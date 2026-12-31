import { readdir, readFile } from 'node:fs/promises'
import pg from 'pg'

// Keep dates as 'YYYY-MM-DD' text; a JS Date would shift them by timezone.
pg.types.setTypeParser(pg.types.builtins.DATE, (v) => v)

type Connection = {
  query(text: string, values?: unknown[]): Promise<pg.QueryResult>
  connect(): Promise<pg.PoolClient>
}
/** Anything that runs queries: a connection, or one transaction on it. */
export type Queryable = Pick<Connection, 'query'>
/** The tables that all businesses share, in the public schema. */
export type Db = Connection & { business(id: number): BusinessDb; end(): Promise<void> }
/**
 * One business's own tables. Its search path has no other schema, so a shared table must be written
 * public.users: a query with the wrong connection fails, instead of reading another business.
 */
export type BusinessDb = Connection & { businessId: number }

const schemaOf = (businessId: number) => {
  if (!Number.isSafeInteger(businessId) || businessId < 1) throw new Error('not a business id')
  return `business_${businessId}`
}

export function connect(url = process.env.DATABASE_URL): Db {
  if (!url) throw new Error('DATABASE_URL is not set')
  const pool = new pg.Pool({ connectionString: url })
  pool.on('error', (err) => console.error('idle database connection failed', err))

  // All businesses share the connections, so each one remembers which schema it was last used for.
  const last = new WeakMap<pg.PoolClient, string>()
  const inSchema = (schema: string): Connection => {
    const connect = async () => {
      const client = await pool.connect()
      if (last.get(client) === schema) return client
      try {
        await client.query(`set search_path to ${schema}`)
      } catch (err) {
        client.release(true)
        throw err
      }
      last.set(client, schema)
      return client
    }
    return {
      connect,
      async query(text, values) {
        const client = await connect()
        try {
          return await client.query(text, values)
        } finally {
          client.release()
        }
      },
    }
  }
  return {
    ...inSchema('public'),
    business: (businessId) => ({ ...inSchema(schemaOf(businessId)), businessId }),
    end: () => pool.end(),
  }
}

export async function transaction<T>(db: Connection, run: (tx: pg.PoolClient) => Promise<T>): Promise<T> {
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

/** Runs the files of migrations/<folder> that this schema has not had yet. */
async function runMigrations(tx: pg.PoolClient, folder: 'public' | 'business', schema: string) {
  const dir = new URL(`../../migrations/${folder}/`, import.meta.url)
  const { rows } = await tx.query('select name from public.migrations where schema = $1', [schema])
  const done = new Set(rows.map((r) => r.name))
  await tx.query(`set local search_path to ${schema}`)
  for (const name of (await readdir(dir)).sort()) {
    if (done.has(name)) continue
    await tx.query(await readFile(new URL(name, dir), 'utf8'))
    await tx.query('insert into public.migrations values ($1, $2)', [schema, name])
  }
  await tx.query('set local search_path to public')
}

/** Makes the tables of a new business. In the caller's transaction, so that a failure leaves nothing behind. */
export async function createSchema(tx: pg.PoolClient, businessId: number) {
  const schema = schemaOf(businessId)
  await tx.query(`create schema ${schema}`)
  await runMigrations(tx, 'business', schema)
}

export async function businessIds(db: Db) {
  return (await db.query('select id from public.business order by id')).rows.map((r) => r.id as number)
}

export async function migrate(db: Db) {
  await transaction(db, async (tx) => {
    await tx.query('select pg_advisory_xact_lock(1)')
    await tx.query(
      'create table if not exists public.migrations (schema text, name text, primary key (schema, name))',
    )
    await runMigrations(tx, 'public', 'public')
    const { rows } = await tx.query('select id from public.business order by id')
    for (const { id } of rows) await runMigrations(tx, 'business', schemaOf(id))
  })
}
