// How a store looks in the app: its tile, badge, categories and place in the
// list. Shared by the store manager (manage.js) and the landing page (landing.js),
// so both draw a store the way lib/stores/store_data.dart does in the app.

// Tile fills. The key is what gets saved in the store's `tile` field.
export const TILES = {
  royal: ['Royal', '#3F74CC', '#1D4FA3'],
  bun: ['Sun', '#EFA45A', '#C9772C'],
  navy: ['Navy', '#1A438C', '#052965'],
  sky: ['Sky', '#6A98E0', '#3966BA'],
  lettuce: ['Lettuce', '#78B04A', '#4E8A2A'],
};

export const numberOr = (v) => (typeof v === 'number' ? v : 0);

/** Lower-case and without accents, so "ca phe" finds "Cà Phê" and "cafe" finds "Café". */
export const plain = (t) => String(t ?? '').normalize('NFD').replace(/[̀-ͯ]/g, '')
  .replace(/đ/g, 'd').replace(/Đ/g, 'D').toLowerCase();

/** Same rule as Store.badge in the app: a trailing number, else the initial. */
export function badge(name) {
  const trimmed = String(name ?? '').trim();
  const last = trimmed.split(/\s+/).pop() ?? '';
  if (/^\d+$/.test(last)) return last;
  return trimmed ? [...trimmed][0].toUpperCase() : '?';
}

/** Only pictures the store manager could have made are drawn (a data URL of a web image). */
const IMAGE_OK = /^data:image\/(webp|jpeg|png);base64,[A-Za-z0-9+/=]+$/;
export const validImage = (v) => typeof v === 'string' && IMAGE_OK.test(v);

/** The categories a saved store has: the list if it has one, else what its old free-text category says. */
export function categoriesOf(s) {
  if (Array.isArray(s.categories) && s.categories.length) return s.categories.filter((c) => typeof c === 'string');
  const text = String(s.category ?? '').toLowerCase();
  return [text.includes('food') ? 'Food' : null, text.includes('bever') ? 'Beverages' : null].filter(Boolean);
}

/** "Food", "Beverages", "Food & Beverages", or the old free text. */
export function categoryLabel(s) {
  const cats = categoriesOf(s);
  if (cats.length === 2) return 'Food & Beverages';
  if (cats.length === 1) return cats[0];
  return String(s.category ?? '').trim();
}

/** Which icons a category line gets: a fork for food, a cup for drinks. */
export function categoryKinds(label) {
  const t = plain(label);
  const out = [];
  if (t.includes('food')) out.push('food');
  if (/bever|drink|coffee|tea|kape/.test(t)) out.push('cup');
  return out;
}

export const tileColors = (key) => (TILES[key] ?? TILES.royal).slice(1);

/** The app's order: `order` first, then name. */
export const menuOrder = (a, b) => numberOr(a.order) - numberOr(b.order)
  || String(a.name ?? '').localeCompare(String(b.name ?? ''));
