import { hashHeader } from '../auth/service.ts'
import { businessIds, type BusinessDb, type Db } from '../database/db.ts'
import type { News, Push } from './firebase.ts'
import * as sqls from './sqls.ts'

/** Where to notify this sign-in, or null to stop. A phone belongs only to whoever signed in on it last. */
export async function setPushId(db: Db, id: string | null, english: boolean, header = '') {
  await sqls.setPushId(db, hashHeader(header), id, english)
}

type Text = Pick<News, 'title' | 'body'>
type Notice = { nepali: Text; english: Text; data: Omit<News['data'], 'business'> }

/** Notifies every phone of one employee, or of the owner when employeeId is null. */
async function notify(db: BusinessDb, push: Push, employeeId: number | null, notice: Notice) {
  const rows = await sqls.listPhones(db, employeeId)
  await Promise.all(
    rows.map(async ({ id, english, name, ownsSeveral }) => {
      const text = english ? notice.english : notice.nepali
      const news = {
        body: text.body,
        title: ownsSeveral ? `${name}: ${text.title}` : text.title,
        data: { ...notice.data, business: String(db.businessId) },
      }
      if (!(await push(id, news))) await sqls.forgetPhone(db, id)
    }),
  )
}

/** Reminds the owner of every business. One that fails does not stop the others. */
export async function remindAll(db: Db, push: Push, remind: typeof notifyDue, onError: (err: unknown) => void) {
  for (const id of await businessIds(db)) await remind(db.business(id), push).catch(onError)
}

// These pass through Google and show on a locked phone, so they never say who or how much.
// An owner of several businesses sees which one it is.
export const notifyAsked = (db: BusinessDb, push: Push) =>
  notify(db, push, null, {
    nepali: { title: 'पेस्कीको माग', body: 'कामदारले पेस्की मागेका छन्। हेर्न थिच्नुहोस्।' },
    english: { title: 'Advance request', body: 'An employee has asked for an advance. Tap to see it.' },
    data: { open: 'advances' },
  })

/** For the employee whose request this is. */
export async function notifyAnswered(db: BusinessDb, push: Push, requestId: string) {
  await notify(db, push, await sqls.findAsker(db, requestId), {
    nepali: { title: 'पेस्कीको जवाफ', body: 'तपाईंको पेस्कीको मागको जवाफ आयो। हेर्न थिच्नुहोस्।' },
    english: { title: 'Advance request answered', body: 'Your advance request has an answer. Tap to see it.' },
    data: { open: 'advances' },
  })
}

/** from is the first day of the month the salary is for, which is often not this month. */
export const notifySalary = (db: BusinessDb, push: Push, employeeId: number, from: string) =>
  notify(db, push, employeeId, {
    nepali: { title: 'तलब', body: 'तपाईंलाई तलब दिएको लेखियो। हेर्न थिच्नुहोस्।' },
    english: { title: 'Salary', body: 'Your salary payment was recorded. Tap to see it.' },
    data: { open: 'salary', from },
  })

/** Reminds the owner, unless today's attendance is saved or there is nobody to mark. */
export async function notifyAttendance(db: BusinessDb, push: Push) {
  if (!(await sqls.isAttendanceMissing(db))) return
  await notify(db, push, null, {
    nepali: { title: 'हाजिरी बाँकी', body: 'आजको हाजिरी सेभ भएको छैन। राख्न थिच्नुहोस्।' },
    english: { title: 'Attendance not marked', body: "Today's attendance is not saved. Tap to mark it." },
    data: { open: 'attendance' },
  })
}

/** Reminds the owner of the money planned for today. */
export async function notifyDue(db: BusinessDb, push: Push) {
  const { receive, pay } = await sqls.countDue(db)
  if (!receive && !pay) return
  const digits = (count: number) => count.toLocaleString('ne-u-nu-deva')
  const nepali = [receive && `${digits(receive)} ठाउँबाट माग्ने`, pay && `${digits(pay)} ठाउँमा दिने`]
  const english = [receive && `${receive} to ask for`, pay && `${pay} to pay`]
  await notify(db, push, null, {
    nepali: { title: 'आजको पैसा', body: `${nepali.filter(Boolean).join(', ')}। हेर्न थिच्नुहोस्।` },
    english: { title: 'Money today', body: `${english.filter(Boolean).join(', ')}. Tap to see.` },
    data: { open: receive ? 'receive' : 'pay' },
  })
}

/** Milliseconds until this hour is next in Nepal, which is 5:45 ahead of UTC all year. */
export function untilReminder(hour: number, now = Date.now()) {
  const [minute, day] = [60_000, 86_400_000]
  const wait = (hour * 60 - 345) * minute - (now % day)
  // A timer can fire a little early. It must not then fire again for the same day.
  return wait > minute ? wait : wait + day
}
