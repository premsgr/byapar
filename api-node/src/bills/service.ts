import { randomUUID } from 'node:crypto'
import type { PoolClient } from 'pg'
import type { Range } from '../common/schemas.ts'
import { hasBill } from '../common/sqls.ts'
import { Refused, refusal, transaction, type BusinessDb } from '../database/db.ts'
import { insertEntry, voidEntry } from '../entries/sqls.ts'
import { lockParty } from '../parties/sqls.ts'
import { deliverBilled } from '../products/sqls.ts'
import { insertItems, insertProject, lockProject } from '../projects/sqls.ts'
import * as sqls from './sqls.ts'

export { getBill } from './sqls.ts'

/** What the owner can leave off his bills. For a new one, add it here, in pdf.ts and in the app's business_screen.dart. */
export const billParts = ['logo', 'phone', 'pan', 'photo', 'code', 'size', 'signature'] as const
export type BillPart = (typeof billParts)[number]
export type Business = {
  name: string
  address: string
  phone: string
  pan: string
  vatRegistered: boolean
  /** Older apps do not send it, which keeps what was chosen. */
  billHides?: BillPart[]
}
export type NewBill = {
  id: string
  date: string
  /** The same day in the Nepali calendar, which only the app can work out. */
  bsDate: string
  discount: number
  customerAddress: string
  customerPan: string
}
/** A line is a product from stock, or something else with just a name, such as a repair. */
export type Line = { productId?: number; name?: string; quantity: number; price: number }
/**
 * settled is the part paid on the spot.
 * project is one to start with the bill, when the items still have to be made.
 */
export type DirectBill = NewBill & { partyId: number; items: Line[]; settled: number; project?: { id: string; name: string } }
export type Item = {
  name: string
  quantity: number
  price: number
  amount: number
  productId?: number
  code?: string
  size?: string
  /** The product's photo on the day of the bill. A replaced photo stays in the bucket, so it always prints the same. */
  photoKey?: string
}
export type Bill = {
  id: string
  /** The fiscal year and a count, such as 2083/84-7. */
  number: string
  date: string
  bsDate: string
  /** Bills from before there was a choice have no hides and no logoKey. */
  seller: Omit<Business, 'vatRegistered' | 'billHides'> & { hides?: BillPart[]; logoKey?: string }
  customerName: string
  customerAddress: string
  customerPan: string
  items: Item[]
  subtotal: number
  discount: number
  vatRate: number
  vat: number
  total: number
  voided: boolean
}

const vatRate = 13

export async function getBusiness(db: BusinessDb) {
  return { ...(await sqls.getBusiness(db)), vatRate }
}

export async function saveBusiness(db: BusinessDb, business: Business) {
  await sqls.updateBusiness(db, business)
  return getBusiness(db)
}

/** The Nepali fiscal year starts with the fourth month, Shrawan. */
function fiscalYear(bsDate: string) {
  const [year, month] = bsDate.split('-').map(Number)
  const start = month >= 4 ? year : year - 1
  return `${start}/${String((start + 1) % 100).padStart(2, '0')}`
}

/** Numbers and saves the bill. Returns its number and total, or an error code. */
async function insertBill(
  tx: PoolClient,
  businessId: number,
  bill: NewBill,
  from: { projectId: string | null; partyId: number; items: Item[]; subtotal: string },
) {
  // Bills are numbered in order, so they cannot be dated back. The two years differ by 56 or 57.
  const yearGap = Number(bill.bsDate.slice(0, 4)) - Number(bill.date.slice(0, 4))
  if (!(await sqls.isToday(tx, bill.date)) || yearGap < 56 || yearGap > 57) return 'wrong_day'

  // This lock makes bills wait for each other, so no number is used twice or skipped.
  const business = await sqls.lockBusiness(tx, businessId)
  if (!business.name || !business.address || !business.pan) return 'no_business'
  if (!(await sqls.isMore(tx, from.subtotal, bill.discount))) return 'discount_too_much'

  return sqls.insertBill(tx, {
    ...bill,
    ...from,
    fiscalYear: fiscalYear(bill.bsDate),
    seller: {
      name: business.name,
      address: business.address,
      phone: business.phone,
      pan: business.pan,
      hides: business.bill_hides,
      logoKey: business.photo_key ?? undefined,
    },
    vatRate: business.vat_registered ? vatRate : 0,
  })
}

/** Puts the sale made with the bill in the customer's balance. */
async function addSale(
  tx: PoolClient,
  bill: NewBill,
  sale: { partyId: number; projectId: string | null; number: string; amount: string; settled: number },
) {
  const entryId = randomUUID()
  await sqls.insertSale(tx, { ...sale, id: entryId, date: bill.date, note: `बिल नं. ${sale.number}` })
  await sqls.setEntry(tx, bill.id, entryId)
}

/**
 * Makes the project's bill and brings the customer's balance up to its total.
 * Returns an error code, or null when saved (now or by an earlier identical request).
 */
