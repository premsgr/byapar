import { billCustomerSql, hasBill, isFutureSql, photoNameSql } from '../common/sql.ts'
import { transaction, type Db } from '../database/db.ts'
import { photoSql } from '../products/service.ts'

export type Item = {
  name: string
  quantity: number
  price: number
  // An app that does not know one of these yet leaves it out.
  size?: string
  /** Special requirements. */
  note?: string
  /** Null for something not in the list of products. */
  productId?: number | null
}
export type Project = { name: string; partyId: number; note?: string; items: Item[] }
export type Cost = {
  id: string
  kind: 'labour' | 'material' | 'other'
  amount: number
  date: string
  note?: string
}

// price is what the customer agreed to pay; sold is the part already added to the customer's balance.
// discount is the one on the bill and any given later. due is what the customer has still to pay for the project.
export const projectSql = `
  select p.id, p.name, p.note, p.done, p.party_id as "partyId", c.name as "partyName",
    i.price::float8 as price, (coalesce(b.discount, 0) + e.discount)::float8 as discount, e.sold::float8 as sold,
    e.received::float8 as received, (coalesce(b.total, i.price) - e.received - e.discount)::float8 as due,
    (a.labour + k.labour)::float8 as labour, (e.bought + k.material + m.used)::float8 as material, k.other::float8 as other,
    (a.labour + k.labour + e.bought + k.material + m.used + k.other)::float8 as cost,
    (i.price - coalesce(b.discount, 0) - e.discount - a.labour - k.labour - e.bought - k.material - m.used - k.other)::float8 as profit
  from projects p
  join parties c on c.id = p.party_id
  left join bills b on b.project_id = p.id and b.voided_at is null
  cross join lateral (
    select coalesce(sum(amount), 0) as price from project_items where project_id = p.id
  ) i
  cross join lateral (
    select coalesce(sum(earned), 0) as labour from attendance where project_id = p.id
  ) a
  cross join lateral (
    select coalesce(sum(amount) filter (where kind = 'purchase'), 0) as bought,
      coalesce(sum(amount) filter (where kind = 'sale'), 0) as sold,
      coalesce(sum(case kind when 'received' then amount when 'sale' then settled end), 0) as received,
      coalesce(sum(amount) filter (where kind = 'discount'), 0) as discount
    from entries where project_id = p.id and voided_at is null
  ) e
  cross join lateral (
    select coalesce(sum(amount) filter (where kind = 'labour'), 0) as labour,
      coalesce(sum(amount) filter (where kind = 'material'), 0) as material,
      coalesce(sum(amount) filter (where kind = 'other'), 0) as other
    from project_costs where project_id = p.id and voided_at is null
  ) k
  cross join lateral (
    select coalesce(sum(cost), 0) as used from material_moves where project_id = p.id and voided_at is null
  ) m`

export async function listProjects(db: Db) {
  return (await db.query(`${projectSql} order by p.done, p.created_at desc`)).rows
}

/** Undefined when there is no such project. */
export async function getProject(db: Db, id: string) {
  const project = (await db.query(`${projectSql} where p.id = $1`, [id])).rows[0]
  if (!project) return undefined
  const [items, workers, purchases, costs, materials, bills, payments, customer] = await Promise.all([
    db.query(
      `select i.name, i.size, i.note, i.quantity::float8 as quantity, i.price::float8 as price, i.amount::float8 as amount,
         i.product_id as "productId", p.code, ${photoSql} as photo
       from project_items i left join products p on p.id = i.product_id
       where i.project_id = $1 order by i.position`,
      [id],
    ),
    db.query(
      `select e.id as "employeeId", e.name, ${photoNameSql('e')} as photo, sum(a.hours)::float8 as hours, sum(a.earned)::float8 as earned
       from attendance a join employees e on e.id = a.employee_id
       where a.project_id = $1 and a.hours > 0 group by e.id order by e.name, e.id`,
      [id],
    ),
    db.query(
      `select e.id, e.party_id as "partyId", p.name as "partyName", e.amount::float8 as amount,
         e.entry_date as date, e.note
       from entries e join parties p on p.id = e.party_id
       where e.project_id = $1 and e.kind = 'purchase' and e.voided_at is null
       order by e.entry_date desc, e.created_at desc`,
      [id],
    ),
    db.query(
      `select id, kind, amount::float8 as amount, cost_date as date, note, voided_at is not null as voided
       from project_costs where project_id = $1 order by cost_date desc, created_at desc`,
      [id],
    ),
    db.query(
      `select v.id, v.material_id as "materialId", m.name, m.unit, v.quantity::float8 as quantity,
         v.cost::float8 as cost, v.move_date as date
       from material_moves v join materials m on m.id = v.material_id
       where v.project_id = $1 and v.voided_at is null order by v.move_date desc, v.created_at desc`,
      [id],
    ),
    db.query(
      `select id, fiscal_year || '-' || number as number, bill_date as date, vat::float8 as vat,
         total::float8 as total, voided_at is not null as voided
       from bills where project_id = $1 order by created_at desc`,
      [id],
    ),
    db.query(
      `select id, kind, (case kind when 'sale' then settled else amount end)::float8 as amount,
         entry_date as date, note, voided_at is not null as voided
       from entries
       where project_id = $1 and (kind in ('received', 'discount') or (kind = 'sale' and settled > 0))
       order by entry_date desc, created_at desc`,
      [id],
    ),
    db.query(billCustomerSql, [project.partyId]),
  ])
  return {
    ...project,
    items: items.rows,
    workers: workers.rows,
    purchases: purchases.rows,
    costs: costs.rows,
    materials: materials.rows,
    bills: bills.rows,
    payments: payments.rows,
    customer: customer.rows[0],
  }
}

