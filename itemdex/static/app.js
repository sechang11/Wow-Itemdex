'use strict';
/* Itemdex single-page app: deals, price spikes, the itemdex, and item pages with price history. */

const $ = (sel, root = document) => root.querySelector(sel);
const $$ = (sel, root = document) => [...root.querySelectorAll(sel)];
const app = $('#app');
const cache = { status: null, classes: null };
let renderSeq = 0;

// ------------------------------------------------------------------------------ helpers

const esc = (v) => String(v ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);

async function api(path, params = {}, init = undefined) {
  const url = new URL(`/api/${path}`, location.origin);
  for (const [k, v] of Object.entries(params)) {
    if (v !== undefined && v !== null && v !== '') url.searchParams.set(k, v);
  }
  const res = await fetch(url, init);
  const body = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(body.error || `${res.status} ${res.statusText}`);
  return body;
}

const sleep = (ms) => new Promise((resolve) => { setTimeout(resolve, ms); });

function debounce(fn, ms) {
  let timer;
  return (...args) => {
    clearTimeout(timer);
    timer = setTimeout(() => fn(...args), ms);
  };
}

const fmtInt = (n) => Number(n || 0).toLocaleString('en-US');

function coinParts(copper, short) {
  const c = Math.round(Math.abs(copper));
  const g = Math.floor(c / 10000);
  const s = Math.floor((c % 10000) / 100);
  const cp = c % 100;
  if (g >= 10000 || (short && g >= 100)) return [[g, 'g']];
  const parts = [];
  if (g) parts.push([g, 'g']);
  if (s) parts.push([s, 's']);
  if (cp && g < (short ? 1 : 100)) parts.push([cp, 'c']);
  return parts.length ? parts : [[0, 'c']];
}

// A gold, silver or copper coin like the game's; the letter stays in the text for copying and screen readers.
const coinIcon = (u) => `<span class="coin ${u}"><span class="sr">${u}</span></span>`;

function money(copper, short = true) {
  if (copper === null || copper === undefined) return '<span class="muted">–</span>';
  const sign = copper < 0 ? '−' : '';
  const parts = coinParts(copper, short).map(([n, u]) => `${fmtInt(n)}${coinIcon(u)}`);
  return `<span class="money">${sign}${parts.join(' ')}</span>`;
}

// As the auction house shows prices: every coin from the largest down, zeros included.
function coins(copper) {
  if (copper === null || copper === undefined) return '<span class="muted">–</span>';
  const c = Math.round(Math.abs(copper));
  const g = Math.floor(c / 10000);
  const s = Math.floor((c % 10000) / 100);
  const parts = g ? [[g, 'g'], [s, 's'], [c % 100, 'c']] : s ? [[s, 's'], [c % 100, 'c']] : [[c, 'c']];
  return `<span class="money">${copper < 0 ? '−' : ''}${parts.map(([n, u]) => `${fmtInt(n)}${coinIcon(u)}`).join(' ')}</span>`;
}

function moneyText(copper, short = true) {
  if (copper === null || copper === undefined) return '–';
  return (copper < 0 ? '−' : '') + coinParts(copper, short).map(([n, u]) => `${fmtInt(n)}${u}`).join(' ');
}

const signed = (x, text) => (x > 0 ? '+' : x < 0 ? '−' : '') + text;
const pct = (x) => (x === null || x === undefined ? '–' : signed(x, `${Math.abs(x * 100).toFixed(0)}%`));
const sigma = (z) => (z === null || z === undefined ? '–' : signed(z, `${Math.abs(z).toFixed(1)}σ`));

function ago(ts) {
  if (!ts) return 'never';
  const s = Math.max(0, Date.now() / 1000 - ts);
  if (s < 90) return 'just now';
  if (s < 5400) return `${Math.round(s / 60)}m ago`;
  if (s < 172800) return `${Math.round(s / 3600)}h ago`;
  return `${Math.round(s / 86400)}d ago`;
}

// Time of day in the viewer's own format and zone, e.g. "7:32 PM".
const clock = (ts) => new Date(ts * 1000).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });

