import { readdir, readFile } from 'node:fs/promises'
import pg from 'pg'

// Keep dates as 'YYYY-MM-DD' text; a JS Date would shift them by timezone.
pg.types.setTypeParser(pg.types.builtins.DATE, (v) => v)

export type Db = pg.Pool

export function connect(url = process.env.DATABASE_URL): Db {
  if (!url) throw new Error('DATABASE_URL is not set')
  const db = new pg.Pool({ connectionString: url })
  db.on('error', (err) => console.error('idle database connection failed', err))
  return db
}

export async function transaction<T>(db: Db, run: (tx: pg.PoolClient) => Promise<T>): Promise<T> {
  const tx = await db.connect()
  try {
    await tx.query('begin')
    const result = await run(tx)
    await tx.query('commit')
    return result
  } catch (err) {
    await tx.query('rollback').catch(() => {})
    throw err
  } finally {
    tx.release()
  }
}

/** Thrown in a transaction, not returned, so that everything saved so far is rolled back. The message is the error code. */
export class Refused extends Error {}
export const refusal = (err: unknown) => {
  if (err instanceof Refused) return err.message
  throw err
}

export async function migrate(db: Db) {
  const dir = new URL('../../migrations/', import.meta.url)
  await transaction(db, async (tx) => {
    await tx.query('select pg_advisory_xact_lock(1)')
    await tx.query('create table if not exists migrations (name text primary key)')
    const done = new Set((await tx.query('select name from migrations')).rows.map((r) => r.name))
    for (const name of (await readdir(dir)).sort()) {
      if (done.has(name)) continue
      await tx.query(await readFile(new URL(name, dir), 'utf8'))
      await tx.query('insert into migrations values ($1)', [name])
    }
  })
}
