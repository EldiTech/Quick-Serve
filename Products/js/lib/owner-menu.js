// The owner's menu on /store, grouped as the app's store page shows it.
import { menuOrder, plain } from './stores.js';

/**
 * Items under their section: the store's own section order first, then any
 * other sections in the order their first item comes; an item with no
 * section goes under "Other". Each section in menu order. Only items whose
 * name matches `search` (case and accents ignored); empty sections dropped.
 * @returns {{section: string, items: object[]}[]}
 */
export function menuGroups(items, sectionOrder, search) {
  const q = plain(search).trim();
  const sorted = items.filter((i) => !q || plain(i.name).includes(q)).sort(menuOrder);
  const groups = new Map();
  for (const s of Array.isArray(sectionOrder) ? sectionOrder : []) {
    if (typeof s === 'string' && s) groups.set(s, []);
  }
  for (const i of sorted) {
    const section = typeof i.section === 'string' && i.section.trim() ? i.section : 'Other';
    if (!groups.has(section)) groups.set(section, []);
    groups.get(section).push(i);
  }
  return [...groups].filter(([, list]) => list.length).map(([section, list]) => ({ section, items: list }));
}
