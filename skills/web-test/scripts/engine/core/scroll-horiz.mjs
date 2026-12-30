export async function scrollHorizontallyByKey({
  page, direction,
  isFullyVisible, getCenterX,
  maxPresses = 100, staleMax = 5,
  delayMs = 50, finalDelayMs = 200,
}) {
  let prevCx = await getCenterX();
  if (prevCx == null) return;
  let stale = 0;
  for (let i = 0; i < maxPresses; i++) {
    await page.keyboard.press(direction);
    await page.waitForTimeout(delayMs);
    if (await isFullyVisible()) break;
    const cx = await getCenterX();
    if (cx == null) break;
    if (Math.abs(cx - prevCx) >= 1) stale = 0;
    else { stale++; if (stale >= staleMax) break; }
    prevCx = cx;
  }
  await page.waitForTimeout(finalDelayMs);
}
