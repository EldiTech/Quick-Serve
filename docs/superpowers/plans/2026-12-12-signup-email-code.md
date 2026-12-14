# Sign-up with a 6-digit email code Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** New customers prove their email with a 6-digit code before their QuickServe account exists, then meet an animated welcome screen.

**Architecture:** A new Vercel project in `server/` exposes two JSON endpoints (`send-code`, `verify`). Pure logic in `server/lib/signup.js` takes its store, mailer and auth as arguments; adapters wire it to Firestore (Admin SDK, database `default`), Firebase Auth (Admin SDK) and Brevo. The Flutter app swaps `signUp` for `sendSignupCode` + `completeSignup` (an HTTP client, then a normal Firebase sign-in), shows a code step inside the sign-up ticket, and replaces sign-up with `WelcomeScreen` on success.

**Tech Stack:** Node 20+ ESM, `firebase-admin` ^13, `node:test`; Vercel Node functions; Brevo transactional email API; Flutter, `http` ^1.

**Spec:** `docs/superpowers/specs/2026-12-12-signup-email-code-design.md`

## Global Constraints

- Code: 6 digits, `crypto.randomInt(0, 1_000_000)` zero-padded; lives 10 minutes (`CODE_TTL_MS = 600_000`).
- Resend: no sooner than 60 s after the last send (`RESEND_MS = 60_000`); at most 5 sends per email per hour; at most 20 sends per IP per hour.
- At most 5 wrong tries per code (`MAX_ATTEMPTS = 5`); then the code is dead.
- Stored as `HMAC-SHA256(CODE_SECRET, normalisedEmail + ':' + code)` hex at `signupCodes/{sha256(normalisedEmail)}`; IP counters at `signupIps/{sha256(ip)}`. Normalised email = trimmed + lower-cased.
- Server validation equals lib/auth/validators.dart: name trimmed 1–60; email `^[^@\s]+@[^@\s]+\.[^@\s]+$`; phone `^\+?[0-9][0-9 ()\-]{5,17}[0-9]$`; password length ≥ 8.
- New accounts: `createUser({ email, password, displayName: name, emailVerified: true })` and `users/{uid}` = `{ name, email, phone, createdAt: serverTimestamp }` — nothing is created before the code checks out.
- Error JSON `{ error, message, ...extra }` with: `invalid-name|invalid-email|invalid-phone|invalid-password` 400, `wrong-code` 400 `{triesLeft}`, `email-already-in-use` 409, `code-expired` 410, `resend-too-soon` 429 `{retryAfter}`, `too-many-requests` 429 `{retryAfter}`, `email-failed` 502, `server-error` 500.
- Secrets only in Vercel env vars: `FIREBASE_SERVICE_ACCOUNT`, `FIRESTORE_DATABASE_ID` (=`default`), `BREVO_API_KEY`, `MAIL_FROM_EMAIL`, `MAIL_FROM_NAME`, `CODE_SECRET`. Never logged: passwords, codes, keys.
- App copy (exact): button `Continue`; under the ticket `We'll email you a 6-digit code to confirm it's you.`; code step title `Check your email`, body `We sent a 6-digit code to {email}`, `Code expires in 10 minutes.`, `Resend code in m:ss` / `Resend code`, `Wrong email? Change it`, button `Confirm`; wrong code `That code isn't right. {n} tries left.` (`1 try left.` when n = 1); dead code `That code has expired. Send a new one.`; welcome `Welcome to QuickServe,` / `{firstName}!` / `Your account is ready. Order from any store with one account.` / button `Start ordering`; signed-up-but-sign-in-failed `Your account is ready. Log in to continue.`
- Pre-existing accounts keep `sendEmailVerification` and the Home/Profile nudges unchanged.
- The project folder is not a git repository: there are no commit steps; each task ends with its checks passing.

## Review Focus

