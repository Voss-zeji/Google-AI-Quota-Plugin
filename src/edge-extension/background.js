'use strict';
importScripts('collector.js');

const pages = {
  Gemini: 'https://gemini.google.com/usage',
  Notebook: 'https://notebook.google.com/',
  Flow: 'https://one.google.com/ai/activity?utm_source=flow&utm_medium=web&utm_campaign=flow_ai_credits_page',
  Credits: 'https://me.developers.google.com/benefits'
};
const pause = ms => new Promise(resolve => setTimeout(resolve, ms));
const owned = new Set();
let port, running;
chrome.tabs.onActivated.addListener(({ tabId }) => owned.delete(tabId));
chrome.tabs.onRemoved.addListener(tabId => owned.delete(tabId));

async function collect(source, request, connection) {
  const url = pages[source];
  const deadline = Date.now() + 36000;
  let tabId, opened, previous, status = 'timeout';
  try {
    const tab = await chrome.tabs.create({ url, active: false });
    if (tab.active) return { status: 'page' };
    tabId = tab.id;
    owned.add(tabId);
    while (Date.now() < deadline && owned.has(tabId) && connection === port) {
      await pause(800);
      const tab = await chrome.tabs.get(tabId);
      if (tab.active || !owned.has(tabId)) {
        owned.delete(tabId);
        return { status: 'page' };
      }
      if (tab.status !== 'complete') continue;
      if (!tab.url) {
        status = 'signin';
        continue;
      }
      if (new URL(tab.url).origin !== new URL(url).origin) return { status: 'page' };
      const [{ result }] = await chrome.scripting.executeScript({
        target: { tabId }, func: readPanel, args: [source, url, request.id, request.proof, opened || '']
      });
      status = result.status;
      if (status === 'ok') {
        // Wait for dynamic cards and optional fields to settle before accepting a snapshot.
        if (previous === result.text) return result;
        previous = result.text;
        status = 'format';
      } else {
        previous = undefined;
        if (status === 'account' || status === 'page') return { status };
        if (result.opened) opened = result.opened;
      }
    }
    return { status };
  } catch {
    return { status: 'page' };
  } finally {
    if (owned.delete(tabId)) await chrome.tabs.remove(tabId).catch(() => {});
  }
}

function badge(text, title) {
  chrome.action.setBadgeText({ text });
  chrome.action.setTitle({ title });
}

async function onMessage(request, connection) {
  if (connection !== port) return;
  if (request.type === 'ready') {
    badge('', '同步六项额度 · Sync all six quotas');
    return;
  }
  if (running || request.type !== 'sync' || !/^[a-f0-9]{32}$/.test(request.id) ||
      !/^[a-f0-9]{64}$/.test(request.proof)) return;
  running = request.id;
  badge('…', '正在查询网页额度 · Checking usage panels');
  let count = 0;
  try {
    await Promise.all(Object.keys(pages).map(async source => {
      const result = await collect(source, request, connection);
      if (connection !== port) return;
      if (result.status === 'ok') count++;
      connection.postMessage({ type: 'result', id: request.id, source, ...result });
    }));
    if (connection === port) badge(count === 4 ? '✓' : count + '/4',
      '已读取网页 · Web panels read ' + count + '/4 · 在桌面查看结果 · Check the desktop app');
  } finally {
    if (running === request.id) running = undefined;
  }
}

function connect(refresh = false) {
  if (!port) {
    const connection = chrome.runtime.connectNative('org.geminimembership.quota');
    port = connection;
    connection.onMessage.addListener(message => onMessage(message, connection));
    connection.onDisconnect.addListener(() => {
      void chrome.runtime.lastError;
      if (connection !== port) return;
      port = running = undefined;
      badge('!', '请打开桌面应用并检查本机桥接 · Open the app and check the local bridge');
    });
    connection.postMessage({ type: 'hello', version: chrome.runtime.getManifest().version });
  }
  if (refresh && !running) port.postMessage({ type: 'refresh' });
}

// The app owns the refresh interval. This alarm only restores a lost native connection.
function start() {
  chrome.alarms.create('connect', { periodInMinutes: 1 });
  connect();
}
chrome.runtime.onInstalled.addListener(start);
chrome.runtime.onStartup.addListener(start);
chrome.alarms.onAlarm.addListener(alarm => { if (alarm.name === 'connect') connect(); });
chrome.action.onClicked.addListener(() => connect(true));
