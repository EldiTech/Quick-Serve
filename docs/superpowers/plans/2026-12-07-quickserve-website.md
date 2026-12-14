# QuickServe Website Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give every QuickServe partner shop its own fast, findable website (menu, promos, hours, location, contact, "get the app"), give QuickServe itself a home page, and give shop owners a dashboard to keep their site up to date, all on the same Firebase data the app uses.

**Architecture:** A separate web project in `website/` (Astro, static output) hosted on Firebase Hosting in the existing `quick-serve-7ec9c` project. Every published store is pre-rendered at build time from Firestore so Google and Facebook/Messenger link previews see real content; each page then refreshes itself from Firestore in the browser, so owners' edits show up immediately without a rebuild. The owner dashboard is a client-side Preact app at `/dashboard` using Firebase Auth and Firestore, guarded by Firestore security rules. The project is on the free Spark plan (checked: billing disabled), so there is no Cloud Storage, no Cloud Functions; photos are compressed in the browser and stored in Firestore, then written out as files at build time.

**Tech Stack:** Astro 7.4 (static), Preact 11.3 + preact-iso, TypeScript 6.0, Firebase JS SDK 13.4 (named database `default`), Vitest 5, @firebase/rules-unit-testing 6, firebase-tools 15.38 (emulators, deploy), Playwright 1.65 driving installed Microsoft Edge (screenshots, smoke tests), sharp (seed photo processing), qrcode (build-time QR), @fontsource-variable/nunito, Leaflet (dashboard map pin).

**Spec:** [Quickserve.md](../../../Quickserve.md) (website features), plus the Design section below. The user opted out of design questions and gave full authority over implementation and design (2026-12-07).

## Global Constraints

- Firestore database ID is `default` (not `(default)`); every SDK call uses `getFirestore(app, 'default')`. Firebase project `quick-serve-7ec9c`.
- Free Spark plan: nothing may require Cloud Storage, Cloud Functions or App Hosting.
- Existing store fields used by the Flutter app stay valid: `name` (string), `category` (string), `tile` (`royal|bun|navy|sky|lettuce`), `order` (number). `stores` stays publicly readable with an unfiltered list query (the app lists the whole collection).
- Existing `users/{uid}` rules stay exactly as they are.
- Money is integer centavos; shown as `₱129` or `₱129.50`. Times are Asia/Manila (UTC+8, no daylight saving) whatever the visitor's time zone.
- Brand comes from `Quickserve.png` via `lib/theme/brand.dart`: navy `#052965`, navyDark `#031A45`, ink `#0B1A36`, slate `#4A5B7C`, royal `#1D4FA3`, sky `#8DB3EE`, skyLight `#D6E5FC`, paper `#F4F8FF`, paperDeep `#E3ECFB`, mist `#C6D6F2`, bun `#E99A4F`; one typeface, Nunito (variable). Logo files: `assets/images/quickserve_logo.png`, `assets/images/quickserve_mark.png`.
- Visual house rules (taste skill) on public pages: headlines at most two lines at 390/768/1440 px; one `h1` on the first screen, a heading on every section; equal outer margins; no gradients, no shadows on resting things, no hairline dividers or 1 px outlined boxes (form fields and real tables excepted), no eyebrow labels, no tiny letter-spaced capitals, no index numbers (01/02), no emoji, no glass, no icon-topped feature cards; buttons are fully round (pill) everywhere, matching the app; motion uses transform/opacity only and has a `prefers-reduced-motion` fallback.
- No invented proof: no customer counts, ratings, testimonials or press. Demo shops, dishes and prices are sample content and are listed as such.
- Project is not under git: commit steps are omitted.

## Review Focus

- A half-filled store (no photos, no hours, empty menu): the site still looks finished: monogram instead of logo, theme colour instead of cover, "Hours not set yet", no empty sections. Test: `StoreSite renders a bare store` (Task 6).
- Overnight and split hours, and a visitor outside the Philippines: status is computed in Manila time. Tests: `openStatus` cases in Task 2.
- Owners uploading 12 MP phone photos or unsupported formats (HEIC on Chrome): photos are shrunk under the size cap or rejected with a plain message. Test: `prepareImage` cases in Task 8.
- A shop slug that collides with a site page (`app`, `dashboard`, `credits`, ...) or contains `ñ`: rejected or transliterated. Test: `slug` cases in Task 2 and the rule `create store with reserved slug` in Task 3.
- A promo that expired after the last build: hidden in the browser by the live refresh. Test: `activePosts` in Task 2.

