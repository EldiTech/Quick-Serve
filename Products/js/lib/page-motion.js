// Motion the landing and download pages share (see the end of landing.css).

/**
 * Parts of the page rise in once as they come into view, 80 ms apart when
 * several arrive together. Only this hides anything, so without scripts (or
 * with reduce motion on) everything is simply there. Parts already on screen,
 * or above it, stay as they are.
 */
export function setUpReveals() {
  if (matchMedia('(prefers-reduced-motion: reduce)').matches || !('IntersectionObserver' in window)) return;
  const parts = [...document.querySelectorAll('[data-reveal]')];
  const fold = innerHeight * 0.85;
  for (const el of parts) if (el.getBoundingClientRect().top < fold) el.classList.add('is-in');
  document.documentElement.classList.add('reveals');
  const watcher = new IntersectionObserver((entries) => {
    const arriving = entries.filter((e) => e.isIntersecting).map((e) => e.target)
      .sort((a, b) => (a.compareDocumentPosition(b) & Node.DOCUMENT_POSITION_FOLLOWING ? -1 : 1));
    arriving.forEach((el, i) => {
      watcher.unobserve(el);
      el.style.setProperty('--reveal-delay', `${i * 80}ms`);
      el.classList.add('is-in');
    });
  }, { rootMargin: '0px 0px -15% 0px' });
  for (const el of parts) if (!el.classList.contains('is-in')) watcher.observe(el);
}

/** The top bar gets its shadow once the page has scrolled 8 px. */
export function setUpBar() {
  const bar = document.querySelector('.topbar');
  const marker = document.createElement('div');
  marker.setAttribute('aria-hidden', 'true');
  marker.style.cssText = 'position:absolute;top:0;left:0;width:1px;height:8px;pointer-events:none';
  document.body.prepend(marker);
  new IntersectionObserver(([e]) => bar.classList.toggle('is-stuck', !e.isIntersecting)).observe(marker);
}
