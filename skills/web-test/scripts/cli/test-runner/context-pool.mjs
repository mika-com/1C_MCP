export function planEviction({ open = [], needed = [], pinned = [], max = null, lruOrder = [] }) {
  const pinnedSet = pinned instanceof Set ? pinned : new Set(pinned);
  const neededSet = new Set(needed);
  const openSet = new Set(open);


  if (max == null) return { toEvict: [], error: null };




  const mustStay = new Set(needed);
  for (const p of pinnedSet) if (openSet.has(p)) mustStay.add(p);
  if (mustStay.size > max) {
    return {
      toEvict: [],
      error: `context pool exhausted: this test needs ${mustStay.size} simultaneous 1C sessions `
        + `(declared contexts + already-open pinned) but maxContexts=${max}. `
        + `Raise maxContexts, reduce declared contexts, or shrink pinnedContexts.`,
    };
  }


  const projected = new Set([...open, ...needed]);
  if (projected.size <= max) return { toEvict: [], error: null };


  const evictable = [];
  for (const name of lruOrder) {
    if (openSet.has(name) && !pinnedSet.has(name) && !neededSet.has(name)) evictable.push(name);
  }

  for (const name of open) {
    if (!lruOrder.includes(name) && !pinnedSet.has(name) && !neededSet.has(name)) {
      evictable.unshift(name);
    }
  }

  const toEvict = [];
  let size = projected.size;
  for (const name of evictable) {
    if (size <= max) break;
    toEvict.push(name);
    size--;
  }


  return { toEvict, error: null };
}



export function touchLru(lruOrder, names) {
  for (const n of (Array.isArray(names) ? names : [names])) {
    const i = lruOrder.indexOf(n);
    if (i >= 0) lruOrder.splice(i, 1);
    lruOrder.push(n);
  }
  return lruOrder;
}


export function dropLru(lruOrder, names) {
  for (const n of (Array.isArray(names) ? names : [names])) {
    const i = lruOrder.indexOf(n);
    if (i >= 0) lruOrder.splice(i, 1);
  }
  return lruOrder;
}
