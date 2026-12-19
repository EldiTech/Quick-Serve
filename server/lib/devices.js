// Which phones and browsers get which account's notifications.
import { createHash } from 'node:crypto';
import { BadRequest } from './http.js';

/** A device's id: the hex sha256 of its push token. */
export const deviceId = (token) => createHash('sha256').update(token).digest('hex');

const PLATFORMS = ['android', 'web'];

function checkToken(token) {
  if (typeof token !== 'string' || token.length === 0 || token.length > 4096) {
    throw new BadRequest('token must be a non-empty string up to 4096 characters');
  }
}

/** Saves the token for this account. A token already saved moves to them. */
export async function registerDevice({ store, uid, token, platform }) {
  checkToken(token);
  if (!PLATFORMS.includes(platform)) throw new BadRequest('platform must be android or web');
  await store.putDevice(deviceId(token), { uid, token, platform });
}

/** Removes the token, but only if it is saved under this account. */
export async function unregisterDevice({ store, uid, token }) {
  checkToken(token);
  const id = deviceId(token);
  if ((await store.deviceOwner(id)) === uid) await store.deleteDevice(id);
}
