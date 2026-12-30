import { cpSync, copyFileSync, existsSync, lstatSync, mkdirSync, readdirSync,
         rmSync, rmdirSync, unlinkSync } from 'node:fs';
import { join, resolve } from 'node:path';





















const NON_ASCII = /[^\x00-\x7F]/;
const RETRY_CODES = new Set(['EBUSY', 'EPERM', 'ENOTEMPTY', 'EMFILE']);



export function pathIsUnsafe(p) {


  if (process.env.CC1C_FSUTIL_FORCE_WALK === "1") return true;
  return process.platform === 'win32' && NON_ASCII.test(resolve(p));
}

function sleepSync(ms) {
  if (ms > 0) Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms);
}

function withRetrySync(fn, maxRetries, retryDelay) {
  for (let attempt = 0; ; attempt++) {
    try { return fn(); }
    catch (e) {
      if (attempt >= maxRetries || !RETRY_CODES.has(e.code)) throw e;
      sleepSync(retryDelay);
    }
  }
}



function removeLeafSync(p) {
  try { unlinkSync(p); }
  catch (e) {
    if (e.code !== 'EPERM' && e.code !== 'EISDIR') throw e;
    rmdirSync(p);
  }
}

function removeTreeWalkSync(dir, maxRetries, retryDelay) {
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const child = join(dir, entry.name);
    if (entry.isDirectory()) removeTreeWalkSync(child, maxRetries, retryDelay);
    else withRetrySync(() => removeLeafSync(child), maxRetries, retryDelay);
  }
  withRetrySync(() => rmdirSync(dir), maxRetries, retryDelay);
}



export function removePathSync(target, opts = {}) {
  const { maxRetries = 0, retryDelay = 100 } = opts;

  if (!pathIsUnsafe(target)) {
    rmSync(target, { recursive: true, force: true, maxRetries, retryDelay });

    if (!existsSync(target)) return;
  } else if (!existsSync(target)) {
    return;
  }

  if (lstatSync(target).isDirectory()) removeTreeWalkSync(target, maxRetries, retryDelay);
  else withRetrySync(() => removeLeafSync(target), maxRetries, retryDelay);

  if (existsSync(target)) throw new Error(`Не удалось удалить путь: ${target}`);
}

function copyTreeWalkSync(src, dest) {
  mkdirSync(dest, { recursive: true });
  for (const entry of readdirSync(src, { withFileTypes: true })) {
    const from = join(src, entry.name);
    const to = join(dest, entry.name);

    if (entry.isDirectory()) copyTreeWalkSync(from, to);
    else copyFileSync(from, to);
  }
}



export function copyTreeSync(src, dest) {
  if (!pathIsUnsafe(src) && !pathIsUnsafe(dest)) {

    cpSync(src, dest, { recursive: true });
    return;
  }
  copyTreeWalkSync(src, dest);
}
