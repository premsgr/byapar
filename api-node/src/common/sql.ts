import type { PoolClient } from 'pg'

/** $1 is the date to check, against today in Nepal. */
export const isFutureSql = `select $1::date > (now() at time zone 'Asia/Kathmandu')::date as future`

/** Names the current photo, so that the app knows when it was replaced. Null when there is none. */
export const photoNameSql = (table: string) => `split_part(${table}.photo_key, '/', 3)`

/** $1 is the party. Its address and PAN, to fill in the next bill. */
export const billCustomerSql = `
  select coalesce(b.customer_address, '') as address, coalesce(nullif(p.pan, ''), b.customer_pan, '') as pan
  from parties p left join bills b on b.party_id = p.id
  where p.id = $1 order by b.created_at desc limit 1`

/** True while the project has a bill that is not cancelled. Lock the project first. */
export async function hasBill(tx: PoolClient, projectId: string) {
  const { rowCount } = await tx.query('select 1 from bills where project_id = $1 and voided_at is null', [projectId])
  return rowCount !== 0
}
