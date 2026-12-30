export class DeadlineError extends Error {
  constructor(label, ms) {
    super(`${label} timed out after ${ms}ms`);
    this.name = 'DeadlineError';
    this.label = label;
    this.ms = ms;
  }
}



export function withDeadline(promise, ms, label = 'operation') {
  let timer;
  return Promise.race([
    Promise.resolve(promise),
    new Promise((_, reject) => { timer = setTimeout(() => reject(new DeadlineError(label, ms)), ms); }),
  ]).finally(() => clearTimeout(timer));
}



export async function softDeadline(promise, ms, label = 'operation') {
  const t0 = Date.now();
  try {
    const value = await withDeadline(promise, ms, label);
    return { ok: true, value, timedOut: false, ms: Date.now() - t0 };
  } catch (err) {
    return { ok: false, err, timedOut: err instanceof DeadlineError, ms: Date.now() - t0 };
  }
}
