// The only place that talks to the API and knows the sign-in.
const messages = {
  wrong_login: 'Wrong phone number or PIN. After 5 wrong tries you have to wait, longer each time.',
  signed_out: 'You were signed out. Sign in again.',
  phone_taken: 'This phone number already has a login. If it is an owner, choose "Someone who already has a login".',
  unknown_owner: 'This owner is no longer there. Reload the page.',
  offline: 'Could not reach the server. Try again.',
}

let onSignedOut = () => {}
/** Called with a message when the server no longer accepts the sign-in. */
export const whenSignedOut = (action) => (onSignedOut = action)

export const isSignedIn = () => sessionStorage.getItem('token') !== null
export const signOut = () => sessionStorage.removeItem('token')
export async function signIn(phone, pin) {
  const { token } = await api('POST', '/admin/login', { phone, pin })
  sessionStorage.setItem('token', token)
}

/** Throws an error with a message to show. */
export async function api(method, path, body) {
  let res
  try {
    res = await fetch(path, {
      method,
      headers: {
        ...(body && { 'content-type': 'application/json' }),
        authorization: `Bearer ${sessionStorage.getItem('token') ?? ''}`,
      },
      body: body && JSON.stringify(body),
    })
  } catch {
    throw new Error(messages.offline)
  }
  const data = await res.json().catch(() => ({}))
  if (res.ok) return data
  if (data.error === 'signed_out') {
    signOut()
    onSignedOut(messages.signed_out)
  }
  throw new Error(messages[data.error] ?? 'Could not save this. Check what you typed and try again.')
}
