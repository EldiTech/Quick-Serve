# Sign-up with a 6-digit email code, then a welcome screen

Date: 2026-12-12 · Status: draft, awaiting approval

## Intent

Today "Create account" makes the Firebase account at once, signs the person in,
and mails a confirmation *link* in the background; Home and Profile then nag
"Confirm your email". The user wants the confirmation to happen **while
creating the account**: the account must not exist until the person has proved
the email is theirs. They chose a **6-digit code** typed into the app. Once the
code is right and the account exists, a **welcome screen with a good animation**
greets them.

## Goals

- No QuickServe account exists for an email until a code sent to that email
  has been typed back correctly.
- New accounts are created already confirmed: they never see the
  "Confirm your email" nudges.
- The code step feels quick: type or paste six digits, it checks itself.
- A celebratory, on-brand welcome screen right after the account is made.

## Non-goals

- Phone-number verification, passwordless log-in, social log-in.
- Changing log-in, forgot-password, or the Profile.
- Migrating accounts made before this change. Old unconfirmed accounts keep the
  existing link-based "Confirm your email" nudge on Home/Profile, unchanged.

## Anti-goals (failure even if it "works")

- An account (Firebase Auth user or `users/{uid}` doc) created before the code
  is checked.
- Codes readable by the app or anyone else, or stored in plain text.
- An endpoint anyone can hammer to send unlimited email through our Brevo
  account, or to brute-force a code.
- Secrets (Brevo key, Firebase service-account key) in the repo or the app.

## Constraints

- Firebase project `quick-serve-7ec9c` is on the free Spark plan, so no Cloud
  Functions. The user chose **Vercel** to host the server and **Brevo** to send
  email.
- Firestore is the named database `default` (not `(default)`).
- The Firestore rules already close every collection not listed; the new
  server-only collections need no rule change (the Admin SDK bypasses rules).
- The app's form rules (lib/auth/validators.dart) must be enforced again on the
  server: name 1–60 chars, valid email, phone matching the app's pattern
  (≤24 chars), password ≥ 8 chars.

## Approaches considered

1. **Confirm by link before entry.** Create the Firebase user, but keep the
   person out until they click Firebase's link. No server needed. *Rejected by
   the user*: they want a code, and the account would exist before confirmation.
2. **6-digit code on Firebase Cloud Functions.** Needs the paid Blaze plan.
   *Rejected*: user prefers Vercel.
3. **6-digit code on Vercel + Brevo (chosen).** Two small Vercel serverless
   endpoints use the Firebase Admin SDK (works on Spark) to store hashed codes
   in Firestore and to create the account only after the code checks out;
   Brevo's transactional API sends the email.

## What the person sees

### Create account → code

```
┌ Create your account ───────────┐     ┌ Check your email ──────────────┐
│ Full name   [ Ana Santos     ] │     │ We sent a 6-digit code to       │
│ Email       [ ana@example.com] │ ──▶ │ ana@example.com                 │
│ Phone       [ 0917 123 4567  ] │     │  [4][8][2][ ][ ][ ]             │
│ Password    [ ••••••••       ] │     │  Code expires in 10 minutes.    │
│ [        Continue          ]   │     │  Resend code in 0:42            │
└────────────────────────────────┘     │  Wrong email? Change it         │
 We'll email you a 6-digit code.       └────────────────────────────────┘
```

- Same form and fields as today, still inside the member ticket. The button
  reads **Continue**; the line under the ticket says
  "We'll email you a 6-digit code to confirm it's you."
- Continue checks the form, then asks the server to send a code. If the email
  already has an account, the error appears on the email field exactly as today
  ("There is already an account with this email. Log in instead?") and no code
  is sent.
- The ticket's contents switch (cross-fade + slight slide) to the code step:
  six boxes backed by one hidden field (numeric keyboard, `oneTimeCode`
  autofill so Android/iOS can offer the code from the email, paste works).
  The sixth digit submits automatically; there is also a **Confirm** button.
- **Resend code** is disabled with a countdown for 60 s after each send.
- **Change email** goes back to the form with everything still filled in.
- Wrong code: boxes shake gently, clear, and say
  "That code isn't right. 3 tries left." After 5 wrong tries, or after
  10 minutes, the code is dead: "That code has expired. Send a new one."
- Back from the code step returns to the form (not out of sign-up).

### Welcome screen

Right after the account is created and signed in, a full-screen page replaces
sign-up:

1. Paper backdrop; the navy member ticket (with their name and member number)
   rises from below with a soft overshoot and settles in the centre.
2. A burst of the logo's four-point sparkles pops around it, staggered, then
   twinkles gently.
3. "Welcome to QuickServe," then their first name in large type, fade-and-rise
   one line after the other; a short subline: "Your account is ready. Order
   from any store with one account."
4. A **Start ordering** button fades in last (~1.4 s in).

Tapping the button (or Back) closes it and lands on Home. The whole entrance
runs about 1.5 s. With "Remove animations" on in the phone's settings, it
shows fully formed with a simple fade. Motion follows the project's
design-motion-principles skill (ease-out entrances, nothing longer than needed,
no looping motion competing with the text except the faint sparkle twinkle).

