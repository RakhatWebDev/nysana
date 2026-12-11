// Cloudflare Pages advanced mode entry: build/web/_worker.js/index.js.
// Copied there by tool/build_demo_web.sh; see apps/nysana/edge/README.md.
import { handle } from './app.mjs';

export default {
  async fetch(request, env, ctx) {
    return handle(request, env, {
      fetch: (...args) => fetch(...args),
      now: () => new Date(),
      cache: typeof caches === 'undefined' ? null : caches.default,
      waitUntil: (p) => ctx.waitUntil(p),
      log: (e) => console.error('public page:', e?.message ?? e),
    });
  },
};
