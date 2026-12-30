import { existsSync, readFileSync } from 'fs';
import { out } from '../util.mjs';
import { SESSION_FILE, cleanup } from '../session.mjs';

export async function cmdStatus() {
  if (!existsSync(SESSION_FILE)) {
    out({ ok: false, ready: false, message: 'No active session' });
    process.exit(1);
  }
  const sess = JSON.parse(readFileSync(SESSION_FILE, 'utf-8'));
  Object.defineProperty(sess, 'token', { enumerable: false });



  try {
    const resp = await fetch(`http://127.0.0.1:${sess.port}${sess.token ? `/${sess.token}` : ''}/status`, { signal: AbortSignal.timeout(2000) });
    const body = await resp.json();
    if (body.connected) {
      out({ ok: true, ready: true, ...sess });
    } else {
      out({ ok: false, ready: false, reason: 'browser-disconnected', ...sess });
      process.exit(1);
    }
  } catch {


    cleanup();
    out({ ok: false, ready: false, reason: 'server-unreachable', ...sess });
    process.exit(1);
  }
}
