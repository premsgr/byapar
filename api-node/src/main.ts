import { buildApp } from './app.ts'
import { connect, migrate } from './database/db.ts'
import { connectPush } from './push/firebase.ts'
import { notifyAttendance, notifyDue, remindAll, untilReminder } from './push/service.ts'
import { connectFiles } from './storage/files.ts'

const db = connect()
await migrate(db)
const push = connectPush()
const app = buildApp(db, connectFiles(), push, true)
await app.listen({ host: '0.0.0.0', port: Number(process.env.PORT ?? 3000) })

// shortcut: skipped when the server is down at that hour; the app shows it too when it is opened.
function remindDaily(hour: number, remind: typeof notifyDue) {
  setTimeout(() => {
    const log = (err: unknown) => app.log.error(err)
    remindAll(db, push, remind, log).catch(log)
    remindDaily(hour, remind)
  }, untilReminder(hour)).unref()
}
remindDaily(9, notifyDue)
remindDaily(18, notifyAttendance)

for (const signal of ['SIGINT', 'SIGTERM']) {
  process.once(signal, async () => {
    await app.close()
    await db.end()
  })
}
