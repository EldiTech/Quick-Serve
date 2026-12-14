// Store details the app shows: the map pin, and invites that link an owner
// to a store. No Firebase here, so the tests can run in Node.

/** Roughly the Philippines. The app ignores a pin outside this box. */
export const PIN_BOX = { latMin: 4, latMax: 22, lngMin: 116, lngMax: 127 };
export const PIN_FORMAT_ERROR = 'Paste the pin as latitude, longitude.';
export const PIN_PLACE_ERROR = "That pin isn't inside the Philippines. Paste latitude, longitude.";

const NUMBER = '[-+]?\\d+(?:\\.\\d+)?';
const PIN = new RegExp(`^(${NUMBER})\\s*,\\s*(${NUMBER})$`);

/**
 * '' or spaces → null; "14.5995, 120.9842" → {lat, lng} (Google Maps copies
 * a pin this way); anything else throws Error(PIN_FORMAT_ERROR or
 * PIN_PLACE_ERROR).
 */
export function parsePin(text) {
  const trimmed = String(text ?? '').trim();
  if (!trimmed) return null;
  const match = PIN.exec(trimmed);
  if (!match) throw new Error(PIN_FORMAT_ERROR);
  const lat = Number(match[1]);
  const lng = Number(match[2]);
  if (!Number.isFinite(lat) || !Number.isFinite(lng)) throw new Error(PIN_FORMAT_ERROR);
  if (lat < PIN_BOX.latMin || lat > PIN_BOX.latMax || lng < PIN_BOX.lngMin || lng > PIN_BOX.lngMax) {
    throw new Error(PIN_PLACE_ERROR);
  }
  return { lat, lng };
}

/** {lat, lng} → "14.5995, 120.9842"; null, undefined or anything else → ''. */
export function pinText(geo) {
  if (!geo || typeof geo.lat !== 'number' || typeof geo.lng !== 'number') return '';
  return `${geo.lat}, ${geo.lng}`;
}

/** No I, O, 0 or 1, so a code read aloud can't be mistaken. 32 characters. */
export const INVITE_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

/**
 * 8 characters: INVITE_ALPHABET[byte % 32] for each of 8 random bytes. 256 is
 * a multiple of 32, so every character is equally likely.
 */
export function newInviteCode(randomBytes = (n) => crypto.getRandomValues(new Uint8Array(n))) {
  return Array.from(randomBytes(8), (byte) => INVITE_ALPHABET[byte % INVITE_ALPHABET.length]).join('');
}

const WEEK_MS = 7 * 24 * 60 * 60 * 1000;

/**
 * The invite document, valid for 7 days and not used yet. manage.js adds
 * createdAt: serverTimestamp() when it saves it.
 */
export function inviteDoc(storeId, adminUid, now) {
  return { storeId, createdBy: adminUid, expiresAt: new Date(+now + WEEK_MS), usedBy: null };
}
