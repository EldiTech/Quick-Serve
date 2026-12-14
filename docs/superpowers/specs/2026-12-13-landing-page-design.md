# Landing page in front of the store manager, customer sign-up, owner-only sign-in

Date: 2026-12-13 · Status: approved in conversation (option A + owner rule)

## Intent

Opening the store manager's address (http://localhost:5173) should show a
typical QuickServe landing page first, with smooth motion, instead of the
sign-in card. The page talks to **customers and partner shops** (option A).
It is the opening screen when QuickServe is presented: what it is, the stores,
how ordering works, then on into the store manager.

The user added a rule for accounts:

- Anyone can **create an account on the website**. It is a normal QuickServe
  customer account (the same kind the app makes, usable in the app).
- The **sign-in page is for store owners only**. A customer account that tries
  to sign in there is refused with a clear message.
- Today the only owner credential is the existing one (`admin` / `admin`).
- **New owners are created only by Claude in conversation**: no page, button or
  rule lets anyone make themselves an owner.

## Goals

- `/` is the landing page; the store manager moves to `/manage`, unchanged
  inside except for sign-in; sign-up lives at `/signup`.
- Landing page: top bar, hero with the app's Home drawn on a phone (with the
  real stores), how it works, the stores on QuickServe (live from Firestore),
  a section for store owners, a closing call to create an account, footer.
- Smooth motion: hero eases in on load; each section's parts rise into place
  once as they scroll into view; menu links glide to their section; buttons
  and cards answer hover and press; moving between landing, sign-up and
  sign-in cross-fades with the top-bar brand staying put. Everything respects
  "reduce motion".
- Sign-up mirrors the app: full name, email, phone, password (8+), then the
  `users/{uid}` profile and Firebase's confirmation link. The page then signs
  that account out, so the website keeps no customer session.
- Owner sign-in accepts `admin` / `admin` (as today) or an owner's email and
  password. An account without an `admins/{uid}` document is signed out at
  once and told it isn't a store owner account.

## Non-goals

- Ordering, payment, tracking or anything else the app doesn't do yet.
- Per-store owners (the `members` collection). An owner here is a full admin,
  as `admin` is today.
- Putting the site online. It stays on 127.0.0.1.

## Anti-goals

- Any path, in the pages or the rules, that turns a website account into an
  owner. (`admins` is never written by clients: firestore.rules allows only
  `get` of your own document. Kept as is.)
- Customer sign-up disturbing a signed-in owner's session in another tab.
- Content hidden if the script fails, or motion that ignores reduced motion.
- Made-up proof: no customer counts, reviews, testimonials or press.

## Constraints

- Plain HTML/CSS/JS served by `Products/serve.mjs`; no build step, nothing to
  install. Same brand world as the app and manager (navy/royal/sky from the
  logo, Nunito), see `Products/styles.css` tokens.
- Firestore database id `default`; stores are publicly readable.
- The app can't take orders or GCash payments yet; the landing page describes
  what QuickServe is built to do (user informed).
- `firebase-config.js` holds the admin password and is downloaded by the
  browser. Public pages import only the public web config.

## Approaches

**Who the page talks to** (asked; user picked A):

- **A. Customers and partner shops** — what QuickServe is, the stores, how it
  works, with owner sign-in in the top bar. Chosen: the typical landing page,
  matches the brief in Quickserve.md.
- B. Store owners only — what the store manager does. Narrower.

**How the pages fit together** (my call):

- **Separate pages on one server** — `/` landing, `/signup`, `/manage`, with
  cross-document view transitions and a fade fallback. Chosen: the manager
  stays as it is, public pages never load the admin config, each page stays
  small.
- One page with a new "landing" view inside the manager — smoother hand-off
  in every browser, but mixes the marketing page into the admin tool and its
  sign-in flow.

## Decisions

- Old links like `/#/store/{id}` are forwarded to `/manage#/store/{id}`.
- The manager's "not an admin yet" screen (Firebase console instructions) is
  removed; a refused account sees a message on the sign-in card instead.
- Sign-up uses a separate in-memory Firebase Auth instance, so creating an
  account never replaces an owner's session.
- Store list on the landing page: same order as the app (`order`, then name),
  store logo when it has one, else the app's coloured tile with its letter.

## Left to the builder

Exact copy, section layouts, motion timings, the phone fragment's details,
and the illustrations for "How it works", within the rules above.
