import { existsSync, statSync } from 'fs';
import { resolve, dirname } from 'path';





const MARKERS = ['webtest.config.mjs', '_hooks.mjs'];





const BOUNDARIES = ['.git', '.v8-project.json'];

const isDir = (p) => { try { return statSync(p).isDirectory(); } catch { return false; } };



export function findSuiteRoot(startPath, { cwd = process.cwd() } = {}) {
  const full = resolve(startPath);
  let dir = isDir(full) ? full : dirname(full);
  const cwdAbs = resolve(cwd);

  while (true) {
    for (const m of MARKERS) {
      if (existsSync(resolve(dir, m))) return { root: dir, marker: m };
    }
    const atBoundary = BOUNDARIES.some(b => existsSync(resolve(dir, b))) || dir === cwdAbs;
    const parent = dirname(dir);
    if (atBoundary || parent === dir) return null;
    dir = parent;
  }
}



export function startDirOf(testPath) {
  const full = resolve(testPath);
  return isDir(full) ? full : dirname(full);
}
