import { makeHandler } from '../lib/http.js';
import { registerDevice, unregisterDevice } from '../lib/devices.js';
import { realDeps } from '../lib/firebase.js';

export const methods = {
  POST: async ({ deps, uid, body }) => {
    await registerDevice({ store: deps.store, uid, token: body?.token, platform: body?.platform });
    return { status: 204 };
  },
  DELETE: async ({ deps, uid, body }) => {
    await unregisterDevice({ store: deps.store, uid, token: body?.token });
    return { status: 204 };
  },
};

export default makeHandler({
  getDeps: realDeps, // called per request, builds the Firebase connection once
  methods,
});
