import type { BusinessDb } from '../database/db.ts'
import type { ProductOption } from './service.ts'

const columns = 'id, type, name, letters'

export async function listOptions(db: BusinessDb) {
  return (await db.query(`select ${columns} from product_options order by lower(name), id`)).rows
}

/** Undefined when the name or the letters are already used. */
export async function insertOption(db: BusinessDb, { type, name, letters }: ProductOption) {
  const { rows } = await db.query(
    `insert into product_options (type, name, letters) values ($1, $2, $3)
     on conflict do nothing returning ${columns}`,
    [type, name.trim(), letters],
  )
  return rows[0]
}

export async function updateOption(db: BusinessDb, id: string, { type, name, letters }: ProductOption) {
  const { rows } = await db.query(
    `update product_options set name = $3, letters = $4 where id = $1 and type = $2 returning ${columns}`,
    [id, type, name.trim(), letters],
  )
  return rows[0]
}
