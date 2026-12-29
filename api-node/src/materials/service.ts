import { isFutureSql } from '../common/sql.ts'
import { transaction, type Db } from '../database/db.ts'

export type NewMaterial = { name: string; unit: string }
export type Move = {
  id: string
  kind: 'in' | 'used' | 'found' | 'lost'
  quantity: number
  /** For one unit. When material is used for a project, it decides the project's cost. */
  price?: number
  projectId?: string
  date: string
  note?: string
}

// price is what one unit cost the last time some came in, or null.
const materialSql = `
  select m.id, m.name, m.unit,
    coalesce((select sum(change) from material_moves where material_id = m.id and voided_at is null), 0)::float8
      as quantity,
    (select price from material_moves
      where material_id = m.id and voided_at is null and kind = 'in' and price > 0
      order by move_date desc, created_at desc limit 1)::float8 as price
  from materials m`

export async function listMaterials(db: Db) {
  return (await db.query(`${materialSql} order by m.name, m.id`)).rows
}

/** Undefined when there is no such material. */
export async function getMaterial(db: Db, id: string | number) {
  const material = (await db.query(`${materialSql} where m.id = $1`, [id])).rows[0]
  if (!material) return undefined
  const { rows } = await db.query(
    `select v.id, v.kind, v.quantity::float8 as quantity, v.price::float8 as price, v.move_date as date, v.note,
       v.voided_at is not null as voided, p.name as "projectName"
     from material_moves v left join projects p on p.id = v.project_id
     where v.material_id = $1 order by v.move_date desc, v.created_at desc`,
    [id],
  )
  return { ...material, moves: rows }
}

/** Null when the name is already used. */
export async function createMaterial(db: Db, { name, unit }: NewMaterial) {
  const { rows } = await db.query(
    'insert into materials (name, unit) values ($1, $2) on conflict (lower(name)) do nothing returning id',
    [name.trim(), unit.trim()],
  )
  return rows[0] ? getMaterial(db, rows[0].id) : null
}

/** Undefined when there is no such material, null when the name is already used. */
export async function updateMaterial(db: Db, id: string, { name, unit }: NewMaterial) {
  try {
    await db.query('update materials set name = $2, unit = $3 where id = $1', [id, name.trim(), unit.trim()])
  } catch (err) {
    if ((err as { code?: string }).code === '23505') return null // unique_violation
    throw err
  }
  return getMaterial(db, id)
}

const hasSql = `
  select coalesce(sum(change), 0) >= round($2::numeric, 2) as enough
  from material_moves where material_id = $1 and voided_at is null`

/** Returns an error code, or null when the move is saved (now or by an earlier identical request). */
export function recordMove(
  db: Db,
  materialId: number,
  { id, kind, quantity, price = 0, projectId, date, note = '' }: Move,
) {
  return transaction(db, async (tx) => {
    // The lock keeps the count still, and makes a retry wait and then see the first request's move.
    const material = await tx.query('select 1 from materials where id = $1 for update', [materialId])
    if (!material.rowCount) return 'unknown_material'
    const earlier = await tx.query(
      `select (material_id, kind, quantity, price, project_id, move_date) is not distinct from
         ($2::int, $3::text, round($4::numeric, 2), round($5::numeric, 2), $6::uuid, $7::date) as same
       from material_moves where id = $1`,
      [id, materialId, kind, quantity, price, projectId, date],
    )
    if (earlier.rows[0]) return earlier.rows[0].same ? null : 'already_saved'
    if ((await tx.query(isFutureSql, [date])).rows[0].future) return 'future_date'
    if (projectId) {
      if (kind !== 'used') return 'not_for_project'
      if (!(await tx.query('select 1 from projects where id = $1', [projectId])).rowCount) return 'unknown_project'
    }
    if ((kind === 'used' || kind === 'lost') && !(await tx.query(hasSql, [materialId, quantity])).rows[0].enough) {
      return 'not_enough'
    }
    await tx.query(
      `insert into material_moves (id, material_id, kind, quantity, price, project_id, move_date, note)
       values ($1, $2, $3, $4, $5, $6, $7, $8)`,
      [id, materialId, kind, quantity, price, projectId, date, note],
    )
    return null
  })
}

/** Keeps the row but stops it counting. Returns an error code, or null when cancelled. */
export function voidMove(db: Db, id: string) {
  return transaction(db, async (tx) => {
    const material = await tx.query(
      'select id from materials where id = (select material_id from material_moves where id = $1) for update',
      [id],
    )
    if (!material.rowCount) return 'not_found'
    const move = (await tx.query('select change, voided_at from material_moves where id = $1', [id])).rows[0]
    if (move.voided_at) return null
    // What came in must not have been used already. Cancelling a use only adds stock.
    if (!(await tx.query(hasSql, [material.rows[0].id, move.change])).rows[0].enough) return 'moved_on'
    await tx.query('update material_moves set voided_at = now() where id = $1', [id])
    return null
  })
}
