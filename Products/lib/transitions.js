// Page hand-offs between QuickServe's pages (landing, sign-up, store manager).
// Browsers that animate page changes themselves (cross-document view
// transitions, set up in styles.css) need nothing from here. In the others,
// a link to another of our pages fades this one out first (160 ms). Either
// way, a page brought back with the Back button is shown, never left faded.
const LEAVE_MS = 160;
const animatesItself = 'onpagereveal' in window;
const reduced = matchMedia('(prefers-reduced-motion: reduce)');
const root = document.documentElement;

if (!animatesItself) {
  document.addEventListener('click', (e) => {
    if (reduced.matches || e.defaultPrevented || e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
    const link = e.target.closest?.('a[href]');
    if (!link || (link.target && link.target !== '_self') || link.hasAttribute('download')) return;
    const to = new URL(link.href, location.href);
    if (to.origin !== location.origin) return;
    if (to.pathname === location.pathname && to.search === location.search) return; // same page: let it scroll
    e.preventDefault();
    root.classList.add('is-leaving');
    setTimeout(() => location.assign(to.href), LEAVE_MS);
  });
}

addEventListener('pageshow', () => root.classList.remove('is-leaving'));
