import type { Db } from '../database/db.ts'

/** A kind of furniture or a colour, with the letters it has in a product code. */
export type ProductOption = { type: 'kind' | 'colour'; name: string; letters: string }

const columns = 'id, type, name, letters'

export async function listOptions(db: Db) {
  return (await db.query(`select ${columns} from product_options order by lower(name), id`)).rows
}

export async function createOption(db: Db, { type, name, letters }: ProductOption) {
  const { rows } = await db.query(
    `insert into product_options (type, name, letters) values ($1, $2, $3)
     on conflict do nothing returning ${columns}`,
    [type, name.trim(), letters],
  )
  return rows[0] ?? 'option_taken'
}

/** Codes already given keep their old letters. Returns the changed option or an error code. */
export async function updateOption(db: Db, id: string, { type, name, letters }: ProductOption) {
  try {
    const { rows } = await db.query(
      `update product_options set name = $3, letters = $4 where id = $1 and type = $2 returning ${columns}`,
      [id, type, name.trim(), letters],
    )
    return rows[0] ?? 'not_found'
  } catch (err) {
    if ((err as { code?: string }).code === '23505') return 'option_taken' // unique_violation
    throw err
  }
}
