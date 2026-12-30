import { spawn } from 'child_process';
import { mkdirSync, statSync, writeFileSync } from 'fs';
import { dirname } from 'path';
import {
  page, recorder, lastCaptions,
  setRecorder, setLastCaptions, setLastRecordingDuration,
  resolveProjectPath, ensureConnected,
} from '../core/state.mjs';
import { resolveFfmpeg } from './tts.mjs';



export async function screenshot() {
  ensureConnected();
  return await page.screenshot({ type: 'png' });
}


export async function wait(seconds) {
  ensureConnected();
  let ms = seconds * 1000;

  if (recorder && recorder.captionCredit) {
    const elapsed = Date.now() - recorder.captionCredit.at;
    const credit = Math.max(0, recorder.captionCredit.waitedMs - elapsed);
    ms = Math.max(0, ms - credit);
    recorder.captionCredit = null;
  }
  if (ms > 0) {


    if (recorder?._flushFrames && ms > 1000) {
      let remaining = ms;
      while (remaining > 0) {
        const chunk = Math.min(remaining, 1000);
        await page.waitForTimeout(chunk);
        remaining -= chunk;
        recorder._flushFrames();
      }
    } else {
      await page.waitForTimeout(ms);
    }
  }
  const { getFormState } = await import('../forms/state.mjs');
  return await getFormState();
}






export function isRecording() {
  return recorder !== null;
}



export async function startRecording(outputPath, opts = {}) {
  ensureConnected();
  if (recorder) {
    if (opts.force) {
      try { await stopRecording(); } catch {}
    } else {
      throw new Error('Already recording. Call stopRecording() first, or use { force: true }.');
    }
  }
  setLastCaptions([]);
  setLastRecordingDuration(null);

  const fps = opts.fps || 25;
  const quality = opts.quality || 80;
  const ffmpegPath = resolveFfmpeg(opts.ffmpegPath);


  const resolvedPath = resolveProjectPath(outputPath);
  mkdirSync(dirname(resolvedPath), { recursive: true });


  const ffmpeg = spawn(ffmpegPath, [
    '-y',
    '-f', 'image2pipe',
    '-framerate', String(fps),
    '-i', '-',
    '-c:v', 'libx264',
    '-preset', 'fast',
    '-crf', '23',
    '-vf', 'scale=in_range=full:out_range=limited',
    '-pix_fmt', 'yuv420p',
    '-color_range', 'tv',
    '-movflags', '+faststart',
    resolvedPath
  ], { stdio: ['pipe', 'ignore', 'pipe'] });

  ffmpeg.on('error', err => { if (recorder) recorder.ffmpegError += err.message; });

  const frameDuration = 1000 / fps;
  const speechRate = opts.speechRate || 70;




  const frameHandler = async ({ data, sessionId }, cdp) => {
    if (!recorder) return;
    const buf = Buffer.from(data, 'base64');
    const now = Date.now();
    if (!ffmpeg.stdin.destroyed) {
      let framesWritten = 0;
      if (recorder.lastFrameTime && recorder.lastFrameBuf) {
        const gap = now - recorder.lastFrameTime;
        const dupes = Math.round(gap / frameDuration) - 1;
        for (let i = 0; i < dupes && i < fps * 30; i++) {
          ffmpeg.stdin.write(recorder.lastFrameBuf);
          framesWritten++;
        }
      }
      ffmpeg.stdin.write(buf);
      framesWritten++;
      recorder.videoTimeMs += framesWritten * frameDuration;
    }
    recorder.lastFrameTime = now;
    recorder.lastFrameBuf = buf;
    try { await cdp.send('Page.screencastFrameAck', { sessionId }); } catch {}
  };


  const _flushFrames = () => {
    if (!recorder || !recorder.lastFrameBuf || !recorder.lastFrameTime || ffmpeg.stdin.destroyed) return;
    const now = Date.now();
    const gap = now - recorder.lastFrameTime;
    const dupes = Math.round(gap / frameDuration);
    for (let i = 0; i < dupes; i++) {
      ffmpeg.stdin.write(recorder.lastFrameBuf);
      recorder.videoTimeMs += frameDuration;
    }
    if (dupes > 0) recorder.lastFrameTime = now;
  };




  const _attachPage = async (targetPage) => {
    if (recorder.cdp) {
      _flushFrames();
      try { await recorder.cdp.send('Page.stopScreencast'); } catch {}
      try { await recorder.cdp.detach(); } catch {}
      recorder.cdp = null;
    }
    const cdp = await targetPage.context().newCDPSession(targetPage);
    cdp.on('Page.screencastFrame', (ev) => frameHandler(ev, cdp));
    await cdp.send('Page.startScreencast', { format: 'jpeg', quality, everyNthFrame: 1 });
    recorder.cdp = cdp;
    recorder.activePage = targetPage;
  };

  setRecorder({
    cdp: null,
    activePage: null,
    ffmpeg,
    startTime: Date.now(),
    outputPath: resolvedPath,
    ffmpegError: '',
    captions: [],
    videoTimeMs: 0,
    frameDuration,
    lastFrameTime: null,
    lastFrameBuf: null,
    _flushFrames,
    _attachPage,
    speechRate,
  });
  ffmpeg.stderr.on('data', d => { recorder.ffmpegError += d.toString(); });

  await _attachPage(page);
}



export async function stopRecording() {
  if (!recorder) return { file: null, duration: 0, size: 0 };

  const { cdp, ffmpeg, startTime, outputPath } = recorder;


  if (recorder._flushFrames) recorder._flushFrames();


  try { await cdp.send('Page.stopScreencast'); } catch {}
  try { await cdp.detach(); } catch {}


  await new Promise((resolve, reject) => {
    const timeout = setTimeout(() => {
      ffmpeg.kill('SIGKILL');
      reject(new Error('ffmpeg timed out after 30s'));
    }, 30000);

    ffmpeg.on('close', (code) => {
      clearTimeout(timeout);
      if (code === 0) resolve();
      else reject(new Error(`ffmpeg exited with code ${code}: ${recorder?.ffmpegError || ''}`));
    });
    ffmpeg.on('error', (err) => {
      clearTimeout(timeout);
      reject(err);
    });

    ffmpeg.stdin.end();
  });

  const duration = (Date.now() - startTime) / 1000;
  const stats = statSync(outputPath);


  setLastCaptions(recorder.captions || []);
  setLastRecordingDuration(duration);
  if (lastCaptions.length) {
    const captionsPath = outputPath.replace(/\.[^.]+$/, '.captions.json');
    const captionsData = { recordingDuration: duration, videoTimestamps: true, captions: lastCaptions };
    writeFileSync(captionsPath, JSON.stringify(captionsData, null, 2), 'utf-8');
  }

  setRecorder(null);

  return {
    file: outputPath,
    duration: Math.round(duration * 10) / 10,
    size: stats.size,
    captions: lastCaptions.length
  };
}
