import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { mkdtemp, readFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { setTimeout as sleep } from 'node:timers/promises';

// Node 22+ and a local Chromium-family browser; no package installation.
const profile = await mkdtemp(join(tmpdir(), 'centli-journal-test-'));
const edge = process.argv[2] || 'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe';
const journalUrl = new URL('./journal.html', import.meta.url).href;
const browser = spawn(edge, ['--headless=new', '--disable-extensions', '--disable-background-networking', '--no-first-run', '--remote-debugging-port=0', '--user-data-dir=' + profile, journalUrl], { stdio: 'ignore', windowsHide: true });
let spawnError;
browser.on('error', (error) => { spawnError = error; });
let socket;
let send;

async function until(fn) {
  for (let i = 0; i < 100; i++) {
    if (spawnError) throw spawnError;
    const found = await fn();
    if (found) return found;
    await sleep(50);
  }
  throw new Error('Browser condition timed out');
}

try {
  const port = await until(async () => (await readFile(join(profile, 'DevToolsActivePort'), 'utf8').catch(() => '')).split(/\r?\n/)[0]);
  const page = await until(async () => {
    const result = await fetch('http://localhost:' + port + '/json/list').catch(() => null);
    return (await result?.json())?.find((item) => item.type === 'page' && item.url === journalUrl);
  });
  socket = new WebSocket(page.webSocketDebuggerUrl);
  await new Promise((resolve, reject) => {
    socket.addEventListener('open', resolve, { once: true });
    socket.addEventListener('error', reject, { once: true });
  });
  const pending = new Map();
  let seq = 0;
  socket.onmessage = ({ data }) => {
    const message = JSON.parse(data);
    const callbacks = pending.get(message.id);
    if (!callbacks) return;
    pending.delete(message.id);
    if (message.error) callbacks.reject(new Error(message.error.message));
    else callbacks.resolve(message.result);
  };
  send = (method, params = {}) => new Promise((resolve, reject) => {
    const id = ++seq;
    pending.set(id, { resolve, reject });
    socket.send(JSON.stringify({ id, method, params }));
  });
  const run = async (expression) => {
    const payload = await send('Runtime.evaluate', { expression, returnByValue: true, awaitPromise: true });
    if (payload.exceptionDetails) throw new Error(payload.result.description);
    return payload.result.value;
  };
  const click = (selector) => run(`document.querySelector(${JSON.stringify(selector)}).click()`);
  const text = (selector) => run(`document.querySelector(${JSON.stringify(selector)}).textContent.trim()`);
  const persisted = () => run(`JSON.parse(localStorage.getItem('centli_journal_v1')).bundle`);
  const viewport = (width, height) => send('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: 1, mobile: false });

  await viewport(1366, 768);
  await until(() => run(`document.querySelectorAll('.j-txn').length`));
  assert.equal(await text('h1'), '生活账簿');
  assert.equal(await run(`getComputedStyle(document.querySelector('.j-rail')).display === 'none'`), false);
  await until(() => run(`[...document.images].every((img) => img.complete && img.naturalWidth > 0)`));
  const before = await persisted();
  const day = await run(`document.querySelector('.j-day time').dateTime`);
  await click(`.j-calendar button[data-id="${day}"]`);
  assert.equal(await run(`document.querySelectorAll('.j-day').length`), 1);
  await click('.j-add--desktop');
  assert.match(await text('#book-sheet [data-action="pick-date"] b'), new RegExp('^' + day));
  await click('button[data-key="1"]');
  await click('button[data-key="2"]');
  await click('[data-id="journal-cat-food"]');
  await click('[data-action="pick-account"][data-role="from"]');
  await click('[data-action="choose-account"][data-id="journal-acct-alipay"]');
  await run(`document.querySelector('#book-note').value = 'Browser smoke test'; document.querySelector('#book-note').dispatchEvent(new Event('input'));`);
  await click('[data-action="save-txn"]');
  const current = await persisted();
  assert.equal(current.transactions.length, before.transactions.length + 1);
  assert.equal(current.transactions.at(-1).amountMinor, 1200);
  assert.equal(await run(`document.querySelector('.j-feed').innerText.includes('Browser smoke test')`), true);
  await click('[data-action="journal-inbox"]');
  await click('[data-action="journal-review"]');
  assert.equal(await text('.book__title'), '核对入账');
  await click('[data-action="save-txn"]');
  const confirmed = await persisted();
  assert.equal(confirmed.pending_captures[0].status, 'confirmed');
  assert.equal(confirmed.transactions.at(-1).pendingId, confirmed.pending_captures[0].id);
  assert.equal(confirmed.transactions.at(-1).source, 'notification');

  await viewport(360, 740);
  assert.equal(await run(`document.querySelector('#main').scrollWidth === document.querySelector('#main').clientWidth`), true);
  assert.equal(await run(`document.querySelector('.j-add--mobile').getBoundingClientRect().height >= 44`), true);
  await click('[data-action="journal-calendar"]');
  assert.equal(await run(`document.querySelectorAll('#modal .j-calendar button').length >= 28`), true);
  await click('#modal [data-action="journal-close"]');
  for (const [id, heading] of [['stats', '账单统计'], ['assets', '资产账户'], ['me', '账本设置']]) {
    await click(`[data-tab="${id}"]`);
    assert.equal(await text('h1'), heading);
    assert.equal(await run(`document.querySelector('#main').scrollWidth === document.querySelector('#main').clientWidth`), true, id + ' view has horizontal overflow');
  }
  await run(`window.testExport = null; URL.createObjectURL = (blob) => { window.testExport = blob.text(); return 'blob:test'; }; HTMLAnchorElement.prototype.click = () => {};`);
  await click('[data-action="export-json"]');
  const exported = JSON.parse(await run('window.testExport'));
  assert.equal(exported.format, 'centli-export');
  assert.equal(exported.schema_version, 4);
  assert.equal(exported.transactions.length, before.transactions.length + 2);
  assert(exported.transactions.every((row) => exported.accounts.some((a) => a.id === row.accountId)));

  await send('Page.navigate', { url: new URL('./index.html', import.meta.url).href });
  await until(() => run(`Boolean(document.querySelector('.hero__balance-value'))`).catch(() => false));
  await click('[data-tab="stats"]');
  assert.equal(await run(`Boolean(document.querySelector('.stats-hero'))`), true);
  await click('#tab-add');
  assert.equal(await text('.book__title'), '记一笔');
  console.log('Passed: desktop and mobile journal, date filter and backfill, notification review, JSON export, original prototype.');
} finally {
  if (send) await Promise.race([send('Browser.close').catch(() => {}), sleep(1000)]);
  socket?.close();
  browser.kill();
}
