import { hashHeader } from '../auth/service.ts'
import type { Db } from '../database/db.ts'
import type { News, Push } from './firebase.ts'

/** Where to notify this sign-in, or null to stop. A phone belongs only to whoever signed in on it last. */
export async function setPushId(db: Db, id: string | null, english: boolean, header = '') {
  await db.query(
    `update sessions set push_id = case when token_hash = $2 then $1::text end,
       english = case when token_hash = $2 then $3 else english end
     where token_hash = $2 or push_id = $1`,
    [id, hashHeader(header), english],
  )
}

type Text = Pick<News, 'title' | 'body'>
type Notice = { nepali: Text; english: Text; data: News['data'] }

/** Notifies every phone of one employee, or of the owner when employeeId is null. */
async function notify(db: Db, push: Push, employeeId: number | null, notice: Notice) {
  const { rows } = await db.query(
    `select s.push_id as id, s.english from sessions s join users u on u.id = s.user_id
     where u.employee_id is not distinct from $1::int and s.push_id is not null and s.expires_at > now()`,
    [employeeId],
  )
  await Promise.all(
    rows.map(async ({ id, english }) => {
      const news = { ...(english ? notice.english : notice.nepali), data: notice.data }
      if (!(await push(id, news))) await db.query('update sessions set push_id = null where push_id = $1', [id])
    }),
  )
}

// These pass through Google and show on a locked phone, so they never say who or how much.
export const notifyAsked = (db: Db, push: Push) =>
  notify(db, push, null, {
    nepali: { title: 'पेस्कीको माग', body: 'कामदारले पेस्की मागेका छन्। हेर्न थिच्नुहोस्।' },
    english: { title: 'Advance request', body: 'An employee has asked for an advance. Tap to see it.' },
    data: { open: 'advances' },
  })

/** For the employee whose request this is. */
export async function notifyAnswered(db: Db, push: Push, requestId: string) {
  const { rows } = await db.query('select employee_id from advance_requests where id = $1', [requestId])
  await notify(db, push, rows[0].employee_id, {
    nepali: { title: 'पेस्कीको जवाफ', body: 'तपाईंको पेस्कीको मागको जवाफ आयो। हेर्न थिच्नुहोस्।' },
    english: { title: 'Advance request answered', body: 'Your advance request has an answer. Tap to see it.' },
    data: { open: 'advances' },
  })
}

/** from is the first day of the month the salary is for, which is often not this month. */
export const notifySalary = (db: Db, push: Push, employeeId: number, from: string) =>
  notify(db, push, employeeId, {
    nepali: { title: 'तलब', body: 'तपाईंलाई तलब दिएको लेखियो। हेर्न थिच्नुहोस्।' },
    english: { title: 'Salary', body: 'Your salary payment was recorded. Tap to see it.' },
    data: { open: 'salary', from },
  })

/** Reminds the owner, unless today's attendance is saved or there is nobody to mark. */
export async function notifyAttendance(db: Db, push: Push) {
  const { rows } = await db.query(
    `select exists (select 1 from employees where active) and not exists (
       select 1 from attendance where work_date = (now() at time zone 'Asia/Kathmandu')::date
     ) as missing`,
  )
  if (!rows[0].missing) return
  await notify(db, push, null, {
    nepali: { title: 'हाजिरी बाँकी', body: 'आजको हाजिरी सेभ भएको छैन। राख्न थिच्नुहोस्।' },
    english: { title: 'Attendance not marked', body: "Today's attendance is not saved. Tap to mark it." },
    data: { open: 'attendance' },
  })
}

/** Reminds the owner of the money planned for today. */
export async function notifyDue(db: Db, push: Push) {
  const { rows } = await db.query(
    `select count(*) filter (where kind = 'receive')::int as receive, count(*) filter (where kind = 'pay')::int as pay
     from reminders where closed_at is null and due_date = (now() at time zone 'Asia/Kathmandu')::date`,
  )
  const { receive, pay } = rows[0] as { receive: number; pay: number }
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
