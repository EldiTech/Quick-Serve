// Tiny local web server for the site (the folder above this one). Run: node tools/serve.mjs
// It listens on 127.0.0.1 only, so nothing outside this computer can reach it.
//
// Addresses: /         the landing page (index.html)
//            /signup   creating a customer account (signup.html)
//            /download the app's download page (download.html); the file is downloads/QuickServe.apk
//            /store    store owners run their store: orders, menu, settings (store.html)
//            /manage   the staff store manager (manage.html)
import { createServer } from 'node:http';
import { createReadStream } from 'node:fs';
import { stat } from 'node:fs/promises';
import { extname, join, normalize, sep } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('..', import.meta.url));
const port = Number(process.env.PORT) || 5173;
const types = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.ttf': 'font/ttf',
  '.svg': 'image/svg+xml',
  '.json': 'application/json; charset=utf-8',
  '.apk': 'application/vnd.android.package-archive',
};
// Never served: the dev tools, notes, and the tests. Compared in lower case
// and without trailing dots or spaces, because Windows opens "TOOLS" or
// "tools." as "tools".
const hidden = new Set(['tools', 'readme.md', 'test']);
const isHidden = (segment) => hidden.has(segment.replace(/[. ]+$/, '').toLowerCase());

const isFile = (file) => stat(file).then((s) => s.isFile(), () => false);

createServer(async (req, res) => {
  try {
    const url = new URL(req.url, 'http://x');
    let path = decodeURIComponent(url.pathname);
    // /manage/ -> /manage, so the page's relative links (img/, styles.css) keep working.
    // Built from the address as sent (still encoded) with one leading slash,
    // so it can never point at another site ("/%2Fevil.com/" stays here).
    if (path.length > 1 && path.endsWith('/')) {
      res.writeHead(301, { Location: '/' + url.pathname.replace(/^\/+|\/+$/g, '') + url.search }).end();
      return;
    }
    if (path === '/') path = '/index.html';
    let file = normalize(join(root, path));
    // No site file has a colon in its name; on Windows "tools::$INDEX_ALLOCATION"
    // would open the tools folder by another name.
    if (path.includes(':') || !file.startsWith(root) || isHidden(file.slice(root.length).split(sep)[0])) {
      res.writeHead(404).end('Not found');
      return;
    }
    // Clean addresses: /signup serves signup.html.
    if (!extname(file) && await isFile(file + '.html')) file += '.html';
    const info = await stat(file);
    if (!info.isFile()) throw new Error('not a file');
    const ext = extname(file);
    res.writeHead(200, {
      'Content-Type': types[ext] ?? 'application/octet-stream',
      'Content-Length': info.size,
      'Cache-Control': 'no-store',
      // The app is saved to the phone, not opened in the browser.
      ...(ext === '.apk' && { 'Content-Disposition': 'attachment; filename="QuickServe.apk"' }),
    });
    if (req.method === 'HEAD') { res.end(); return; }
    // Streamed: the app is about 60 MB, too big to read into memory for every download.
    createReadStream(file).on('error', () => res.destroy()).pipe(res);
  } catch {
    res.writeHead(404).end('Not found');
  }
}).listen(port, '127.0.0.1', () => {
  console.log(`QuickServe: http://localhost:${port}  (store owners: http://localhost:${port}/store, staff: http://localhost:${port}/manage)`);
});