## How it's built

### Server: `server/` (a new Vercel project)

Node (ESM), no framework, deployed with `vercel` from the `server/` folder.

- `POST /api/signup/send-code` `{ email }`
  1. Validate email. Reject if `auth.getUserByEmail` finds an account
     (`409 email-already-in-use`).
  2. Rate limits (Firestore, server-only):
     - per email: one send per 60 s, at most 5 per hour (`429 resend-too-soon`
       with `retryAfter` seconds / `429 too-many-requests`);
     - per IP: at most 20 sends per hour.
  3. Code = `crypto.randomInt(0, 1_000_000)` zero-padded to 6 digits. Store at
     `signupCodes/{sha256(lowercased email)}`:
     `{ codeHash: HMAC-SHA256(CODE_SECRET, email + ':' + code), expiresAt: now+10min,
        attempts: 0, lastSentAt, sendsInWindow, windowStart }`.
     A new send replaces the old code.
  4. Send via Brevo `POST https://api.brevo.com/v3/smtp/email`: subject
     "Your QuickServe code: 482913", a branded HTML body (big code, "expires in
     10 minutes", "If you didn't ask for this, ignore this email") plus a
     plain-text part. If Brevo fails, delete the stored code and return
     `502 email-failed`.
  5. `200 { expiresIn: 600, resendIn: 60 }`.
- `POST /api/signup/verify` `{ name, email, phone, password, code }`
  1. Validate every field with the app's rules.
  2. In a Firestore transaction on the code doc: missing or expired →
     `410 code-expired`; attempts ≥ 5 → `410 code-expired`; hash mismatch →
     attempts+1, `400 wrong-code` with `triesLeft`; match → delete the doc.
  3. `auth.createUser({ email, password, displayName: name, emailVerified: true })`
     (`409 email-already-in-use` if someone got there first; Firebase
     password errors → `400 weak-password`).
  4. Write `users/{uid}` = `{ name, email, phone, createdAt: serverTimestamp }`
     (the shape the rules and app already use).
  5. `200 { ok: true }`.
- Shared module `server/lib/signup.js` holds the logic with the clock, store,
  mailer and auth passed in, so it is unit-tested with `node --test` and fakes.
- Errors are JSON `{ error: '<code>', message, ...extra }`. CORS allows POST
  from any origin (the Flutter web build); no cookies are used.
- Environment variables, set by the user in the Vercel dashboard, never
  committed: `FIREBASE_SERVICE_ACCOUNT` (the service-account JSON),
  `FIRESTORE_DATABASE_ID=default`, `BREVO_API_KEY`, `MAIL_FROM_EMAIL` (a sender
  verified in Brevo), `MAIL_FROM_NAME=QuickServe`, `CODE_SECRET` (long random
  string). A `server/.env.example` lists them; `.gitignore` covers `.env*`
  and `*-firebase-adminsdk-*.json`.
- IP rate-limit docs at `signupIps/{sha256(ip)}`; both collections hold only
  short-lived data, cleaned up as they're read (expired docs replaced) — no
  scheduled cleanup needed at this size.

### App

- Add the `http` package. A `SignupApi` client posts to the server; its base
  URL comes from `--dart-define=QUICKSERVE_API=…` with the deployed Vercel URL
  as the default once known.
- `AccountRepository.signUp(...)` is replaced by:
  - `sendSignupCode(String email)` → returns when the code was sent; throws
    `AccountException` (email field for already-in-use / bad email; form-level
    for rate limits, offline, server down), with a `retryAfter` when relevant.
  - `completeSignup({name, email, phone, password, code})` → calls verify,
    then `signInWithEmailAndPassword`. Wrong/expired code errors carry a new
    `AccountField.code`.
- `FakeAccountRepository` and `UnavailableAccountRepository` follow suit (the
  fake records sent codes so tests can "read the email").
- `SignUpScreen` gets two steps (form, code) inside the same ticket; on success
  it replaces itself with `WelcomeScreen` (new, `lib/auth/welcome_screen.dart`).
- If verify succeeds but the sign-in right after it fails (connection drops),
  the account exists: show "Your account is ready. Log in to continue." and
  open Log in with the email filled in, rather than an error.
- The password travels to our server over HTTPS only to create the account;
  the server never logs or stores it (Firebase stores its own hash).
- The old `sendEmailVerification` / nudges stay for pre-existing accounts.
- Tests: widget tests for the form → code → welcome path, wrong code, expired
  code, resend countdown, change email, email already used; golden render of
  the welcome screen into design/screens via tool/screens_test.dart.

## What the user has to do (needs their accounts)

1. Brevo: create the free account, verify the sender address, create an API key.
2. Firebase console → Project settings → Service accounts → generate a private
   key (JSON). Keep it out of the repo.
3. Vercel: sign in (`npx vercel login`), then I deploy `server/`; the user
   pastes the env vars into the Vercel project settings (I'll list them).

## Left to the builder

Exact copy, animation curves and durations within the shape above, file
layout inside `server/`, the HTML email's look (brand colours from
lib/theme/brand.dart), and test structure.
