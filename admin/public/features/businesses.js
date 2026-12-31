import { api } from '../lib/api.js'
import { $, digits, element, onSubmit, openForm, showMessage } from '../lib/page.js'
import { listOwners, openResetPin, ownerLabel } from './owners.js'

const day = new Intl.DateTimeFormat('en-GB', { dateStyle: 'medium', timeZone: 'Asia/Kathmandu' })

function businessItem(business) {
  const owner = ownerLabel(business.ownerName, business.ownerPhone)
  const about = element('div')
  about.append(
    element('h3', business.name),
    element('p', `Owner: ${owner}`),
    element('p', `Created ${day.format(new Date(business.createdAt))}`, 'meta'),
  )
  const reset = element('button', 'Reset PIN')
  reset.setAttribute('aria-label', `Reset the PIN of ${owner}`)
  reset.addEventListener('click', () => openResetPin(business.ownerId, owner))
  const item = element('li')
  item.append(about, reset)
  return item
}

export async function showBusinesses() {
  try {
    const businesses = await api('GET', '/admin/businesses')
    $('businesses').replaceChildren(...businesses.map(businessItem))
    if (!businesses.length) showMessage('No businesses yet. Create the first one.')
  } catch (err) {
    showMessage(err.message)
  }
}

const dialog = $('new-business')
const form = dialog.querySelector('form')
let requestId

function showOwnerFields() {
  const isNew = form.elements.owner.value === 'new'
  $('new-owner').hidden = !isNew
  $('existing-owner').hidden = isNew
}
form.addEventListener('change', showOwnerFields)

$('add').addEventListener('click', async () => {
  try {
    const owners = await listOwners()
    form.elements.ownerId.replaceChildren(...owners.map((o) => new Option(ownerLabel(o.name, o.phone), o.id)))
    requestId = crypto.randomUUID() // Kept until it is saved, so that trying again does not create two.
    openForm(dialog)
    showOwnerFields()
  } catch (err) {
    showMessage(err.message)
  }
})

function ownerFrom(fields) {
  if (fields.owner.value === 'existing') return { id: Number(fields.ownerId.value) }
  const name = fields.ownerName.value.trim()
  if (!name) throw new Error("Enter the owner's name")
  return { name, phone: digits(fields.phone, 10, "The owner's phone"), pin: digits(fields.pin, 6, 'The PIN') }
}

onSubmit(form, async (fields) => {
  const name = fields.name.value.trim()
  if (!name) throw new Error('Enter the business name')
  await api('POST', '/admin/businesses', { requestId, name, owner: ownerFrom(fields) })
  dialog.close()
  showMessage(`${name} was created. Its owner can sign in to the app now.`)
  await showBusinesses()
})