1. A pasted code with spaces or dashes (`482 913`, `482-913`) fills the boxes with the six digits and submits. → Task 4 test `pasting a spaced code fills the boxes`.
2. The email typed differently between send and verify (`Ana@Example.com ` vs `ana@example.com`) still matches the code. → Task 1 test `email case and spaces don't matter`.
3. After a resend, the earlier code no longer works. → Task 1 test `a new code replaces the old one`.
4. The sixth digit auto-submits while Confirm is also tapped: only one verify goes out. → Task 4 test `confirming twice sends one request`.
5. Back on the code step returns to the filled-in form, not out of sign-up. → Task 4 test `Back on the code step returns to the form`.

---

### Task 1: Server sign-up logic (pure, unit-tested)

**Files:**
- Create: `server/package.json` (`"type": "module"`, `"engines": {"node": ">=20"}`, scripts `"test": "node --test"`, dependency `firebase-admin` ^13)
- Create: `server/lib/signup.js`
- Test: `server/test/signup.test.js`, with `server/test/fakes.js` (in-memory store, mailer, auth)

**Interfaces:**
- Produces:
  - `export class SignupError extends Error { constructor(status: number, code: string, message: string, extra?: object) }` with fields `status`, `code`, `extra`.
  - `export function normaliseEmail(email: string): string`
  - `export function validateSignup({ name, email, phone, password }): { name, email, phone }` (normalised; throws `SignupError` 400 `invalid-*`).
  - `export function createSignup({ store, mailer, auth, secret, now = Date.now, randomCode }): { sendCode({ email, ip }): Promise<{ expiresIn: 600, resendIn: 60 }>, verify({ name, email, phone, password, code }): Promise<{ ok: true }> }`
  - Store port: `withDoc(collection: 'signupCodes' | 'signupIps', id: string, fn: (data: object | null) => { next?: object | null, result?: any }): Promise<any>` — runs `fn` atomically; `next: undefined` leaves the doc, `null` deletes it. Times are stored as epoch ms numbers.
  - Mailer port: `sendCode({ to: string, code: string }): Promise<void>` (throws on failure).
  - Auth port: `emailExists(email): Promise<boolean>`; `createAccount({ name, email, phone, password }): Promise<string /* uid */>` (throws `SignupError` 409 `email-already-in-use` / 400 `invalid-password`).

- [ ] **Step 1: Write the failing tests** in `server/test/signup.test.js` (fake clock starts at `Date.UTC(2026, 11, 12)`; `randomCode` returns `'482913'` then `'105577'`):
  - `sends a code and stores only its hash`: `sendCode({email:'ana@example.com', ip:'1.2.3.4'})` → `{expiresIn:600, resendIn:60}`; mailer got `{to:'ana@example.com', code:'482913'}`; the stored doc's JSON does not contain `'482913'`.
  - `refuses an email that already has an account`: auth knows the email → rejects `{status:409, code:'email-already-in-use'}`; mailer not called.
  - `asks to wait before resending`: send, advance 30 s, send → `{status:429, code:'resend-too-soon', extra:{retryAfter:30}}`; advance to 61 s → succeeds.
  - `caps sends per email per hour`: 5 sends 61 s apart succeed, the 6th → 429 `too-many-requests`; an hour after the first, sends again.
  - `caps sends per IP per hour`: 20 different emails from one IP succeed, the 21st → 429 `too-many-requests`.
  - `deletes the code when the email can't be sent`: mailer throws → rejects 502 `email-failed`; then `verify` with `'482913'` → 410 `code-expired`.
  - `verify creates a confirmed account with the profile`: → `{ok:true}`; auth.createAccount got `{name:'Ana Santos', email:'ana@example.com', phone:'0917 123 4567', password:'long-enough-1'}`; the code doc is gone (second verify → 410).
  - `a wrong code counts down the tries`: wrong code → 400 `wrong-code` `triesLeft:4`; four more wrong → last one `triesLeft:0`; then the right code → 410 `code-expired`; no account created.
  - `an old code expires`: advance 10 min + 1 ms → right code → 410.
  - `a new code replaces the old one`: send (`482913`), advance 61 s, send (`105577`); verify `'482913'` → 400 `wrong-code`; verify `'105577'` → ok.
  - `email case and spaces don't matter`: send to `'Ana@Example.com '`, verify with `'ana@example.com'` → ok, account email `'ana@example.com'`.
  - `validates every field like the app`: name `''` → `invalid-name`; name of 61 chars → `invalid-name`; email `'ana@'` → `invalid-email`; phone `'call me'` → `invalid-phone`; password `'short'` → `invalid-password`; code `'12a456'` → 400 `wrong-code` without spending a try.

