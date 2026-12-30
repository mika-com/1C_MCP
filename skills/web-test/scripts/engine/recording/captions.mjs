import { existsSync as fsExistsSync, readFileSync } from 'fs';
import { extname } from 'path';
import {
  page, recorder, lastCaptions, ensureConnected, resolveProjectPath,
} from '../core/state.mjs';



export async function showCaption(text, opts = {}) {
  ensureConnected();


  let smartWaitMs = 0;
  if (recorder && (text.trim() || typeof opts.speech === 'string') && opts.speech !== false) {
    const speech = typeof opts.speech === 'string' ? opts.speech : text;

    recorder.captions.push({ text: text || speech, speech, time: Math.round(recorder.videoTimeMs), ...(opts.voice ? { voice: opts.voice } : {}) });

    smartWaitMs = Math.max(2000, speech.length * (recorder.speechRate || 70));
  }
  const position = opts.position || 'bottom';
  const fontSize = opts.fontSize || 24;
  const bg = opts.background || 'rgba(0,0,0,0.7)';
  const color = opts.color || '#fff';

  await page.evaluate(({ text, position, fontSize, bg, color }) => {
    let el = document.getElementById('__web_test_caption');
    if (!el) {
      el = document.createElement('div');
      el.id = '__web_test_caption';
      el.style.cssText = `
        position: fixed; left: 0; right: 0; z-index: 99999;
        text-align: center; padding: 12px 24px;
        font-family: Arial, sans-serif; pointer-events: none;
      `;
      document.body.appendChild(el);
    }
    el.style[position === 'top' ? 'top' : 'bottom'] = '20px';
    el.style[position === 'top' ? 'bottom' : 'top'] = 'auto';
    el.style.fontSize = fontSize + 'px';
    el.style.background = bg;
    el.style.color = color;
    el.textContent = text;
  }, { text, position, fontSize, bg, color });




  if (smartWaitMs > 0) {
    let remaining = smartWaitMs;
    while (remaining > 0) {
      const chunk = Math.min(remaining, 1000);
      await page.waitForTimeout(chunk);
      remaining -= chunk;
      if (recorder?._flushFrames) recorder._flushFrames();
    }
    recorder.captionCredit = { waitedMs: smartWaitMs, at: Date.now() };
  }
}


export async function hideCaption() {
  ensureConnected();
  await page.evaluate(() => {
    const el = document.getElementById('__web_test_caption');
    if (el) el.remove();
  });
}



export function getCaptions() {
  if (recorder) return [...recorder.captions];
  return [...lastCaptions];
}



export async function showTitleSlide(text, opts = {}) {
  ensureConnected();
  const {
    subtitle = '',
    background = 'linear-gradient(135deg, #1a1a2e 0%, #16213e 50%, #0f3460 100%)',
    color = '#fff',
    fontSize = 36,
    speech,
  } = opts;


  let smartWaitMs = 0;
  if (recorder && speech && speech !== false) {
    const captionText = typeof speech === 'string' ? speech : text.replace(/\n/g, ' ');
    if (captionText) {
      recorder.captions.push({ text: captionText, speech: captionText, time: Math.round(recorder.videoTimeMs), ...(opts.voice ? { voice: opts.voice } : {}) });
      smartWaitMs = Math.max(2000, captionText.length * (recorder.speechRate || 70));
    }
  }

  await page.evaluate(({ text, subtitle, background, color, fontSize }) => {
    let div = document.getElementById('__web_test_title');
    if (!div) {
      div = document.createElement('div');
      div.id = '__web_test_title';
      document.body.appendChild(div);
    }
    div.style.cssText = [
      'position:fixed', 'top:0', 'left:0', 'width:100%', 'height:100%',
      `background:${background}`,
      'display:flex', 'align-items:center', 'justify-content:center',
      'z-index:999999', 'pointer-events:none',
    ].join(';');

    const img = document.getElementById('__web_test_image');
    if (img) img.remove();
    const esc = s => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/\n/g, '<br>');
    let html = `<div style="font-size:${fontSize}px;font-weight:600;line-height:1.4;">${esc(text)}</div>`;
    if (subtitle) {
      html += `<div style="font-size:${Math.round(fontSize * 0.5)}px;margin-top:16px;opacity:0.7;">${esc(subtitle)}</div>`;
    }
    div.innerHTML = `<div style="text-align:center;max-width:70%;color:${color};font-family:'Segoe UI',Arial,sans-serif;">${html}</div>`;
  }, { text, subtitle, background, color, fontSize });


  if (smartWaitMs > 0) {
    let remaining = smartWaitMs;
    while (remaining > 0) {
      const chunk = Math.min(remaining, 1000);
      await page.waitForTimeout(chunk);
      remaining -= chunk;
      if (recorder?._flushFrames) recorder._flushFrames();
    }
    recorder.captionCredit = { waitedMs: smartWaitMs, at: Date.now() };
  }
}


