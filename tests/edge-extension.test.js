'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const { createHash } = require('node:crypto');
const { readFileSync } = require('node:fs');
const vm = require('node:vm');
const readPanel = require('../src/edge-extension/collector');
const manifest = require('../src/edge-extension/manifest.json');
const digest = value => createHash('sha256').update(value).digest('hex');
const id = 'a'.repeat(32);
const proof = digest(id + ':' + digest('demo@example.invalid'));
const address = 'Google 账号： Example (Demo@EXAMPLE.invalid)';
const account = { getAttribute: () => address, matches: () => false };
const site = {
  Gemini: 'https://gemini.google.com/usage',
  Flow: 'https://one.google.com/ai/activity',
  Notebook: 'https://notebook.google.com/',
  Credits: 'https://me.developers.google.com/benefits'
};

function sample(source, { text = '', labels = [account], cards = [], dialogs = [], url = site[source], opened = '' } = {}) {
  global.location = new URL(url);
  global.document = {
    querySelector: selector => selector === 'main' ? { innerText: text } : null,
    querySelectorAll(selector) {
      if (selector === 'main h3') return cards;
      if (selector === '[role="dialog"]') return dialogs;
      if (selector === 'a[aria-label],button[aria-label]') return labels;
      throw Error('Unexpected selector: ' + selector);
    }
  };
  return readPanel(source, site[source], id, proof, opened);
}

test('fixed public ID and four host permissions only', () => {
  const hex = digest(Buffer.from(manifest.key, 'base64')).slice(0, 32);
  const extensionId = [...hex].map(c => String.fromCharCode(97 + parseInt(c, 16))).join('');
  assert.equal(extensionId, 'aljhmndogpmchdhdfompdganiofaknco');
  assert.deepEqual(manifest.permissions.sort(), ['alarms', 'nativeMessaging', 'scripting']);
  assert.deepEqual(manifest.host_permissions.sort(), Object.values(site).map(u => new URL(u).origin + '/*').sort());
});

test('missing, different, ambiguous and redirected accounts are rejected before opening a panel', async () => {
  const other = { getAttribute: () => 'Google Account (other@example.invalid)' };
  assert.equal((await sample('Notebook', { labels: [] })).status, 'signin');
  assert.equal((await sample('Notebook', { labels: [other] })).status, 'account');
  assert.equal((await sample('Notebook', { labels: [account, other] })).status, 'account');
  assert.equal((await sample('Gemini', { url: 'https://gemini.google.com/app' })).status, 'page');
  assert.equal((await sample('Gemini', { url: site.Flow })).status, 'page');
});

test('Gemini keeps both resets, rejects a partial page and strips unrelated content', async () => {
  const text = '用量限额\n当前用量\n已使用 12%\n重置时间：14:30\n每周限额\n重置时间：1月4日15:10\n已使用 6%\nPRIVATE';
  const result = await sample('Gemini', { text });
  assert.equal(result.text, 'Usage limits Current usage\n12% used\n重置时间：14:30\nWeekly limit\n6% used\n重置时间：1月4日15:10');
  for (const broken of [text.replace('12%', '122%'), text.replace('14:30', ''), text.repeat(2)])
    assert.equal((await sample('Gemini', { text: broken })).status, 'format');
});

test('Notebook opens only Settings and Usage once each, reads only the usage dialog', async () => {
  const clicked = [];
  const button = (role, name) => ({
    matches: selector => selector === role,
    getAttribute: attribute => attribute === 'aria-label' ? name : 'false',
    click: () => clicked.push(name)
  });
  const labels = [account, button('button', '设置'), button('button', 'PRIVATE')];
  const first = await sample('Notebook', { labels });
  await sample('Notebook', { labels, opened: first.opened });
  labels.push(button('button[role="menuitem"]', '显示用量对话框'));
  const menu = await sample('Notebook', { labels, opened: first.opened });
  await sample('Notebook', { labels, opened: menu.opened });
  assert.deepEqual(clicked, ['设置', '显示用量对话框']);
  const dialogs = [{ innerText: 'PRIVATE' }, { innerText: 'Current Gemini Notebook AI usage 0% used Resets at 11:00 PM Weekly limit 2% used Resets Jan 4 at 4:00 PM' }];
  const result = await sample('Notebook', { labels, dialogs, text: 'PRIVATE' });
  assert.equal(result.text, 'Current Gemini Notebook AI usage\n0% used\nResets at 11:00 PM\nWeekly limit\n2% used\nResets Jan 4 at 4:00 PM');
});

