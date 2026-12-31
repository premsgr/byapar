import type { BusinessDb } from '../database/db.ts'
import * as sqls from './sqls.ts'

export { getMyBusiness, listCoworkers, listMyProjects } from './sqls.ts'

/** What to make, without prices. Undefined when there is no such project. */
export async function getMyProject(db: BusinessDb, id: string) {
  const project = await sqls.findProject(db, id)
  if (!project) return undefined
  return { ...project, items: await sqls.listItems(db, id) }
}
