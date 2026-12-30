import { waitForStable } from '../core/wait.mjs';
import { modifierClick, returnFormState } from '../core/helpers.mjs';
import { getGridToggleIcon, shouldClickToggle } from './grid-toggle.mjs';



export async function clickGridGroupTarget(target, ctx) {
  const { formNum, modifier, toggle, expand } = ctx;
  if (expand != null || toggle) {


    const levelIconInfo = await getGridToggleIcon(target, formNum, {
      iconSelector: '.gridListH, .gridListV',
      isExpandedExpr: "icon.classList.contains('gridListV')",
    });
    const shouldClick = shouldClickToggle(levelIconInfo, expand, toggle);
    if (shouldClick) {
      if (levelIconInfo) {
        await modifierClick(levelIconInfo.x, levelIconInfo.y, modifier);
      } else {

        await modifierClick(target.x, target.y, modifier, { dbl: true });
      }
    }
    await waitForStable(formNum);
    return returnFormState({
      clicked: { kind: target.kind, name: target.name, toggled: shouldClick, ...(modifier ? { modifier } : {}) },
      hint: shouldClick ? 'Group toggled. Use readTable to see updated list.' : 'Group already in desired state.',
    });
  }

  await modifierClick(target.x, target.y, modifier, { dbl: true });
  await waitForStable(formNum);
  return returnFormState({ clicked: { kind: target.kind, name: target.name, ...(modifier ? { modifier } : {}) } });
}



export async function clickGridTreeNodeTarget(target, ctx) {
  const { formNum, modifier, toggle, expand } = ctx;
  if (expand != null || toggle) {

    const treeIconInfo = await getGridToggleIcon(target, formNum, {
      iconSelector: '.gridBoxImg [tree="true"]',
      isExpandedExpr: '(icon.style.backgroundImage || "").includes("gx=0")',
    });
    const shouldClick = shouldClickToggle(treeIconInfo, expand, toggle);
    if (shouldClick) {
      if (treeIconInfo) {
        await modifierClick(treeIconInfo.x, treeIconInfo.y, modifier);
      } else {

        await modifierClick(target.x, target.y, modifier, { dbl: true });
      }
    }
    await waitForStable(formNum);
    return returnFormState({
      clicked: { kind: 'gridTreeNode', name: target.name, toggled: shouldClick, ...(modifier ? { modifier } : {}) },
      hint: shouldClick ? 'Tree node toggled. Use readTable to see updated tree.' : 'Tree node already in desired state.',
    });
  }

  await modifierClick(target.x, target.y, modifier);
  await waitForStable(formNum);
  return returnFormState({
    clicked: { kind: 'gridTreeNode', name: target.name, ...(modifier ? { modifier } : {}) },
    hint: 'Row selected. Use { expand: true } to expand/collapse.',
  });
}



export async function clickGridRowTarget(target, ctx) {
  const { modifier, dblclick } = ctx;
  await modifierClick(target.x, target.y, modifier, { dbl: !!dblclick });
  await waitForStable();
  return returnFormState({
    clicked: { kind: 'gridRow', name: target.name, ...(dblclick ? { dblclick: true } : {}), ...(modifier ? { modifier } : {}) },
  });
}
