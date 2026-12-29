import Fastify from 'fastify'
import { advanceRoutes } from './advances/controller.ts'
import { attendanceRoutes } from './attendance/controller.ts'
import { authRoutes, pinRoutes, profileRoutes, requireRole } from './auth/controller.ts'
import { billRoutes } from './bills/controller.ts'
import { idText, uuid } from './common/schemas.ts'
import type { Db } from './database/db.ts'
import { employeeRoutes } from './employees/controller.ts'
import { entryRoutes } from './entries/controller.ts'
import { materialRoutes } from './materials/controller.ts'
import { meRoutes } from './me/controller.ts'
import { partyRoutes } from './parties/controller.ts'
import { paymentRoutes } from './payments/controller.ts'
import { productOptionRoutes } from './product-options/controller.ts'
import { productRoutes } from './products/controller.ts'
import { projectRoutes } from './projects/controller.ts'
import { pushRoutes } from './push/controller.ts'
import type { Push } from './push/firebase.ts'
import { reminderRoutes } from './reminders/controller.ts'
import { salaryRoutes } from './salary/controller.ts'
import type { Files } from './storage/files.ts'
import { acceptPhotos, photoRoutes } from './storage/photos.ts'

export function buildApp(db: Db, files: Files, push: Push, logger = false) {
  // Coercion would turn a missing (null) amount into 0, so wrong types are rejected instead.
  const app = Fastify({ logger, ajv: { customOptions: { coerceTypes: false, removeAdditional: false } } })

  app.get('/health', async () => {
    await db.query('select 1')
    return { ok: true }
  })
  authRoutes(app, db)

  app.register(async (app) => {
    requireRole(app, db, 'any')
    pinRoutes(app, db)
    pushRoutes(app, db)
  })

  // All that employees can use, apart from their PIN, notifications and some photos.
  app.register(async (app) => {
    requireRole(app, db, 'employee')
    acceptPhotos(app)
    meRoutes(app, db, files, push)
  })

  // Everything registered in here is only for the owner.
  app.register(async (app) => {
    requireRole(app, db, 'owner')
    acceptPhotos(app)
    profileRoutes(app, db)
    photoRoutes(app, db, files, 'users', idText)
    employeeRoutes(app, db)
    photoRoutes(app, db, files, 'employees', idText)
    attendanceRoutes(app, db)
    salaryRoutes(app, db)
    paymentRoutes(app, db, push)
    advanceRoutes(app, db, push)
    partyRoutes(app, db)
    entryRoutes(app, db)
    reminderRoutes(app, db)
    photoRoutes(app, db, files, 'entries', uuid)
    projectRoutes(app, db)
    productRoutes(app, db)
    photoRoutes(app, db, files, 'products', idText)
    productOptionRoutes(app, db)
    materialRoutes(app, db)
    billRoutes(app, db, files)
    photoRoutes(app, db, files, 'business', { const: 'true' }) // Its only row.
  })

  return app
}
