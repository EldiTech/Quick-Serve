// Tiny local web server for this folder. Run: node serve.mjs
// It listens on 127.0.0.1 only, so nothing outside this computer can reach it.
//
// Addresses: /         the landing page (index.html)
//            /signup   creating a customer account (signup.html)
//            /manage   the store manager, for store owners (manage.html)
import { createServer } from 'node:http';
import { readFile, stat } from 'node:fs/promises';
import { extname, join, normalize, sep } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('.', import.meta.url));
const port = Number(process.env.PORT) || 5173;
const types = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.ttf': 'font/ttf',
  '.svg': 'image/svg+xml',
};
// Never served: the server itself, notes, and the tests.
const hidden = new Set(['serve.mjs', 'README.md', 'start.cmd', 'test']);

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
    if (!file.startsWith(root) || hidden.has(file.slice(root.length).split(sep)[0])) {
      res.writeHead(404).end('Not found');
      return;
    }
    // Clean addresses: /signup serves signup.html.
    if (!extname(file) && await isFile(file + '.html')) file += '.html';
    const body = await readFile(file);
    res.writeHead(200, {
      'Content-Type': types[extname(file)] ?? 'application/octet-stream',
      'Cache-Control': 'no-store',
    });
    res.end(body);
  } catch {
    res.writeHead(404).end('Not found');
  }
}).listen(port, '127.0.0.1', () => {
  console.log(`QuickServe: http://localhost:${port}  (store manager: http://localhost:${port}/manage)`);
});
