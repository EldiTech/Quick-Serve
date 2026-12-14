---
name: layman-terms
description: After every edit (file change, new file, deletion, config or command that changes something), Claude explains what it just did in plain everyday language, as if talking to someone with no technical background. Use for every task in this project, or when the user says "layman terms", "explain like I'm not a programmer", or "explain what you did".
---

# Layman Terms

After every edit, tell the user what you just did in plain, everyday words. No jargon. Think of explaining it to a smart friend who has never written code, such as a panelist, a client, or a classmate from another course.

## When this applies

Every time Claude changes something:

- Editing or rewriting a file
- Creating or deleting a file
- Changing settings, config, or database rules
- Running a command that changes something (install, build, migrate, commit)

It stays on for the whole session. Do not wait for the user to ask each time.

It does not apply to pure reading, searching, or answering questions. Those already follow the "explain in layman's terms" preference.

## What to write after each edit

A short block right after the change, using this shape:

**What I did:** one or two plain sentences about the change.
**Why:** the reason, in terms of what the user or the app's customer will notice.
**What you'll see:** the visible result, or "nothing visible, this is behind the scenes" when that is the truth.

Keep it to roughly 3 to 6 lines. If several edits belong to one goal, explain them together once instead of repeating the block for each file.

## How to explain

- Lead with the meaning, not the mechanics. Say "the Pay button now stays greyed out until the form is filled in", not "added a disabled prop bound to form validity".
- Use everyday comparisons: a database is a filing cabinet, an API is a waiter carrying orders to the kitchen, a bug is a typo in a recipe, a cache is a sticky note so you don't look it up again.
- If a technical word is unavoidable, define it in a few words right where it first appears. Example: "the webhook (a message Xendit sends us when a payment goes through)".
- Name things the way the user sees them in the app ("the booking page", "the Master Chef screen") before naming the file.
- Mention file names and code only as a small side note at the end, if at all. File paths should be clickable links when you include them.
- Be honest about size and risk. Say plainly if a change is small, if it touches payments or customer data, or if it could break something else. Say "I haven't tested this yet" when that is true.
- No filler, no flattery, no "great question". Short and clear beats long and thorough.

## Example

Technical (don't write this):

> Refactored `booking_repository.dart` to debounce Firestore writes and added an idempotency key to the Xendit webhook handler.

Layman Terms (write this):

> **What I did:** Made the app wait a moment before saving a booking, so tapping the button twice no longer creates two bookings. I also made the payment confirmation ignore duplicates.
> **Why:** Before, a double tap or a repeated message from the payment company could charge or record the same order twice.
> **What you'll see:** Nothing different on screen. It just stops double bookings from happening behind the scenes.

## Guardrails

- Do not skip the explanation because the edit was tiny. A one-line explanation is fine, but still give it.
- Do not let the explanation replace correctness. If something failed or was only partly done, say so plainly in the same block.
- Do not invent a benefit. If the reason is just tidying up, say "this is cleanup, nothing changes for users".
- Keep the user's language. If they write in Tagalog or Taglish, explain in that same language.
- Works alongside other skills. If another skill (for example caveman or ponytail) shortens replies, keep this block, but make it as short as it can be while staying plain.

## Turning off

On "stop layman terms", "normal mode", or "no need to explain": go back to the normal reply style and acknowledge in one short line.
