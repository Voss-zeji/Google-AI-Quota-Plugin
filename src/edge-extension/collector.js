// Runs in Edge's isolated world. Only the fields selected below can leave the tab.
async function readPanel(source, url, id, proof, opened) {
  const target = new URL(url);
  const path = value => value.replace(/^\/u\/\d+\//, '/').replace(/\/$/, '');
  if (location.origin !== target.origin || path(location.pathname) !== path(target.pathname))
    return { status: 'page' };

  const labels = [...document.querySelectorAll('a[aria-label],button[aria-label]')];
  const addresses = new Set();
  for (const el of labels) {
    const label = el.getAttribute('aria-label') || '';
    if (!/Google\s*(?:账号|帐号|account\b)/i.test(label)) continue;
    const email = label.match(/\(([^()\s@]+@[^()\s@]+)\)/)?.[1];
    if (email) addresses.add(email.toLowerCase());
  }
  if (!addresses.size) return { status: 'signin' };
  const digest = async value => {
    const hash = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(value));
    return [...new Uint8Array(hash)].map(b => b.toString(16).padStart(2, '0')).join('');
  };
  if (addresses.size !== 1 || await digest(id + ':' + await digest([...addresses][0])) !== proof)
    return { status: 'account' };

  const clean = s => (s || '').replace(/[\u200b-\u200f\ufeff]/g, '').replace(/[\u00a0\u202f]/g, ' ');
  const wait = { status: 'format' };
  const ok = text => text && text.length <= 16000 ? { status: 'ok', text } : wait;
  if (source === 'Credits') {
    const cards = [];
    for (const title of document.querySelectorAll('main h3')) {
      const heading = clean(title.innerText);
      if (!/cloud/i.test(heading) || !/Gen(?:erative)?\s*AI|生成式\s*AI/i.test(heading) ||
          !/credit|赠金/i.test(heading)) continue;
      const card = title.closest('gdp-card') || title.closest('gdp-benefit-card');
      const fields = clean(card?.innerText).replace(/[‘’]/g, "'");
      const month = fields.match(/^[ \t]*(?:[一二三四五六七八九十]{1,3}月\s*'? *(?:20)?\d{2}|[a-z]{3,9} +'? *(?:20)?\d{2}|20\d\d年\s*\d{1,2}月)[ \t]*$/im);
      const amount = heading.match(/\$\s*(\d+(?:\.\d{1,2})?)(?![\d.,])/);
      const date = fields.match(/(?:到期时间|有效期至|到期日期|Expires?(?:\s+on)?|Expiration date)\s*[:：]?\s*(20\d\d年\s*\d{1,2}月\s*\d{1,2}日|20\d\d-\d\d-\d\d|[a-z]{3,9}\s+\d{1,2},?\s+20\d\d|\d{1,2}\s+[a-z]{3,9}\s+20\d\d)/i);
      const left = fields.match(/(?:剩余赠金|剩余抵用金|赠金余额|Remaining (?:credits?|balance|value)|Credits? remaining)\s*[:：]?\s*(?:US|USD\s*)?\$\s*(\d+(?:\.\d{1,2})?)(?![\d.,])/i);
      const status = left ? 'Remaining credit $' + left[1] :
        /选择结算账号|(?:select|choose) (?:a |your )?billing account|未领取|unclaimed/i.test(fields) ? 'Unclaimed' :
        /已过期|\bExpired\b/i.test(fields) ? 'Expired' : '';
      // An applied card without a loaded balance cannot replace a saved amount.
      if (!month || !amount || !date || !status) return wait;
      cards.push([month[0].trim(), 'Gen AI Cloud credit $' + amount[1], 'Expires ' + date[1], status].join('\n'));
    }
    return ok(cards.join('\n'));
  }

  let panel;
  if (source === 'Notebook') {
    panel = [...document.querySelectorAll('[role="dialog"]')].find(el =>
      /(?:Gemini Notebook|NotebookLM)\s*(?:AI )?(?:用量|usage)/i.test(el.innerText));
    if (!panel) {
      // Open only the usage dialog, once per step. Never open a notebook.
      const settings = labels.find(el => el.matches('button') && /^(设置|Settings)$/i.test(el.getAttribute('aria-label')));
      const usage = labels.find(el => el.matches('button[role="menuitem"]') &&
        /^(显示用量对话框|用量|Show usage dialog|Usage)$/i.test(el.getAttribute('aria-label')));
      if (usage && opened !== 'usage') {
        usage.click();
        return { ...wait, opened: 'usage' };
      }
      if (settings && !opened && settings.getAttribute('aria-expanded') === 'false') {
        settings.click();
        return { ...wait, opened: 'settings' };
      }
      return wait;
    }
  } else {
    panel = document.querySelector('main');
  }
  const text = clean(panel?.innerText).replace(/\s+/g, ' ');
  if (source === 'Flow') {
    if (!/Google Flow (?:活动记录|(?:credits? )?activity)/i.test(text)) return wait;
    const n = '([0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?![0-9,.])';
    const value = (prefix, suffix = '') => text.match(new RegExp(prefix + '\\s*' + n + suffix, 'i'))?.[1];
    const total = value('(?:Google )?Flow (?:抵用金|点数|credits?)\\s*[:：]?');
    if (!total) return wait;
    const today = value('(?:今天还剩|you have|remaining today:?)', '\\s*(?:个\\s*(?:Google )?Flow 点数|(?:Google )?Flow credits? (?:left|remaining) today)');
    const extra = value('AI (?:点数|credits?)\\s*[:：]?');
    const unit = '\\s*(?:个\\s*)?Google Flow (?:点数|credits?)';
    const monthly = value('(?:已包含|includes?)', unit);
    const daily = value('(?:每天还会额外获得|additional|extra)', unit);
    return ok(['Google Flow activity', 'Google Flow credits ' + total,
      today && 'You have ' + today + ' Flow credits left today', extra && 'AI credits ' + extra,
      monthly && 'Includes ' + monthly + ' Google Flow credits', daily && 'Extra ' + daily + ' Google Flow credits'
    ].filter(Boolean).join('\n'));
  }
  const notebook = source === 'Notebook';
  if (!notebook && !/用量限额|usage limits|Gemini usage/i.test(text)) return wait;
  const halves = text.split(notebook ? /当前\s*(?:Gemini Notebook|NotebookLM)\s*AI 用量|Current (?:Gemini Notebook|NotebookLM) (?:AI )?usage/i :
    /当前用量|current (?:AI )?usage/i);
  if (halves.length !== 2) return wait;
  const sections = halves[1].split(/每周(?:用量)?限额|weekly (?:usage )?limit/i);
  if (sections.length !== 2) return wait;
  const output = [notebook ? 'Current Gemini Notebook AI usage' : 'Usage limits Current usage'];
  for (const [index, section] of sections.entries()) {
    const part = section.slice(0, 175);
    const pct = part.match(/(?:已使用|已用|used)\s*[:：]?\s*(\d{1,3})\s*%|(?<![\d.])(\d{1,3})\s*%\s*(?:used|已使用)/i);
    const reset = part.match(/(?:重置时间|下次重置|刷新时间|resets?|refreshes)\s*[:：]?\s*(?:(?:\d{1,2}月\s*\d{1,2}日|[a-z]{3,9}\s+\d{1,2})\s*,?\s*)?(?:at\s*)?\d{1,2}:\d\d\s*(?:[ap]m)?/i);
    if (!pct || Number(pct[1] ?? pct[2]) > 100 || !reset) return wait;
    if (index) output.push('Weekly limit');
    output.push((pct[1] ?? pct[2]) + '% used', reset[0].trim());
  }
  return ok(output.join('\n'));
}

if (typeof module !== 'undefined') module.exports = readPanel;
