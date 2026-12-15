// A product's sizes and choice groups, and a store's pickup hours, as the
// store manager edits them and the app reads them
// (lib/stores/product_data.dart, lib/stores/store_data.dart).
//
// Product `optionGroups`:
//   {name: 'Size', min: 1, max: 1, options: [{name, price}]}   price = full price
//   {name, min, max, options: [{name, price, default?}]}       price = extra
// Store `hours`: {mon: {open: 'HH:MM', close: 'HH:MM'}, …}; a missing day is closed.

/** The most option groups a product may have (firestore.rules). */
export const MAX_GROUPS = 8;

export const DAYS = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];
const DAY_NAMES = { mon: 'Mon', tue: 'Tue', wed: 'Wed', thu: 'Thu', fri: 'Fri', sat: 'Sat', sun: 'Sun' };

const wholePesos = (p) => Number.isInteger(p) && p >= 0;

/** The Size group for these options, or null when there are fewer than two. */
export function sizeGroup(options) {
  if (!Array.isArray(options) || options.length < 2) return null;
  for (const o of options) {
    if (!String(o?.name ?? '').trim() || !wholePesos(o?.price)) {
      throw new Error('Give every size a name and a price.');
    }
  }
  return { name: 'Size', min: 1, max: 1, options: options.map((o) => ({ name: o.name.trim(), price: o.price })) };
}

/** A product's option groups other than Size. */
export const choiceGroupsOf = (item) =>
  (Array.isArray(item?.optionGroups) ? item.optionGroups : []).filter((g) => g?.name !== 'Size');

/**
 * A choice group from the form. mode: 'required' (pick one), 'optional'
 * (pick one or none), 'many' (pick up to max) or 'some' (pick 1 up to max).
 * A default only applies to the pick-one modes: defaultIndex (its position,
 * so it holds while the name is typed) or else defaultName.
 */
export function buildChoiceGroup({ name, mode, max, options, defaultName, defaultIndex }) {
  const title = String(name ?? '').trim();
  if (!title) throw new Error('Give the choice group a name, like Sugar.');
  if (title.toLowerCase() === 'size') throw new Error('Sizes have their own list above. Pick another name.');
  const list = Array.isArray(options) ? options : [];
  if (!list.length) throw new Error(`${title}: add at least one choice.`);
  const names = list.map((o) => String(o?.name ?? '').trim());
  if (names.some((n) => !n) || new Set(names).size !== names.length) {
    throw new Error(`${title}: each choice needs its own name.`);
  }
  if (list.some((o) => !wholePesos(o?.price))) throw new Error(`${title}: extra prices are whole pesos, 0 or more.`);
  const single = mode !== 'many' && mode !== 'some';
  const isDefault = (i) => (Number.isInteger(defaultIndex)
    ? i === defaultIndex
    : !!defaultName && names[i] === defaultName);
  const out = list.map((o, i) => (single && isDefault(i)
    ? { name: names[i], price: o.price, default: true }
    : { name: names[i], price: o.price }));
  const top = single ? 1 : Math.min(Math.max(1, Math.trunc(Number(max) || 1)), out.length);
  return { name: title, min: mode === 'required' || mode === 'some' ? 1 : 0, max: top, options: out };
}

/** A product's option groups with [groups] in place of its choice groups: its Size group first. */
export function withGroups(item, groups) {
  const size = (Array.isArray(item?.optionGroups) ? item.optionGroups : []).find((g) => g?.name === 'Size');
  const all = [...(size ? [size] : []), ...groups];
  if (all.length > MAX_GROUPS) throw new Error(`A product can have at most ${MAX_GROUPS} option groups.`);
  return all;
}

const TIME = /^([01]\d|2[0-3]):([0-5]\d)$/;
const minutes = (t) => {
  const m = TIME.exec(t ?? '');
  return m ? Number(m[1]) * 60 + Number(m[2]) : null;
};

/** The seven rows of the hours form from a saved `hours` map. */
export const hoursRows = (map) => DAYS.map((day) => {
  const d = map && typeof map === 'object' ? map[day] : null;
  return d && minutes(d.open) !== null && minutes(d.close) !== null
    ? { day, open: d.open, close: d.close, closed: false }
    : { day, open: '', close: '', closed: true };
});

/** The `hours` map to save; closed days are left out. */
export function hoursToMap(rows) {
  const out = {};
  for (const r of rows) {
    if (r.closed) continue;
    const open = minutes(r.open);
    const close = minutes(r.close);
    const name = DAY_NAMES[r.day] ?? r.day;
    if (open === null || close === null) throw new Error(`${name}: enter an opening and a closing time.`);
    // The app reads a day's hours as ending that same day.
    if (close === 0 && open > 0) throw new Error(`${name}: to close at midnight, use 11:59 PM.`);
    if (close <= open) throw new Error(`${name}: closing must be after opening.`);
    out[r.day] = { open: r.open, close: r.close };
  }
  return out;
}

/**
 * The writes that give every product in [section] these choice groups,
 * keeping each one's sizes; [exceptId] (the product being edited) is left
 * to its own Save.
 */
export const copyGroupsToSection = (items, section, groups, exceptId) => items
  .filter((i) => i.section === section && i.id !== exceptId)
  .map((i) => ({ id: i.id, optionGroups: withGroups(i, groups) }));

const priceOr0 = (p) => (Number.isFinite(Number(p)) ? Number(p) : 0);

/** A saved choice group as the form edits it: its mode, and the default by position. */
export function formGroup(group) {
  const options = (Array.isArray(group?.options) ? group.options : [])
    .map((o) => ({ name: String(o?.name ?? ''), price: priceOr0(o?.price) }));
  const max = Math.max(1, Math.trunc(priceOr0(group?.max)) || 1);
  const required = priceOr0(group?.min) >= 1;
  const defaultIndex = (Array.isArray(group?.options) ? group.options : []).findIndex((o) => o?.default);
  return {
    name: String(group?.name ?? ''),
    mode: max > 1 ? (required ? 'some' : 'many') : (required ? 'required' : 'optional'),
    max,
    options,
    defaultIndex: defaultIndex >= 0 ? defaultIndex : null,
  };
}

/**
 * How the product form opens a product's price: 'sizes' with the list when
 * it has two or more sizes, else 'one' (a lone size opens as its price).
 */
export function pricingOf(item) {
  const size = (Array.isArray(item?.optionGroups) ? item.optionGroups : []).find((g) => g?.name === 'Size');
  const options = Array.isArray(size?.options) ? size.options : [];
  if (options.length >= 2) return { mode: 'sizes', price: '', sizes: options };
  if (options.length === 1 && Number.isInteger(options[0]?.price)) return { mode: 'one', price: options[0].price, sizes: [] };
  return { mode: 'one', price: Number.isInteger(item?.price) ? item.price : '', sizes: [] };
}