test('Flow includes daily points once and distinguishes zero from missing', async () => {
  const text = 'Google Flow 活动记录\n已包含 1,000 个 Google Flow 点数。每天还会额外获得 40 个 Google Flow 点数。\nGoogle Flow 抵用金\n750\n今天还剩 20 个 Flow 点数。AI 点数\n0\nPRIVATE';
  const result = await sample('Flow', { text });
  assert.equal(result.text, 'Google Flow activity\nGoogle Flow credits 750\nYou have 20 Flow credits left today\nAI credits 0\nIncludes 1,000 Google Flow credits\nExtra 40 Google Flow credits');
  assert.equal((await sample('Flow', { text: 'Google Flow activity Google Flow credits 0' })).text,
    'Google Flow activity\nGoogle Flow credits 0');
  assert.equal((await sample('Flow', { text: 'Google Flow activity' })).status, 'format');
});

test('benefits export only monthly USD fields, wait for a missing amount, never click claim', async () => {
  const card = (heading, content) => ({ innerText: heading, closest: () => ({ innerText: content }) });
  const pending = card('$10 Gen AI and Cloud credits', "Feb '30\nExpires Feb 1, 2031\nSelect a billing account");
  const issued = card('每月 $10的生成式 AI 和 Cloud 赠金', "一月 '30\n到期时间：2031年1月1日\nPRIVATE\n剩余赠金：$0.00");
  const partial = card('GenAI Cloud credits $10', "Mar '30\nExpires Mar 1, 2031\nApplied");
  assert.equal((await sample('Credits', { cards: [issued, partial] })).status, 'format');
  const result = await sample('Credits', { cards: [pending, issued] });
  assert.equal(result.text, "Feb '30\nGen AI Cloud credit $10\nExpires Feb 1, 2031\nUnclaimed\n一月 '30\nGen AI Cloud credit $10\nExpires 2031年1月1日\nRemaining credit $0.00");
});

test('toolbar, reconnect and single-flight collection leave user-activated tabs open', async () => {
  const events = {}, sent = [], tabs = [], removed = [];
  const event = name => ({ addListener: handler => { events[name] = handler; } });
  const port = { onMessage: event('request'), onDisconnect: event('offline'), postMessage: value => sent.push(value) };
  const chrome = {
    runtime: { onInstalled: event('installed'), onStartup: event('startup'), getManifest: () => manifest, connectNative: () => port },
    alarms: { create() {}, onAlarm: event('alarm') },
    action: { setBadgeText() {}, setTitle() {}, onClicked: event('toolbar') },
    tabs: {
      onActivated: event('activate'), onRemoved: event('removed'),
      create: async tab => { assert.equal(tab.active, false); return { ...tab, id: tabs.push(tab) }; },
      get: async id => ({ ...tabs[id-1], status: 'complete' }),
      remove: async id => removed.push(id)
    },
    scripting: { executeScript: async ({ target }) => {
      if (target.tabId === 1) events.activate({ tabId: 1 });
      return [{ result: { status: 'ok', text: 'sample' } }];
    } }
  };
  vm.runInNewContext(readFileSync(require.resolve('../src/edge-extension/background.js'), 'utf8'),
    { chrome, setTimeout: fn => setImmediate(fn), importScripts() {}, URL, readPanel });
  events.startup();
  events.toolbar();
  assert.deepEqual(sent.map(x => x.type), ['hello', 'refresh']);
  const job = { type: 'sync', id, proof };
  await Promise.all([events.request(job), events.request(job)]);
  assert.equal(tabs.length, 4);
  assert.equal(sent.filter(x => x.type === 'result').length, 4);
  assert.deepEqual(removed.sort(), [2, 3, 4]);
  events.offline();
  events.alarm({ name: 'connect' });
  assert.equal(sent.at(-1).type, 'hello');
});
