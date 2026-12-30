import { page } from '../core/state.mjs';
import { scrollGroupIntoViewScript } from '../../dom.mjs';
import { waitForStable } from '../core/wait.mjs';
import { modifierClick, returnFormState } from '../core/helpers.mjs';
import { shouldClickToggle } from '../table/grid-toggle.mjs';





const norm = (s) => (s || '').replace(/ /g, ' ').replace(/ё/gi, 'е').trim().toLowerCase();

export async function clickFormGroupTarget(target, ctx) {
  const { formNum, modifier, toggle, expand } = ctx;

  const state = target.collapsed == null ? null : { isExpanded: !target.collapsed };
  const shouldClick = shouldClickToggle(state, expand, toggle);
  if (shouldClick) {



    const pt = await page.evaluate(scrollGroupIntoViewScript(formNum, target.label));
    await modifierClick(pt?.x ?? target.x, pt?.y ?? target.y, modifier);
  }
  await waitForStable(formNum);
  const result = await returnFormState({
    clicked: { kind: 'formGroup', name: target.name, toggled: shouldClick, ...(modifier ? { modifier } : {}) },
    hint: shouldClick
      ? 'Group toggled. Call getFormState — its groups[].collapsed and revealed/hidden content update.'
      : 'Group already in desired state.',
  });



  const after = (result.groups || []).find(g => g.name === target.label);
  if (target.label) result.clicked.group = target.label;
  if (after) {
    result.clicked.title = after.title;
    if (norm(after.title) !== norm(target.name)) {
      result.hint += ` The group is now titled "${after.title}"`
        + ` — click it by that caption or by its technical name "${target.label}".`;
    }
  }




  if (shouldClick && target.collapsed != null) {
    if (after && after.collapsed === target.collapsed) {
      throw new Error(`clickElement: group "${target.name}" did not toggle `
        + `(collapsed stayed ${after.collapsed})`);
    }
  }
  return result;
}
