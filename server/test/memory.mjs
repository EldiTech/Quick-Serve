// In-memory stand-ins for the store, the auth check and the sender.
import { readOrder } from '../lib/orders.js';

/**
 * seed: { orders: {id: orderDocData}, members: {storeId: [uid, ...]},
 *         devices: {id: {uid, token, platform}} }
 * Claims and devices are readable afterwards: store.claims, store.devices.
 */
export function memoryStore(seed = {}) {
  const orders = new Map(Object.entries(seed.orders ?? {}));
  const members = new Map(Object.entries(seed.members ?? {}).map(([s, u]) => [s, new Set(u)]));
  const devices = new Map(Object.entries(seed.devices ?? {}).map(([id, d]) => [id, { ...d }]));
  const claims = new Set();
  return {
    devices,
    claims,
    async getOrder(id) { return orders.has(id) ? readOrder(id, orders.get(id)) : null; },
    async isMember(storeId, uid) { return members.get(storeId)?.has(uid) ?? false; },
    async memberUids(storeId) { return [...(members.get(storeId) ?? [])]; },
    async devicesOf(uids) {
      return [...devices].filter(([, d]) => uids.includes(d.uid))
        .map(([id, d]) => ({ id, token: d.token, platform: d.platform }));
    },
    async claimSend(key) {
      if (claims.has(key)) return false;
      claims.add(key);
      return true;
    },
    async releaseClaim(key) { claims.delete(key); },
    async putDevice(id, { uid, token, platform }) { devices.set(id, { uid, token, platform }); },
    async deviceOwner(id) { return devices.get(id)?.uid ?? null; },
    async deleteDevice(id) { devices.delete(id); },
  };
}

/** tokens: {idToken: uid}. verify throws for any other token. */
export function memoryAuth(tokens = {}) {
  return {
    async verify(idToken) {
      if (!Object.hasOwn(tokens, idToken)) throw Object.assign(new Error('invalid token'), { code: 'auth/invalid-id-token' });
      return tokens[idToken];
    },
  };
}

/**
 * Records every send in .calls ({tokens, message}). Answers {ok: true} for each
 * token unless results says otherwise: results = {token: {ok, code?}}.
 */
export function memorySender(results = {}) {
  const calls = [];
  return {
    calls,
    async send(tokens, message) {
      calls.push({ tokens: [...tokens], message });
      return tokens.map((t) => results[t] ?? { ok: true });
    },
  };
}
