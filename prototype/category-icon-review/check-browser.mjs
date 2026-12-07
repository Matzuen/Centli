import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';

// Use an isolated Chromium profile and a localhost-only ephemeral debugging port.
const binary = process.env.CENTLI_BROWSER || (process.platform === 'win32'
  ? 'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe'
  : 'chromium');
const profile = mkdtempSync(join(tmpdir(), 'centli-review-browser-'));
const browser = spawn(binary, [
  '--headless=new', '--disable-gpu', '--no-first-run', '--no-default-browser-check',
  '--remote-debugging-address=127.0.0.1', '--remote-debugging-port=0',
  `--user-data-dir=${profile}`, 'about:blank',
], { windowsHide: true, stdio: 'ignore' });
let browserError;
browser.on('error', (error) => { browserError = error; });
let socket;
try {
  let port;
  for (let attempt = 0; attempt < 50 && !port; attempt++) {
    if (browserError) throw browserError;
    try { port = readFileSync(join(profile, 'DevToolsActivePort'), 'utf8').split(/\r?\n/)[0]; }
    catch (_) { await delay(120); }
  }
  assert.match(port ?? '', /^\d+$/);
  const targets = await (await fetch(`http://127.0.0.1:${port}/json/list`)).json();
  socket = new WebSocket(targets.find((target) => target.type === 'page').webSocketDebuggerUrl);
  await new Promise((resolve, reject) => {
    socket.addEventListener('open', resolve, { once: true });
    socket.addEventListener('error', reject, { once: true });
  });
  let seq = 0;
  const pending = new Map();
  const errors = [];
  socket.addEventListener('message', ({ data }) => {
    const message = JSON.parse(data);
    if (message.method === 'Runtime.exceptionThrown') errors.push(message.params.exceptionDetails);
    const callback = pending.get(message.id);
    if (callback) {
      pending.delete(message.id);
      callback.resolve(message);
    }
  });
  const call = (method, params = {}) => new Promise((resolve, reject) => {
    const id = ++seq;
    const timer = setTimeout(() => { pending.delete(id); reject(new Error(`CDP timeout: ${method}`)); }, 7000);
    pending.set(id, { resolve: (message) => {
      clearTimeout(timer);
      if (message.error) reject(new Error(message.error.message));
      else resolve(message.result);
    } });
    socket.send(JSON.stringify({ id, method, params }));
  });
  const js = async (expression) => {
    const result = await call('Runtime.evaluate', { expression, returnByValue: true });
    if (result.exceptionDetails) throw new Error(JSON.stringify(result.exceptionDetails));
    return result.result.value;
  };
  await call('Page.enable');
  await call('Runtime.enable');
  await call('Emulation.setDeviceMetricsOverride', {
    width: 1400, height: 850, deviceScaleFactor: 1, mobile: false,
  });
  const preview = new URL('index.html', import.meta.url);
  await call('Page.navigate', { url: process.argv[2] || preview.href });
  for (let attempt = 0; attempt < 40; attempt++) {
    if (await js(`Boolean(document.querySelector('#selected-icon svg'))`)) break;
    await delay(150);
  }
  assert.equal(await js(`document.querySelectorAll('.tile').length`), 30);
  assert.equal(await js(`document.querySelectorAll('.hero-icon').length`), 13);
  assert.equal(await js(`document.querySelectorAll('symbol').length`), 510);
  const bounds = await js(`(() => {
    const markup = document.querySelectorAll('symbol');
    const ns = 'http://www.w3.org/2000/svg';
    const board = document.createElementNS(ns, 'svg');
    board.style = 'position:absolute;visibility:hidden';
    document.body.append(board);
    const invalid = [];
    for (const symbol of markup) {
      board.innerHTML = symbol.innerHTML;
      const {x, y, width, height} = board.getBBox();
      if (!(width >= 10 && height >= 10 && Math.max(width, height) >= 18 &&
            x >= 1.5 && y >= 1.5 && x + width <= 30.5 && y + height <= 30.5)) {
        invalid.push([symbol.id, x, y, x + width, y + height]);
      }
    }
    board.remove();
    return invalid;
  })()`);
  assert.deepEqual(bounds, []);
  if (process.env.CENTLI_REVIEW_SCREENSHOT) {
    const { data } = await call('Page.captureScreenshot', { format: 'png' });
    writeFileSync(new URL('preview.png', preview), Buffer.from(data, 'base64'));
  }
  const exercise = await js(`(() => {
    const $ = (sel) => document.querySelector(sel);
    const groups = JSON.parse($('#manifest').textContent).groups;
    const counts = groups.map((group) => {
      $('.group[data-group="' + group.id + '"]').click();
      return document.querySelectorAll('.tile').length;
    });
    $('#query').value = '咖啡';
    $('#query').dispatchEvent(new Event('input'));
    const coffee = $('.tile[data-icon="dining-coffee"]');
    coffee.click();
    $('#theme').click();
    $('#size').value = '16';
    $('#size').dispatchEvent(new Event('change'));
    $('#bookmark').click();
    $('#query').value = '';
    $('#saved').click();
    const saved = document.querySelectorAll('.tile[data-pinned]').length;
    const blob = URL.createObjectURL;
    let download;
    URL.createObjectURL = (body) => { download = body; return 'blob:centli-test'; };
    const click = HTMLAnchorElement.prototype.click;
    HTMLAnchorElement.prototype.click = () => {};
    $('#export').click();
    URL.createObjectURL = blob;
    HTMLAnchorElement.prototype.click = click;
    return [counts, $('#selected-title').textContent, $('#review').dataset.theme, getComputedStyle($('.tile svg')).width, saved, download.type, document.documentElement.scrollWidth <= document.documentElement.clientWidth];
  })()`);
  assert.equal(exercise[0].length, 22);
  assert.ok(exercise[0].every((count) => count >= 30));
  assert.deepEqual(exercise.slice(1), ['咖啡', 'dark', '16px', 1, 'image/svg+xml', true]);
  await call('Emulation.setDeviceMetricsOverride', {
    width: 320, height: 688, deviceScaleFactor: 1, mobile: false,
  });
  const mobile = await js(`(() => {
    const select = document.querySelector('#mobile-group');
    select.value = 'bank';
    select.dispatchEvent(new Event('change'));
    return [document.querySelectorAll('.tile').length, getComputedStyle(select).display, document.documentElement.scrollWidth <= document.documentElement.clientWidth];
  })()`);
  assert.equal(mobile[0], 30);
  assert.notEqual(mobile[1], 'none');
  assert.equal(mobile[2], true);
  assert.deepEqual(errors, []);
  console.log(`Browser OK: 510 SVG bounds, 22 groups, 1400px / 320px, search, size, light/dark, bookmark and SVG download${process.argv[2] ? ` (${process.argv[2]})` : ''}.`);
} finally {
  socket?.close();
  browser.kill();
}
