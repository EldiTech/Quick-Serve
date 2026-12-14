// The sign-up page. It makes a QuickServe customer account, the same kind the
// app makes (lib/account/firebase_account_repository.dart, signUp). It never
// makes an owner: an owner is an account with an admins/{uid} document, and no
// page can write those (firestore.rules).
//
// It runs its own Firebase instance that keeps the new account in memory only,
// so a store manager signed in on another tab stays signed in.
import { firebaseConfig, databaseId } from './firebase/firebase-public.js';
import { validateName, validateEmail, validatePhone, validateNewPassword } from './lib/validate.js';
import { accountMessage } from './lib/account-errors.js';

const SDK = 'https://www.gstatic.com/firebasejs/11.10.0';
const $ = (id) => document.getElementById(id);

// ================================================================ Firebase, loaded once

let connecting = null;

/** Loads Firebase and sets up this page's own instance; after a failed load, the next call tries again. */
function connect() {
  if (!connecting) {
    connecting = Promise.all([
      import(`${SDK}/firebase-app.js`),
      import(`${SDK}/firebase-auth.js`),
      import(`${SDK}/firebase-firestore.js`),
    ]).then(([appSdk, authSdk, dbSdk]) => {
      const app = appSdk.initializeApp(firebaseConfig, 'signup');
      return {
        auth: authSdk.initializeAuth(app, { persistence: authSdk.inMemoryPersistence }),
        db: dbSdk.getFirestore(app, databaseId),
        authSdk,
        dbSdk,
      };
    });
    connecting.catch(() => { connecting = null; });
  }
  return connecting;
}
connect().catch(() => {}); // start now; a failure is reported when the form is sent

// ================================================================ form helpers (as in the store manager)

/** Shows a button at work (spinner, new label, can't be pressed again), or restores it. */
function setBusy(btn, busy, label) {
  const text = btn.querySelector('.btn__label');
  if (busy) {
    btn.dataset.idle = text.textContent;
    text.textContent = label;
    btn.classList.add('is-busy');
    btn.disabled = true;
    btn.setAttribute('aria-busy', 'true');
  } else {
    text.textContent = btn.dataset.idle ?? text.textContent;
    delete btn.dataset.idle;
    btn.classList.remove('is-busy');
    btn.disabled = false;
    btn.removeAttribute('aria-busy');
  }
}

/** Marks a field as wrong and shows why under it. */
function fieldError(id, message) {
  const input = $(id);
  const msg = input.closest('.field').querySelector(':scope > .field__error');
  msg.id ||= `${id}-error`;
  msg.textContent = message;
  msg.hidden = false;
  input.setAttribute('aria-invalid', 'true');
  const described = new Set((input.getAttribute('aria-describedby') ?? '').split(/\s+/).filter(Boolean));
  described.add(msg.id);
  input.setAttribute('aria-describedby', [...described].join(' '));
}

function clearField(field) {
  const msg = field.querySelector(':scope > .field__error');
  for (const input of field.querySelectorAll('[aria-invalid]')) {
    input.removeAttribute('aria-invalid');
    const described = (input.getAttribute('aria-describedby') ?? '').split(/\s+/).filter((id) => id && id !== msg?.id);
    if (described.length) input.setAttribute('aria-describedby', described.join(' '));
    else input.removeAttribute('aria-describedby');
  }
  if (msg) msg.hidden = true;
}

// ================================================================ the form

const form = $('signup-form');
const submit = $('signup-submit');
const formError = $('signup-error');
const FIELD_INPUT = { email: 'su-email', password: 'su-password' };

// Typing in a field clears its own message.
form.addEventListener('input', (e) => {
  const field = e.target.closest('.field');
  if (field) clearField(field);
});

$('su-password-toggle').addEventListener('click', (e) => {
  const toggle = e.currentTarget;
  const show = toggle.getAttribute('aria-pressed') !== 'true';
  toggle.setAttribute('aria-pressed', String(show));
  $('su-password').type = show ? 'text' : 'password';
});

form.addEventListener('submit', async (e) => {
  e.preventDefault();
  if (submit.disabled) return;
  for (const field of form.querySelectorAll('.field')) clearField(field);
  formError.hidden = true;

  const name = $('su-name').value.trim();
  const email = $('su-email').value.trim();
  const phone = $('su-phone').value.trim();
  const password = $('su-password').value;
  const wrong = [
    ['su-name', validateName(name)],
    ['su-email', validateEmail(email)],
    ['su-phone', validatePhone(phone)],
    ['su-password', validateNewPassword(password)],
  ].filter(([, message]) => message);
  if (wrong.length) {
    for (const [id, message] of wrong) fieldError(id, message);
    $(wrong[0][0]).focus();
    return;
  }

  setBusy(submit, true, 'Creating your account…');
  let firebase = null;
  let user;
  try {
    firebase = await connect();
    ({ user } = await firebase.authSdk.createUserWithEmailAndPassword(firebase.auth, email, password));
  } catch (err) {
    setBusy(submit, false);
    // If Firebase itself didn't load, the connection is the problem.
    const { message, field } = accountMessage(firebase ? err?.code : 'network-request-failed', 'signUp');
    if (field) {
      fieldError(FIELD_INPUT[field], message);
      $(FIELD_INPUT[field]).focus();
    } else {
      formError.textContent = message;
      formError.hidden = false;
    }
    return;
  }

  // The account exists from here on, so whatever happens next, the person is told it was made.
  const emailed = await finishAccount(firebase, user, name, phone);
  showDone(name, user.email ?? email, emailed);
});

/**
 * As the app does: saves the name and the profile, and sends the confirmation
 * link. Each failure is logged, not shown (the account exists either way).
 * Then signs out. Resolves true/false for whether the link went, or null if
 * that is still unknown after 10 seconds.
 */
async function finishAccount({ auth, db, authSdk, dbSdk }, user, name, phone) {
  const logged = (what) => (err) => console.warn(`${what} failed:`, err);
  let emailed = null;
  const work = Promise.all([
    authSdk.updateProfile(user, { displayName: name }).catch(logged('Saving the name on the account')),
    dbSdk.setDoc(dbSdk.doc(db, 'users', user.uid), {
      name,
      email: user.email,
      phone,
      createdAt: dbSdk.serverTimestamp(),
    }).catch(logged('Saving the new profile')),
    authSdk.sendEmailVerification(user).then(
      () => { emailed = true; },
      (err) => { emailed = false; logged('Sending the confirmation link')(err); },
    ),
  ]);
  // A bad connection mustn't keep the person waiting.
  await Promise.race([work, new Promise((resolve) => setTimeout(resolve, 10000))]);
  await authSdk.signOut(auth).catch(logged('Signing out'));
  return emailed;
}

function showDone(name, email, emailed) {
  const firstName = name.split(/\s+/)[0];
  $('signup-done-title').textContent = `You're all set, ${firstName}!`;
  // The address in bold, so the person can check it's the one they meant.
  const address = document.createElement('b');
  address.textContent = email;
  $('signup-done-text').replaceChildren(...(emailed === false
    ? ["Your account is ready, but the confirmation link didn't go out. Log in to the QuickServe app with ", address, ' and send it again from there.']
    : ['We sent a link to ', address, '. Open it to confirm your address, then log in to the QuickServe app with this email.']));
  form.reset(); // the password doesn't stay on the page
  setBusy(submit, false);
  $('signup-start').hidden = true;
  $('signup-note').hidden = true;
  $('signup-back').hidden = true;
  $('signup-done').hidden = false;
  $('signup-done-title').focus();
}