---

## Design

### Who uses what

| Visitor | Surface | Mode |
|---|---|---|
| Hungry customer who found a shop on Google/Facebook | Store site `/{slug}` | Persuade: see the menu, check if it's open, get the app |
| Someone who heard of QuickServe | Home `/`, Get the app `/app` | Persuade: understand, find a shop, download |
| Shop owner | Dashboard `/dashboard` | Operate: update menu, promos, hours; see the change live |
| QuickServe team (admin) | Dashboard, admin view | Operate: add shops, hand out invite links |

### Routes (Firebase Hosting)

| Path | Built from | Notes |
|---|---|---|
| `/` | `src/pages/index.astro` | QuickServe home |
| `/{slug}` | `src/pages/[slug].astro` | One page per published store, `build.format: 'file'` gives `/{slug}.html`, served at `/{slug}` by `cleanUrls` |
| `/{slug}` (not yet built) | rewrite `^/[a-z0-9-]{1,40}$` to `/store-loader.html` | Loads the store in the browser by path; `noindex`; shows a 404 view if no such store |
| `/app` | `src/pages/app.astro` | Download page; `?store=slug` personalises it |
| `/dashboard/**` | rewrite to `/dashboard.html` | Client app, routes under `/dashboard/` |
| `/credits` | `src/pages/credits.astro` | Photo credits, aggregated from image docs |
| `/404` | `src/pages/404.astro` | |
| `/img/{storeId}/{imageId}.webp` | written at build | `Cache-Control: public, max-age=31536000, immutable` |
| `/sitemap.xml`, `/robots.txt` | static endpoints | |

Reserved slugs: `app, dashboard, credits, 404, img, _astro, store-loader, sitemap, robots, admin, api, login, signup, download, help, about, partners, privacy, terms, s, www, quickserve`.

### Data model (Firestore, database `default`)

`stores/{slug}`: the document ID is the slug, so slugs are unique by construction.

| Field | Type | Who edits |
|---|---|---|
| `name`, `category` | string (1–60, 0–40) | owner |
| `tile`, `order` | app fields | admin |
| `published` | bool | owner |
| `tagline` | string ≤120 | owner |
| `about` | string ≤1500 | owner |
| `theme` | ThemeId | owner |
| `logo`, `cover` | ImageRef or null | owner |
| `address` ≤200, `area` ≤60 | string | owner |
| `geo` | `{lat, lng}` or null | owner |
| `phone` ≤24, `email` ≤120 | string | owner |
| `socials` | `{facebook?, instagram?, tiktok?}` URLs ≤200 | owner |
| `hours` | `{mon..sun: Range[]}`, Range `{open:'HH:MM', close:'HH:MM'}`, close ≤ open means past midnight, `00:00–00:00` means 24 hours | owner |
| `hoursNote` ≤120, `pickupNote` ≤200 | string | owner |
| `menuSections` | `{id, name}[]` (order = array order, ≤20) | owner |
| `rev` | int, `increment(1)` on every content save (store, menu, posts) | owner/admin |
| `updatedAt`, `createdAt` | timestamp | |

`stores/{slug}/menu/{itemId}`: `name ≤60, description ≤300, price (int centavos, 0–10,000,000), section (section id), image (ImageRef|null), available (bool), featured (bool), tags (string[] from 'bestseller'|'new'|'spicy'|'vegetarian'), order (number), optionGroups (OptionGroup[] ≤8)`.

`OptionGroup = {id, name ≤40, min (0|1..), max (≥1), options: {id, name ≤40, price (centavos delta ≥0), default?: bool, available?: bool}[] ≤12}`. `min ≥ 1` means required; `max = 1` means pick one. The app's future ordering screen uses the same shape.

`stores/{slug}/posts/{postId}`: `kind ('promo'|'announcement'), title ≤80, body ≤600, image (ImageRef|null), startsAt (timestamp|null), endsAt (timestamp|null), pinned (bool), createdAt, updatedAt`.

`stores/{slug}/images/{imageId}`: `data (bytes, WebP, ≤600 KiB), type ('image/webp'), w, h (int), alt ≤160, credit ({title, author, license, url}|null), createdAt`. `ImageRef = {id, w, h, alt}`.

`admins/{uid}`: exists = admin. Written only from the console or the seed script.
`members/{slug}_{uid}`: `{storeId, uid, role: 'owner', inviteCode|null, createdAt}`.
`invites/{code}`: `{storeId, createdBy, createdAt, expiresAt, usedBy (uid|null), usedAt}`; code is 10 characters from `ABCDEFGHJKMNPQRSTUVWXYZ23456789`.

