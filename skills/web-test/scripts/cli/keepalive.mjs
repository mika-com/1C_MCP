import { randomBytes, timingSafeEqual } from 'crypto';
import { writeFileSync, renameSync, chmodSync } from 'fs';

export const SESSION_TOKEN = randomBytes(24).toString('hex');
export const DEFAULT_IDLE_MIN = 30;

export function idleMinutes(env = process.env) {
  const raw = env.WEB_TEST_IDLE_MIN;
  if (raw === undefined || raw === '') return DEFAULT_IDLE_MIN;
  const n = Number(raw);
  return Number.isFinite(n) && n >= 0 ? n : DEFAULT_IDLE_MIN;
}


export function authorize(req, token = SESSION_TOKEN) {
  const url = String(req.url || '');
  const m = /^\/([^/?#]+)(\/.*)?$/.exec(url);
  if (!m || !token) return false;
  const a = Buffer.from(m[1]);
  const b = Buffer.from(token);
  if (a.length !== b.length || !timingSafeEqual(a, b)) return false;
  req.url = m[2] || '/';
  return true;
}


export function tokenPrefix(sess) {
  return sess && sess.token ? `/${sess.token}` : '';
}


export function writeSessionFile(file, obj) {
  const tmp = `${file}.${process.pid}.tmp`;
  writeFileSync(tmp, JSON.stringify(obj, null, 2), { mode: 0o600 });
  try { chmodSync(tmp, 0o600); } catch {}
  renameSync(tmp, file);
}

let lastActivity = Date.now();
let inflight = 0;
let watchdog = null;


export function trackRequest() {
  inflight++;
  lastActivity = Date.now();
  let done = false;
  return () => {
    if (done) return;
    done = true;
    inflight = Math.max(0, inflight - 1);
    lastActivity = Date.now();
  };
}

export function idleState() {
  return { inflight, idleMs: Date.now() - lastActivity };
}



export function armIdleStop(stop, { idleMin = idleMinutes(), checkMs } = {}) {
  let stopping = false;
  const once = async (reason) => {
    if (stopping) return;
    stopping = true;
    try { process.stderr.write(`web-test: ${reason} — сеанс закрывается\n`); } catch {}
    try { await stop(reason); } finally { process.exit(0); }
  };
  for (const sig of ['SIGTERM', 'SIGHUP']) {
    try { process.on(sig, () => once(sig)); } catch {}
  }
  if (watchdog) clearInterval(watchdog);
  watchdog = null;
  lastActivity = Date.now();
  if (idleMin > 0) {
    const limit = idleMin * 60 * 1000;
    watchdog = setInterval(() => {
      if (inflight === 0 && Date.now() - lastActivity >= limit) once(`простой ${idleMin} мин`);
    }, checkMs ?? Math.min(30000, Math.max(200, limit / 4)));
    watchdog.unref?.();
  }
  return () => { if (watchdog) clearInterval(watchdog); watchdog = null; };
}


export function sameUrl(a, b) {
  const norm = (u) => {
    try {
      const x = new URL(String(u));
      return `${x.protocol}//${x.host.toLowerCase()}${x.pathname.replace(/\/+$/, '')}${x.search}`;
    } catch { return String(u || '').replace(/\/+$/, ''); }
  };
  return norm(a) === norm(b);
}
