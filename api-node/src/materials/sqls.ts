import type { PoolClient } from 'pg'
import type { BusinessDb } from '../database/db.ts'
import type { Move, NewMaterial } from './service.ts'

// price is what one unit cost the last time some came in, or null.
const materialSql = `
  select m.id, m.name, m.unit,
    coalesce((select sum(change) from material_moves where material_id = m.id and voided_at is null), 0)::float8
      as quantity,
    (select price from material_moves
      where material_id = m.id and voided_at is null and kind = 'in' and price > 0
      order by move_date desc, created_at desc limit 1)::float8 as price
  from materials m`

export async function listMaterials(db: BusinessDb) {
  return (await db.query(`${materialSql} order by m.name, m.id`)).rows
}

export async function findMaterial(db: BusinessDb, id: string | number) {
  const { rows } = await db.query(`${materialSql} where m.id = $1`, [id])
  return rows[0]
}

export async function listMoves(db: BusinessDb, materialId: string | number) {
  const { rows } = await db.query(
    `select v.id, v.kind, v.quantity::float8 as quantity, v.price::float8 as price, v.move_date as date, v.note,
       v.voided_at is not null as voided, p.name as "projectName"
     from material_moves v left join projects p on p.id = v.project_id
     where v.material_id = $1 order by v.move_date desc, v.created_at desc`,
    [materialId],
  )
  return rows
}

/** Undefined when the name is already used. */
export async function insertMaterial(db: BusinessDb, { name, unit }: NewMaterial) {
  const { rows } = await db.query(
    'insert into materials (name, unit) values ($1, $2) on conflict (lower(name)) do nothing returning id',
    [name.trim(), unit.trim()],
  )
  return rows[0]
}

export async function updateMaterial(db: BusinessDb, id: string, { name, unit }: NewMaterial) {
  await db.query('update materials set name = $2, unit = $3 where id = $1', [id, name.trim(), unit.trim()])
}

export async function lockMaterial(tx: PoolClient, id: number) {
  const { rowCount } = await tx.query('select 1 from materials where id = $1 for update', [id])
  return rowCount !== 0
}

/** Undefined when nothing has this id yet. same is false when it is a different one. */
export async function findSaved(
  tx: PoolClient,
  materialId: number,
  { id, kind, quantity, price, projectId, date }: Move & { price: number },
) {
  const { rows } = await tx.query(
    `select (material_id, kind, quantity, price, project_id, move_date) is not distinct from
       ($2::int, $3::text, round($4::numeric, 2), round($5::numeric, 2), $6::uuid, $7::date) as same
     from material_moves where id = $1`,
    [id, materialId, kind, quantity, price, projectId, date],
  )
  return rows[0]
}

export async function projectExists(tx: PoolClient, id: string) {
  const { rowCount } = await tx.query('select 1 from projects where id = $1', [id])
  return rowCount !== 0
}

export async function hasEnough(tx: PoolClient, materialId: number, quantity: number | string) {
  const { rows } = await tx.query(
    `select coalesce(sum(change), 0) >= round($2::numeric, 2) as enough
     from material_moves where material_id = $1 and voided_at is null`,
    [materialId, quantity],
  )
  return rows[0].enough as boolean
}

export async function insertMove(
  tx: PoolClient,
  materialId: number,
  { id, kind, quantity, price, projectId, date, note }: Move & { price: number },
) {
  await tx.query(
    `insert into material_moves (id, material_id, kind, quantity, price, project_id, move_date, note)
     values ($1, $2, $3, $4, $5, $6, $7, $8)`,
    [id, materialId, kind, quantity, price, projectId, date, note],
  )
}

export async function lockMaterialOf(tx: PoolClient, moveId: string) {
  const { rows } = await tx.query(
    'select id from materials where id = (select material_id from material_moves where id = $1) for update',
    [moveId],
  )
  return rows[0]
}

export async function findMove(tx: PoolClient, id: string) {
  const { rows } = await tx.query('select change, voided_at from material_moves where id = $1', [id])
  return rows[0]
}

export async function voidMove(tx: PoolClient, id: string) {
  await tx.query('update material_moves set voided_at = now() where id = $1', [id])
}
