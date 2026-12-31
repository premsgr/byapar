import { setAdmin } from '../src/auth/service.ts'
import { connect, migrate } from '../src/database/db.ts'

const [phone, pin] = process.argv.slice(2)
if (!phone || !pin) {
  console.error('Usage: make set-admin PHONE=<10 digits> PIN=<6 digits>')
  process.exit(1)
}
const db = connect()
await migrate(db)
await setAdmin(db, phone, pin)
await db.end()
console.log('Admin saved. Sign in to the admin app.')