function fmtTime(t, withTime = true) {
  const opts = withTime ? { month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit' } : { month: 'short', day: 'numeric', year: 'numeric' };
  return new Date(t * 1000).toLocaleString([], opts);
}

const QUALITY = { POOR: 'Poor', COMMON: 'Common', UNCOMMON: 'Uncommon', RARE: 'Rare', EPIC: 'Epic', LEGENDARY: 'Legendary', ARTIFACT: 'Artifact', HEIRLOOM: 'Heirloom', WOW_TOKEN: 'WoW Token' };
const qClass = (q) => `q-${String(q || 'common').toLowerCase()}`;

function icon(src, quality, size = 36) {
  const img = src ? `<img src="${esc(src)}" alt="" loading="lazy" onerror="this.remove()">` : '';
  return `<span class="icon ${qClass(quality)}" style="--s:${size}px">${img}</span>`;
}

const itemHref = (d) => `#/item/${d.item_id}?source=${d.source_id}&variant=${d.variant_id}`;

function selectField(name, label, options, value) {
  const opts = options.map(([v, text]) => `<option value="${esc(v)}"${String(v) === String(value) ? ' selected' : ''}>${esc(text)}</option>`).join('');
  return `<label class="field"><span>${esc(label)}</span><select name="${name}">${opts}</select></label>`;
}

function numberField(name, label, value, step, min) {
  return `<label class="field"><span>${esc(label)}</span><input type="number" name="${name}" value="${esc(value)}" step="${step}" min="${min}"></label>`;
}

function textField(name, label, value, cls = '') {
  return `<label class="field"><span>${esc(label)}</span><input type="search" name="${name}" value="${esc(value)}" class="${cls}" autocomplete="off"></label>`;
}

// ------------------------------------------------------------------------------ item tooltips

// Hovering an item shows its tooltip as the game draws it (stats, effects, requirements).
const tips = { cache: new Map(), key: '', timer: 0, x: 0, y: 0, el: null };

function tipAttr(r) {
  if (!r.item_id || r.variant === 'battle pet') return '';
  return ` data-tip="${r.item_id}${r.variant_id ? `:${r.variant_id}` : ''}"`;
}

function tipHtml(t) {
  const lines = t.lines.map(([left, right, color]) => `<div class="tip-line${color ? ` ${color}` : ''}"><span>${esc(left)}</span>`
    + `${right ? `<span>${esc(right)}</span>` : ''}</div>`).join('');
  const bonus = t.suffix_stats.length
    ? `<div class="tip-line green"><span>Random bonus: ${esc(t.suffix_stats.join(', '))}</span></div>` : '';
  const sell = t.sell_price ? `<div class="tip-line"><span>Sell price: ${money(t.sell_price, false)}</span></div>` : '';
  return `<div class="tip-name ${qClass(t.quality)}">${esc(t.name)}</div>${lines}${bonus}${sell}`;
}

function placeTip() {
  const el = tips.el;
  const w = el.offsetWidth;
  const h = el.offsetHeight;
  let left = tips.x + 18;
  let top = tips.y + 18;
  if (left + w > window.innerWidth - 8) left = Math.max(8, tips.x - w - 18);
  if (top + h > window.innerHeight - 8) top = Math.max(8, tips.y - h - 12);
  el.style.left = `${left}px`;
  el.style.top = `${top}px`;
}

function showTip(key) {
  const t = tips.cache.get(key);
  if (tips.key !== key || !t) return;
  tips.el.innerHTML = tipHtml(t);
  tips.el.hidden = false;
  placeTip();
}

function hideTip() {
  tips.key = '';
  clearTimeout(tips.timer);
  if (tips.el) tips.el.hidden = true;
}

document.addEventListener('mouseover', (e) => {
  const el = e.target.closest('[data-tip]');
  if (!el || el.dataset.tip === tips.key) return;
  if (!tips.el) {
    tips.el = document.createElement('div');
    tips.el.className = 'tip';
    tips.el.hidden = true;
    document.body.appendChild(tips.el);
  }
  const key = el.dataset.tip;
  tips.key = key;
  tips.x = e.clientX;
  tips.y = e.clientY;
  clearTimeout(tips.timer);
  if (tips.cache.has(key)) {
    showTip(key);
    return;
  }
  tips.timer = setTimeout(() => {  // a short wait, so sweeping the mouse over a list doesn't fetch every row
    const [item, variant] = key.split(':');
    api('tooltip', { item, variant }).then((t) => {
      tips.cache.set(key, t);
      showTip(key);
    }).catch(() => {});
  }, 120);
});
document.addEventListener('mouseout', (e) => {
  const el = e.target.closest('[data-tip]');
  if (el && !el.contains(e.relatedTarget)) hideTip();
});
document.addEventListener('mousemove', (e) => {
  tips.x = e.clientX;
  tips.y = e.clientY;
  if (tips.el && !tips.el.hidden) placeTip();
});
window.addEventListener('hashchange', hideTip);

// ------------------------------------------------------------------------------ routing

function currentRoute() {
  const raw = location.hash.replace(/^#\/?/, '');
  const [path, query = ''] = raw.split('?');
  return { parts: path.split('/').filter(Boolean), params: Object.fromEntries(new URLSearchParams(query)) };
}

function hashFor(path, params = {}) {
  const q = new URLSearchParams();
  for (const [k, v] of Object.entries(params)) {
    if (v !== '' && v !== null && v !== undefined) q.set(k, v);
  }
  const s = q.toString();
  return `#/${path}${s ? `?${s}` : ''}`;
}

const stale = (seq) => seq !== renderSeq;

async function render() {
  const seq = ++renderSeq;
  const { parts, params } = currentRoute();
  const view = parts[0] || 'ah';
  $$('[data-nav]').forEach((a) => a.classList.toggle('active', a.dataset.nav === view || (view === 'item' && a.dataset.nav === 'dex')));
  document.title = 'Itemdex · Auction house tracker';
  window.scrollTo({ top: 0 });
  try {
    live.shown = newestOf(await getStatus());
    if (stale(seq)) return;
    if (view === 'ah') await renderAH(params, seq);
    else if (view === 'deals' || view === 'spikes') await renderDeals(params, view === 'spikes' ? 'high' : 'low', seq);
    else if (view === 'dex') await renderDex(params, seq);
    else if (view === 'addon') await renderAddon(params, seq);
    else if (view === 'item' && /^\d+$/.test(parts[1] || '')) await renderItem(Number(parts[1]), params, seq);
    else app.innerHTML = '<div class="panel empty">Nothing here. <a href="#/ah">Back to the auction house</a></div>';
  } catch (err) {
    if (!stale(seq)) app.innerHTML = `<div class="panel empty error">Couldn't load this page: ${esc(err.message)}</div>`;
  }
}

async function getStatus(force = false) {
  if (!cache.status || force) cache.status = await api('status');
  return cache.status;
}

async function getClasses() {
  if (!cache.classes) cache.classes = await api('classes');
  return cache.classes;
}

// ------------------------------------------------------------------------------ freshness & Check now

// live.shown: the newest snapshot when the page on screen was drawn. checking: a Check now is under way.
// offered: the snapshot last announced as "in", so it's offered once.
const live = { shown: 0, checking: false, offered: 0, noticeTimer: null };
const newestOf = (s) => Math.max(0, ...s.sources.map((x) => x.last_taken_at || 0));

// "~7:32 PM", or "due now" once that's under a minute away or past.
const dueText = (due, now) => (due - now > 60 ? `~${clock(due)}` : 'due now');

async function refreshStatus() {
  try {
    const s = await getStatus(true);
    const newest = newestOf(s);
    if (!live.shown) live.shown = newest;
    const houses = `${s.sources.length} auction ${s.sources.length === 1 ? 'house' : 'houses'}`;
    const due = s.check && s.next_due ? ` · next ${dueText(s.next_due, s.now)}` : '';
    const title = newest && s.check && s.next_due
      ? `${houses}. Blizzard's snapshot from ${clock(newest)}; Blizzard publishes a new one about every hour, the next around ${clock(s.next_due)}.`
      : houses;
    $('#status').innerHTML = `${s.demo ? '<span class="badge" title="Made-up prices for trying out the UI">DEMO</span>' : ''}`
      + `<span class="hide-md" title="${esc(title)}">${esc(s.region.toUpperCase())} · snapshot ${esc(ago(newest))}${esc(due)}</span>`;
    $('#check-now').hidden = !s.check;
    if (s.demo) $('#data-note').textContent = 'Demo: made-up prices for real Classic items (details from Wowhead, icons from Blizzard).';
    if (newest > live.shown && newest > live.offered && !live.checking) {
      live.offered = newest;
      notice(`Blizzard's ${esc(clock(newest))} snapshot is in.`, { action: 'Show it', onAction: render, hold: 0 });
    }
  } catch {
    $('#status').textContent = 'server offline';
  }
}

function hideNotice() {
  clearTimeout(live.noticeTimer);
  $('#notice').hidden = true;
}

// A message under the top bar. hold: ms before it goes by itself (0 = stays until closed).
function notice(html, { action = '', onAction = null, error = false, hold = 12_000 } = {}) {
  const box = $('#notice');
  clearTimeout(live.noticeTimer);
  box.classList.toggle('error', error);
  box.innerHTML = `<span class="notice-text">${html}</span>`
    + `${action ? `<button type="button" class="primary" data-act>${esc(action)}</button>` : ''}`
    + '<button type="button" class="ghost notice-close" aria-label="Dismiss" data-close>×</button>';
  box.hidden = false;
  if (action) box.querySelector('[data-act]').addEventListener('click', () => { hideNotice(); onAction(); });
  box.querySelector('[data-close]').addEventListener('click', hideNotice);
  if (hold) live.noticeTimer = setTimeout(hideNotice, hold);
}

// Check now: ask the server to check Blizzard for a newer snapshot, wait for the answer, and
// redraw the page if there's newer data than it shows (from this check or the collector's).
async function checkNow() {
  if (live.checking) return;
  const button = $('#check-now');
  live.checking = true;
  button.disabled = true;
  button.textContent = 'Checking…';
  notice('Asking Blizzard for a newer snapshot…', { hold: 0 });
  try {
    let st = await api('check', {}, { method: 'POST' });
    for (const until = Date.now() + 5 * 60_000; st.running && Date.now() < until;) {
      await sleep(1500);
      st = await api('check');
    }
    showCheck(st);
  } catch (err) {
    notice(`Couldn't check: ${esc(err.message)}`, { error: true });
  } finally {
    live.checking = false;
    button.disabled = false;
    button.textContent = 'Check now';
    refreshStatus();
  }
}

function showCheck(st) {
  if (st.running) return notice('Still storing the new snapshot. It will show up in a minute or two.');
  if (st.error) return notice(`Couldn't reach Blizzard: ${esc(st.error)}`, { error: true });
  const failed = st.failed.length ? ` Couldn't check ${esc(st.failed.join(', '))}: try again in a minute.` : '';
  if (!st.newest) return notice(`Blizzard has no snapshot of these auction houses yet.${failed}`);
  if (st.newest > live.shown) {
    live.offered = st.newest;
    notice(`Loaded Blizzard's ${esc(clock(st.newest))} snapshot.${failed}`, { error: !!failed });
    cache.status = null;
    render();
    return undefined;
  }
  const minutes = Math.round((st.next_due - st.now) / 60);
  const next = st.next_due && minutes >= 1
    ? `The next one is due around ${esc(clock(st.next_due))}, in ${minutes} min.`
    : 'The next one is due any minute now: try again shortly.';
  return notice(`You have Blizzard's newest snapshot, from ${esc(clock(st.newest))}. Blizzard publishes one an hour. ${next}${failed}`,
    { error: !!failed, hold: 20_000 });
}

// ------------------------------------------------------------------------------ deals & spikes

async function renderDeals(params, direction, seq) {
  const [status, classes] = await Promise.all([getStatus(), getClasses()]);
  if (stale(seq)) return;
  const d = status.defaults;
  const low = direction === 'low';
  const f = {
    source: params.source ?? '', signal: params.signal ?? 'any', sigma: params.sigma ?? d.sigma,
    discount: params.discount ?? Math.round(d.discount * 100), gap: params.gap ?? Math.round(d.gap * 100),
    min_gold: params.min_gold ?? d.min_value / 10000, class: params.class ?? '', q: params.q ?? '', sort: params.sort ?? 'sigma',
  };
  const sorts = low
    ? [['sigma', 'Deviation'], ['discount', 'Biggest discount'], ['profit', 'Est. profit'], ['value', 'Item value']]
    : [['sigma', 'Deviation'], ['discount', 'Biggest jump'], ['value', 'Item value']];
  app.innerHTML = `
    <h1>${low ? 'Deals' : 'Price spikes'}</h1>
    <p class="lede">${low
      ? 'Auctions listed far below their regular price in the latest snapshot. Click an item to see its price history.'
      : 'Items whose cheapest listing is far above normal. Supply has dried up, so it may be a good moment to sell.'}</p>
    <form class="filters" id="filters" autocomplete="off">
      ${selectField('source', 'Auction house', [['', 'All'], ...status.sources.map((s) => [s.id, s.name])], f.source)}
      ${low ? selectField('signal', 'Signal', [['any', 'History or gap'], ['history', 'Price history (σ)'], ['gap', 'Gap vs other listings']], f.signal) : ''}
      ${numberField('sigma', 'Min deviation (σ)', f.sigma, 0.5, 0)}
      ${numberField('discount', low ? 'Min % below' : 'Min % above', f.discount, 5, 0)}
      ${low ? numberField('gap', 'Min gap %', f.gap, 5, 0) : ''}
      ${numberField('min_gold', 'Worth at least (g)', f.min_gold, 1, 0)}
      ${selectField('class', 'Category', [['', 'All'], ...classes.map((c) => [c.id, c.name])], f.class)}
      ${textField('q', 'Name contains', f.q)}
      ${selectField('sort', 'Sort by', sorts, f.sort)}
    </form>
    <div id="results" class="panel"></div>
    ${low ? howItWorks(d) : ''}`;
  const form = $('#filters');
  const reload = debounce(() => loadDeals(form, direction, status), 250);
  form.addEventListener('input', reload);
  form.addEventListener('submit', (e) => { e.preventDefault(); reload(); });
  await loadDeals(form, direction, status);
}

let dealsSeq = 0;
async function loadDeals(form, direction, status) {
  const seq = ++dealsSeq;
  const fd = Object.fromEntries(new FormData(form));
  history.replaceState(null, '', hashFor(direction === 'low' ? 'deals' : 'spikes', fd));
  const results = $('#results');
  results.classList.add('loading');
  const minGold = parseFloat(fd.min_gold);
  try {
    const data = await api('deals', {
      direction, source: fd.source, signal: fd.signal, sigma: fd.sigma, discount: fd.discount, gap: fd.gap,
      min_value: Number.isFinite(minGold) ? Math.round(minGold * 10000) : '', class: fd.class, q: fd.q, sort: fd.sort, limit: 300,
    });
    if (seq !== dealsSeq || !results.isConnected) return;
    results.innerHTML = dealsTable(data, direction, status);
    $$('tr[data-href]', results).forEach((tr) => tr.addEventListener('click', (e) => {
      if (!e.target.closest('a')) location.hash = tr.dataset.href;
    }));
  } catch (err) {
    if (seq === dealsSeq && results.isConnected) results.innerHTML = `<div class="empty error">${esc(err.message)}</div>`;
  } finally {
    if (seq === dealsSeq) results.classList.remove('loading');
  }
}

function dealsTable({ deals, total }, direction, status) {
  const low = direction === 'low';
  if (!deals.length) return `<div class="empty">${emptyDeals(status)}</div>`;
  const rows = deals.map((d) => {
    const href = itemHref(d);
    const variant = d.variant && d.variant !== 'battle pet' ? ` · ${esc(d.variant)}` : '';
    const dev = d.signal === 'gap'
      ? '<span class="pill" title="No price history yet: compared with the other listings right now">gap</span>'
      : sigma(d.z);
    return `<tr class="link" data-href="${esc(href)}">
      <td><div class="itemcell"${tipAttr(d)}>${icon(d.icon, d.quality)}<div class="meta">
        <a class="name ${qClass(d.quality)}" href="${esc(href)}">${esc(d.name)}</a>
        <div class="sub">${esc(d.source)}${variant}</div></div></div></td>
      <td class="num">${money(d.price)}</td>
      <td class="num">${regularCell(d)}</td>
      <td class="num">${salesCell(d)}</td>
      <td class="num ${low ? 'down' : 'up'}">${pct(d.change)}</td>
      <td class="num">${dev}</td>
      ${low ? `<td class="num">${fmtInt(d.deal_qty)}</td><td class="num">${d.profit ? money(d.profit) : '–'}</td>` : `<td class="num">${fmtInt(d.quantity)}</td>`}
      <td class="num sub">${esc(ago(d.taken_at))}</td></tr>`;
  }).join('');
  const noun = low ? (total === 1 ? 'deal' : 'deals') : (total === 1 ? 'spike' : 'spikes');
  const tail = low
    ? '<th class="num">Deal qty</th><th class="num" title="(resale price − AH cut − deal price) for the units under the deal cutoff, no more than sold over the last week">Est. profit</th>'
    : '<th class="num">Listed</th>';
  return `<div class="results-head">${fmtInt(total)} ${noun}${total > deals.length ? `, showing the top ${deals.length}` : ''}</div>
    <div class="table-scroll"><table class="grid">
      <thead><tr><th>Item</th><th class="num">Now</th><th class="num" title="${HISTORY_HELP}">Regular</th>
        <th class="num" title="${SALE_HELP}">Sales (7 d)</th><th class="num">Change</th><th class="num">Deviation</th>${tail}
        <th class="num">Snapshot</th></tr></thead>
      <tbody>${rows}</tbody></table></div>`;
}

function emptyDeals(status) {
  if (!status.sources.length) {
    return 'No auction data yet. Run <code>python dex.py collect</code>, or try <code>python dex.py serve --demo</code>.';
  }
  const history = Math.max(0, ...status.sources.map((s) => s.max_samples || 0));
  if (history < status.defaults.min_samples) {
    return `Nothing yet. Price history is still building: an item needs ${status.defaults.min_samples} hourly snapshots `
      + 'before it gets a regular price, so for now only gap deals can show up.';
  }
  return 'Nothing matches these filters right now. Try a lower deviation or discount.';
}

function howItWorks(d) {
  return `<details class="panel howto"><summary>How deals are found</summary><div class="howto-body">
    <p><b>Regular price</b> is the median of an item's hourly market price (the average of the cheapest 15% of units listed) over the last ${d.baseline_days} days. It only counts for deals once it's proven: three or more listings at a time, or sales this week at three quarters of it or more. One seller's asking price that nobody pays proves nothing, so those items show "unproven".</p>
    <p><b>Deviation (σ)</b> says how unusual the cheapest listing is compared with how much that item's price normally moves. It is measured on a log scale with robust measures (the median absolute deviation, or the spread between the quartiles when that's wider), so a single troll listing can't skew it and a price that keeps swinging between two levels isn't taken for a steady one. To count as a deal a listing must be at least ${d.sigma}σ and ${Math.round(d.discount * 100)}% below regular.</p>
    <p><b>Gap</b> is for items too new to have a regular price (that takes ${d.min_samples} hourly snapshots): the cheapest listing is at least ${Math.round(d.gap * 100)}% below where the rest of the current listings sit.</p>
    <p><b>Sales (7 d)</b>, units sold per day and their average price, are estimates: an auction that's gone at the next hourly snapshot (or a stack with fewer units) counts as sold, unless it could have run out or a cheaper one was still there, which means it was cancelled. Blizzard's data doesn't say what sold, so a cancel at the bottom of the list still counts.</p>
    <p><b>"10 d of data"</b> under a regular price is how many hourly snapshots the item was listed in over the last 14 days: the more, the firmer the price.</p>
    <p><b>Est. profit</b> is (resale price − auction house cut − deal price) for the cheapest units under the deal cutoff, but no more of them than sold over the last week: units nobody buys aren't profit. The resale price is the average sale price when at least 5 sold over the last 7 days; with fewer sales, the regular price or what they sold for, whichever is lower. Snapshots are about an hour old, so a deal may already be gone.</p>
  </div></details>`;
}

// ------------------------------------------------------------------------------ auction house

const RULESET_LABELS = { pvp: 'PvP', normal: 'Normal', rp: 'RP', 'rp-pvp': 'RP-PvP', hardcore: 'Hardcore' };
const RARITY = [['', 'All'], ['POOR', 'Poor and up'], ['COMMON', 'Common and up'], ['UNCOMMON', 'Uncommon and up'],
  ['RARE', 'Rare and up'], ['EPIC', 'Epic and up'], ['LEGENDARY', 'Legendary']];
// Two ways to list the same auctions: each auction on its own row, as in the game, or one row per item.
const AH_VIEWS = { auctions: 'Every auction', items: 'One row per item' };
const AH_SORTS = {
  auctions: [['name', 'Name'], ['quality', 'Rarity'], ['level', 'Level'], ['time', 'Time left'], ['price', 'Price per unit'],
    ['ilvl', 'Item level'], ['deal', 'Discount']],
  items: [['name', 'Name'], ['price', 'Buyout'], ['qty', 'Available'], ['sold', 'Sold per day'], ['level', 'Level'],
    ['ilvl', 'Item level'], ['quality', 'Rarity'], ['deal', 'Discount'], ['vendor', 'Vendor profit']],
};
const AH_DIR = { name: 'asc', price: 'asc', qty: 'desc', level: 'desc', ilvl: 'desc', quality: 'desc', deal: 'asc', vendor: 'asc', time: 'asc', sold: 'desc' };
const AH_KEYS = ['source', 'view', 'q', 'exact', 'class', 'subclass', 'slot', 'quality', 'lmin', 'lmax', 'imin', 'imax',
  'pmin', 'pmax', 'deals', 'vendor', 'sort', 'dir', 'page'];
const ARMORY_CLASSES = [2, 4]; // Weapons and Armor: the categories the slot filter is for
const ah = { st: null, facets: null, status: null, seq: 0, open: new Set() };
const ahView = () => (ah.st.view === 'items' ? 'items' : 'auctions');

function wowheadUrl(itemId) {
  const flavor = cache.status ? cache.status.flavor : 'retail';
  return flavor === 'retail' ? `https://www.wowhead.com/item=${itemId}` : `https://www.wowhead.com/classic/item=${itemId}`;
}

function houseOptions(sources, selected) {
  const groups = new Map();
  for (const s of sources) {
    const label = s.ruleset ? `${RULESET_LABELS[s.ruleset] || s.ruleset} ruleset` : 'Auction houses';
    if (!groups.has(label)) groups.set(label, []);
    groups.get(label).push(`<option value="${s.id}"${String(s.id) === String(selected) ? ' selected' : ''}>${esc(s.name)}</option>`);
  }
  return [...groups].map(([label, opts]) => (groups.size > 1 ? `<optgroup label="${esc(label)}">${opts.join('')}</optgroup>` : opts.join(''))).join('');
}

function rangeField(label, minName, maxName, minValue, maxValue, step = 1) {
  const input = (name, value, hint) => `<input type="number" name="${name}" value="${esc(value)}" min="0" step="${step}" placeholder="${hint}" aria-label="${esc(label)} ${hint}">`;
  return `<div class="field"><span>${esc(label)}</span><div class="range">${input(minName, minValue, 'min')}<span aria-hidden="true">–</span>${input(maxName, maxValue, 'max')}</div></div>`;
}

const toGold = (copper) => (copper === '' || copper === undefined ? '' : String(Number(copper) / 10000));
const toCopper = (gold) => {
  const g = parseFloat(gold);
  return Number.isFinite(g) && g >= 0 ? String(Math.round(g * 10000)) : '';
};

// A sort that doesn't exist in the current view falls back to name.
function fixSort() {
  const { st } = ah;
  if (!AH_SORTS[ahView()].some(([k]) => k === st.sort)) Object.assign(st, { sort: 'name', dir: '' });
  if (st.dir !== 'asc' && st.dir !== 'desc') st.dir = AH_DIR[st.sort];
}

async function renderAH(params, seq) {
  const status = await getStatus();
  if (stale(seq)) return;
  if (!status.sources.length) {
    app.innerHTML = `<h1>Auction House</h1><div class="panel empty">${emptyDeals(status)}</div>`;
    return;
  }
  const st = Object.fromEntries(AH_KEYS.map((k) => [k, params[k] ?? '']));
  if (!status.sources.some((s) => String(s.id) === st.source)) st.source = String(status.sources[0].id);
  if (st.view !== 'items') st.view = '';
  st.page = Number(st.page) || 1;
  Object.assign(ah, { st, status, facets: null, open: new Set() });
  fixSort();

  app.innerHTML = `
    <h1>Auction House</h1>
    <p class="lede">The latest snapshot, laid out like the in-game browser: every auction, cheapest first within each item, prices per unit. Blizzard's data doesn't say who the seller is.</p>
    <div class="filters ah-top">
      <label class="field"><span>Auction house</span><select id="ah-source">${houseOptions(status.sources, st.source)}</select></label>
      <div class="ah-meta" id="ah-meta"></div>
    </div>
    <form class="panel ah-search" id="ah-form" role="search" autocomplete="off">
      <div class="ah-search-row">
        <label class="field ah-name"><span>Name</span><input type="search" name="q" value="${esc(st.q)}" placeholder="Search all categories"></label>
        <label class="field check"><input type="checkbox" name="exact" value="1"${st.exact === '1' ? ' checked' : ''}><span>Exact match</span></label>
        ${rangeField('Level range', 'lmin', 'lmax', st.lmin, st.lmax)}
        ${selectField('quality', 'Rarity', RARITY, st.quality)}
        <div class="ah-buttons"><button type="submit" class="primary">Search</button><button type="button" class="ghost" id="ah-reset">Reset</button></div>
      </div>
      <div class="ah-search-row more">
        ${rangeField('Item level', 'imin', 'imax', st.imin, st.imax)}
        ${rangeField('Price per unit (gold)', 'pmin_g', 'pmax_g', toGold(st.pmin), toGold(st.pmax), 'any')}
        <label class="field" id="slot-field" hidden><span>Slot</span><select name="slot"></select></label>
        <label class="field check"><input type="checkbox" name="deals" value="1"${st.deals === '1' ? ' checked' : ''}><span>Deals only <span class="sub" id="n-deals"></span></span></label>
        <label class="field check"><input type="checkbox" name="vendor" value="1"${st.vendor === '1' ? ' checked' : ''}><span>Below vendor price <span class="sub" id="n-vendor"></span></span></label>
      </div>
    </form>
    <div class="ah">
      <nav class="panel ah-side" id="ah-cats" aria-label="Categories"></nav>
      <section class="ah-main"><div class="panel" id="ah-results"></div></section>
    </div>`;

  $('#ah-source').addEventListener('change', (e) => {
    Object.assign(ah.st, { source: e.target.value, class: '', subclass: '', slot: '', page: 1 });
    ah.open.clear();
    loadFacets().then(() => loadAH());
  });
  const form = $('#ah-form');
  const read = () => {
    const fd = Object.fromEntries(new FormData(form));
    Object.assign(ah.st, {
      q: fd.q.trim(), exact: fd.exact || '', quality: fd.quality, lmin: fd.lmin, lmax: fd.lmax, imin: fd.imin, imax: fd.imax,
      pmin: toCopper(fd.pmin_g), pmax: toCopper(fd.pmax_g), slot: fd.slot || '', deals: fd.deals || '', vendor: fd.vendor || '', page: 1,
    });
    loadAH();
  };
  form.addEventListener('input', debounce(read, 250));
  form.addEventListener('submit', (e) => { e.preventDefault(); read(); });
  $('#ah-reset').addEventListener('click', () => {
    Object.assign(ah.st, { q: '', exact: '', class: '', subclass: '', slot: '', quality: '', lmin: '', lmax: '', imin: '', imax: '', pmin: '', pmax: '', deals: '', vendor: '', page: 1 });
    for (const el of form.elements) {
      if (el.type === 'checkbox') el.checked = false;
      else if (el.name) el.value = '';
    }
    renderCategories();
    loadAH();
  });
  await loadFacets();
  await loadAH();
}

function syncAHHash() {
  const st = { ...ah.st };
  if (st.page === 1) st.page = '';
  if (st.sort === 'name' && st.dir === 'asc') st.sort = st.dir = '';
  history.replaceState(null, '', hashFor('ah', st));
}

async function loadFacets() {
  const facets = await api('ah/facets', { source: ah.st.source });
  ah.facets = facets;
  const c = facets.counts;
  $('#ah-meta').innerHTML = `${fmtInt(c.items)} items · ${fmtInt(c.auctions)} auctions · snapshot ${esc(ago(facets.source.last_taken_at))}`
    + ` · ${Math.round(facets.ah_cut * 100)}% auction house cut`;
  $('#n-deals').textContent = `(${fmtInt(c.deals)} items)`;
  $('#n-vendor').textContent = `(${fmtInt(c.below_vendor)} items)`;
  renderCategories();
}

// What the name search covers: the category picked on the left, or everything.
function scopeName() {
  const { facets, st } = ah;
  const cls = facets && st.class !== '' ? facets.classes.find((c) => String(c.id) === String(st.class)) : null;
  if (!cls) return 'all categories';
  const sub = st.subclass !== '' ? cls.subclasses.find((s) => String(s.id) === String(st.subclass)) : null;
  const slot = sub && st.slot ? sub.slots.find((x) => x.id === st.slot) : null;
  return [cls.name, sub && sub.name, slot && slot.name].filter(Boolean).join(' › ');
}

function renderCategories() {
  const { facets, st } = ah;
  if (!facets) return;
  const button = (cls, sub, slot, name, n, current, extra = '') => `<button type="button" class="cat${extra}" `
    + `data-class="${cls}" data-subclass="${sub}" data-slot="${slot}" aria-current="${current}">`
    + `<span>${esc(name)}</span><span class="n">${fmtInt(n)}</span></button>`;
  const rows = [button('', '', '', 'All categories', facets.counts.items, !st.class)];
  for (const c of facets.classes) {
    const open = String(c.id) === String(st.class);
    rows.push(button(c.id, '', '', c.name, c.n, open && !st.subclass, c.id === -1 ? ' unknown' : ''));
    if (!open) continue;
    for (const s of c.subclasses) {
      const here = String(s.id) === String(st.subclass);
      const slotHere = here && s.slots.some((x) => x.id === st.slot);
      rows.push(button(c.id, s.id, '', s.name, s.n, here && !slotHere, ' sub'));
      // Armor goes one level deeper, by slot, as in game: Miscellaneous › Ring, Cloth › Hands...
      if (here) for (const x of s.slots) rows.push(button(c.id, s.id, x.id, x.name, x.n, x.id === st.slot, ' sub2'));
    }
  }
  const nav = $('#ah-cats');
  nav.innerHTML = rows.join('');
  $$('.cat', nav).forEach((b) => b.addEventListener('click', () => {
    Object.assign(ah.st, { class: b.dataset.class, subclass: b.dataset.subclass, slot: b.dataset.slot, page: 1 });
    renderCategories();
    loadAH();
  }));
  // the slot filter only makes sense for gear
  const cls = facets.classes.find((x) => String(x.id) === String(st.class));
  const gear = !st.class || (cls && ARMORY_CLASSES.includes(cls.id));
  const field = $('#slot-field');
  field.hidden = !gear || !facets.slots.length;
  if (!gear) st.slot = '';
  field.querySelector('select').innerHTML = [['', 'Any slot'], ...facets.slots.map((s) => [s.id, `${s.name} (${fmtInt(s.n)})`])]
    .map(([v, t]) => `<option value="${esc(v)}"${v === st.slot ? ' selected' : ''}>${esc(t)}</option>`).join('');
  $('#ah-form input[name="q"]').placeholder = `Search ${scopeName()}`;
}

async function loadAH() {
  const seq = ++ah.seq;
  syncAHHash();
  const box = $('#ah-results');
  box.classList.add('loading');
  try {
    const view = ahView();
    const data = await api(view === 'items' ? 'ah' : 'ah/auctions', { ...ah.st, per: 50 });
    if (seq !== ah.seq || !box.isConnected) return;
    const table = !data.results.length ? ahEmpty() : view === 'items' ? itemsTable(data) : auctionsTable(data);
    const pager = ahPager(data);
    box.innerHTML = resultsHead(data, view) + table + (pager ? `<div class="results-foot">${pager}</div>` : '');
    bindResults(box, data, view);
  } catch (err) {
    if (seq === ah.seq && box.isConnected) box.innerHTML = `<div class="empty error">${esc(err.message)}</div>`;
  } finally {
    if (seq === ah.seq) box.classList.remove('loading');
  }
}

function ahEmpty() {
  const { st } = ah;
  if (st.q && st.class !== '') {
    return `<div class="empty">No “${esc(st.q)}” in ${esc(scopeName())}. `
      + '<button type="button" class="linkbtn" id="ah-all">Search all categories</button></div>';
  }
  return '<div class="empty">Nothing on this auction house matches these filters.</div>';
}

function ahSubline(r) {
  if (!r.known) return 'Not in Blizzard\'s item data yet';
  const variant = r.variant && r.variant !== 'battle pet' ? r.variant : '';
  return [r.subclass_name || r.class_name, r.slot, variant].filter(Boolean).join(' · ');
}

function ahPager(data) {
  const pages = Math.max(1, Math.ceil(data.total / data.per));
  if (pages <= 1) return '';
  return `<div class="pager small"><button type="button" data-page="${data.page - 1}"${data.page <= 1 ? ' disabled' : ''}>← Previous</button>`
    + `<span>Page ${fmtInt(data.page)} of ${fmtInt(pages)}</span>`
    + `<button type="button" data-page="${data.page + 1}"${data.page >= pages ? ' disabled' : ''}>Next →</button></div>`;
}

function resultsHead(data, view) {
  const { st } = ah;
  const noun = view === 'items' ? ['item', 'items'] : ['auction', 'auctions'];
  const toggle = `<div class="seg" role="group" aria-label="List">${Object.entries(AH_VIEWS)
    .map(([k, label]) => `<button type="button" data-view="${k}" aria-pressed="${k === view}">${label}</button>`).join('')}</div>`;
  const sort = `<label class="inline">Sort <select id="ah-sort">${AH_SORTS[view].map(([k, label]) => `<option value="${k}"${k === st.sort ? ' selected' : ''}>${label}</option>`).join('')}</select></label>`
    + `<button type="button" class="ghost" id="ah-dir" aria-label="Sort direction">${st.dir === 'asc' ? '▲ Ascending' : '▼ Descending'}</button>`;
  return `<div class="results-head ah-head"><span>${fmtInt(data.total)} ${data.total === 1 ? noun[0] : noun[1]}</span>${toggle}`
    + `<span class="spacer"></span>${sort}${ahPager(data)}</div>`;
}

function sortHeads(columns) {
  const { st } = ah;
  return columns.map(([key, label, cls, help]) => {
    const title = help ? ` title="${esc(help)}"` : '';
    if (!key) return `<th class="${cls}"${title}>${label}</th>`;
    const on = st.sort === key;
    const arrow = on ? (st.dir === 'asc' ? ' ▲' : ' ▼') : '';
    return `<th class="${cls}"${title} aria-sort="${on ? (st.dir === 'asc' ? 'ascending' : 'descending') : 'none'}"><button type="button" class="sort" data-sort="${key}">${label}${arrow}</button></th>`;
  }).join('');
}

function dealBadges(r) {
  return [
    r.deal ? `<span class="pill deal" title="${r.deal === 'gap' ? 'Far below the other listings' : 'Far below its regular price'}">deal</span>` : '',
    r.below_vendor ? `<span class="pill vendor" title="A vendor pays ${esc(moneyText(r.sell_price, false))} each">under vendor</span>` : '',
  ].join('');
}

function changeCell(r) {
  const badges = dealBadges(r);
  const change = r.change === null || r.change === undefined
    ? '<span class="muted">–</span>' : `<span class="${r.change < 0 ? 'down' : 'up'}">${pct(r.change)}</span>`;
  return `${change}${badges ? `<div class="badges">${badges}</div>` : ''}`;
}

// The item's icon with the stack size in its corner, as in the game.
function stackIcon(src, quality, count, size = 36) {
  const n = count > 1 ? `<span class="stack">${count}</span>` : '';  // no separator: "1000" fits the icon
  return `<span class="iconwrap">${icon(src, quality, size)}${n}</span>`;
}

function auctionsTable(data) {
  const { st } = ah;
  const head = sortHeads([['name', 'Item', ''], ['level', 'Lvl', 'num'], ['time', 'Time left', ''],
    ['price', 'Price per unit', 'num'], ['deal', 'vs regular', 'num']]);
  const rows = data.results.map((r) => {
    const href = `#/item/${r.item_id}?source=${st.source}&variant=${r.variant_id}`;
    const bid = r.bid_each !== null ? `<div class="bid"><span class="lbl">Bid</span>${coins(r.bid_each)}</div>` : '';
    const buyout = r.unit_price !== null
      ? `<div class="buyout"><span class="lbl">Buyout</span>${coins(r.unit_price)}</div>`
      : '<div class="muted">no buyout</div>';
    return `<tr class="link auc-row${r.deal ? ' hit' : ''}" data-href="${esc(href)}">
      <td><div class="itemcell"${tipAttr(r)}>${stackIcon(r.icon, r.quality, r.quantity)}<div class="meta">
        <a class="name ${qClass(r.quality)}" href="${esc(href)}">${esc(r.name)}</a>
        <div class="sub">${esc(ahSubline(r))}</div></div></div></td>
      <td class="num">${r.known ? Math.max(1, r.required_level || 0) : ''}</td>
      <td>${esc(r.time_left_label || '')}</td>
      <td class="num ppu">${bid}${buyout}</td>
      <td class="num">${changeCell(r)}</td>
    </tr>`;
  }).join('');
  return `<div class="table-scroll"><table class="grid ah-table"><thead><tr>${head}</tr></thead><tbody>${rows}</tbody></table></div>`;
}

function itemsTable(data) {
  const head = sortHeads([['name', 'Item', ''], ['level', 'Lvl', 'num'], ['ilvl', 'iLvl', 'num'], ['qty', 'Available', 'num'],
    ['price', 'Buyout each', 'num'], [null, 'Regular', 'num', HISTORY_HELP], ['sold', 'Sales (7 d)', 'num', SALE_HELP],
    ['deal', 'vs regular', 'num']]);
  const rows = data.results.map((r) => `<tr class="link ah-row" data-variant="${r.variant_id}" data-item="${r.item_id}">
      <td><div class="itemcell"${tipAttr(r)}>${icon(r.icon, r.quality)}<div class="meta">
        <button type="button" class="linkbtn name ${qClass(r.quality)}" aria-expanded="${ah.open.has(r.variant_id)}">${esc(r.name)}</button>
        <div class="sub">${esc(ahSubline(r))}</div></div></div></td>
      <td class="num">${r.required_level > 1 ? r.required_level : ''}</td>
      <td class="num">${r.item_level ?? ''}</td>
      <td class="num">${fmtInt(r.quantity)}<div class="sub">${fmtInt(r.auctions)} ${r.auctions === 1 ? 'auction' : 'auctions'}</div></td>
      <td class="num">${r.price !== null ? money(r.price) : '<span class="muted">bid only</span>'}${r.min_bid !== null ? `<div class="sub">bid ${money(r.min_bid)}</div>` : ''}</td>
      <td class="num">${regularCell(r)}</td>
      <td class="num">${salesCell(r)}</td>
      <td class="num">${changeCell(r)}</td>
    </tr>`).join('');
  return `<div class="table-scroll"><table class="grid ah-table"><thead><tr>${head}</tr></thead><tbody>${rows}</tbody></table></div>`;
}

function bindResults(box, data, view) {
  const setSort = (key, dir) => {
    Object.assign(ah.st, { sort: key, dir: dir || AH_DIR[key], page: 1 });
    loadAH();
  };
  $$('button.sort', box).forEach((b) => b.addEventListener('click', () => {
    const key = b.dataset.sort;
    setSort(key, ah.st.sort === key ? (ah.st.dir === 'asc' ? 'desc' : 'asc') : AH_DIR[key]);
  }));
  $('#ah-sort', box).addEventListener('change', (e) => setSort(e.target.value));
  $('#ah-dir', box).addEventListener('click', () => setSort(ah.st.sort, ah.st.dir === 'asc' ? 'desc' : 'asc'));
  $$('[data-page]', box).forEach((b) => b.addEventListener('click', () => {
    ah.st.page = Number(b.dataset.page);
    loadAH();
    $('#ah-results').scrollIntoView({ block: 'start' });
  }));
  $$('[data-view]', box).forEach((b) => b.addEventListener('click', () => {
    if (b.dataset.view === view) return;
    Object.assign(ah.st, { view: b.dataset.view === 'items' ? 'items' : '', page: 1 });
    fixSort();
    ah.open.clear();
    loadAH();
  }));
  const all = $('#ah-all', box);
  if (all) {
    all.addEventListener('click', () => {
      Object.assign(ah.st, { class: '', subclass: '', page: 1 });
      renderCategories();
      loadAH();
    });
  }
  if (view === 'items') {
    $$('tr.ah-row', box).forEach((tr) => {
      const row = data.results.find((r) => String(r.variant_id) === tr.dataset.variant);
      tr.addEventListener('click', () => toggleListings(tr, row));
      if (ah.open.has(row.variant_id)) toggleListings(tr, row, true);
    });
  } else {
    $$('tr.auc-row', box).forEach((tr) => tr.addEventListener('click', (e) => {
      if (!e.target.closest('a')) location.hash = tr.dataset.href;
    }));
  }
}

async function toggleListings(tr, row, forceOpen = false) {
  const next = tr.nextElementSibling;
  const button = tr.querySelector('.linkbtn');
  if (next && next.classList.contains('detail') && !forceOpen) {
    next.remove();
    ah.open.delete(row.variant_id);
    button.setAttribute('aria-expanded', 'false');
    return;
  }
  ah.open.add(row.variant_id);
  button.setAttribute('aria-expanded', 'true');
  const detail = document.createElement('tr');
  detail.className = 'detail';
  detail.innerHTML = `<td colspan="8"><div class="listings"><div class="sub">Loading auctions…</div></div></td>`;
  tr.after(detail);
  try {
    const data = await api('ah/listings', { source: ah.st.source, variant: row.variant_id });
    const history = `#/item/${row.item_id}?source=${ah.st.source}&variant=${row.variant_id}`;
    const lines = data.listings.map((l) => {
      const each = l.unit_price;
      const hit = data.cutoff && each !== null && each <= data.cutoff;
      const underVendor = row.sell_price && each !== null && each < row.sell_price;
      return `<tr class="${hit ? 'hit' : ''}"><td class="num">${fmtInt(l.quantity)}</td>`
        + `<td class="num">${l.bid ? coins(Math.ceil(l.bid / l.quantity)) : '<span class="muted">–</span>'}</td>`
        + `<td class="num">${each !== null ? coins(each) : '<span class="muted">no buyout</span>'}</td>`
        + `<td class="num">${l.buyout ? coins(l.buyout) : '<span class="muted">–</span>'}</td>`
        + `<td>${esc(l.time_left_label || '')}</td>`
        + `<td>${hit ? '<span class="pill deal">deal</span>' : ''}${underVendor ? '<span class="pill vendor">under vendor</span>' : ''}</td></tr>`;
    }).join('');
    detail.querySelector('.listings').innerHTML = `
      <div class="listings-head"><b>${fmtInt(data.listings.length)} ${data.listings.length === 1 ? 'auction' : 'auctions'}</b>
        ${data.cutoff ? `<span class="sub">a deal is at or below ${money(data.cutoff)} each</span>` : ''}
        ${row.sell_price ? `<span class="sub">vendor pays ${money(row.sell_price, false)} each</span>` : ''}
        <span class="spacer"></span><a href="${esc(history)}">Price history →</a>
        ${row.known ? `<a href="${esc(wowheadUrl(row.item_id))}" target="_blank" rel="noopener noreferrer">Wowhead ↗</a>` : ''}</div>
      <table class="grid compact"><thead><tr><th class="num">Stack</th><th class="num">Bid each</th><th class="num">Buyout each</th>
        <th class="num">Buyout total</th><th>Time left</th><th></th></tr></thead><tbody>${lines}</tbody></table>`;
    detail.querySelector('a[href^="#/item"]').addEventListener('click', (e) => e.stopPropagation());
  } catch (err) {
    detail.querySelector('.listings').innerHTML = `<div class="empty error small">${esc(err.message)}</div>`;
  }
}

// ------------------------------------------------------------------------------ addon

// The shopping list: deals picked here, cut to a budget, sent to the in-game addon in Data.lua.
const shop = { deals: [], picked: new Set(), source: '' };

async function renderAddon(params, seq) {
  const status = await getStatus();
  if (stale(seq)) return;
  if (!status.sources.length) {
    app.innerHTML = `<h1>In-game addon</h1><div class="panel empty">${emptyDeals(status)}</div>`;
    return;
  }
  shop.source = status.sources.some((s) => String(s.id) === params.source) ? params.source : String(status.sources[0].id);
  app.innerHTML = `
    <h1>In-game addon</h1>
    <p class="lede">The Itemdex addon buys your shopping list and prices your bags at the auction house. Blizzard only lets
      an addon buy or post when you click, so it's one click per auction. Addons can't reach the internet: you pick the
      list here and hand it to the addon as a file.</p>
    <div class="panel steps"><ol>
      <li><a href="/downloads/Itemdex.zip">Download the addon</a> and extract it into your WoW: Forever folder's
        <code>Interface\\AddOns</code>, so you end up with <code>Interface\\AddOns\\Itemdex</code>.</li>
      <li>Pick what to buy below, then <b>Download Data.lua</b>. Each item is bought at most at its deal price, and no
        more of it than sold there over the last week. The file also carries the average prices the addon sells by.
        Put it in <code>Interface\\AddOns\\Itemdex</code>, replacing the one there.</li>
      <li>In game, type <code>/reload</code>. The Itemdex window opens next to the auction house. Download a fresh
        Data.lua for new prices; the addon won't use one older than 29 days.</li>
    </ol></div>
    <h2 class="section-title">Shopping list</h2>
    <form class="filters" id="shop-form" autocomplete="off">
      <label class="field"><span>Auction house</span><select name="source">${houseOptions(status.sources, shop.source)}</select></label>
      ${textField('q', 'Name', '')}
      <label class="field"><span>Category</span><select name="cls"><option value="">All</option></select></label>
      <label class="field"><span>At least % off</span><input type="number" name="off" min="0" max="99" step="1" placeholder="any"></label>
      <label class="field"><span>Sort</span><select name="sort"><option value="profit">Est. profit</option>
        <option value="discount">Discount</option><option value="cost">Cost</option></select></label>
      <label class="field"><span>Budget (gold)</span><input type="number" name="budget" min="0" step="any" placeholder="no cap"></label>
    </form>
    <div class="panel" id="shop-list"><div class="empty">Loading deals…</div></div>
    <div class="shop-foot"><span id="shop-total"></span>
      <button type="button" class="primary" id="shop-download">Download Data.lua</button></div>
    <div class="sub" id="shop-error"></div>
    <h2 class="section-title">How the addon prices your bags</h2>
    <div class="panel rules">
      <p><b>Average price</b> is what the item sold for on that auction house over the last 7 days, when at least 5
        sold (sales are estimated from the snapshots). Otherwise it's the regular price: the median of the hourly
        market price (the average of the cheapest 15% listed) over the last 14 days, or the long-term average when
        there's no regular price yet. Each random suffix has its own.</p>
      <table class="grid compact"><thead><tr><th>On the auction house now</th><th>The addon</th></tr></thead><tbody>
        <tr><td>Nobody else is selling it</td><td>posts at 150% of average</td></tr>
        <tr><td>Someone sells at average or cheaper (up to 10% above average counts as average)</td><td>doesn't post</td></tr>
        <tr><td>Everyone else is more than 10% above average</td><td>posts 1 copper under the cheapest</td></tr>
        <tr><td>No average price yet</td><td>doesn't post</td></tr>
      </tbody></table>
      <p class="sub">It never posts below what a vendor pays, and your own auctions don't count as others. Change the
        numbers in game: <code>/itemdex high 150</code>, <code>/itemdex band 10</code>, <code>/itemdex undercut 1</code>,
        <code>/itemdex duration 24</code>.</p>
    </div>`;
  const form = $('#shop-form');
  form.source.addEventListener('change', () => loadShop());
  form.addEventListener('input', debounce((e) => { if (e.target.name !== 'source') drawShop(); }, 150));
  form.addEventListener('submit', (e) => e.preventDefault());
  $('#shop-download').addEventListener('click', downloadData);
  await loadShop();
}

async function loadShop() {
  const form = $('#shop-form');
  shop.source = form.source.value;
  history.replaceState(null, '', hashFor('addon', { source: shop.source }));
  const box = $('#shop-list');
  box.classList.add('loading');
  try {
    const data = await api('deals', { source: shop.source, sort: 'profit', limit: 1000 });
    if (!box.isConnected || form.source.value !== shop.source) return;
    shop.deals = data.deals.filter((d) => d.cut && d.deal_qty);
    shop.picked = new Set(shop.deals.map((d) => d.variant_id));
    const listed = new Set(shop.deals.map((d) => d.class_id));
    const classes = (await getClasses()).filter((c) => listed.has(c.id));  // the auction house's order and names
    if (!box.isConnected || form.source.value !== shop.source) return;
    form.cls.innerHTML = [['', 'All'], ...classes.map((c) => [c.id, c.name])].map(([v, t]) => `<option value="${esc(v)}">${esc(t)}</option>`).join('');
    drawShop();
  } catch (err) {
    box.innerHTML = `<div class="empty error">${esc(err.message)}</div>`;
  } finally {
    box.classList.remove('loading');
  }
}

const budgetCopper = () => Number(toCopper($('#shop-form').budget.value) || 0);

// The deals shown, in order, each with how many units fit the budget (first come, first served).
function shopPlan() {
  const form = $('#shop-form');
  const q = form.q.value.trim().toLowerCase();
  const off = (Number(form.off.value) || 0) / 100;
  const rows = shop.deals.filter((d) => (!q || d.name.toLowerCase().includes(q)) && (!form.cls.value || String(d.class_id) === form.cls.value)
    && (!off || (d.change !== null && -d.change >= off)));
  const order = { discount: (a, b) => a.change - b.change, cost: (a, b) => a.deal_cost - b.deal_cost };
  rows.sort(order[form.sort.value] || ((a, b) => (b.profit || 0) - (a.profit || 0)));
  let left = budgetCopper() || Infinity;
  for (const r of rows) {
    r.units = 0;
    r.spend = 0;
    if (!shop.picked.has(r.variant_id)) continue;
    const each = r.deal_cost / r.deal_qty;
    // no more than sold in a week (resell_qty): more would only sit on the auction house
    r.units = Math.min(r.deal_qty, r.resell_qty || 0, Math.floor(left / each));
    r.spend = Math.round(r.units * each);
    left -= r.spend;
  }
  return rows;
}

function drawShop() {
  const rows = shopPlan();
  const box = $('#shop-list');
  const planned = rows.filter((r) => r.units > 0);
  const units = planned.reduce((n, r) => n + r.units, 0);
  const cost = planned.reduce((n, r) => n + r.spend, 0);
  const profit = planned.reduce((n, r) => n + (r.profit || 0) * (r.units / r.resell_qty), 0);
  const budget = budgetCopper();
  $('#shop-total').innerHTML = planned.length
    ? `${fmtInt(planned.length)} ${planned.length === 1 ? 'item' : 'items'} · ${fmtInt(units)} units · ${money(cost)}`
      + `${budget ? ` of ${money(budget)}` : ''} · est. profit ${money(profit)}`
    : 'Nothing picked: the file will only carry prices for selling.';
  $('#shop-download').textContent = planned.length ? 'Download Data.lua' : 'Download Data.lua (prices only)';
  if (!rows.length) {
    box.innerHTML = `<div class="empty">${shop.deals.length ? 'No deals match these filters.' : 'No deals on this auction house right now.'}</div>`;
    return;
  }
  const body = rows.map((r) => {
    const picked = shop.picked.has(r.variant_id);
    const capped = r.units === r.resell_qty ? 'As many as sold there over the last week' : 'As many as your budget allows';
    const unitsCell = !picked ? fmtInt(r.deal_qty)
      : !r.resell_qty ? '<span class="pill" title="None seen selling this week: nothing to resell them to">not selling</span>'
        : r.units === 0 ? '<span class="pill">over budget</span>'
          : r.units < r.deal_qty ? `<span title="${capped}">${fmtInt(r.units)} of ${fmtInt(r.deal_qty)}</span>` : fmtInt(r.units);
    return `<tr class="${picked ? (r.units ? '' : 'over') : 'off'}">
      <td><input type="checkbox" data-pick="${r.variant_id}" aria-label="Buy ${esc(r.name)}"${picked ? ' checked' : ''}></td>
      <td><div class="itemcell"${tipAttr(r)}>${icon(r.icon, r.quality)}<div class="meta">
        <a class="name ${qClass(r.quality)}" href="${esc(itemHref(r))}">${esc(r.name)}</a>
        <div class="sub">${esc([r.subclass_name || r.class_name, r.signal === 'gap' ? 'far below other listings' : 'far below its regular price'].filter(Boolean).join(' · '))}</div></div></div></td>
      <td class="num">${money(Math.floor(r.cut), false)}</td>
      <td class="num">${unitsCell}</td>
      <td class="num">${money(picked ? r.spend : r.deal_cost)}</td>
      <td class="num">${money(r.profit)}</td>
      <td class="num">${salesCell(r)}</td>
      <td class="num">${changeCell(r)}</td></tr>`;
  }).join('');
  box.innerHTML = `<div class="results-head ah-head"><span>${fmtInt(rows.length)} deals · ${fmtInt(rows.filter((r) => shop.picked.has(r.variant_id)).length)} picked</span>
      <button type="button" class="ghost" data-all="1">Pick all</button><button type="button" class="ghost" data-all="0">Pick none</button></div>
    <div class="table-scroll"><table class="grid shop"><thead><tr><th></th><th>Item</th><th class="num">Buy up to (each)</th>
      <th class="num">Units</th><th class="num">Cost</th><th class="num">Est. profit</th><th class="num" title="${SALE_HELP}">Sales (7 d)</th>
      <th class="num">vs regular</th></tr></thead>
      <tbody>${body}</tbody></table></div>`;
  $$('[data-pick]', box).forEach((c) => c.addEventListener('change', () => {
    if (c.checked) shop.picked.add(Number(c.dataset.pick)); else shop.picked.delete(Number(c.dataset.pick));
    drawShop();
  }));
  $$('[data-all]', box).forEach((b) => b.addEventListener('click', () => {
    for (const r of rows) {
      if (b.dataset.all === '1') shop.picked.add(r.variant_id); else shop.picked.delete(r.variant_id);
    }
    drawShop();
  }));
}

async function downloadData() {
  const items = shopPlan().filter((r) => r.units > 0).map((r) => ({ variant_id: r.variant_id, max: Math.floor(r.cut), units: r.units }));
  const error = $('#shop-error');
  error.textContent = '';
  try {
    const res = await fetch('/api/addon/data', {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ source: shop.source, budget: budgetCopper(), items }),
    });
    if (!res.ok) throw new Error((await res.json().catch(() => ({}))).error || res.statusText);
    const link = document.createElement('a');
    link.href = URL.createObjectURL(await res.blob());
    link.download = 'Data.lua';
    document.body.appendChild(link);
    link.click();
    link.remove();
    setTimeout(() => URL.revokeObjectURL(link.href), 2000);
  } catch (err) {
    error.textContent = `Couldn't make the file: ${err.message}`;
  }
}

