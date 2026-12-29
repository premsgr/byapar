import { photoNameSql } from '../common/sql.ts'
import type { Db } from '../database/db.ts'
import { photoSql } from '../products/service.ts'

// Everything here is shown to employees. List each column, so that a new one never reaches them by accident.

/** Without the daily rate or anything else about their pay. */
export async function listCoworkers(db: Db) {
  return (
    await db.query(
      `select id, name, phone, ${photoNameSql('employees')} as photo from employees where active order by name, id`,
    )
  ).rows
}

/** For the top of the app. */
export async function getMyBusiness(db: Db) {
  return (await db.query(`select name, ${photoNameSql('business')} as photo from business`)).rows[0]
}

const projectSql = `select p.id, p.name, p.note, p.done, c.name as "partyName"
  from projects p join parties c on c.id = p.party_id`

export async function listMyProjects(db: Db) {
  return (await db.query(`${projectSql} order by p.done, p.created_at desc`)).rows
}

/** What to make, without prices. Undefined when there is no such project. */
export async function getMyProject(db: Db, id: string) {
  const project = (await db.query(`${projectSql} where p.id = $1`, [id])).rows[0]
  if (!project) return undefined
  const { rows } = await db.query(
    `select i.name, i.quantity::float8 as quantity, i.size, i.note, i.product_id as "productId", p.code, ${photoSql} as photo
     from project_items i left join products p on p.id = i.product_id
     where i.project_id = $1 order by i.position`,
    [id],
  )
  return { ...project, items: rows }
}
