import { showBusinesses } from './features/businesses.js'
import { setUpLogin } from './features/login.js'
import { api, isSignedIn, signOut, whenSignedOut } from './lib/api.js'
import { $, showMessage } from './lib/page.js'

async function showHome() {
  $('login').hidden = true
  $('home').hidden = $('sign-out').hidden = false
  showMessage('')
  await showBusinesses()
}

function showLogin(message = '') {
  for (const dialog of document.querySelectorAll('dialog')) dialog.close()
  $('home').hidden = $('sign-out').hidden = true
  $('login').hidden = false
  $('login').querySelector('.error').textContent = message
}

setUpLogin(showHome)
whenSignedOut(showLogin)
$('sign-out').addEventListener('click', () => {
  api('POST', '/admin/logout').catch(() => {}) // Without a connection it ends by itself after 12 hours.
  signOut()
  showLogin()
})
for (const button of document.querySelectorAll('.cancel')) {
  button.addEventListener('click', () => button.closest('dialog').close())
}

if (isSignedIn()) showHome()
else showLogin()
