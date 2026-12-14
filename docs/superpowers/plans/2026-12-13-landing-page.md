# Landing page, sign-up and owner-only sign-in Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `/` shows a QuickServe landing page with smooth motion, `/signup` makes customer accounts, `/manage` is the store manager, and only owners get past its sign-in.

**Architecture:** Three plain pages served by `Products/serve.mjs` (clean URLs). Pure helpers live in `Products/lib/*.js` (tested with `node:test`); pages import them as ES modules. Public pages load only `firebase-public.js`; the manager keeps `firebase-config.js`. Pages hand off with cross-document view transitions, with a fade fallback.

**Tech Stack:** HTML, CSS, ES modules, Firebase JS SDK 11.10.0 from gstatic, Node 26 (`node:test`) for tests, Edge + puppeteer-core in the scratchpad for screenshots and flows (not installed into the project).

**Spec:** `docs/superpowers/specs/2026-12-13-landing-page-design.md`

## Global Constraints

- No build step, nothing installed into the project. Not a git repo: no commit steps.
- Addresses: `/` landing, `/signup` sign-up, `/manage` store manager; `/manage/` and `/signup/` redirect (301) to the slash-less form.
- Firestore database id `default`; Firebase SDK URLs exactly as in `Products/app.js` (11.10.0).
- Brand: tokens from `Products/styles.css` `:root`, Nunito from `fonts/Nunito.ttf`, logo `img/quickserve_logo.png`, mark `img/quickserve_mark.png`.
- Passwords at least 8 characters. Profile `users/{uid}` keys only `name`, `email`, `phone`, `createdAt` (server timestamp).
- Owner = account with an `admins/{uid}` document. No client code writes `admins`.
- `index.html` and `signup.html` never import `firebase-config.js`.
- Every animation has a `prefers-reduced-motion` fallback; no content is hidden when scripts fail.
- No invented proof: no customer counts, reviews, testimonials, press.

## Review Focus

1. An owner signed in on `/manage` in one tab while someone signs up in another tab: the owner stays signed in (Task 4 flow test).
2. Sign-up with an email that already has an account: message on the email field, nothing created (Task 4 unit + flow test).
3. Firestore unreachable while the landing page loads: the stores section settles on a message within 10 s, never an endless placeholder; the rest of the page works (Task 5 flow test with requests blocked).
4. Scripts off, or reduce motion on: every section's content is visible (Task 6 screenshots with JS disabled and with reduced motion).
5. Back button after leaving the landing page through the fade fallback: the page is visible, not faded out (Task 6 flow test, `pageshow` with `persisted`).

---

### Task 1: Shared store helpers

**Files:**
- Create: `Products/lib/stores.js`, `Products/test/stores.test.mjs`
- Modify: `Products/app.js` (delete the moved definitions, import them)

**Interfaces:**
- Produces (named exports of `lib/stores.js`): `TILES` (same object as today), `numberOr(v)`, `plain(t)`, `badge(name) → string`, `validImage(v) → boolean`, `categoriesOf(store) → string[]`, `categoryLabel(store) → string`, `categoryKinds(label) → ('food'|'cup')[]`, `tileColors(key) → [from, to]`, `menuOrder(a, b) → number`.

- [ ] **Step 1: Write the failing tests** (`node:test` + `node:assert/strict`)
  - `badge('Store 12') === '12'`, `badge('west side') === 'W'`, `badge('  ') === '?'`
  - `validImage('data:image/png;base64,AAAA') === true`, `validImage('https://x.y/a.png') === false`
  - `categoryLabel({ categories: ['Food', 'Beverages'] }) === 'Food & Beverages'`, `categoryLabel({ category: 'Food and Beverages' }) === 'Food & Beverages'`, `categoryLabel({ category: 'Snacks' }) === 'Snacks'`
  - `categoryKinds('Food & Beverages')` deep-equals `['food', 'cup']`; `categoryKinds('Kape')` deep-equals `['cup']`; `categoryKinds('')` deep-equals `[]`
  - `tileColors('nope')` deep-equals `['#3F74CC', '#1D4FA3']`; `tileColors('bun')` deep-equals `['#EFA45A', '#C9772C']`
  - `[{name:'B',order:2},{name:'A',order:2},{name:'C',order:1},{name:'D'}].sort(menuOrder).map(s => s.name)` deep-equals `['D','C','A','B']`
- [ ] **Step 2: Run** `cd Products && node --test "test/*.test.mjs"` — expect FAIL (module not found).
- [ ] **Step 3: Implement** by moving the bodies from `app.js` unchanged; `categoryKinds` is the test half of today's `categoryIcons` (`food` when the plain label has "food"; `cup` on `/bever|drink|coffee|tea|kape/`). In `app.js`, `categoryIcons(label)` becomes `categoryKinds(label).map((k) => icon(k))`.
- [ ] **Step 4: Run tests** — expect PASS. Load the manager, sign in as admin, open a store: cards, tiles, categories and order look as before (screenshot).