- [ ] **Step 2: Run** `cd server && npm install && npm test` — Expected: FAIL (`signup.js` missing).

- [ ] **Step 3: Implement `server/lib/signup.js` and `server/test/fakes.js`.** Hash with `crypto.createHmac('sha256', secret)`, compare with `crypto.timingSafeEqual`; ids with `createHash('sha256')`. Per-email window lives on the code doc (`windowStart`, `sendsInWindow`, `lastSentAt`, `attempts`, `expiresAt`, `codeHash`) and must survive a delete-on-mail-failure: on mail failure write `{...window fields, codeHash: null}` rather than deleting, and treat `codeHash: null` as expired. The IP doc holds `{ windowStart, sends }`. `sendCode` checks the account first, then limits, then stores, then mails.

- [ ] **Step 4: Run** `npm test` — Expected: all tests pass.

### Task 2: Server adapters and Vercel endpoints

**Files:**
- Create: `server/lib/http.js`, `server/lib/deps.js`, `server/lib/firestore-store.js`, `server/lib/firebase-auth.js`, `server/lib/brevo-mailer.js`
- Create: `server/api/signup/send-code.js`, `server/api/signup/verify.js`
- Create: `server/.env.example`, `server/.gitignore` (`node_modules`, `.env*` except `.env.example`, `.vercel`, `*-firebase-adminsdk-*.json`), `server/README.md` (env vars, deploy, local run with `vercel dev`)
- Test: `server/test/http.test.js`, `server/test/brevo-mailer.test.js`

**Interfaces:**
- Consumes: `SignupError`, `createSignup` and the three ports from Task 1.
- Produces:
  - `export function jsonHandler(run: (body: object, ctx: { ip: string }) => Promise<object>): (req, res) => Promise<void>` — CORS (`Access-Control-Allow-Origin: *`, methods `POST, OPTIONS`, header `Content-Type`), `OPTIONS` → 204, non-POST → 405 `{error:'method-not-allowed'}`, body from `req.body` (object or JSON string; bad JSON → 400 `{error:'bad-request'}`), `SignupError` → its status and `{error: code, message, ...extra}`, anything else → logged (`console.error(err.message)` only) and 500 `{error:'server-error', message:'Something went wrong. Try again.'}`. `ip` = first entry of `x-forwarded-for`, else `req.socket?.remoteAddress`, else `'unknown'`.
  - `export function getSignup(): ReturnType<typeof createSignup>` in `deps.js` — built once per cold start from env vars; initialises `firebase-admin` with `cert(JSON.parse(FIREBASE_SERVICE_ACCOUNT))`, `getFirestore(app, FIRESTORE_DATABASE_ID || 'default')`.
  - `export function firestoreStore(db)` (store port via `db.runTransaction`), `export function firebaseAuth(auth, db)` (`createAccount` creates the user, then sets `users/{uid}`; maps `auth/email-already-exists` → 409, `auth/invalid-password` → 400 `invalid-password`), `export function brevoMailer({ apiKey, fromEmail, fromName, fetch = globalThis.fetch })`.
  - Brevo request: `POST https://api.brevo.com/v3/smtp/email`, headers `api-key`, `content-type: application/json`, `accept: application/json`; body `{ sender: {name, email}, to: [{email}], subject: 'Your QuickServe code: 482913', htmlContent, textContent }`. HTML uses the hex values of `Brand.navy`, `Brand.royal` and `Brand.paperLight` from lib/theme/brand.dart (copied, not guessed), the code large and letter-spaced, "This code expires in 10 minutes." and "If you didn't ask for this, you can ignore this email." Non-2xx → throw.
  - Endpoint files: `export default jsonHandler((body, {ip}) => getSignup().sendCode({ email: body.email, ip }))` and the same for `verify` with `{ name, email, phone, password, code }`.

