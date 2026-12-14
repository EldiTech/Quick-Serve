// Which stores a signed-in owner can run on /store.

export const NOT_LINKED = "This account isn't linked to a store yet. In the QuickServe app, open Profile, "
  + 'tap I run a store and type the invite code from QuickServe.';

/**
 * The owner's stores, by name: one per store, and only stores that still exist.
 * @param {{storeId: string}[]} memberDocs  their members/{storeId}_{uid} documents
 * @param {Map<string, {name: string}>} stores  those stores' documents, by id
 * @returns {{id: string, name: string}[]}
 */
export function pickStores(memberDocs, stores) {
  const ids = new Set(memberDocs.map((m) => m?.storeId).filter((id) => typeof id === 'string' && stores.has(id)));
  return [...ids]
    .map((id) => ({ id, name: typeof stores.get(id)?.name === 'string' ? stores.get(id).name : id }))
    .sort((a, b) => a.name.localeCompare(b.name) || a.id.localeCompare(b.id));
}
