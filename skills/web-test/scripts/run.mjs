#!/usr/bin/env node




import * as browser from './browser.mjs';
import { usage } from './cli/util.mjs';
import { cmdStart } from './cli/commands/start.mjs';
import { cmdRun } from './cli/commands/run.mjs';
import { cmdExec } from './cli/commands/exec.mjs';
import { cmdShot } from './cli/commands/shot.mjs';
import { cmdStop } from './cli/commands/stop.mjs';
import { cmdStatus } from './cli/commands/status.mjs';
import { cmdTest } from './cli/commands/test.mjs';
import { cmdOpen } from './cli/commands/open.mjs';

const [,, cmd, ...rawArgs] = process.argv;
const flags = {
  noRecord: rawArgs.includes('--no-record'),
  execTimeoutMs: parseExecTimeoutMs(rawArgs),
};
const args = rawArgs.filter(a => !a.startsWith('--'));



const preserveClipboard = !rawArgs.includes('--no-preserve-clipboard')
  && process.env.WEB_TEST_PRESERVE_CLIPBOARD !== '0';
browser.setPreserveClipboard(preserveClipboard);

function parseExecTimeoutMs(argv) {
  const DEFAULT_MS = 30 * 60 * 1000;
  const flagMs = argv.find(a => a.startsWith('--timeout='));
  if (flagMs) return Math.max(1, Number(flagMs.slice('--timeout='.length))) || DEFAULT_MS;
  const flagMin = argv.find(a => a.startsWith('--timeout-min='));
  if (flagMin) return Math.max(1, Number(flagMin.slice('--timeout-min='.length))) * 60 * 1000 || DEFAULT_MS;
  const env = process.env.WEB_TEST_EXEC_TIMEOUT_MS;
  if (env) return Math.max(1, Number(env)) || DEFAULT_MS;
  return DEFAULT_MS;
}

switch (cmd) {
  case 'start':  await cmdStart(args[0]); break;
  case 'run':    await cmdRun(args[0], args[1]); break;
  case 'exec':   await cmdExec(args[0], flags); break;
  case 'shot':   await cmdShot(args[0]); break;
  case 'stop':   await cmdStop(); break;
  case 'status': await cmdStatus(); break;
  case 'test':   await cmdTest(rawArgs); break;
  case 'open':   await cmdOpen(args[0], rawArgs); break;
  default:       usage();
}