- [ ] **Step 1: Write failing tests:**
  - `http.test.js`: `OPTIONS gets 204 with CORS headers`; `GET gets 405`; `a SignupError becomes its status and JSON` (run throws `new SignupError(429,'resend-too-soon','Wait',{retryAfter:30})` → 429 body `{error:'resend-too-soon', message:'Wait', retryAfter:30}`); `an unexpected error is a 500 without details` (run throws `Error('secret stuff')` → body has no `'secret stuff'`); `takes the first forwarded IP` (`x-forwarded-for: '9.9.9.9, 10.0.0.1'` → ctx.ip `'9.9.9.9'`); `a JSON string body is parsed`. Use a minimal fake `res` with `status()`, `setHeader()`, `json()`, `end()`.
  - `brevo-mailer.test.js`: `posts the code to Brevo` (fake fetch captures URL, `api-key` header, `to[0].email`, subject contains `482913`, textContent contains `482913`); `a Brevo error throws` (fake fetch returns `{ok:false, status:401}`).
- [ ] **Step 2: Run** `npm test` — Expected: new tests FAIL.
- [ ] **Step 3: Implement the files above.**
- [ ] **Step 4: Run** `npm test` — Expected: all pass. Also `node -e "import('./api/signup/send-code.js')"` exits 0 (imports resolve without env vars; `getSignup` must not run at import time).

### Task 3: App account contract and HTTP client

**Files:**
- Modify: `pubspec.yaml` (`flutter pub add http`)
- Create: `lib/account/signup_api.dart`
- Modify: `lib/account/account.dart`, `lib/account/firebase_account_repository.dart`, `test/support/fake_accounts.dart`
- Test: `test/signup_api_test.dart`

**Interfaces:**
- Produces (in `account.dart`):
  - `enum AccountField { name, email, phone, password, currentPassword, code }`
  - `AccountException(String message, {AccountField? field, Duration? retryAfter})`
  - `class AccountReadyButSignedOut extends AccountException` — `const AccountReadyButSignedOut(String email)`, message `Your account is ready. Log in to continue.`, field `null`, field `final String email`.
  - `class SignupCodeSent { const SignupCodeSent({required Duration expiresIn, required Duration resendIn}); }`
  - On `AccountRepository`, `signUp` is removed and replaced by:
    - `Future<SignupCodeSent> sendSignupCode(String email);`
    - `Future<void> completeSignup({required String name, required String email, required String phone, required String password, required String code});`
  - `UnavailableAccountRepository` returns `Future.error(_unavailable)` for both.
- Produces (in `signup_api.dart`):
  - `const signupApiBase = String.fromEnvironment('QUICKSERVE_API', defaultValue: 'https://quickserve-signup.vercel.app');` (Task 6 sets the real URL)
  - `class SignupApi { SignupApi({http.Client? client, Uri? base}); Future<SignupCodeSent> sendCode(String email); Future<void> verify({required String name, required String email, required String phone, required String password, required String code}); }` — POSTs JSON to `{base}/api/signup/send-code` and `/verify`, 15 s timeout. Maps errors to `AccountException`: `email-already-in-use` → existing message `There is already an account with this email. Log in instead?` on `email`; `invalid-email|invalid-name|invalid-phone|invalid-password` → server `message` on that field; `wrong-code` → `That code isn't right. {n} tries left.` on `code`; `code-expired` → `That code has expired. Send a new one.` on `code`; `resend-too-soon|too-many-requests` → server message, form-level, `retryAfter`; `SocketException`/`ClientException`/timeout → `You're offline. Check your connection and try again.`; anything else → `Something went wrong. Try again.`