### Security rules (summary)

- Everything under `stores/**` is publicly readable (app compatibility; nothing there is private).
- `stores/{id}` create/delete: admin. Update: admin, or a member (`members/{id}_{uid}` exists) changing only owner fields with valid types and sizes, never `order`, `tile`, `createdAt`.
- `menu`, `posts`, `images` writes: admin or member, with validation; images only create/delete (no update), `data` bytes ≤ 614,400.
- `admins/{uid}`: the user may read their own doc; no client writes.
- `members`: read own (query `where uid == me`) or admin; create by admin, or by the user themself when the same batch marks a matching unexpired, unused invite as used by them (`getAfter`); delete own or admin.
- `invites/{code}`: `get` for any signed-in user (the code is the secret), `list` admin; create/delete admin; update only `usedBy`/`usedAt`, from null to self, while the member doc exists after the batch.

### Store themes (owner picks one)

Names come from Filipino flavours; each is a full set of roles so any pick stays readable. Contrast is enforced by a test: ink on ground ≥ 7, ink on soft ≥ 7, onAccent on accent ≥ 4.5, accent on ground ≥ 4.5, fieldInk on field ≥ 4.5.

| id | name | ground | soft | ink | accent | onAccent | field | fieldInk |
|---|---|---|---|---|---|---|---|---|
| quickserve | QuickServe Blue | #F4F8FF | #E3ECFB | #0B1A36 | #1D4FA3 | #FFFFFF | #052965 | #FFFFFF |
| kape | Kape | #FAF7F3 | #EFE6DC | #24170F | #6F4127 | #FFFFFF | #2B1B12 | #F6EADC |
| sili | Sili | #FFF8F6 | #F8E6E1 | #2A100C | #B0271C | #FFFFFF | #7C1711 | #FFFFFF |
| ube | Ube | #F9F6FD | #ECE4F6 | #22113A | #5E2C8C | #FFFFFF | #3A1A5E | #FFFFFF |
| pandan | Pandan | #F5FAF5 | #E2EFE3 | #10261A | #2D6A3C | #FFFFFF | #1C4627 | #FFFFFF |
| mangga | Mangga | #FFFAF0 | #FBEBC8 | #2B1B04 | #9A4B00 | #FFFFFF | #F2A516 | #2B1B04 |
| dagat | Dagat | #F3FAFB | #DCEFF2 | #06282D | #00697A | #FFFFFF | #00434E | #FFFFFF |
| uling | Uling | #F6F6F3 | #E8E8E2 | #141414 | #1F1F1F | #FFFFFF | #141414 | #F6F6F3 |

(Values may be nudged by the contrast test; the test is the authority.)

### Pages, in outline

