import { page } from '../core/state.mjs';



export async function getGridToggleIcon(target, formNum, { iconSelector, isExpandedExpr }) {
  return await page.evaluate(`(() => {
    const p = ${JSON.stringify(`form${formNum}_`)};
    const gridSel = ${JSON.stringify(target.gridId ? '#' + target.gridId : null)};
    const grid = gridSel ? document.querySelector(gridSel) : document.querySelector('[id^="' + p + '"].grid');
    const body = grid?.querySelector('.gridBody');
    if (!body) return null;
    const targetY = ${target.y};
    const lines = [...body.querySelectorAll('.gridLine')];
    for (const line of lines) {
      const lr = line.getBoundingClientRect();
      if (targetY < lr.top || targetY > lr.bottom) continue;
      const icon = line.querySelector(${JSON.stringify(iconSelector)});
      if (icon) {
        const r = icon.getBoundingClientRect();
        const isExpanded = ${isExpandedExpr};
        return { x: Math.round(r.x + r.width / 2), y: Math.round(r.y + r.height / 2), isExpanded };
      }
    }
    return null;
  })()`);
}



export function shouldClickToggle(iconInfo, expand, toggle) {
  return toggle || !iconInfo
    || (expand === true && !iconInfo.isExpanded)
    || (expand === false && iconInfo.isExpanded);
}