export async function hideTitleSlide() {
  ensureConnected();
  await page.evaluate(() => {
    const el = document.getElementById('__web_test_title');
    if (el) el.remove();
  });
}



export async function showImage(imagePath, opts = {}) {
  ensureConnected();
  const style = opts.style || 'blur';
  const speech = opts.speech;


  const presets = {
    blur:  { bg: '#222',    fit: 'contain', shadow: true,  blur: true  },
    dark:  { bg: '#2a2a2a', fit: 'contain', shadow: true,  blur: false },
    light: { bg: '#ffffff', fit: 'contain', shadow: true,  blur: false },
    full:  { bg: '#000',    fit: 'contain', shadow: false, blur: false },
  };
  const preset = presets[style] || presets.blur;

  const bg      = opts.background || preset.bg;
  const fit     = preset.fit;
  const shadow  = opts.shadow !== undefined ? opts.shadow : preset.shadow;
  const useBlur = opts.background ? false : preset.blur;


  const absPath = resolveProjectPath(imagePath);
  if (!fsExistsSync(absPath)) {
    throw new Error(`showImage: file not found: ${absPath}`);
  }
  const buf = readFileSync(absPath);
  const ext = extname(absPath).toLowerCase().replace('.', '');
  const mime = ext === 'jpg' || ext === 'jpeg' ? 'image/jpeg'
    : ext === 'png' ? 'image/png'
    : ext === 'gif' ? 'image/gif'
    : ext === 'webp' ? 'image/webp'
    : ext === 'svg' ? 'image/svg+xml'
    : 'image/png';
  const dataUrl = `data:${mime};base64,${buf.toString('base64')}`;


  let smartWaitMs = 0;
  if (recorder && speech && speech !== false) {
    const captionText = typeof speech === 'string' ? speech : '';
    if (captionText) {
      recorder.captions.push({ text: captionText, speech: captionText, time: Math.round(recorder.videoTimeMs), ...(opts.voice ? { voice: opts.voice } : {}) });
      smartWaitMs = Math.max(2000, captionText.length * (recorder.speechRate || 70));
    }
  }


  const isFull = style === 'full';
  const maxSize = isFull ? '100%' : '92%';

  await page.evaluate(({ dataUrl, fit, bg, useBlur, shadow, maxSize, isFull }) => {
    let div = document.getElementById('__web_test_image');
    if (!div) {
      div = document.createElement('div');
      div.id = '__web_test_image';
      document.body.appendChild(div);
    }

    const title = document.getElementById('__web_test_title');
    if (title) title.remove();

    div.style.cssText = [
      'position:fixed', 'top:0', 'left:0', 'width:100%', 'height:100%',
      `background:${bg}`,
      'display:flex', 'align-items:center', 'justify-content:center',
      'z-index:999999', 'pointer-events:none', 'overflow:hidden'
    ].join(';');

    let html = '';


    if (useBlur) {
      html += `<img src="${dataUrl}" style="position:absolute;top:0;left:0;width:100%;height:100%;object-fit:cover;filter:blur(30px) brightness(0.5);transform:scale(1.1);" />`;
    }


    const shadowCss = shadow ? 'box-shadow:0 4px 40px rgba(0,0,0,0.5);' : '';
    const sizeCss = isFull
      ? `width:100%;height:100%;object-fit:${fit};`
      : `max-width:${maxSize};max-height:${maxSize};min-width:50%;min-height:50%;object-fit:${fit};`;
    html += `<img src="${dataUrl}" style="position:relative;${sizeCss}${shadowCss}" />`;

    div.innerHTML = html;
  }, { dataUrl, fit, bg, useBlur, shadow, maxSize, isFull });


  if (smartWaitMs > 0) {
    let remaining = smartWaitMs;
    while (remaining > 0) {
      const chunk = Math.min(remaining, 1000);
      await page.waitForTimeout(chunk);
      remaining -= chunk;
      if (recorder?._flushFrames) recorder._flushFrames();
    }
    recorder.captionCredit = { waitedMs: smartWaitMs, at: Date.now() };
  }
}


export async function hideImage() {
  ensureConnected();
  await page.evaluate(() => {
    const el = document.getElementById('__web_test_image');
    if (el) el.remove();
  });
}