**Store site `/{slug}`** (each shop's own look; QuickServe appears only as the ordering channel):
1. Bar: shop logo or monogram, name, links Menu · Promos · Visit, one action "Order ahead" (to `/app?store=slug`).
2. First screen: `h1` shop name; tagline under it; live status line ("Open now · until 7:00 PM", computed after load, never baked into HTML); area; actions "Order ahead in QuickServe" and "See the menu"; cover photo large (≥ 40% of the screen); without a cover, a full field of the theme colour with the monogram.
3. Promos & news (only if any are active): pinned one large with picture, others as a list with dates.
4. Menu: section links; bestsellers first with large photos; then every section as a menu board (name, description, price aligned with tabular figures, "Sold out" state). Tapping an item opens a sheet (`<dialog>`) where the visitor tries the options (size, sugar, add-ons) and sees the price change live, then "Order this in QuickServe". This is the page's live thing: it previews the app's customisation.
5. Visit: hours for the week with today marked, hours note, address, map (OpenStreetMap embed, lazy), "Get directions", phone, socials, pickup note.
6. Get the app band (theme field colour): "Skip the line at {name}", download button, QR code on desktop.
7. Footer: shop name large, "Ordering by QuickServe" link, credits link.

**QuickServe home `/`**. Idea: *the claim stub you wait with at a busy counter becomes the order ticket the page prints as you scroll.*
1. First screen: `h1` "Order ahead. Skip the line."; one sentence: what QuickServe is (order and pay with GCash at local food and drink shops, pick up when it's ready); "Get the app" + "Find a shop"; on the right, the ticket (a real HTML order stub from a demo shop's real menu item, price and options).
2. How it works: four steps (pick a shop, make it yours, pay with GCash, pick up when it's ready); as you scroll, the ticket fills in line by line (CSS scroll-driven animation with an IntersectionObserver fallback; reduced motion shows the finished ticket).
3. Partner shops: every published shop with cover photo, category, area, live open/closed status, link to its site.
4. Get the app: full navy field, download + QR.
5. For shop owners: what a shop gets (its own site like these, pre-orders, GCash, a dashboard on the phone); "Talk to us" (mailto) and "Shop owner sign in".
6. Footer: the logo at full width, links, credits.

**Get the app `/app`**: what the app does, Android download (APK URL or Play Store URL from `src/config/site.ts`; "coming soon" state when neither exists), QR code, iPhone "not yet" stated plainly; with `?store=slug`, the shop's name and logo up top ("Order from Kape Kalye in the QuickServe app").

**Dashboard `/dashboard`** (QuickServe navy chrome; Operate mode):
- Sign in, create account, reset password; join a shop with an invite link (`/dashboard/join/{code}`).
- Admin home: all shops, "Add a shop" (name, slug, category) which creates the store (unpublished) and an invite link to send the owner.
- Shop editor: sidebar (Overview, Shop details, Menu, Promos & news, Hours & contact), top bar (shop switcher, Published switch, "View site").
  - Overview: readiness checklist (logo, cover, ≥5 menu items, hours, location, contact) and the site link.
  - Shop details: name, tagline, about, category, theme swatches, logo and cover upload.
  - Menu: sections (add, rename, reorder, delete when empty); items per section with inline Available and Bestseller switches; item editor with photo, price, tags and an option-group editor.
  - Promos & news: list, create/edit with kind, title, text, picture, start/end dates, pin.
  - Hours & contact: per-day open/closed with one or two time ranges, copy-to-all, note; address, area, map pin (Leaflet + OpenStreetMap tiles), phone, email, socials, pickup note.
  - Live preview: the real `StoreSite` component rendering the unsaved draft in a phone-width frame beside the form (desktop) or behind a "Preview" button (phone).
- Every save is one batch that also bumps `stores/{id}.rev` and `updatedAt`.

### Data flow

- Build: `getStaticPaths` asks `fetchPublishedStores()`, then `fetchStoreBundle(slug)` (store + menu + posts) per page; the `bake-images` integration writes every referenced image to `dist/img/...` and the page gets the set of baked image IDs.
- Browser, store page: hydrate with the built bundle; after first paint, lazy-load Firestore, read the store doc; if `rev` differs from the built one, read menu and posts too; images not baked are read from `images/` and shown as blob URLs.
- Dashboard: live listeners on the member's store, menu and posts.

---

## File Structure

```
firebase.json                      modify: add hosting + emulators
firestore.rules                    modify: add stores/**, admins, members, invites rules
website/
  package.json, astro.config.mjs, tsconfig.json, vitest.config.ts, .gitignore, README.md
  integrations/bake-images.ts      writes baked images into dist/img after build
  scripts/
    emulators.mjs                  starts firebase emulators with JAVA_HOME from Android Studio when unset
    seed.mjs                       demo data into the emulator (default) or production (--prod)
    firestore-rest.mjs             value encoding + REST writes (emulator owner token / CLI OAuth token)
    fetch-photos.mjs               one-off: download chosen Wikimedia Commons photos, make WebP + credits.json
    shots.mjs                      Playwright + Edge screenshots at 390/768/1440
  seed/demo.mjs                    sample shops, menus, posts; photos/ (WebP) + credits.json
  public/                          favicons, logo files, og default image, download/ (APK if present)
  src/
    config/site.ts                 site URL, app download URLs, contact email
    lib/model.ts                   types: Store, MenuItem, OptionGroup, Option, Post, ImageRef, Hours, Range, DayKey, ThemeId
    lib/parse.ts                   parseStore, parseMenuItem, parsePost, parseImageRef
    lib/money.ts                   formatPeso, priceFor, defaultSelection, selectionErrors
    lib/hours.ts                   manilaNow, openStatus, statusLabel, weekRows, formatTime
    lib/themes.ts                  THEMES, themeVars, contrastRatio
    lib/slug.ts                    RESERVED_SLUGS, isValidSlug, slugify
    lib/posts.ts                   activePosts, postDateLabel
    lib/firebase.ts                app, db (database 'default'), auth (lazy), emulator switch
    lib/data.ts                    fetchPublishedStores, fetchStoreBundle, fetchImage
    lib/live.ts                    refreshBundle (rev check), useLiveBundle hook
    lib/images.ts                  imageSrc, useImageSrc, prepareImage (browser compress)
    lib/seo.ts                     storeJsonLd, storeMeta
    components/store/*.tsx         StoreSite and its sections, ItemSheet
    components/home/*              home sections (Astro) + Ticket, StoreDirectory islands
    components/ui/*.tsx            Icon, OpenStatus, Monogram, QR (astro)
    layouts/Base.astro             html shell, fonts, meta
    pages/index.astro, [slug].astro, store-loader.astro, app.astro, credits.astro, 404.astro, dashboard.astro, sitemap.xml.ts, robots.txt.ts
    dashboard/                     App.tsx (router), auth/, admin/, editor/ (Overview, Details, Menu, ItemEditor, Posts, HoursContact, Preview), ui/ (form parts), state.ts
    styles/tokens.css, base.css, store.css, home.css, dashboard.css
  test/
    money.test.ts, hours.test.ts, themes.test.ts, slug.test.ts, parse.test.ts, posts.test.ts, render.test.tsx, images.test.ts
    rules/rules.test.ts            needs the Firestore emulator (run via emulators:exec)
```

---

### Task 1: Scaffold the web project and local Firebase

**Files:** Create `website/package.json`, `website/astro.config.mjs`, `website/tsconfig.json`, `website/vitest.config.ts`, `website/src/config/site.ts`, `website/src/lib/firebase.ts`, `website/scripts/emulators.mjs`, `website/src/styles/tokens.css`, `website/src/styles/base.css`, `website/src/layouts/Base.astro`; modify `firebase.json`.

**Interfaces:**
- Produces: `db: Firestore` and `getAuthLazy(): Promise<Auth>` from `src/lib/firebase.ts`; `site` config `{ url, android: { apk: string|null, playStore: string|null }, contactEmail }`; CSS tokens `--qs-*` (brand) and `--s-*` (store theme roles); npm scripts `dev`, `build`, `test`, `test:rules`, `emulators`, `seed`, `shots`.

- [ ] **Step 1:** `npm i` astro@7.4, @astrojs/preact@6.1, preact@11.3, preact-iso@2.12, preact-render-to-string@6.8, firebase@13.4.0, qrcode, @fontsource-variable/nunito, leaflet; dev: typescript@6.0, @astrojs/check, vitest@5.1, @firebase/rules-unit-testing@6, firebase-tools@15.38.1, playwright@1.65, sharp.
- [ ] **Step 2:** Astro config: `output: 'static'`, `build.format: 'file'`, `trailingSlash: 'never'`, `site` from `SITE_URL` (default `https://quick-serve-7ec9c.web.app`), Preact integration.
- [ ] **Step 3:** `firebase.json`: keep the `firestore` array; add `hosting` (public `website/dist`, `cleanUrls: true`, `trailingSlash: false`, the two rewrites and the cache headers above) and `emulators` (auth 9099, firestore 8080, hosting 5000, ui 4000, `singleProjectMode: true`).
- [ ] **Step 4:** `scripts/emulators.mjs` sets `JAVA_HOME` to `D:\Android Studio\jbr` when unset and that folder exists, then runs `firebase emulators:start --only auth,firestore` (pass-through args).
- [ ] **Step 5:** Verify: `npm run emulators` starts; a scratch read with `getFirestore(app,'default')` connected to the emulator returns 0 docs without error; `npm run build` on an empty page succeeds.

### Task 2: Domain logic (pure, test-first)

**Files:** Create `src/lib/model.ts`, `parse.ts`, `money.ts`, `hours.ts`, `themes.ts`, `slug.ts`, `posts.ts`; tests in `test/`.

**Interfaces (produced):**
- `formatPeso(centavos: number): string`
- `defaultSelection(item: MenuItem): Selection` where `Selection = Record<string, string[]>` (group id → option ids)
- `priceFor(item: MenuItem, sel: Selection): number`
- `selectionErrors(item: MenuItem, sel: Selection): Record<string, string>`
- `manilaNow(date?: Date): { day: DayKey; minutes: number }`
- `openStatus(hours: Hours, now?: Date): OpenStatus` where `OpenStatus = { state: 'open'|'closed'|'unset'; until?: string; opensAt?: { day: DayKey; time: string }; soon: boolean; allDay?: boolean }`
- `statusLabel(s: OpenStatus, now?: Date): string`
- `weekRows(hours: Hours): { day: DayKey; label: string; text: string }[]`
- `formatTime('HH:MM'): string` ("7:00 AM")
- `THEMES: Record<ThemeId, Theme>`, `themeVars(id): Record<string,string>`, `contrastRatio(a: string, b: string): number`
- `RESERVED_SLUGS: Set<string>`, `isValidSlug(s): boolean`, `slugify(name): string`
- `parseStore(id, data): Store`, `parseMenuItem(id, data): MenuItem`, `parsePost(id, data): Post`
- `activePosts(posts: Post[], now?: Date): Post[]` (pinned first, then newest; drops ended and not-yet-started)

- [ ] **Step 1: Write the failing tests** (Vitest), including:
  - `formatPeso`: `12900 → '₱129'`, `12950 → '₱129.50'`, `150000 → '₱1,500'`, `0 → '₱0'`.
  - `priceFor`: base ₱140 + Large (+₱20) + Oat (+₱30) = `19000`; ignores unknown option ids; `defaultSelection` picks the `default` option, else the first available, for groups with `min ≥ 1`, and nothing for optional groups.
  - `selectionErrors`: required group empty → error under its id; more than `max` → error.
  - `openStatus` (dates given in UTC, Manila = UTC+8): Mon 10:00 Manila with Mon 07:00–19:00 → open until 19:00, `soon` false; Mon 18:45 → open, `soon` true; Mon 20:00 → closed, opens Tue 07:00; Sat 01:00 with Fri 18:00–02:00 → open until 02:00; all days empty → `closed` with no `opensAt`; `{}` → `unset`; 00:00–00:00 → open, `allDay`; split day 06:00–14:00 & 17:00–22:00 at 15:00 → closed, opens today 17:00. A visitor's local time zone does not change the result.
  - `statusLabel`: "Open now · until 7:00 PM", "Closing soon · 7:00 PM", "Closed · opens 7:00 AM", "Closed · opens Tue 7:00 AM", "Open 24 hours", "Hours not set yet".
  - themes: every theme meets the contrast floors in the Design section.
  - slug: `slugify('Tita Nena’s Silugan') === 'tita-nenas-silugan'`, `slugify('Piña Shake') === 'pina-shake'`, `isValidSlug('app') === false`, `isValidSlug('-x') === false`, 41 chars false.
  - `parseStore('x', {})` returns defaults (name "Unnamed shop", theme `quickserve`, `published` false, empty hours) without throwing; bad `theme` falls back; malformed hours ranges are dropped.
  - `activePosts`: ended post dropped, future `startsAt` dropped, pinned first.
- [ ] **Step 2:** Run `npx vitest run` and see them fail.
- [ ] **Step 3:** Implement. `manilaNow` uses `Intl.DateTimeFormat('en-US', { timeZone: 'Asia/Manila', weekday: 'short', hour: '2-digit', minute: '2-digit', hourCycle: 'h23' })`. `openStatus` checks yesterday's overnight ranges first, then today's; next opening scans up to 7 days ahead.
- [ ] **Step 4:** Run `npx vitest run`: all pass.

### Task 3: Firestore security rules (test-first, emulator)

**Files:** Modify `firestore.rules`; create `website/test/rules/rules.test.ts`, `website/vitest.rules.config.ts`.

- [ ] **Step 1: Write the failing tests** with `initializeTestEnvironment({ projectId: 'quick-serve-7ec9c', firestore: { rules } })`, data set up with `withSecurityRulesDisabled`:
  - guest can list `stores` and read `menu`, `posts`, `images`; guest cannot write any of them.
  - member `alice` of `kape-kalye` can update `tagline`, `rev` and `updatedAt`; cannot change `order` or `tile`; cannot update `halo-halo-haus`; tagline of 121 chars denied.
  - member can create/update/delete menu items; price `-1` denied; `name` missing denied.
  - member can create an image with 600 KiB of bytes; 601 KiB denied; image update denied.
  - non-member signed-in user denied all store writes.
  - admin can create a store and an invite; non-admin cannot.
  - claim: `bob` with a valid invite commits batch {create `members/kape-kalye_bob`, update invite usedBy=bob} → allowed; same with an expired invite → denied; second claim of a used invite → denied; creating a member doc without touching the invite → denied.
  - `members` query `where('uid','==','bob')` as bob → allowed; as carol → denied.
  - `users/{uid}` behaviour unchanged (owner read; other user denied).
- [ ] **Step 2:** Run `npm run test:rules` (wraps `firebase emulators:exec --only firestore "vitest run -c vitest.rules.config.ts"`): fails.
- [ ] **Step 3:** Write the rules per the Design section; keep the `users` block byte-for-byte.
- [ ] **Step 4:** `npm run test:rules`: all pass.

### Task 4: Demo content and seeding

**Files:** Create `scripts/fetch-photos.mjs`, `scripts/firestore-rest.mjs`, `scripts/seed.mjs`, `seed/demo.mjs`, `seed/photos/*.webp`, `seed/photos/credits.json`.

**Interfaces:** `seed.mjs [--prod] [--reset]`. Emulator mode writes with `Authorization: Bearer owner`, creates Auth users `admin@quickserve.test` and one owner per shop (`owner+{slug}@quickserve.test`, password `quickserve123`), writes `admins/` and `members/`. `--prod` writes stores, menus, posts and images only, using the Firebase CLI login's OAuth token, and refuses to run without `--yes`.

- [ ] **Step 1:** Sample shops (all fictional, listed in README as sample content): Kape Kalye (coffee, `kape`, Sampaloc, Manila), Tita Nena's Silugan (all-day silog, `mangga`, split hours, Cubao), Halo-Halo Haus (desserts, `ube`, closed Mondays, Marikina), Tsaa Bar (milk tea, `dagat`, late Fridays/Saturdays, Los Baños), Lugawan sa Kanto (porridge, `uling`, no photos, minimal content: exercises the bare-store look). Each full menu has real option groups (size, sugar, add-ons, rice/egg choices) and 1–2 posts.
- [ ] **Step 2:** `fetch-photos.mjs` downloads chosen Wikimedia Commons files (CC0/PD/CC BY/CC BY-SA only), resizes with sharp (covers 1600 px, items 900 px wide, WebP q≈80, each ≤600 KiB) and records `{title, author, license, url}`. Choose by looking at contact sheets, not by title.
- [ ] **Step 3:** `seed.mjs` encodes values for the REST API (string, int, double, bool, null, map, array, bytes base64, timestamp) and writes everything; `--reset` deletes the demo docs first.
- [ ] **Step 4:** Verify: emulator UI shows five stores with menus, posts, images; the Flutter app's fields (`name`, `category`, `tile`, `order`) are present.

### Task 5: Data layer and image baking

**Files:** Create `src/lib/data.ts`, `src/lib/live.ts`, `src/lib/images.ts` (read side), `integrations/bake-images.ts`.

**Interfaces:**
- `fetchPublishedStores(): Promise<Store[]>` (sorted by `order`, then name)
- `fetchStoreBundle(slug): Promise<StoreBundle | null>` where `StoreBundle = { store: Store; menu: MenuItem[]; posts: Post[] }`
- `bundleImageIds(b: StoreBundle): string[]`
- `fetchImage(storeId, imageId): Promise<{ bytes: Uint8Array; type: string } | null>`
- `refreshBundle(b: StoreBundle): Promise<StoreBundle>` (reads the store doc; re-reads menu/posts only when `rev` changed)
- `useLiveBundle(initial: StoreBundle, opts: { live: boolean }): StoreBundle`
- `imageSrc(storeId, ref, baked: Set<string>): string | null` (`/img/{storeId}/{id}.webp` when baked)
- `useImageSrc(storeId, ref, baked): string | null` (falls back to a Firestore read + blob URL)

- [ ] **Step 1:** Implement, with one module-level cache so a build reads each store once.
- [ ] **Step 2:** `bake-images` hooks `astro:build:done`, fetches every image referenced by published stores and writes `dist/img/{storeId}/{imageId}.webp`; writes nothing and warns when Firestore can't be reached.
- [ ] **Step 3:** Verify against the seeded emulator: build produces `dist/img/kape-kalye/*.webp` files and the page HTML references them.

### Task 6: Store site

**Files:** Create `src/components/store/StoreSite.tsx`, `StoreBar.tsx`, `StoreHero.tsx`, `StorePosts.tsx`, `StoreMenu.tsx`, `ItemSheet.tsx`, `StoreVisit.tsx`, `AppBand.tsx`, `StoreFooter.tsx`, `src/components/ui/Icon.tsx`, `OpenStatus.tsx`, `Monogram.tsx`, `src/lib/seo.ts`, `src/pages/[slug].astro`, `src/pages/store-loader.astro`, `src/styles/store.css`; test `test/render.test.tsx`.

**Interfaces:** `<StoreSite bundle={StoreBundle} baked={string[]} mode={'live'|'preview'} />` (preview: no network, no dialog portal side effects; used by the dashboard).

- [ ] **Step 1: Write failing render tests** (preact-render-to-string): `StoreSite renders a bare store` (only a name: has the `h1`, no "Promos" heading, no menu section, shows "Hours not set yet"); `StoreSite renders the full Kape Kalye bundle` (one `h1`, headings Menu and Visit, every item name and price, sold-out item marked, JSON-LD script present from the page); expired post absent.
- [ ] **Step 2:** Run: fail. **Step 3:** Build the components and page following the Design section and the craft rules; `seo.ts` produces title, description, canonical, Open Graph (cover as `og:image`, absolute URL) and JSON-LD (`CafeOrCoffeeShop`/`Restaurant` with address, geo, telephone, `openingHoursSpecification`, `hasMenu`). **Step 4:** Run: pass.
- [ ] **Step 5:** Look: screenshots of `kape-kalye`, `tita-nenas-silugan`, `lugawan-sa-kanto` at 390/768/1440, plus the item sheet open on a phone; fix the worst three problems; look again (up to three rounds).

### Task 7: QuickServe home, Get the app, credits, 404, sitemap

**Files:** Create `src/pages/index.astro`, `app.astro`, `credits.astro`, `404.astro`, `sitemap.xml.ts`, `robots.txt.ts`, `src/components/home/*`, `src/styles/home.css`.

- [ ] **Step 1:** Write the copy deck (headlines ≤ 32 characters where possible) and build the sections per the Design section; the ticket uses a real Kape Kalye item, its real options and price from the seed, formatted with `priceFor`.
- [ ] **Step 2:** QR codes generated at build with `qrcode` as inline SVG for `site.url + '/app'`.
- [ ] **Step 3:** Look at 390/768/1440 (static and mid-scroll), fix, look again.

### Task 8: Owner dashboard

**Files:** Create `src/pages/dashboard.astro`, `src/dashboard/**`, `src/lib/images.ts` (write side: `prepareImage`), `src/styles/dashboard.css`; test `test/images.test.ts`.

**Interfaces:**
- `prepareImage(file: Blob, kind: 'cover'|'logo'|'item'|'post'): Promise<{ bytes: Uint8Array; w: number; h: number }>`: max widths cover 1600, post 1200, item 900, logo 512 (square crop); WebP, quality stepping down from 0.85 to 0.5 until ≤ 600 KiB; throws `ImageError` with a plain message for undecodable files.
- `saveStore(id, patch)`, `saveItem(storeId, item)`, `deleteItem`, `savePost`, `deletePost`, `uploadImage(storeId, prepared, alt): ImageRef`, `claimInvite(code)`, `createStore({name, slug, category})`, `createInvite(storeId)`: every content write is one batch that also sets `rev: increment(1)` and `updatedAt: serverTimestamp()` on the store.

- [ ] **Step 1: Write failing tests** for the pure parts: `targetSize` (fits within max width, keeps aspect, logo is square), `qualitySteps` sequence, `inviteCode()` alphabet and length.
- [ ] **Step 2:** Implement auth screens, join flow, admin list + add shop + invite link, editor shell, the five editor pages, live preview with the real `StoreSite`.
- [ ] **Step 3:** Smoke test (Playwright + Edge against emulators + `astro dev`): sign in as the Kape Kalye owner, change the tagline, save; open `/kape-kalye` and see the new tagline after the live refresh; sign in as a non-member and confirm the editor is not offered.
- [ ] **Step 4:** Look at the dashboard at 390 and 1440; fix; look again.

### Task 9: Hosting, docs, and final checks

**Files:** Create `website/README.md`; modify root `.gitignore` (website build outputs).

- [ ] **Step 1:** `npm run build` against the seeded emulator; serve `website/dist` with the Hosting emulator; check `/kape-kalye`, `/new-shop` (loader), `/nope` (404 view), `/dashboard/menu` (rewrite), cache headers on `/img/...`.
- [ ] **Step 2:** All unit tests, rules tests and the smoke test pass; `astro check` reports no errors.
- [ ] **Step 3:** README: what each part is, how to run locally, how to seed, how to deploy (`firebase deploy --only firestore:rules,hosting` from the project root after `npm run build`), how to add a shop and invite its owner, what is sample content, photo credits, and the upgrade path (Blaze plan → move photos to Cloud Storage; custom domain; app deep links).

### Task 10 (ask first): Go live

Deploy the new rules, upload the sample shops to the live database (the live `stores` collection is empty today), make the user an admin, and publish the site at `https://quick-serve-7ec9c.web.app`. Each of these changes live, public things, so it waits for the user's go-ahead.
