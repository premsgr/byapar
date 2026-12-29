import { AwsClient } from 'aws4fetch'

export type Files = ReturnType<typeof connectFiles>

/** Keeps files in one private MinIO bucket. Phones never reach MinIO: the API passes the bytes on. */
export function connectFiles(url = process.env.MINIO_URL, password = process.env.MINIO_PASSWORD) {
  if (!url || !password) throw new Error('MINIO_URL or MINIO_PASSWORD is not set')
  const client = new AwsClient({
    accessKeyId: 'byapar',
    secretAccessKey: password,
    service: 's3',
    region: 'us-east-1',
    retries: 1,
  })
  const bucket = `${url}/byapar`
  const send = (path: string, init: RequestInit = {}) =>
    client.fetch(bucket + path, { ...init, signal: AbortSignal.timeout(15_000) })

  return {
    async put(key: string, body: Buffer<ArrayBuffer>) {
      let res = await send(`/${key}`, { method: 'PUT', body })
      if (res.status === 404) {
        await send('', { method: 'PUT' }) // The first photo creates the bucket.
        res = await send(`/${key}`, { method: 'PUT', body })
      }
      if (!res.ok) throw new Error(`MinIO refused a file: ${res.status} ${await res.text()}`)
    },
    async get(key: string) {
      const res = await send(`/${key}`)
      if (!res.ok) throw new Error(`MinIO did not return ${key}: ${res.status}`)
      return Buffer.from(await res.arrayBuffer())
    },
  }
}
