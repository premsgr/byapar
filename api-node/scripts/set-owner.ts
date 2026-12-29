import { setOwner } from '../src/auth/service.ts'
import { connect, migrate } from '../src/database/db.ts'

const [phone, pin] = process.argv.slice(2)
if (!phone || !pin) {
  console.error('Usage: make set-owner PHONE=<10 digits> PIN=<6 digits>')
  process.exit(1)
}
const db = connect()
await migrate(db)
await setOwner(db, phone, pin)
await db.end()
console.log('Owner saved. Sign in on the phone with the new PIN.')
