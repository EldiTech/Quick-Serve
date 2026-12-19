// The small HTTP layer shared by the api/ files: CORS, sign-in check, and
// turning errors into answers. Works on Vercel's (req, res) objects.

export class BadRequest extends Error {
  constructor(message = 'bad request') { super(message); this.name = 'BadRequest'; }
}
export class Forbidden extends Error {
  constructor(message = 'forbidden') { super(message); this.name = 'Forbidden'; }
}

const allowedOrigins = () =>
  (process.env.ALLOWED_ORIGINS ?? '').split(',').map((s) => s.trim()).filter(Boolean);

/** Echoes the caller's origin only when it is on the ALLOWED_ORIGINS list. */
export function cors(req, res, methods) {
  res.setHeader('Vary', 'Origin');
  const origin = req.headers?.origin;
  if (origin && allowedOrigins().includes(origin)) {
    res.setHeader('Access-Control-Allow-Origin', origin);
    res.setHeader('Access-Control-Allow-Methods', [...methods, 'OPTIONS'].join(', '));
    res.setHeader('Access-Control-Allow-Headers', 'Authorization, Content-Type');
    res.setHeader('Access-Control-Max-Age', '600');
  }
}

/** The idToken from `Authorization: Bearer <idToken>`, or null. */
export function bearer(req) {
  const h = req.headers?.authorization;
  if (typeof h !== 'string') return null;
  const m = /^Bearer\s+(\S+)\s*$/i.exec(h);
  return m ? m[1] : null;
}

/** The JSON body whether Vercel parsed it or left it as text. */
export function readBody(req) {
  const b = req.body;
  if (b === undefined || b === null || b === '') return {};
  if (typeof b === 'string') {
    try { return JSON.parse(b); } catch { throw new BadRequest('body is not JSON'); }
  }
  if (Buffer.isBuffer(b)) {
    try { return JSON.parse(b.toString('utf8')); } catch { throw new BadRequest('body is not JSON'); }
  }
  return b;
}

function send(res, status, json) {
  res.statusCode = status;
  if (json === undefined) { res.end(); return; }
  res.setHeader('Content-Type', 'application/json');
  res.end(JSON.stringify(json));
}

/**
 * Wraps handler functions per method. Each gets ({deps, uid, body}) and
 * returns {status, json?}. getDeps is called per request (memoise it).
 */
export function makeHandler({ methods, getDeps }) {
  const allowed = Object.keys(methods);
  return async function handler(req, res) {
    try {
      cors(req, res, allowed);
      if (req.method === 'OPTIONS') return send(res, 204);
      const fn = methods[req.method];
      if (!fn) {
        res.setHeader('Allow', allowed.join(', '));
        return send(res, 405, { error: 'method not allowed' });
      }
      const deps = await getDeps();
      const token = bearer(req);
      let uid = null;
      if (token) {
        try {
          uid = await deps.auth.verify(token);
        } catch (err) {
          // a bad or expired token is ordinary; anything else (keys, network) needs a look
          if (!String(err?.code ?? '').startsWith('auth/')) console.error('token check failed', err);
          uid = null;
        }
      }
      if (!uid) return send(res, 401, { error: 'unauthenticated' });
      const out = await fn({ deps, uid, body: readBody(req) });
      return send(res, out?.status ?? 204, out?.json);
    } catch (err) {
      if (err instanceof BadRequest) return send(res, 400, { error: err.message });
      if (err instanceof Forbidden) return send(res, 403, { error: err.message });
      console.error('request failed', err);
      return send(res, 500, { error: 'server error' });
    }
  };
}
