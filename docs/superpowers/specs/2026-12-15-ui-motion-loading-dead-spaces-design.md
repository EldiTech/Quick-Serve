# Motion, loading screens and dead spaces — design

Approved 2026-12-15 (short design: approach and design agreed in conversation; the user
said "Write the plan").

## Intent

Ordering works end to end in the app and on the website. What's left is how it feels:
waits show a plain spinner or a single grey line, several screens are half empty, and
the motion stops at page changes. The goal is for QuickServe to feel finished and alive
when people try it (customers, partner store owners, anyone it's shown to), without
changing how anything works.

## Goals

- **Loading screens.** Every wait in the app and on the store-owner website gets a
  designed state: placeholders shaped like what's about to appear for lists, and the
  brand's plate loader (the "Q" on a plate with a turning dashed rim and sparkles) for
  whole-screen waits.
- **Dead spaces.** The big empty areas get drawings in the style of the app's existing
  "No stores yet" storefront; the busy working screens get the brand's quiet patterns
  behind them.
- **Motion.** Quick, quiet feedback where people tap all the time, and a bit of play
  only at rare moments.
- One style across app and website, built on what each already has.

## Non-goals

- No new features, screens, data, wording or flows. No change to what any button does,
  what is loaded or saved, the order steps, or the database rules.
- No redesign of the existing look (colours, type, layout of working screens). This is
  a refinement inside the current brand world (`Quickserve.png`, `lib/theme/brand.dart`).
- No new packages (no Lottie, Rive or flutter_svg) and no animation files made in other
  tools.
- The staff store manager (`/manage`) gets only what it shares for free (its opening
  screen and sign-in page); its inner screens are out of scope.

## Anti-goals (a failure even if it technically works)

- Anything that changes behaviour. On the website not one `.js` file changes; in the app
  no repository, model, rule, cart, order, account or device code changes.
- Different words on screen. Every existing message, label and button text stays
  exactly as it is (tests look for many of them).
- Motion that never stops on ordinary screens. It drains the store's phone, which shows
  the order board all day, and it hangs the app's tests, which wait for screens to go
  still (`pumpAndSettle`, about 200 uses across 30 test files).
- Anything that could pass for a new order on the store owner's screens: no bell
  wiggles or flashes on an empty board.
- Jank on the user's Honor phone (weak Adreno GPU, 60 Hz): no see-through layers over
  large areas, no blur, no full-screen animated shaders.
- Ornament for its own sake: decorative blobs, emoji, fake data or invented numbers.

## Constraints

- **App:** Flutter 3.50, `package:material_ui`, Nunito, colours only from `Brand`.
  Motion numbers live in `BrandMotion` (`lib/theme/transitions.dart`). Every animation
  reads `MediaQuery.disableAnimationsOf` and shows its final frame when "reduce motion"
  is on.
- **Ambient motion is finite.** Drawings play once (at most two short cycles) and rest.
  Only loading animations loop, and only while the thing is loading.
- **Website:** plain HTML and CSS. JS-rendered parts (`.owner-note`, `.board__empty`,
  `.board__none`, `.empty`, `.state-card`) are styled through the class names the scripts
  already emit. New pictures are SVG files under `Products/img/art/`. The global
  reduce-motion block in `styles.css` covers everything new.
- **The website's order board redraws itself every 60 seconds** (`board.js` replaces its
  children), so any CSS animation on board content would replay every minute. Board
  content stays still on the website.
- **The website stores no per-card state**, so it can't tell a new order card from an
  old one; highlighting new orders is app-only.
- Tests: all existing app and website tests keep passing. The one exception is a look
  check: `test/stores_test.dart` expects a `CircularProgressIndicator` while stores load;
  it changes to expect the new placeholder.
- Work starts only after the uncommitted work on `store-owner-website` is committed,
  on its own branch, because several of the same files have pending edits today.

## Approaches considered (for the dead spaces)

1. **Drawings** in the "No stores yet" style: a street of shops, a paper bag and
   receipt, a counter with a bell and a steaming cup. Each moves once, then rests. Most
   charm; most drawing work.
2. **Brand patterns**: the existing brush swooshes, chef-hat and fork outlines and
   sparkles, spread to every empty area. Quick and consistent, but screens still read as
   empty-with-decoration.
