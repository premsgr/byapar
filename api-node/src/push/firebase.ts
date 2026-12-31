import { createSign } from 'node:crypto'

/** `data` tells the app what to open: `open` is the screen, `business` its id, and `from` the first day of a salary's month. */
export type News = { title: string; body: string; data: { open: 'advances' | 'salary' | 'attendance' | 'receive' | 'pay'; business: string; from?: string } }

/** Sends one notification. False when the app is gone from that phone. */
export type Push = (id: string, news: News) => Promise<boolean>

const tokenUrl = 'https://oauth2.googleapis.com/token'
const base64url = (value: object) => Buffer.from(JSON.stringify(value)).toString('base64url')

/** FIREBASE_KEY is the service account's JSON file in base64. Without it nothing is sent. */
export function connectPush(key = process.env.FIREBASE_KEY): Push {
  if (!key) return async () => true
  let account: { project_id: string; client_email: string; private_key: string }
  try {
    account = JSON.parse(Buffer.from(key, 'base64').toString())
    createSign('RSA-SHA256').update('').sign(account.private_key)
  } catch {
    throw new Error('FIREBASE_KEY is not a service account key file in base64')
  }
  let access = { token: '', until: 0 }

  async function accessToken() {
    const now = Math.floor(Date.now() / 1000)
    if (now < access.until) return access.token
    const claims = {
      iss: account.client_email,
      scope: 'https://www.googleapis.com/auth/firebase.messaging',
      aud: tokenUrl,
      iat: now,
      exp: now + 3600,
    }
    const unsigned = `${base64url({ alg: 'RS256', typ: 'JWT' })}.${base64url(claims)}`
    const signature = createSign('RSA-SHA256').update(unsigned).sign(account.private_key, 'base64url')
    const res = await fetch(tokenUrl, {
      method: 'POST',
      body: new URLSearchParams({
        grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
        assertion: `${unsigned}.${signature}`,
      }),
      signal: AbortSignal.timeout(15_000),
    })
    if (!res.ok) throw new Error(`Google refused FIREBASE_KEY: ${res.status} ${await res.text()}`)
    const { access_token, expires_in } = (await res.json()) as { access_token: string; expires_in: number }
    access = { token: access_token, until: now + expires_in - 60 }
    return access_token
  }

  // shortcut: sent once, not retried when Google is down; the app shows the same news when it is opened.
  return async (id, { title, body, data }) => {
    const res = await fetch(`https://fcm.googleapis.com/v1/projects/${account.project_id}/messages:send`, {
      method: 'POST',
      headers: { authorization: `Bearer ${await accessToken()}`, 'content-type': 'application/json' },
      body: JSON.stringify({
        message: {
          fid: id,
          notification: { title, body },
          data,
          // The tag makes a newer notification replace the older one of its kind, from the same business.
          android_v2: { ttl: '86400s', remote_notification: { notification: { tag: `${data.open}-${data.business}` } } },
        },
      }),
      signal: AbortSignal.timeout(15_000),
    })
    if (res.ok) return true
    const error = await res.text()
    if (res.status === 404 && error.includes('UNREGISTERED')) return false
    throw new Error(`Firebase refused a notification: ${res.status} ${error}`)
  }
}