### Task 2: Owner-only sign-in

**Files:**
- Create: `Products/lib/owner-login.js`, `Products/lib/account-errors.js`, `Products/test/owner-login.test.mjs`, `Products/test/account-errors.test.mjs`
- Modify: `Products/app.js` (login submit, `checkAdmin`, views), `Products/index.html` (renamed in Task 3; edit sign-in markup), `Products/styles.css` (sign-in notes)

**Interfaces:**
- Produces: `classifyLogin(identifier, password, gate) → 'gate' | 'gate-wrong' | 'email' | 'unknown'` (identifier trimmed; gate username compared case-insensitively; `EMAIL = /^[^@\s]+@[^@\s]+\.[^@\s]+$/`, exported).
- Produces: `accountMessage(code, action) → { message, field }`, `action` is `'logIn' | 'signUp'`, `field` is `'email' | 'password' | null`; accepts codes with or without the `auth/` prefix.

- [ ] **Step 1: Write the failing tests**
  - `classifyLogin(' Admin ', 'admin', {username:'admin',password:'admin'}) === 'gate'`; `(..., 'nope', ...) === 'gate-wrong'`; `('ana@example.com', 'x', gate) === 'email'`; `('ana', 'x', gate) === 'unknown'`; `('', 'x', gate) === 'unknown'`
  - `accountMessage('auth/invalid-credential','logIn')` deep-equals `{ message: "That email and password don't match.", field: null }` (same for `wrong-password`, `user-not-found`, `invalid-login-credentials`)
  - `accountMessage('auth/email-already-in-use','signUp')` deep-equals `{ message: 'There is already an account with this email.', field: 'email' }`
  - `accountMessage('invalid-email','signUp').field === 'email'`; `accountMessage('auth/weak-password','signUp')` deep-equals `{ message: 'Choose a stronger password: at least 8 characters.', field: 'password' }`
  - `accountMessage('auth/network-request-failed','logIn').message === "You're offline. Check your connection and try again."`; `accountMessage('auth/too-many-requests','logIn').message === 'Too many tries in a row. Wait a minute, then try again.'`; unknown code → `'Something went wrong. Try again.'`
- [ ] **Step 2: Run tests** — expect FAIL.
- [ ] **Step 3: Implement both modules** (messages as in the tests; the rest mirror `lib/account/account_errors.dart`).
- [ ] **Step 4: Wire the sign-in** in `app.js`:
  - Submit: empty checks as today, then `classifyLogin`. `gate` → today's Firebase sign-in as `firebaseAccount`. `gate-wrong` / `unknown` → today's "That username or password is not right." `email` → `signInWithEmailAndPassword(auth, id, password)`; errors via `accountMessage(code, 'logIn')`.
  - `checkAdmin`: no `admins/{uid}` document → remember `user.email`, `await signOut(auth)`; `handleUser(null)` then shows the login view with `#login-error`: "`{email}` isn't a store owner account, so it can't open the store manager. Only store owners can sign in here." and keeps the email in the field.
  - Delete the `not-admin` view and its code (`uid`, `copy-uid`, `check-again`, `console-link`, `VIEWS` entry).
  - Markup: label "Email or username"; lead "For QuickServe store owners. Sign in to manage your stores, menus and add-ons."; under the card "Owner accounts are set up by QuickServe." and a "Back to home" link to `/`.
