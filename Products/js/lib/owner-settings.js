// Checks for the store owner's settings, matching the app's
// lib/store_side/store_settings.dart.

export { GCASH_NUMBER } from './orders.js';

export const GCASH_NAME = 'Enter the name GCash shows (up to 60 characters)';
export const MAX_GCASH_NAME = 60;

/** Minutes to prepare an order, and days of notice. */
export const PREP = { min: 1, max: 240 };
export const LEAD = { min: 0, max: 30 };

/** The number with spaces and dashes taken out, when it is 11 digits from 09; else null. */
export function gcashNumber(text) {
  const number = String(text ?? '').replace(/[\s-]/g, '');
  return /^09\d{9}$/.test(number) ? number : null;
}

/** The name trimmed, when it has 1 to 60 characters (an emoji counts once); else null. */
export function gcashName(text) {
  const name = String(text ?? '').trim();
  const length = [...new Intl.Segmenter().segment(name)].length;
  return length >= 1 && length <= MAX_GCASH_NAME ? name : null;
}

/** A whole number from min to max, written in digits; else null. */
export function wholeIn(text, min, max) {
  const t = String(text ?? '').trim();
  if (!/^\d+$/.test(t)) return null;
  const n = Number(t);
  return n >= min && n <= max ? n : null;
}

/** "0917 123 4567" for an 11-digit mobile number; anything else as it is. */
export function formatPhone(n) {
  const s = String(n ?? '');
  if (!/^09\d{9}$/.test(s)) return s;
  return `${s.slice(0, 4)} ${s.slice(4, 7)} ${s.slice(7)}`;
}

/** The rules' limit for a stored picture, in bytes (600 KiB). */
export const MAX_QR_BYTES = 614400;
export const CHOOSE_QR = 'Choose your GCash QR picture';
export const QR_TOO_BIG = 'That picture is too big. Try a screenshot instead.';

/** The size to draw a w×h picture at so its longest side is at most `max` (never larger). */
export function fitWithin(w, h, max) {
  const scale = Math.min(1, max / Math.max(w, h));
  return { w: Math.max(1, Math.round(w * scale)), h: Math.max(1, Math.round(h * scale)) };
}

/**
 * Encodes at quality 0.9, then 0.8 … 0.5 until the bytes fit `maxBytes`.
 * @param {(quality: number) => Promise<Uint8Array>} encode
 * @returns {Promise<Uint8Array|null>} null when still too big at 0.5
 */
export async function smallEnough(encode, maxBytes) {
  for (const quality of [0.9, 0.8, 0.7, 0.6, 0.5]) {
    const bytes = await encode(quality);
    if (bytes.length <= maxBytes) return bytes;
  }
  return null;
}