- `FirebaseAccountRepository({FirebaseAuth? auth, FirebaseFirestore? db, SignupApi? signupApi})`: `sendSignupCode` → `api.sendCode`; `completeSignup` → `api.verify`, then `signInWithEmailAndPassword`; if that sign-in throws a `FirebaseException`, throw `AccountReadyButSignedOut(email)`.
- `FakeAccountRepository`: `final codesSentTo = <String>[]`; `String code = '123456'`; `var completeSignupCalls = 0`; `void expireCode()`; `bool failSignInAfterSignup = false`. `sendSignupCode` throws the taken-email error like the server; `completeSignup` counts the call, checks the code (5 tries, same messages and fields as `SignupApi`), creates a **verified** account and signs in (or throws `AccountReadyButSignedOut` when `failSignInAfterSignup`).

- [ ] **Step 1: Write failing tests** in `test/signup_api_test.dart` using `package:http/testing.dart` `MockClient`:
  - `sendCode posts the email and reads the timings` → request path `/api/signup/send-code`, JSON body `{email:'ana@example.com'}`; result `expiresIn == Duration(minutes: 10)`, `resendIn == Duration(seconds: 60)`.
  - `a taken email lands on the email field` (409) → `field == AccountField.email`, message contains `already an account`.
  - `a wrong code says how many tries are left` (400 `{error:'wrong-code', triesLeft:3}`) → field `code`, message `That code isn't right. 3 tries left.`; with `triesLeft:1` → `That code isn't right. 1 try left.`
  - `an expired code asks for a new one` (410) → field `code`, message `That code has expired. Send a new one.`
  - `waiting to resend carries the wait` (429 `{error:'resend-too-soon', message:'Wait 30 seconds.', retryAfter:30}`) → `retryAfter == Duration(seconds: 30)`, field null.
  - `no connection reads as offline` (client throws `http.ClientException`) → message starts `You're offline`.
  - `a server failure is a plain retry message` (500) → `Something went wrong. Try again.`
- [ ] **Step 2: Run** `flutter test test/signup_api_test.dart` — Expected: FAIL (file missing).
- [ ] **Step 3: Implement** `signup_api.dart`, the contract changes, the Firebase repository and the fake.
- [ ] **Step 4: Run** `flutter test test/signup_api_test.dart` — Expected: PASS. `flutter analyze lib test` will still report `SignUpScreen` calling the removed `signUp`; Task 4 fixes it.

### Task 4: Sign-up screen with the code step

**Files:**
- Create: `lib/auth/code_boxes.dart`
- Modify: `lib/auth/sign_up_screen.dart`, `lib/auth/login_screen.dart`, `test/account_flow_test.dart`

**Interfaces:**
- Consumes: `sendSignupCode`, `completeSignup`, `AccountField.code`, `AccountReadyButSignedOut`, `SignupCodeSent` (Task 3).
- Produces:
  - `class CodeBoxes extends StatefulWidget { const CodeBoxes({super.key, required TextEditingController controller, required ValueChanged<String> onCompleted, String? errorText, bool enabled = true}); }` — six boxes drawn over one hidden `TextField` (`keyboardType: number`, `autofillHints: [AutofillHints.oneTimeCode]`, `autofocus`); keeps digits only, at most 6 (a formatter strips everything else, so pasted `482 913` becomes `482913`); calls `onCompleted` when 6 digits are present; a new non-null `errorText` plays a short horizontal shake (skipped when `MediaQuery.disableAnimationsOf`) and the error shows under the boxes. Semantics label `6-digit code`.
  - `SignUpScreen` shows a step, either form or code, inside the same `FormTicket`, swapped with `AnimatedSwitcher` (fade + 8 px slide). The form step submits through `sendSignupCode` with the button `Continue`. The code step holds the countdown from `resendIn` (a `Timer.periodic` each second, cancelled in dispose), `Resend code`, `Wrong email? Change it` (back to the form, fields kept, code cleared), and `Confirm` (disabled until 6 digits). A `PopScope` on the code step returns to the form. A `_verifying` flag ignores a second submit while one is in flight. On success it calls `Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => WelcomeScreen(user: repo.currentUser!)))`; until Task 5 lands, it pops and shows the existing welcome snackbar. On `AccountReadyButSignedOut` it pops with `e.email` as the route result and a snackbar carrying that message; `LoginScreen` (lib/auth/login_screen.dart) awaits the sign-up route and, given a `String`, puts it in its email field.