// ------------------------------------------------------------------------------ itemdex

async function renderDex(params, seq) {
  const classes = await getClasses();
  if (stale(seq)) return;
  app.innerHTML = `
    <h1>Itemdex</h1>
    <p class="lede" id="dex-lede">Every item we know about, with its lowest current price.</p>
    <form class="filters" id="dexform" autocomplete="off">
      ${textField('q', 'Name or item ID', params.q ?? '', 'wide')}
      ${selectField('class', 'Category', [['', 'All'], ...classes.map((c) => [c.id, `${c.name} (${fmtInt(c.n)})`])], params.class ?? '')}
      ${selectField('sort', 'Sort by', [['relevance', 'On the AH first, A–Z'], ['price', 'Highest price'], ['ilvl', 'Item level'], ['id', 'Item ID']], params.sort ?? 'relevance')}
      <label class="field check"><input type="checkbox" name="listed" value="1"${params.listed === '1' ? ' checked' : ''}><span>Only items on the AH now</span></label>
    </form>
    <div id="dex"></div>`;
  const form = $('#dexform');
  const reload = debounce(() => loadDex(form, 1), 250);
  form.addEventListener('input', reload);
  form.addEventListener('submit', (e) => { e.preventDefault(); reload(); });
  await loadDex(form, Number(params.page) || 1);
}

