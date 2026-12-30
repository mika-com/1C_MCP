import http from 'http';
import { writeFileSync } from 'fs';
import * as browser from '../../browser.mjs';
import { out, die } from '../util.mjs';
import { SESSION_FILE, cleanup } from '../session.mjs';
import { handleRequest } from '../server.mjs';
import { SESSION_TOKEN, writeSessionFile, armIdleStop, idleMinutes } from '../keepalive.mjs';

export async function cmdStart(url) {
  if (!url) die('Usage: node src/run.mjs start <url>');




  let state;
  try {
    state = await browser.connect(url);
  } catch (e) {
    die(e.message);
  }

  const httpServer = http.createServer(handleRequest);
  httpServer.listen(0, '127.0.0.1', () => {
    const port = httpServer.address().port;
    const session = {
      port,
      url,
      pid: process.pid,
      startedAt: new Date().toISOString(),
      token: SESSION_TOKEN,
      idleMin: idleMinutes(),
    };
    writeSessionFile(SESSION_FILE, session);
    armIdleStop(async () => { await browser.disconnect(); cleanup(); });
    out({ ok: true, message: 'Browser ready', port, ...state });
  });

  process.on('SIGINT', async () => {
    await browser.disconnect();
    cleanup();
    process.exit(0);
  });
}
