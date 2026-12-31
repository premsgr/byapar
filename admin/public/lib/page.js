// Small helpers for the page. Names from the server go in as text, never as HTML.
export const $ = (id) => document.getElementById(id)
export const element = (tag, text = '', className = '') =>
  Object.assign(document.createElement(tag), { textContent: text, className })
export const showMessage = (text) => ($('message').textContent = text)

/** Runs action when the form is sent, and shows what went wrong in the form. */
export function onSubmit(form, action) {
  form.addEventListener('submit', async (event) => {
    event.preventDefault()
    const button = form.querySelector('button.main')
    const error = form.querySelector('.error')
    error.textContent = ''
    button.disabled = true
    try {
      await action(form.elements)
    } catch (err) {
      error.textContent = err.message
    } finally {
      button.disabled = false
    }
  })
}

/** Opens a dialog with an empty form. */
export function openForm(dialog) {
  const form = dialog.querySelector('form')
  form.reset()
  form.querySelector('.error').textContent = ''
  dialog.showModal()
}

export function digits(input, count, label) {
  const value = input.value.trim()
  if (!new RegExp(`^[0-9]{${count}}$`).test(value)) throw new Error(`${label} must be ${count} digits`)
  return value
}
