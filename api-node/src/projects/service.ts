import { billCustomer, hasBill, isFuture } from '../common/sqls.ts'
import { transaction, type BusinessDb } from '../database/db.ts'
import * as sqls from './sqls.ts'

export { listProjects, setDone, voidCost } from './sqls.ts'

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

/** Undefined when there is no such project. */
export async function getProject(db: BusinessDb, id: string) {
  const project = await sqls.findProject(db, id)
  if (!project) return undefined
  const [items, workers, purchases, costs, materials, bills, payments, customer] = await Promise.all([
    sqls.listItems(db, id),
    sqls.listWorkers(db, id),
    sqls.listPurchases(db, id),
    sqls.listCosts(db, id),
    sqls.listMaterials(db, id),
    sqls.listBills(db, id),
    sqls.listPayments(db, id),
    billCustomer(db, project.partyId),
  ])
  return { ...project, items, workers, purchases, costs, materials, bills, payments, customer }
}

/** Creates the project or replaces its details and items. Returns an error code, or null when saved. */
export function saveProject(db: BusinessDb, id: string, { name, partyId, note = '', items }: Project) {
  return transaction(db, async (tx) => {
    if (!(await sqls.partyExists(tx, partyId))) return 'unknown_party'
    const productIds = [...new Set(items.flatMap((i) => i.productId ?? []))]
    if ((await sqls.countProducts(tx, productIds)) !== productIds.length) return 'unknown_product'
    await sqls.insertProject(tx, id, { name, partyId, note })
    const old = await sqls.lockProject(tx, id)
    if (await hasBill(tx, id)) return 'billed'
    if (old.party_id !== partyId) {
      // These are in the old customer's balance, so the two would no longer match.
      if (await sqls.hasCustomerEntries(tx, id)) return 'project_sold'
    }
    await sqls.updateProject(tx, id, { name, partyId, note })
    // What an older app leaves out must not erase what is there.
    const saved = await sqls.listSavedItems(tx, id)
    const full = items.map((item, n) => {
      const name = item.name.trim()
      const { size = '', note = '', productId = null } =
        (saved[n]?.name === name ? saved[n] : saved.find((s) => s.name === name)) ?? {}
      return { size, note, productId, ...item, name }
    })
    await sqls.deleteItems(tx, id)
    await sqls.insertItems(tx, id, full)
    return null
  })
}

/** Returns an error code, or null when the cost is saved (now or by an earlier identical request). */
export function recordCost(db: BusinessDb, projectId: string, { id, kind, amount, date, note = '' }: Cost) {
  return transaction(db, async (tx) => {
    // The lock makes a retry wait for the first request, then see its cost.
    const project = await sqls.lockProject(tx, projectId)
    if (!project) return 'unknown_project'
    const earlier = await sqls.findSavedCost(tx, projectId, { id, kind, amount, date })
    if (earlier) return earlier.same ? null : 'already_saved'
    if (await isFuture(tx, date)) return 'future_date'
    await sqls.insertCost(tx, projectId, { id, kind, amount, date, note })
    return null
  })
}