3. **Helpful content**: e.g. an "Order ahead, pay with GCash, pick up" strip. Useful, but
   adds new wording, which this work rules out.

**Picked:** 1 for the big empty states, 2 behind the busy working screens.

## Decisions (how it's built)

- **Drawings are code.** Flutter `CustomPainter`s in the style of `StorefrontPainter`
  (navy outlines, royal and white awnings, sky tints, one bun accent, logo sparkles). The
  website uses SVG files drawn in the same design coordinates as the painters, so both
  look the same.
- **Placeholders:** grey "bones" shaped like the real content with a soft light sweeping
  across them, painted (no see-through layers), shown only if loading takes longer than
  about 150 ms. The words that show today while loading (e.g. "Loading your orders…")
  stay, above the placeholders.
- **The plate loader** comes out of `LoadingScreen` into a reusable widget, and the
  website's opening screen is restyled into the same plate in CSS.
- **Motion rules (frequency gate):**
  - Tapped all the time (tabs, buttons, switches, cards, store rows): 110–180 ms, no
    bounce.
  - Occasional (the order bar appearing, a step changing on the tracking screen):
    220–320 ms, a small overshoot at most.
  - Rare (first open of Home, an order turning Ready): up to about 1.6 s, playful,
    then rest.
- **Sign-in and sign-up on a computer:** from 1100 px wide the page splits: a navy panel
  with the street drawing on one side, today's form on the other. Done with CSS
  (`.view--center:has(> .auth)`). Phones and narrow windows keep today's layout.

## Inventory

| Where | Today | Becomes |
|---|---|---|
| App · Stores tab loading | Spinner, no header | Header + grid of placeholder store cards |
| App · Home "Popular stores" loading | Spinner | Row of placeholder store cards |
| App · store page, menu loading | Spinner | Placeholder menu rows |
| App · Orders tab loading | "Loading your orders…" | Same line + placeholder order rows |
| App · order tracking loading | "Loading your order…" | Plate loader + same line |
| App · store side: orders / menu / one order / settings loading | One grey line | Same line + placeholders, or plate loader for whole-screen waits |
| App · pay card, QR loading | "Loading QR…" in an empty box | QR-shaped placeholder + same words |
| App · Home below the stores | Blank band | Street-of-shops drawing, plays once |
| App · Orders tab empty / guest | Small card at the top | Bag-and-receipt drawing + same words and button |
| App · store side, no orders | One line on a blank page | Counter-bell-cup drawing + same line (steam only, no bell motion) |
| App · store page "No products yet." / store side "No items on the menu yet." | Text only | Small storefront drawing (already exists) + same words |
| App · short lists (Orders, Stores, About, board with orders) | Blank below | Faint fork outline at the bottom left, behind content |
| App · taps | Ripple only | Store cards and menu rows press in slightly |
| App · order bar | Appears and changes instantly | Slides up; the bag icon hops when the count changes |
| App · order tracking | Static steps | Current step's dot pulses 3 times then rests; check marks pop in; "Ready for pickup" gets one sparkle burst |
| App · store side, new order arrives | Appears instantly | Row glows bun-orange once, fading over about 1.2 s |
| Web · store and staff opening screen | Small ring around the Q | Plate loader in CSS, same words |
| Web · board loading | "Loading orders…" | Same line + still placeholder columns (gentle pulse) |
| Web · board, no orders | One sentence in a white box | Counter-bell-cup drawing above the same sentence (still) |
| Web · board, empty columns | "None" | "None" inside a dashed tray outline |
| Web · store-owner views below the content | Blank | Brush-swoosh corner, fixed, behind content |
| Web · sign-in / sign-up on a computer | Form in a wide blank page | Navy art panel + the same form |
| Web · landing, stores section left column | Blank under the count | Street drawing under "N stores so far" (wide screens only) |
| Web · cards and buttons | Hover only | Press in slightly on click |

## Left to the builder

- The exact drawings, inside the style above.
- Exact durations and offsets inside the ranges above.
- Whether a placeholder block shows a sweep or a gentle pulse, per place, as long as it
  matches the neighbouring screens.