- [ ] **Step 5: Run tests** — expect PASS. Browser: `admin`/`admin` reaches Stores; `admin`/`wrong` shows the username message; a non-owner email account (Task 4's test account, or a throwaway one created in the flow script) shows the refusal and is signed out (reload stays on sign-in).

### Task 3: Pages and addresses, static landing page

**Files:**
- Rename: `Products/index.html` → `Products/manage.html`
- Create: `Products/index.html` (landing), `Products/landing.css`, `Products/firebase-public.js`, `Products/test/server.test.mjs`
- Modify: `Products/serve.mjs`, `Products/firebase-config.js` (re-export public part), `Products/start.cmd` (unchanged URL is fine; check), `Products/README.md`

**Interfaces:**
- Produces: `firebase-public.js` exports `firebaseConfig`, `databaseId`; `firebase-config.js` re-exports both and keeps `localLogin`, `firebaseAccount`.
- Produces: landing markup hooks for Tasks 5–6: `#how`, `#stores`, `#owners`, `#store-list` (stores grid), `#phone-stores` (phone row), `#stores-status`, `[data-reveal]` on section parts, `#demo-switch`, `#demo-card`.

- [ ] **Step 1: Write the failing server test**: spawn `node serve.mjs` with `PORT=5391`, wait for its log line, then: `GET /` 200 and body contains `Order ahead.`; `GET /manage` 200 and contains `id="login-form"`; `GET /manage/` 301 with `Location: /manage`; `GET /signup` 200 and contains `id="signup-form"` (passes after Task 4); `GET /serve.mjs`, `/README.md`, `/start.cmd`, `/test/server.test.mjs` → 404; `GET /firebase-public.js` 200 `text/javascript`; `GET /nope` 404.
- [ ] **Step 2: Run** — expect FAIL.
- [ ] **Step 3: Server**: extension-less path → `<path>.html` if it exists; trailing slash (not root) → 301 to the trimmed path; add `test` to hidden; log `QuickServe: http://localhost:5173 (store manager: /manage)`.
- [ ] **Step 4: Landing page, still** (no motion yet). One `h1`, sections in this order, copy fixed here:
  - Top bar (sticky, `.brand` same markup as the manager): links How it works · Stores · For store owners; buttons **Create account** (`/signup`) and **Owner sign in** (`/manage`). Phone: links hidden, both buttons kept compact.
  - Hero: h1 "Order ahead. Skip the line."; text "QuickServe lets you pre-order food and drinks from local stores, pay before you arrive, and pick up the moment it's ready."; buttons **Create your account** · **See the stores** (`#stores`); right: phone drawing the app's guest Home (logo, Guest pill, "Hello, guest!", "What are you ordering today?", "Popular stores · See all", `#phone-stores`, bottom bar Home · Stores · About app · Log In).
  - `#how` "How it works" — "Order on your phone before you leave. Walk in, pick it up, go." `<ol>`: Pick a store / Every partner store and its full menu, in one app. · Make it yours / Choose the size and add-ons, and leave a note for the store. · Pay ahead with GCash / Pay before you get there, so there's nothing to settle at the counter. · Pick up when it's ready / Choose a pickup time and get a heads-up when your order is ready. Each with a small drawing in the app's style (store tiles; size chips Medium ₱50 / Large ₱60 and "Salty cream +₱15"; "Total ₱98 · Pay with GCash"; "Your order is ready · Pick up at the counter").
  - `#stores` on a navy field: "Stores on QuickServe" — "Straight from the app. When a store joins, it shows up here too." `#store-list`, `#stores-status`.
  - `#owners` "For store owners" — "Put your menu in front of every QuickServe customer, and keep it right from one page." Four points: Your own store page · Sold out in one switch · Your terms, up front · See it before you save (texts per spec conversation); **Sign in to the store manager** (`/manage`); "Owner accounts are set up by QuickServe." Right: demo with a manager product row (`#demo-switch`) and the app card (`#demo-card`).
  - Closing: "One account for every store." — "Create it here, then log in to the QuickServe app with the same email." **Create your account**.
  - Footer: logo, "Pre-ordering for local food and drink stores.", the links, "© 2026 QuickServe".
  - In `<head>`: `<script>` that forwards `#/…` hashes: `location.replace('/manage' + location.hash)`.
- [ ] **Step 5: Run tests** — expect PASS except the `/signup` case. Screenshots at 1440, 768, 390: one `h1`, headings ≤ 2 lines, equal margins, no horizontal scroll.

### Task 4: Sign-up page

**Files:**
- Create: `Products/signup.html`, `Products/signup.js`, `Products/lib/validate.js`, `Products/test/validate.test.mjs`
- Modify: `Products/styles.css` (password toggle, success state)

**Interfaces:**
- Consumes: `accountMessage` (Task 2), `firebaseConfig`, `databaseId` (Task 3).
- Produces: `validateName(v)`, `validateEmail(v)`, `validatePhone(v)`, `validateNewPassword(v)` → message or `null`; `MIN_PASSWORD = 8`.

- [ ] **Step 1: Write the failing tests**: `validateName('') === 'Enter your name.'`, `validateName('x'.repeat(61)) === 'Keep it under 60 characters.'`, `validateEmail('') === 'Enter your email address.'`, `validateEmail('ana@x') === "That email address doesn't look right."`, `validateEmail(' ana@example.com ') === null`, `validatePhone('') === 'Enter your phone number.'`, `validatePhone('0917 123 4567') === null`, `validatePhone('+63 (917) 123-4567') === null`, `validatePhone('call me') === 'Use numbers only, like 0917 123 4567.'`, `validateNewPassword('1234567') === 'Use at least 8 characters.'`, `validateNewPassword('12345678') === null`. Regexes as in `lib/auth/validators.dart`.
- [ ] **Step 2: Run** — expect FAIL.
- [ ] **Step 3: Implement `lib/validate.js`**, then the page: same app bar and card as the manager's sign-in; title "Create your account", lead "One account for every store."; fields Full name, Email, Phone number (placeholder `0917 123 4567`), Password (show/hide button, hint "At least 8 characters."); button **Create account** (busy "Creating your account…", disabled while busy); under the card "We'll email you a link to confirm your address." and "Back to home".
- [ ] **Step 4: `signup.js`**: `initializeApp(firebaseConfig, 'signup')` + `initializeAuth(app, { persistence: inMemoryPersistence })`; on submit: validate → `createUserWithEmailAndPassword` → `updateProfile({ displayName })` → `setDoc(users/{uid}, { name, email: user.email, phone, createdAt: serverTimestamp() })` and `sendEmailVerification(user)` (each failure logged, not shown: the account exists) → `signOut`. Errors via `accountMessage(code, 'signUp')` on their field or the form. Success replaces the form: "You're all set, {first name}!" — "We sent a link to {email}. Open it to confirm your address, then log in to the QuickServe app with this email." **Back to home**.
- [ ] **Step 5: Run tests** — all PASS (server `/signup` included). Flow (scratchpad script): admin signs in on `/manage` in tab A; tab B signs up `qs-test-<time>@example.com`; success shows; same email again → "There is already an account with this email."; tab A reloads and is still on Stores; that account on `/manage` gets the refusal. Clean up: sign in as the test account in Node, delete `users/{uid}`, delete the user.

### Task 5: Live stores on the landing page

**Files:**
- Create: `Products/landing.js`
- Modify: `Products/index.html`, `Products/landing.css`

**Interfaces:**
- Consumes: `lib/stores.js` (Task 1), `firebase-public.js` (Task 3).

- [ ] **Step 1: Implement**: one `onSnapshot(collection(db, 'stores'))`, sorted with `menuOrder`; fills `#store-list` (logo when `validImage(image)`, else the tile colour and `badge`; name; category line with `categoryKinds` icons) and the phone row with the first 5. Skeletons until the first answer; after 10 s without one, or on error, `#stores-status` says "The store list couldn't load right now." with **Try again**; empty list says "The first stores are on their way."
- [ ] **Step 2: Demo**: `#demo-switch` (a real `role="switch"` checkbox) toggles `#demo-card` between available and sold out ("Sold out" pill, greyed photo). Works by keyboard.
- [ ] **Step 3: Verify**: screenshots show the real stores; with gstatic and Firestore requests blocked the status message appears within 10 s and the rest of the page is intact.

### Task 6: Motion

**Files:**
- Create: `Products/lib/transitions.js`
- Modify: `Products/landing.css`, `Products/landing.js`, `Products/styles.css`, `Products/index.html`, `Products/manage.html`, `Products/signup.html`

**Interfaces:**
- Produces: `lib/transitions.js` (self-running module on all three pages): for same-origin page links when cross-document view transitions are unsupported, fades `body` out (`.is-leaving`, 160 ms) then navigates; removes `.is-leaving` on `pageshow`.

- [ ] **Step 1: Page hand-off**: in `styles.css` `@view-transition { navigation: auto; }` inside `prefers-reduced-motion: no-preference`; `.brand { view-transition-name: brand; }`; old root fades out 200 ms, new root fades and rises 12 px over 380 ms `cubic-bezier(.16,1,.3,1)`.
- [ ] **Step 2: Landing**: `html.js` set in `<head>`; hero parts enter on load (stagger 80 ms, rise 24 px, 700 ms); `[data-reveal]` parts rise 24 px and fade in once, 80 ms apart, when their section is 15 % visible (IntersectionObserver); top bar gains a solid surface after the first 8 px of scroll (sentinel observer); `scroll-behavior: smooth` with `scroll-margin-top` for the bar; buttons and cards: hover lift/darken 120–180 ms, press `scale(.98)`; phone drifts up to 24 px with scroll where `animation-timeline: view()` is supported; demo pill pops (scale .8 → 1, 200 ms).
- [ ] **Step 3: Reduced motion and no-JS**: under `prefers-reduced-motion: reduce` nothing travels, reveals are instant, scrolling jumps; without JS, `[data-reveal]` is visible.
- [ ] **Step 4: Verify**: screenshots mid-scroll at 1440 and 390 show content appearing; reduced-motion and JS-disabled screenshots show every section; landing → Owner sign in → back shows the landing fully visible; Edge shows the brand staying put during the hand-off.

### Task 7: Docs and final check

**Files:**
- Modify: `Products/README.md`

- [ ] **Step 1: README**: the three addresses; sign-up makes customer accounts (app accounts); sign-in is owners only; owners are accounts with an `admins` document, added by hand (never by the pages); public pages load `firebase-public.js` only.
- [ ] **Step 2: Final run**: `node --test "test/*.test.mjs"` all PASS; screenshots of `/`, `/signup`, `/manage` at 1440, 768, 390, read one by one; fix and re-shoot what looks wrong.
