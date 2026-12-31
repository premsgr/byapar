import { signIn } from '../lib/api.js'
import { $, onSubmit } from '../lib/page.js'

/** onDone is called after a sign-in. */
export function setUpLogin(onDone) {
  const form = $('login').querySelector('form')
  onSubmit(form, async (fields) => {
    await signIn(fields.phone.value.trim(), fields.pin.value.trim())
    form.reset()
    await onDone()
  })
}