let dexSeq = 0;
async function loadDex(form, page) {
  const seq = ++dexSeq;
  const fd = Object.fromEntries(new FormData(form));
  history.replaceState(null, '', hashFor('dex', { ...fd, page: page > 1 ? page : '' }));
  const box = $('#dex');
  box.classList.add('loading');
  try {
    const data = await api('items', { ...fd, page, per: 48 });
    if (seq !== dexSeq || !box.isConnected) return;
    const pages = Math.max(1, Math.ceil(data.total / data.per));
    $('#dex-lede').textContent = `${fmtInt(data.total)} ${data.total === 1 ? 'item' : 'items'}${fd.q ? ` matching “${fd.q}”` : ''}.`;
    if (!data.items.length) {
      box.innerHTML = '<div class="panel empty">No items match. The itemdex fills in as items show up on the auction house; '
        + 'run <code>python dex.py items --all</code> to load every item in the game.</div>';
      return;
    }
    const pager = pages > 1
      ? `<div class="pager"><button type="button" data-page="${page - 1}"${page <= 1 ? ' disabled' : ''}>← Previous</button>`
        + `<span>Page ${fmtInt(page)} of ${fmtInt(pages)}</span>`
        + `<button type="button" data-page="${page + 1}"${page >= pages ? ' disabled' : ''}>Next →</button></div>`
      : '';
    box.innerHTML = `<div class="cards">${data.items.map(card).join('')}</div>${pager}`;
    $$('[data-page]', box).forEach((b) => b.addEventListener('click', () => {
      loadDex(form, Number(b.dataset.page));
      window.scrollTo({ top: 0 });
    }));
  } catch (err) {
    if (seq === dexSeq) box.innerHTML = `<div class="panel empty error">${esc(err.message)}</div>`;
  } finally {
    if (seq === dexSeq) box.classList.remove('loading');
  }
}

