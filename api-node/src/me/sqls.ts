import { photoNameSql } from '../common/sqls.ts'
import type { BusinessDb } from '../database/db.ts'
import { photoSql } from '../products/sqls.ts'

// Everything here is shown to employees. List each column, so that a new one never reaches them by accident.

/** Without the daily rate or anything else about their pay. */
export async function listCoworkers(db: BusinessDb) {
  return (
    await db.query(
      `select id, name, phone, ${photoNameSql('employees')} as photo from employees where active order by name, id`,
    )
  ).rows
}

/** For the top of the app. */
export async function getMyBusiness(db: BusinessDb) {
  return (await db.query(`select name, ${photoNameSql('business')} as photo from public.business where id = $1`, [db.businessId])).rows[0]
}

const projectSql = `select p.id, p.name, p.note, p.done, c.name as "partyName"
  from projects p join parties c on c.id = p.party_id`

export async function listMyProjects(db: BusinessDb) {
  return (await db.query(`${projectSql} order by p.done, p.created_at desc`)).rows
}

export async function findProject(db: BusinessDb, id: string) {
  const { rows } = await db.query(`${projectSql} where p.id = $1`, [id])
  return rows[0]
}

export async function listItems(db: BusinessDb, projectId: string) {
  const { rows } = await db.query(
    `select i.name, i.quantity::float8 as quantity, i.size, i.note, i.product_id as "productId", p.code, ${photoSql} as photo
     from project_items i left join products p on p.id = i.product_id
     where i.project_id = $1 order by i.position`,
    [projectId],
  )
  return rows
}
