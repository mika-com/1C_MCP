#!/usr/bin/env node



import { spawnSupervised } from './lib/proc-tree.mjs';

const [cmd, ...args] = process.argv.slice(2);
if (!cmd) { process.stderr.write('Использование: node run-supervised.mjs <команда> [аргументы]\n'); process.exit(2); }
const { child } = spawnSupervised(cmd, args, {
  tag: cmd, stdio: ['pipe', 'inherit', 'inherit'], watchStdin: true,
  shell: process.platform === 'win32',
});
process.stdin.pipe(child.stdin);
child.stdin.on('error', () => {   });