function card(it) {
  const detail = [it.subclass_name || it.class_name, it.item_level ? `ilvl ${it.item_level}` : ''].filter(Boolean).join(' · ');
  return `<a class="card" href="#/item/${it.id}"${tipAttr({ item_id: it.id })}>
    ${icon(it.icon, it.quality, 40)}
    <div class="meta"><span class="name ${qClass(it.quality)}">${esc(it.name || `Item #${it.id}`)}</span>
      <div class="sub">${esc(detail || (it.name ? '' : 'details not loaded yet'))}</div></div>
    <div class="price">${it.min_price !== null && it.min_price !== undefined ? money(it.min_price) : '<span class="sub">not listed</span>'}</div>
  </a>`;
}

// ------------------------------------------------------------------------------ item page

const RANGES = [['1d', '24h', 1], ['7d', '7 days', 7], ['30d', '30 days', 30], ['all', 'All', 0]];

function marketLabel(m) {
  const variant = [m.suffix, m.variant === 'battle pet' ? m.name : m.variant].filter(Boolean).join(' · ');
  return `${m.source}${variant ? ` · ${variant}` : ''}${m.listed ? '' : ' (not listed now)'}`;
}

async function renderItem(id, params, seq) {
  const [data, status] = await Promise.all([api('item', { id }), getStatus()]);
  if (stale(seq)) return;
  const { item, markets } = data;
  const title = item.name || `Item #${item.id}`;
  document.title = `${title} · Itemdex`;
  let market = markets.find((m) => String(m.source_id) === params.source && String(m.variant_id) === params.variant) || markets[0];
  let range = RANGES.some(([r]) => r === params.range) ? params.range : '7d';
  const facts = [
    QUALITY[item.quality], item.class_name, item.subclass_name,
    item.item_level ? `Item level ${item.item_level}` : '', item.required_level > 1 ? `Requires level ${item.required_level}` : '',
  ].filter(Boolean);
  const marketControl = markets.length > 1
    ? selectField('market', 'Market', markets.map((m, i) => [i, marketLabel(m)]), markets.indexOf(market))
    : `<div class="field"><span>Market</span><div style="padding:6px 0">${esc(market ? marketLabel(market) : '')}</div></div>`;
  app.innerHTML = `
    <div class="crumbs"><a href="#/dex">Itemdex</a> / ${esc(title)}</div>
    <div class="item-head">
      <span id="head-icon">${icon(market ? market.icon : item.icon, item.quality, 64)}</span>
      <div>
        <h1 class="${qClass(item.quality)}" id="head-name">${esc(market ? market.name : title)}</h1>
        <div class="sub">${esc(facts.join(' · ') || 'Details not loaded yet')}${item.sell_price ? ` · sells to a vendor for ${money(item.sell_price, false)}` : ''}</div>
        <div class="sub">Item ${item.id} · <a href="${esc(wowheadUrl(item.id))}" target="_blank" rel="noopener noreferrer">Wowhead ↗</a></div>
      </div>
    </div>
    ${markets.length ? `
      <div class="filters">
        ${marketControl}
        <div class="field"><span>Range</span><div class="seg" role="group" aria-label="Chart range">${RANGES.map(([r, label]) => `<button type="button" data-range="${r}" aria-pressed="${r === range}">${label}</button>`).join('')}</div></div>
      </div>
      <div id="tiles" class="tiles"></div>
      <div class="panel"><div class="chart" id="chart"></div>
        <details class="tableview"><summary>Show the chart as a table</summary><div id="table"></div></details></div>
      <div class="two-col" style="margin-top:16px">
        <div class="panel"><div class="section-head"><h2>Cheapest listings now</h2><span class="sub" id="cutoff-note"></span></div><div id="ladder"></div></div>
        <div class="panel"><div class="section-head"><h2>Flagged deals</h2><span class="sub">in this range</span></div><div id="flagged"></div></div>
      </div>` : '<div class="panel empty">This item hasn\'t been seen on the auction house yet.</div>'}`;
  if (!markets.length) return;
  const select = $('select[name="market"]');
  if (select) {
    select.addEventListener('change', () => {
      market = markets[Number(select.value)];
      $('#head-icon').innerHTML = icon(market.icon || item.icon, item.quality, 64);
      $('#head-name').textContent = market.name;  // with its random suffix or pet name
      loadMarket(item, market, range);
    });
  }
  $$('[data-range]').forEach((b) => b.addEventListener('click', () => {
    range = b.dataset.range;
    $$('[data-range]').forEach((x) => x.setAttribute('aria-pressed', String(x === b)));
    loadMarket(item, market, range);
  }));
  await loadMarket(item, market, range);
}

