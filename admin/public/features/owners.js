import { api } from '../lib/api.js'
import { $, digits, onSubmit, openForm, showMessage } from '../lib/page.js'

/** How an owner is shown. An admin may have no name. */
export const ownerLabel = (name, phone) => [name, phone].filter(Boolean).join(', ')
export const listOwners = () => api('GET', '/admin/owners')

const dialog = $('reset-pin')
let ownerId

export function openResetPin(id, label) {
  ownerId = id
  $('reset-who').textContent = label
  openForm(dialog)
}

onSubmit(dialog.querySelector('form'), async (fields) => {
  await api('PUT', `/admin/owners/${ownerId}/pin`, { pin: digits(fields.pin, 6, 'The PIN') })
  dialog.close()
  showMessage('The new PIN is saved.')
})