- [ ] **Step 1: Update and add tests** in `test/account_flow_test.dart`, group `Create an account` (tap `Continue` wherever the old tests tapped `Create account`; helper `fillForm(tester)` enters `Juan dela Cruz`, `juan@example.com`, `0917 123 4567`, `long-enough-1`):
  - `the form sits inside the ticket`: 4 fields; `Continue` button inside `FormTicket`.
  - `Continue emails a code and asks for it`: after fillForm + Continue → `repo.codesSentTo == ['juan@example.com']`; `find.text('Check your email')`; `find.textContaining('juan@example.com')`; `repo.hasAccount('juan@example.com')` is **false**.
  - `the right code creates a confirmed account`: enter `123456` in the code field → `repo.currentUser!.emailVerified` true, `repo.currentUser!.phone == '0917 123 4567'`, `find.byType(SignUpScreen)` nothing.
  - `a wrong code says so and keeps the step`: enter `000000` → `find.text("That code isn't right. 4 tries left.")`; still `Check your email`; no account.
  - `an expired code asks for a new one`: `repo.expireCode()` then `123456` → `That code has expired. Send a new one.`
  - `Resend waits a minute`: `Resend code in 1:00` visible and disabled; `tester.pump(Duration(seconds: 61))` → `Resend code` enabled; tap → `repo.codesSentTo.length == 2`.
  - `Wrong email goes back with the form filled`: tap `Wrong email? Change it` → `Continue` visible, the Full name field still holds `Juan dela Cruz`.
  - `Back on the code step returns to the form`: `await tester.pageBack()` (or `binding.handlePopRoute()`) → form visible, `SignUpScreen` still present.
  - `pasting a spaced code fills the boxes`: `tester.enterText(codeField, '123 456')` → account created.
  - `confirming twice sends one request`: enter `123456` and tap `Confirm` in the same frame → `repo.completeSignupCalls == 1`.
  - `if signing in fails after the account is made, it says to log in`: `repo.failSignInAfterSignup = true` → `find.text('Your account is ready. Log in to continue.')`, `SignUpScreen` gone, the Log in form's Email field holds `juan@example.com`.
  - Keep `a short password…`, `a phone number is required…`, `an email that is taken…` (taken email → no code sent: `repo.codesSentTo` empty).
- [ ] **Step 2: Run** `flutter test test/account_flow_test.dart` — Expected: the new tests FAIL.
- [ ] **Step 3: Implement** `code_boxes.dart` and the two-step `SignUpScreen`; read `.agents/skills/impeccable/SKILL.md` and `design-motion-principles/SKILL.md` first. The code boxes are 48 px+ tall touch targets on the navy ticket, in the ticket's own colours (`onDark` style like `PasswordField`).
- [ ] **Step 4: Run** `flutter analyze lib test` (no issues) and `flutter test` — Expected: all pass.

### Task 5: Welcome screen

**Files:**
- Create: `lib/auth/welcome_screen.dart`
- Modify: `lib/shell/app_shell.dart` (add `static void showTab(BuildContext context, AppTab tab)` that finds `_AppShellState` and calls `_go`; no-op without a shell), `lib/auth/sign_up_screen.dart` (push-replace to `WelcomeScreen`), `tool/screens_test.dart` (add a `welcome` render)
- Test: `test/welcome_screen_test.dart`, `test/account_flow_test.dart`