let marketSeq = 0;
async function loadMarket(item, m, range) {
  const seq = ++marketSeq;
  history.replaceState(null, '', hashFor(`item/${item.id}`, { source: m.source_id, variant: m.variant_id, range }));
  const chartEl = $('#chart');
  chartEl.classList.add('loading');
  try {
    const days = RANGES.find(([r]) => r === range)[2];
    const h = await api('history', { source: m.source_id, variant: m.variant_id, days });
    if (seq !== marketSeq || !chartEl.isConnected) return;
    renderTiles(m, h);
    drawChart(chartEl, h);
    renderTable(h);
    renderLadder(h);
    renderFlagged(h);
  } catch (err) {
    if (seq === marketSeq && chartEl.isConnected) chartEl.innerHTML = `<div class="empty error">${esc(err.message)}</div>`;
  } finally {
    if (seq === marketSeq) chartEl.classList.remove('loading');
  }
}

const SALE_HELP = 'Estimated from auctions that are gone (or smaller) at the next hourly snapshot. Cancels can look like sales.';
const HISTORY_HELP = 'How many hourly snapshots the item was listed in over the last 14 days: the more, the firmer its regular price.';

// How much there is to go on: hourly snapshots the item was listed in, as hours or days.
function historyText(seen) {
  const n = seen || 0;
  return n >= 48 ? `${(n / 24).toFixed(n >= 240 ? 0 : 1)} d of data` : `${n} h of data`;
}

