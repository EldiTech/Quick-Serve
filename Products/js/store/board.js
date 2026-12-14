// Placeholder until this screen is built.
import { h } from '../lib/dom.js';

export function mountBoard(el) {
  el.replaceChildren(h('p', { class: 'owner-note' }, 'Coming soon'));
  return { stop() {} };
}