**Interfaces:**
- Consumes: `AppUser`, `MemberTicket.of(user)`, `PaperBackdrop`, `Sparkle` shapes from `lib/widgets/brand_shapes.dart`, `AppShell.showTab`.
- Produces: `class WelcomeScreen extends StatefulWidget { const WelcomeScreen({super.key, required AppUser user}); }`. One `AnimationController` of 1500 ms drives every part through `Interval`s: ticket rises 60 px → 0 with `Curves.easeOutBack` over 0–0.45; a ring of 8 sparkles scales 0 → 1 → settles, staggered 0.25–0.7, then a slow twinkle (opacity 0.6 ↔ 1, 2.4 s repeat) only while the screen is up; `Welcome to QuickServe,` fades/rises 12 px at 0.35–0.6, `{firstName}!` at 0.45–0.7, the subline at 0.55–0.8; `Start ordering` (FilledButton) fades in at 0.8–1.0. With `MediaQuery.disableAnimationsOf(context)` true: everything shown at its end state with a 200 ms fade, no twinkle. `Start ordering` and Back both call `AppShell.showTab(context, AppTab.home)` and then pop. Name fallback when `firstName` is empty: `Welcome to QuickServe!` on one line.

- [ ] **Step 1: Write failing tests** in `test/welcome_screen_test.dart`:
  - `greets the new member by first name`: pump `WelcomeScreen(user: AppUser(uid:'u1abcdef', name:'Juan dela Cruz', email:'juan@example.com'))`, `pumpAndSettle` is not usable (twinkle repeats), so `pump(Duration(milliseconds: 1600))` → `Welcome to QuickServe,`, `Juan!`, `Start ordering` found; `MemberTicket` found.
  - `the button is not there at the start`: after `pump()` only, `Start ordering` has opacity 0 (find the `FadeTransition`/`Opacity` ancestor, or check `tester.widget<FilledButton>` is wrapped in `IgnorePointer(ignoring: true)` until it shows).
  - `with animations off it shows at once and does not repeat`: `MediaQuery(data: MediaQueryData(disableAnimations: true))` → after `pumpAndSettle()` (must settle) everything is visible.
  - In `account_flow_test.dart`, `the right code creates a confirmed account` now also expects `find.byType(WelcomeScreen)`; then tap `Start ordering` → `find.byType(HomeScreen)` visible and `WelcomeScreen` gone.
- [ ] **Step 2: Run** `flutter test test/welcome_screen_test.dart` — Expected: FAIL.
- [ ] **Step 3: Implement** `WelcomeScreen`, `AppShell.showTab`, and the sign-up hand-off, following the design-motion-principles and taste skills (one orchestrated entrance, ease-out, nothing bouncing after it settles except the faint twinkle).
- [ ] **Step 4: Run** `flutter analyze lib test` and `flutter test` — Expected: no issues, all pass. Then `flutter test tool/screens_test.dart --update-goldens` and look at the new `design/screens/` welcome PNG (and the sign-up code step if the tool renders sign-up) to check the layout by eye.

### Task 6: Deploy and connect (needs the user's accounts)

**Files:**
- Modify: `lib/account/signup_api.dart` (`defaultValue` = the real deployment URL)
- Modify: `server/README.md` (the URL and what was set)

- [ ] **Step 1:** Give the user the checklist: Brevo account → verify the sender address → create an API key; Firebase console → Project settings → Service accounts → Generate new private key (keep the file outside the repo); `npx vercel login`.
- [ ] **Step 2:** `cd server && npx vercel link` then `npx vercel deploy --prod`; record the URL.
- [ ] **Step 3:** The user adds the six env vars in Vercel → Project → Settings → Environment Variables (Production), pasting the service-account JSON as one value and a `CODE_SECRET` from `node -e "console.log(require('crypto').randomBytes(32).toString('hex'))"`; redeploy.
- [ ] **Step 4:** Smoke test: `curl -s -X POST {url}/api/signup/send-code -H 'content-type: application/json' -d '{"email":"<user's own address>"}'` → `{"expiresIn":600,"resendIn":60}` and the email arrives; a second call within 60 s → 429 `resend-too-soon`.
- [ ] **Step 5:** Set `signupApiBase`'s default to the URL; `flutter analyze` and `flutter test` pass; the user tries a real sign-up on the phone.