const UNPROVEN_HELP = 'Not used for deals yet: one or two listings at a time and no sales near this price this week, so it may be an asking price nobody pays.';

// The regular price, and under it how much history it stands on. A price taken from the other
// listings has under a day of history by definition, so it says that instead; one that isn't
// proven yet says so, since no deals come from it.
function regularCell(r) {
  const unproven = r.normal && r.ref_kind !== 'listings' && r.proven === false;
  const sub = r.normal && r.ref_kind === 'listings' ? 'vs other listings' : unproven ? 'unproven' : (r.seen ? historyText(r.seen) : '');
  const help = unproven ? UNPROVEN_HELP : r.seen ? `Listed in ${fmtInt(r.seen)} hourly snapshots over the last 14 days` : '';
  return `${money(r.normal)}${sub ? `<div class="sub"${help ? ` title="${esc(help)}"` : ''}>${sub}</div>` : ''}`;
}

function soldText(perDay) {
  if (perDay === 0) return '0';
  return perDay < 10 ? perDay.toFixed(1) : fmtInt(Math.round(perDay));
}

// Sold per day, and under it the average price they sold at.
function salesCell(r) {
  if (r.sold_day === null || r.sold_day === undefined) return '<span class="muted" title="Needs two snapshots an hour apart">–</span>';
  return `<span title="${fmtInt(r.sold7 || 0)} sold over the last 7 days (estimated)">${soldText(r.sold_day)} / day</span>`
    + `${r.sale_price ? `<div class="sub">avg ${money(r.sale_price)}</div>` : ''}`;
}

function salesTile(c) {
  if (c.sold_day === null || c.sold_day === undefined) {
    return tile('Sold (est.)', '<span class="muted">watching…</span>', 'needs two snapshots an hour apart', SALE_HELP);
  }
  return tile('Sold (est.)', `${soldText(c.sold_day)} <span class="sub">/ day</span>`,
    c.sale_price ? `avg sale ${money(c.sale_price)} · last 7 days` : 'none seen sold this week', SALE_HELP);
}

function tile(label, value, note = '', title = '') {
  return `<div class="tile"${title ? ` title="${esc(title)}"` : ''}><div class="label">${esc(label)}</div><div class="value">${value}</div>${note ? `<div class="note">${note}</div>` : ''}</div>`;
}

// One number per item, recalculated daily: Blizzard's API terms don't allow keeping dated prices past 30 days.
function longTermTile(h, lowest) {
  if (!h.longterm_half_life) return '';
  const lt = h.longterm;
  if (!lt) return tile('Long-term average', '<span class="muted">building…</span>', 'starts after a full day of prices');
  const vs = lowest ? ` · lowest now <span class="${lowest < lt.price ? 'down' : 'up'}">${pct(lowest / lt.price - 1)}</span>` : '';
  return tile('Long-term average', money(lt.price), `${fmtInt(lt.days)} ${lt.days === 1 ? 'day' : 'days'}${vs}`,
    `Average of the daily prices since tracking began. Recent days count more: a day counts half as much after ${h.longterm_half_life} days.`);
}

function renderTiles(m, h) {
  const c = h.current;
  const box = $('#tiles');
  if (!c) {
    box.innerHTML = tile('Lowest when last seen', money(m.min_price), esc(`not listed now · last seen ${ago(m.taken_at)}`))
      + tile('Market when last seen', money(m.market), 'average of the cheapest 15%') + longTermTile(h, null);
    return;
  }
  const change = c.normal ? c.min_price / c.normal - 1 : null;
  const swing = c.spread ? Math.exp(c.spread) - 1 : null;
  box.innerHTML = [
    tile('Lowest now', money(c.min_price), change === null ? '' : `<span class="${change < 0 ? 'down' : 'up'}">${pct(change)}</span> vs regular`),
    tile('Regular price', c.normal ? money(c.normal) : '<span class="muted">building…</span>',
      !c.normal ? `needs ${h.min_samples} hourly snapshots`
        : `median of ${fmtInt(c.samples)} hourly snapshots${c.proven ? '' : ' · unproven, so no deals'}`,
      c.normal && !c.proven ? UNPROVEN_HELP : ''),
    longTermTile(h, c.min_price),
    salesTile(c),
    tile('Deviation', c.z === null ? '<span class="muted">–</span>' : sigma(c.z), swing ? `1σ is about ±${(swing * 100).toFixed(0)}% for this item` : ''),
    tile('Market', money(c.market), 'average of the cheapest 15%'),
    tile('Listed', `${fmtInt(c.quantity)} <span class="sub">units</span>`, `${fmtInt(c.auctions)} auctions · ${esc(ago(c.taken_at))}`),
  ].join('');
}

function renderTable(h) {
  const c = h.current;
  const lt = h.longterm;
  const notes = [
    c && c.normal ? `Regular price ${money(c.normal)}, normal range (±2σ) ${money(c.normal * Math.exp(-2 * c.spread))} to ${money(c.normal * Math.exp(2 * c.spread))}.` : '',
    lt ? `Long-term average ${money(lt.price)} over ${fmtInt(lt.days)} ${lt.days === 1 ? 'day' : 'days'}.` : '',
  ].filter(Boolean).join(' ');
  const ref = notes ? `<div class="sub" style="padding:10px 16px">${notes}</div>` : '';
  const rows = [...h.points].reverse().map((p) => `<tr><td>${esc(p.daily ? `${fmtTime(p.t, false)} (daily average)` : fmtTime(p.t))}</td>`
    + `<td class="num">${money(p.min)}</td><td class="num">${money(p.market)}</td><td class="num">${fmtInt(p.qty)}</td></tr>`).join('');
  $('#table').innerHTML = rows
    ? `${ref}<div class="table-scroll"><table class="grid"><thead><tr><th>Snapshot</th><th class="num">Lowest</th><th class="num">Market</th><th class="num">Units listed</th></tr></thead><tbody>${rows}</tbody></table></div>`
    : '<div class="empty small">No data in this range.</div>';
}

function renderLadder(h) {
  $('#cutoff-note').innerHTML = h.cutoff ? `deal cutoff ${money(h.cutoff)}` : '';
  const box = $('#ladder');
  if (!h.ladder.length) {
    box.innerHTML = '<div class="empty small">Not listed right now.</div>';
    return;
  }
  const rows = h.ladder.map((l) => {
    const hit = h.cutoff && l.price <= h.cutoff;
    return `<tr class="${hit ? 'hit' : ''}"><td class="num">${coins(l.price)}</td><td class="num">${fmtInt(l.quantity)}</td>`
      + `<td class="num">${fmtInt(l.auctions)}</td><td>${hit ? '<span class="pill deal">deal</span>' : ''}</td></tr>`;
  }).join('');
  box.innerHTML = `<div class="table-scroll"><table class="grid"><thead><tr><th class="num">Price each</th><th class="num">Units</th><th class="num">Auctions</th><th></th></tr></thead><tbody>${rows}</tbody></table></div>`;
}

function renderFlagged(h) {
  const box = $('#flagged');
  if (!h.deals.length) {
    box.innerHTML = '<div class="empty small">Nothing flagged in this range.</div>';
    return;
  }
  const rows = [...h.deals].reverse().map((d) => {
    const ref = d.normal || d.gap_ref;
    const dev = d.z === null || d.z === undefined ? '<span class="pill">gap</span>' : sigma(d.z);
    return `<tr><td>${esc(fmtTime(d.t))}</td><td class="num">${money(d.price)}</td><td class="num down">${ref ? pct(d.price / ref - 1) : '–'}</td>`
      + `<td class="num">${dev}</td><td class="num">${fmtInt(d.deal_qty)}</td></tr>`;
  }).join('');
  box.innerHTML = `<div class="table-scroll"><table class="grid"><thead><tr><th>When</th><th class="num">Price</th><th class="num">vs regular</th><th class="num">Deviation</th><th class="num">Units</th></tr></thead><tbody>${rows}</tbody></table></div>`;
}

// ------------------------------------------------------------------------------ price chart (SVG)

const SVG_NS = 'http://www.w3.org/2000/svg';
function svgEl(tag, attrs, parent) {
  const node = document.createElementNS(SVG_NS, tag);
  for (const [k, v] of Object.entries(attrs || {})) node.setAttribute(k, v);
  if (parent) parent.appendChild(node);
  return node;
}

function niceStep(span, count) {
  const raw = span / Math.max(1, count);
  const mag = 10 ** Math.floor(Math.log10(raw));
  const norm = raw / mag;
  return (norm < 1.5 ? 1 : norm < 3 ? 2 : norm < 7 ? 5 : 10) * mag;
}

function linearTicks(lo, hi, count) {
  const step = niceStep(hi - lo, count);
  const out = [];
  for (let v = Math.ceil(lo / step) * step; v <= hi + step * 1e-9; v += step) out.push(v);
  return out;
}

function logTicks(lo, hi) {
  const out = [];
  for (let e = Math.floor(Math.log10(lo)); e <= Math.ceil(Math.log10(hi)); e += 1) {
    for (const k of [1, 2, 5]) {
      const v = k * 10 ** e;
      if (v >= lo && v <= hi) out.push(v);
    }
  }
  if (out.length > 7) return out.filter((v) => Math.abs(Math.log10(v) - Math.round(Math.log10(v))) < 1e-9);
  return out.length >= 3 ? out : linearTicks(lo, hi, 4);
}

