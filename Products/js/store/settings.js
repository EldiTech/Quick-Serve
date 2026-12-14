// Placeholder until this screen is built.
import { h } from '../lib/dom.js';

export function mountSettings(el) {
  el.replaceChildren(h('p', { class: 'owner-note' }, 'Coming soon'));
  return { stop() {} };
}