export function createBill(db: BusinessDb, projectId: string, bill: NewBill) {
  return transaction(db, async (tx) => {
    // Customer first, then project: the same order as recordEntry, so the two cannot deadlock.
    await sqls.lockCustomerOf(tx, projectId)
    const project = await lockProject(tx, projectId)
    if (!project) return 'unknown_project'
    const earlier = await sqls.findSavedOfProject(tx, projectId, bill)
    if (earlier) return earlier.same ? null : 'already_saved'
    if (await hasBill(tx, projectId)) return 'billed'

    // Keeps the codes the same until the bill is saved.
    await sqls.lockProductsOf(tx, projectId)
    const lines = await sqls.linesOfProject(tx, projectId)
    const partyId = project.party_id as number
    const saved = await insertBill(tx, db.businessId, bill, { projectId, partyId, ...lines })
    if (typeof saved === 'string') return saved

    const unsold = await sqls.unsoldPart(tx, projectId, saved.total)
    if (Number(unsold) < 0) throw new Refused('sold_more')
    if (Number(unsold) > 0) {
      await addSale(tx, bill, { partyId, projectId, number: saved.number, amount: unsold, settled: 0 })
    }
    return null
  }).catch(refusal)
}

/**
 * Makes a bill from lines, adds its sale to the customer's balance and takes the products out of stock.
 * With a project, it starts that project from the lines instead, and leaves the stock alone.
 * Returns an error code, or null when saved (now or by an earlier identical request).
 */
export function createDirectBill(db: BusinessDb, { partyId, items, settled, project, ...bill }: DirectBill) {
  return transaction(db, async (tx) => {
    // The lock makes a retry wait for the first request, then see its bill.
    if (!(await lockParty(tx, partyId))) return 'unknown_party'
    // Keeps codes and counts still. Always in the same order, so two bills cannot deadlock.
    const productIds = [...new Set(items.flatMap((i) => i.productId ?? []))]
    const products = await sqls.lockProducts(tx, productIds)
    if (products.length !== productIds.length) return 'unknown_product'

    const lines = await sqls.priceLines(tx, items)
    const earlier = await sqls.findSavedDirect(tx, partyId, settled, project?.id ?? null, bill)
    if (earlier) {
      // Without a product's name and code, which may have been changed since.
      const asked = (all: Item[]) => JSON.stringify(all.map((i) => [i.productId ?? i.name, i.quantity, i.price]))
      return earlier.same && asked(earlier.items) === asked(lines.items) ? null : 'already_saved'
    }
    if (products.some((p) => !p.code)) return 'no_code'

    if (project) {
      if (await lockProject(tx, project.id)) return 'already_saved'
      await insertProject(tx, project.id, { name: project.name, partyId, note: '' })
      await insertItems(tx, project.id, lines.items.map(({ name, quantity, price, productId = null, size = '' }) =>
        ({ name, quantity, price, productId, size, note: '' })))
    }
    const projectId = project?.id ?? null
    const saved = await insertBill(tx, db.businessId, bill, { projectId, partyId, ...lines })
    // Thrown, so that the project is not left behind.
    if (typeof saved === 'string') throw new Refused(saved)
    if (settled > Number(saved.total)) throw new Refused('settled_too_much')
    if (project) {
      await addSale(tx, bill, { partyId, projectId, number: saved.number, amount: saved.total, settled: 0 })
      // On its own, so that cancelling the bill leaves the advance. It has the bill's id, for findSavedDirect.
      if (settled) {
        await insertEntry(tx, {
          id: bill.id, partyId, kind: 'received', amount: settled, settled: 0, date: bill.date,
          note: `बिल नं. ${saved.number}`, projectId: project.id, billNumber: '',
        })
      }
      return null
    }
    await addSale(tx, bill, { partyId, projectId: null, number: saved.number, amount: saved.total, settled })
    for (const id of productIds) {
      const quantity = items.reduce((sum, i) => (i.productId === id ? sum + i.quantity : sum), 0)
      await deliverBilled(tx, id, quantity, { id: bill.id, date: bill.date, note: `बिल नं. ${saved.number}` })
    }
    return null
  }).catch(refusal)
}

/** Cancels the bill and the sale made with it, and puts its pieces back in stock. The number stays used. False when there is no such bill. */
export function voidBill(db: BusinessDb, id: string) {
  return transaction(db, async (tx) => {
    await sqls.lockProjectOf(tx, id)
    const bill = await sqls.voidBill(tx, id)
    if (!bill) return false
    await voidEntry(tx, bill.entry_id)
    await sqls.voidMovesOf(tx, id)
    return true
  })
}

/** The bills between two days, the newest first. Cancelled ones are listed but not in the totals. */
export async function listBills(db: BusinessDb, range: Range) {
  return { ...(await sqls.sumBills(db, range)), bills: await sqls.listBills(db, range) }
}