function timeTicks(t0, t1, maxTicks) {
  const H = 3600;
  const D = 86400;
  const steps = [H, 2 * H, 3 * H, 6 * H, 12 * H, D, 2 * D, 7 * D, 14 * D, 30 * D, 91 * D];
  const step = steps.find((s) => (t1 - t0) / s <= maxTicks) || 182 * D;
  const ticks = [];
  if (step < D) {
    const every = step / H;
    for (let t = Math.ceil(t0 / H) * H; t <= t1; t += H) {
      if (new Date(t * 1000).getHours() % every === 0) ticks.push(t);
    }
  } else {
    const every = step / D;
    const d = new Date(t0 * 1000);
    d.setHours(0, 0, 0, 0);
    if (d.getTime() / 1000 < t0) d.setDate(d.getDate() + 1);
    for (let n = 0; d.getTime() / 1000 <= t1; n += 1) {
      if (n % every === 0) ticks.push(d.getTime() / 1000);
      d.setDate(d.getDate() + 1);
    }
  }
  return { ticks, step };
}

function tickLabel(t, step) {
  const d = new Date(t * 1000);
  if (step < 86400 && (d.getHours() !== 0 || d.getMinutes() !== 0)) {
    return d.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
  }
  return d.toLocaleDateString([], { month: 'short', day: 'numeric' });
}

function linePath(points, key, xs, ys) {
  let d = '';
  let prev = null;
  for (const p of points) {
    const v = p[key];
    if (!(v > 0)) {
      prev = null;
      continue;
    }
    const limit = p.daily || (prev && prev.daily) ? 2.5 * 86400 : 4 * 3600;  // break the line across gaps
    const x = xs(p.t).toFixed(1);
    const y = ys(v).toFixed(1);
    d += prev && p.t - prev.t <= limit ? `L${x},${y}` : `M${x},${y}l0,0`;
    prev = p;
  }
  return d;
}

function drawChart(el, h) {
  el._history = h;
  const points = h.points.filter((p) => p.min > 0 && p.market > 0);
  el.innerHTML = '';
  if (!points.length) {
    el.innerHTML = '<div class="empty">No price history in this range yet.</div>';
    return;
  }
  const c = h.current;
  const normal = c && c.normal ? c.normal : null;
  const spread = normal ? c.spread : 0;
  const deals = h.deals.filter((d) => d.price > 0);

  const legend = document.createElement('div');
  legend.className = 'legend';
  legend.innerHTML = [
    '<span><span class="key line" style="background:var(--series-1)"></span>Market (cheapest 15%)</span>',
    '<span><span class="key line" style="background:var(--series-2)"></span>Lowest listing</span>',
    deals.length ? '<span><span class="key dot" style="background:var(--series-3)"></span>Flagged deal</span>' : '',
    normal ? '<span><span class="key dash"></span>Regular price</span>' : '',
    normal ? '<span><span class="key band"></span>Normal range (±2σ)</span>' : '',
  ].join('');
  el.appendChild(legend);

  const W = Math.max(320, Math.round(el.clientWidth - 24));
  const H = 300;
  const m = { l: 70, r: normal ? 100 : 16, t: 10, b: 28 };

  const values = [];
  for (const p of points) values.push(p.min, p.market);
  for (const d of deals) values.push(d.price);
  if (normal) values.push(normal * Math.exp(-2 * spread), normal * Math.exp(2 * spread));
  let lo = Math.min(...values);
  let hi = Math.max(...values);
  const useLog = hi / lo > 6;
  if (useLog) {
    lo /= 1.15;
    hi *= 1.15;
  } else {
    const pad = (hi - lo) * 0.08 || hi * 0.05 || 1;
    lo = Math.max(0, lo - pad);
    hi += pad;
  }
  const f = useLog ? Math.log : (v) => v;
  const ys = (v) => m.t + (1 - (f(v) - f(lo)) / (f(hi) - f(lo))) * (H - m.t - m.b);
  let t0 = points[0].t;
  let t1 = points[points.length - 1].t;
  for (const d of deals) {
    t0 = Math.min(t0, d.t);
    t1 = Math.max(t1, d.t);
  }
  if (t1 - t0 < 3600) {
    t0 -= 1800;
    t1 += 1800;
  }
  const xs = (t) => m.l + ((t - t0) / (t1 - t0)) * (W - m.l - m.r);

  const root = svgEl('svg', {
    viewBox: `0 0 ${W} ${H}`, width: W, height: H, role: 'img', tabindex: '0',
    'aria-label': `Price history, ${points.length} snapshots. Arrow keys step through the values.`,
  });
  el.appendChild(root);

  // grid and axes (hairline, recessive)
  for (const v of useLog ? logTicks(lo, hi) : linearTicks(lo, hi, 5)) {
    const y = ys(v);
    svgEl('line', { x1: m.l, x2: W - m.r, y1: y, y2: y, stroke: 'var(--line)', 'stroke-width': 1 }, root);
    svgEl('text', { x: m.l - 8, y: y + 4, 'text-anchor': 'end' }, root).textContent = moneyText(v);
  }
  svgEl('line', { x1: m.l, x2: W - m.r, y1: H - m.b + 0.5, y2: H - m.b + 0.5, stroke: 'var(--axis)', 'stroke-width': 1 }, root);
  const { ticks, step } = timeTicks(t0, t1, Math.max(2, Math.floor((W - m.l - m.r) / 90)));
  for (const t of ticks) {
    const x = xs(t);
    svgEl('line', { x1: x, x2: x, y1: H - m.b, y2: H - m.b + 4, stroke: 'var(--axis)', 'stroke-width': 1 }, root);
    svgEl('text', { x, y: H - m.b + 18, 'text-anchor': 'middle' }, root).textContent = tickLabel(t, step);
  }

  // regular price: normal-range wash, then a dashed reference line that ends in its name and number
  if (normal) {
    const top = ys(normal * Math.exp(2 * spread));
    const bottom = ys(normal * Math.exp(-2 * spread));
    svgEl('rect', { x: m.l, y: top, width: W - m.l - m.r, height: Math.max(0, bottom - top), fill: 'rgba(154,163,173,0.10)' }, root);
    const y = ys(normal);
    svgEl('line', { x1: m.l, x2: W - m.r, y1: y, y2: y, stroke: 'var(--text-2)', 'stroke-width': 1.5, 'stroke-dasharray': '6 4' }, root);
    svgEl('text', { x: W - m.r + 8, y: y - 3 }, root).textContent = 'Regular';
    svgEl('text', { x: W - m.r + 8, y: y + 11 }, root).textContent = moneyText(normal);
  }

  // the two series, then flagged deals on top
  const lineAttrs = { fill: 'none', 'stroke-width': 2, 'stroke-linejoin': 'round', 'stroke-linecap': 'round' };
  svgEl('path', { ...lineAttrs, d: linePath(points, 'market', xs, ys), stroke: 'var(--series-1)' }, root);
  svgEl('path', { ...lineAttrs, d: linePath(points, 'min', xs, ys), stroke: 'var(--series-2)' }, root);
  for (const d of deals) {
    svgEl('circle', { cx: xs(d.t), cy: ys(d.price), r: 4.5, fill: 'var(--series-3)', stroke: 'var(--surface)', 'stroke-width': 2 }, root);
  }

  // hover layer: crosshair snaps to the nearest snapshot; one tooltip lists every series
  const cross = svgEl('line', { y1: m.t, y2: H - m.b, stroke: 'var(--text-2)', 'stroke-width': 1, opacity: 0.6, visibility: 'hidden' }, root);
  const dotMarket = svgEl('circle', { r: 4.5, fill: 'var(--series-1)', stroke: 'var(--surface)', 'stroke-width': 2, visibility: 'hidden' }, root);
  const dotLow = svgEl('circle', { r: 4.5, fill: 'var(--series-2)', stroke: 'var(--surface)', 'stroke-width': 2, visibility: 'hidden' }, root);
  const hit = svgEl('rect', { x: m.l - 6, y: 0, width: W - m.l - m.r + 12, height: H, fill: 'transparent' }, root);
  const tip = document.createElement('div');
  tip.className = 'tooltip';
  tip.hidden = true;
  el.appendChild(tip);
  const dealAt = new Map(deals.map((d) => [d.t, d]));
  let index = -1;

  const show = (i) => {
    index = Math.max(0, Math.min(points.length - 1, i));
    const p = points[index];
    const x = xs(p.t);
    for (const [node, v] of [[dotMarket, p.market], [dotLow, p.min]]) {
      node.setAttribute('cx', x);
      node.setAttribute('cy', ys(v));
      node.setAttribute('visibility', 'visible');
    }
    cross.setAttribute('x1', x);
    cross.setAttribute('x2', x);
    cross.setAttribute('visibility', 'visible');
    const deal = dealAt.get(p.t);
    tip.innerHTML = `<div class="t">${esc(p.daily ? `${fmtTime(p.t, false)} (daily average)` : fmtTime(p.t))}</div>
      <div class="row"><span class="key line" style="background:var(--series-2)"></span><b>${esc(moneyText(p.min))}</b><span>lowest</span></div>
      <div class="row"><span class="key line" style="background:var(--series-1)"></span><b>${esc(moneyText(p.market))}</b><span>market</span></div>
      ${deal ? `<div class="row"><span class="key dot" style="background:var(--series-3)"></span><b>${esc(moneyText(deal.price))}</b><span>flagged deal</span></div>` : ''}
      <div class="row"><span class="key line"></span><b>${fmtInt(p.qty)}</b><span>units listed</span></div>`;
    tip.hidden = false;
    const box = root.getBoundingClientRect();
    const host = el.getBoundingClientRect();
    const scale = box.width / W;
    const px = box.left - host.left + x * scale;
    let left = px + 14;
    if (left + tip.offsetWidth > el.clientWidth - 4) left = px - 14 - tip.offsetWidth;
    tip.style.left = `${Math.max(4, left)}px`;
    tip.style.top = `${box.top - host.top + m.t * scale + 4}px`;
  };
  const hide = () => {
    tip.hidden = true;
    for (const node of [cross, dotMarket, dotLow]) node.setAttribute('visibility', 'hidden');
  };
  const nearest = (t) => {
    let a = 0;
    let b = points.length - 1;
    while (b - a > 1) {
      const mid = (a + b) >> 1;
      if (points[mid].t < t) a = mid;
      else b = mid;
    }
    return Math.abs(points[a].t - t) <= Math.abs(points[b].t - t) ? a : b;
  };
  hit.addEventListener('pointermove', (e) => {
    const box = root.getBoundingClientRect();
    const x = ((e.clientX - box.left) / box.width) * W;
    show(nearest(t0 + ((x - m.l) / (W - m.l - m.r)) * (t1 - t0)));
  });
  hit.addEventListener('pointerleave', hide);
  root.addEventListener('focus', () => show(index < 0 ? points.length - 1 : index));
  root.addEventListener('blur', hide);
  root.addEventListener('keydown', (e) => {
    if (e.key === 'Escape') return hide();
    const moves = { ArrowLeft: index - 1, ArrowRight: index + 1, Home: 0, End: points.length - 1 };
    if (!(e.key in moves)) return undefined;
    e.preventDefault();
    return show(moves[e.key]);
  });
}

// ------------------------------------------------------------------------------ boot

$('#search').addEventListener('submit', (e) => {
  e.preventDefault();
  location.hash = hashFor('dex', { q: $('#search-input').value.trim() });
});
window.addEventListener('hashchange', render);
$('#check-now').addEventListener('click', checkNow);
window.addEventListener('resize', debounce(() => {
  const el = $('#chart');
  if (el && el._history) drawChart(el, el._history);
}, 150));
if (!location.hash) history.replaceState(null, '', '#/ah');
refreshStatus();
setInterval(refreshStatus, 60_000);
render();