/** Creates the project or replaces its details and items. Returns an error code, or null when saved. */
export function saveProject(db: Db, id: string, { name, partyId, note = '', items }: Project) {
  return transaction(db, async (tx) => {
    if (!(await tx.query('select 1 from parties where id = $1', [partyId])).rowCount) return 'unknown_party'
    const productIds = [...new Set(items.flatMap((i) => i.productId ?? []))]
    const products = await tx.query('select 1 from products where id = any($1::int[])', [productIds])
    if (products.rowCount !== productIds.length) return 'unknown_product'
    await tx.query(
      `insert into projects (id, party_id, name, note) values ($1, $2, $3, $4) on conflict (id) do nothing`,
      [id, partyId, name.trim(), note],
    )
    const old = await tx.query('select party_id from projects where id = $1 for update', [id])
    if (await hasBill(tx, id)) return 'billed'
    if (old.rows[0].party_id !== partyId) {
      // These are in the old customer's balance, so the two would no longer match.
      const entries = await tx.query(
        `select 1 from entries where project_id = $1 and kind <> 'purchase' and voided_at is null`,
        [id],
      )
      if (entries.rowCount) return 'project_sold'
    }
    await tx.query('update projects set party_id = $2, name = $3, note = $4 where id = $1', [
      id,
      partyId,
      name.trim(),
      note,
    ])
    // What an older app leaves out must not erase what is there.
    const { rows: saved } = await tx.query(
      `select name, size, note, product_id as "productId" from project_items where project_id = $1 order by position`,
      [id],
    )
    const full = items.map((item, n) => {
      const name = item.name.trim()
      const { size = '', note = '', productId = null } =
        (saved[n]?.name === name ? saved[n] : saved.find((s) => s.name === name)) ?? {}
      return { size, note, productId, ...item, name }
    })
    await tx.query('delete from project_items where project_id = $1', [id])
    await tx.query(
      `insert into project_items (project_id, position, name, quantity, price, product_id, size, note)
       select $1, x.position, x.name, x.quantity, x.price, x.product_id, x.size, x.note
       from unnest($2::text[], $3::numeric[], $4::numeric[], $5::int[], $6::text[], $7::text[])
         with ordinality as x(name, quantity, price, product_id, size, note, position)`,
      [
        id,
        full.map((i) => i.name),
        full.map((i) => i.quantity),
        full.map((i) => i.price),
        full.map((i) => i.productId),
        full.map((i) => i.size.trim()),
        full.map((i) => i.note.trim()),
      ],
    )
    return null
  })
}

/** False when there is no such project. */
export async function setDone(db: Db, id: string, done: boolean) {
  return (await db.query('update projects set done = $2 where id = $1', [id, done])).rowCount === 1
}

/** Returns an error code, or null when the cost is saved (now or by an earlier identical request). */
export function recordCost(db: Db, projectId: string, { id, kind, amount, date, note = '' }: Cost) {
  return transaction(db, async (tx) => {
    // The lock makes a retry wait for the first request, then see its cost.
    const project = await tx.query('select 1 from projects where id = $1 for update', [projectId])
    if (!project.rowCount) return 'unknown_project'
    const earlier = await tx.query(
      `select (project_id, kind, amount, cost_date) = ($2::uuid, $3::text, round($4::numeric, 2), $5::date) as same
       from project_costs where id = $1`,
      [id, projectId, kind, amount, date],
    )
    if (earlier.rows[0]) return earlier.rows[0].same ? null : 'already_saved'
    if ((await tx.query(isFutureSql, [date])).rows[0].future) return 'future_date'
    await tx.query(
      `insert into project_costs (id, project_id, kind, amount, cost_date, note) values ($1, $2, $3, $4, $5, $6)`,
      [id, projectId, kind, amount, date, note],
    )
    return null
  })
}

/** Keeps the row but stops it counting. False when there is no such cost. */
export async function voidCost(db: Db, id: string) {
  const { rowCount } = await db.query(
    'update project_costs set voided_at = coalesce(voided_at, now()) where id = $1',
    [id],
  )
  return rowCount === 1
}
