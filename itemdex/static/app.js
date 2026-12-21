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
    else if (view === 'bags') await renderBags(params, seq);
    else if (view === 'lab') await renderLab(params, seq);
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
    <p><b>Buyouts only.</b> Every price here, hourly or long-term, is a buyout per unit. Auctions with no buyout, which you can only bid on, never count: not toward the cheapest, the regular price, the deals or the sales.</p>
    <p><b>Sales (7 d)</b>, units sold per day and what they usually sold for (the middle sale, so one odd price can't move it), are estimates: an auction that's gone at the next hourly snapshot (or a stack with fewer units) counts as sold, unless it could have run out or a cheaper one was still there, which means it was cancelled. Blizzard's data doesn't say what sold, so a cancel at the bottom of the list still counts.</p>
    <p><b>"10 d of data"</b> under a regular price is how many hourly snapshots the item was listed in over the last 14 days: the more, the firmer the price.</p>
    <p><b>Est. profit</b> is (resale price − auction house cut − deal price) for the cheapest units under the deal cutoff, but no more of them than sold over the last week: units nobody buys aren't profit. The resale price is the usual sale price when at least 5 sold over the last 7 days; with fewer sales, the regular price or what they sold for, whichever is lower. Snapshots are about an hour old, so a deal may already be gone.</p>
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
  // the count is items for sale, not auctions: one item can have many auctions
  const button = (cls, sub, slot, name, n, current, extra = '') => `<button type="button" class="cat${extra}" `
    + `data-class="${cls}" data-subclass="${sub}" data-slot="${slot}" aria-current="${current}" `
    + `title="${fmtInt(n)} different ${n === 1 ? 'item' : 'items'} for sale (each can have many auctions)">`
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
  // every auction: say how many items they are too, as the category counts do ("Soul Bag 3": 3 items)
  const items = view === 'auctions' && Number.isFinite(data.items)
    ? `${fmtInt(data.items)} ${data.items === 1 ? 'item' : 'items'} · ` : '';
  return `<div class="results-head ah-head"><span>${items}${fmtInt(data.total)} ${data.total === 1 ? noun[0] : noun[1]}</span>${toggle}`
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

// The shopping list: what's worth buying to resell (the server's buying.plan), picked here, cut to a
// budget and bag space, sent to the in-game addon in Data.lua.
const shop = { rows: [], picked: new Set(), source: '', plan: null, seq: 0 };
// The buying rule's numbers, as buying.py has them (each plan carries them too, in `rules`). The last two
// are where the cut-off fields start.
const BUY_RULES = { min_sell: 0.2, min_return: 0.3, min_gain: 2500 };
// Ready-made picks from the lots that make the list, each fitted to the budget and the bags. Chosen
// on the live Alliance list of 2026-12-19 to differ: few goods sit this far under their price, so a
// basket of goods was nearly always empty. `ok` says which lots one takes; best profit for the budget
// and bags they use first (the server's order), or with `perLot` the biggest profit per lot; at most
// `gold` and `lots` of them.
const BASKET_BUDGET = { gold: 10, slots: 20 };  // what a basket is fitted to until you type your own
// sells for sure, as far as its own record says: not similar gear's, nor a price from a few odd sales
const isSure = (r) => r.chance_basis === 'item' && r.ended >= 5 && r.chance >= 0.6 && r.resale_basis === 'sales';
const BASKETS = [
  { key: 'best', name: 'Most profit', ok: () => true,
    text: 'The most gold for your budget and bag space, out of everything on the list.' },
  { key: 'sure', name: 'Surest sellers', ok: isSure,
    text: 'Only items with a good record of their own: 5 or more sold this week, and at least 60% of their auctions sell. Less profit, fewer surprises.' },
  { key: 'clicks', name: 'Fewest clicks', ok: () => true, perLot: true,
    text: 'The biggest profit per lot, so fewer buys and posts for your time.' },
  { key: 'try', name: 'First try', ok: isSure, gold: 1, lots: 5,
    text: 'Up to five cheap, sure lots for at most 1g: enough to learn the addon, little to lose.' },
];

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
    <p class="lede">The Itemdex addon sells what's in your bags and buys good deals at the auction house. It works
      out the prices; you click every buy and every sale yourself (Blizzard's rule). It can't go online, so this page
      gives it a file of prices, <b>Data.lua</b>.</p>
    <div class="panel steps howto-setup">
      <h2>First time only: install it</h2>
      <ol>
        <li>Click <a href="/downloads/Itemdex.zip">Download the addon</a>.</li>
        <li>Open the zip and copy the <b>Itemdex</b> folder into <code>World of Warcraft\\_forever_\\Interface\\AddOns</code>.
          Check: you want <code>AddOns\\Itemdex\\Itemdex.toc</code>, not <code>AddOns\\Itemdex\\Itemdex\\Itemdex.toc</code>.</li>
        <li>Restart the game. If the AddOns list says <i>Out of date</i>, tick <i>Load out of date AddOns</i>.</li>
      </ol>
    </div>
    <div class="addon-get house-pick">
      <label class="field"><span>Your auction house</span><select id="addon-source">${houseOptions(status.sources, shop.source)}</select></label>
      <p class="sub">Pick the one you'll stand at: your realm type and your faction. Alliance and Horde are separate
        markets; Blackwater is the neutral one in Booty Bay, Gadgetzan and Everlook.</p>
    </div>
    <div class="howto-grid">
      <div class="panel steps howto-card">
        <h2>Sell what's in your bags</h2>
        <ol>
          <li>Click <button type="button" class="primary" id="sell-download">Download Data.lua for selling</button></li>
          <li>Put the file in the <b>Itemdex</b> addon folder, named exactly <code>Data.lua</code> (replace the old one).
            In game, type <code>/reload</code>.</li>
          <li>Open the auction house. The Itemdex window opens next to it. Click <b>Sell</b>, and wait a few seconds while
            it checks prices.</li>
          <li>Read the marks: <b>✓</b> means a good price, sell it. <b>✗</b> means others sell it as cheap or cheaper
            right now, so waiting may pay more. Hover a line to see why.</li>
          <li>Click <b>Post</b>. It sells the next ✓ item. Click Post again for the next one. Between posts the button
            waits 2 seconds; that's the auction house's limit.</li>
          <li>Want to sell an ✗ item anyway? Click its line, then click Post.</li>
          <li>Done? Click <b>Save</b>.</li>
          <li>Later, to see what sold: open your mailbox in game (the addon reads the auction house's mail), type
            <code>/reload</code>, then open <a href="#/bags">Your bags</a> and pick the addon's file.</li>
        </ol>
        <p class="sub">Weapons and armor start unticked so you don't sell your gear by mistake. Type
          <code>/itemdex gear on</code> to include them. To see what your bags are worth first, open
          <a href="#/bags">Your bags</a>.</p>
      </div>
      <div class="panel steps howto-card">
        <h2>Buy cheap, sell for more</h2>
        <ol>
          <li>Scroll down to the <button type="button" class="linkbtn" id="shop-jump">Shopping list</button>. Type your
            <b>Budget</b> (the most gold to spend) and <b>Bag space</b> (your free bag slots).</li>
          <li>Pick a <b>basket</b>: a ready-made list of deals that should sell for a profit after the auction house's
            fees. New to this? Use <i>First try</i>: a few sure items for 1 gold or less. Or tick items yourself.</li>
          <li>Click <b>Download Data.lua with this list</b>. Put it in the Itemdex folder (replace the old one) and type
            <code>/reload</code>.</li>
          <li>Open the auction house. Itemdex finds your list by itself. Click <b>Buy</b> for each one. For stacks (cloth,
            ore, herbs) click <b>Buy</b>, then <b>Confirm</b>.</li>
          <li>What you buy goes to your mailbox. Take it out, then sell it the way the left side says. Itemdex never
            sells it for less than you paid.</li>
        </ol>
        <p class="sub">It never spends more than your budget, or more than the max price for each deal. If a price
          jumps while you shop, it stops and tells you.</p>
      </div>
    </div>
    <p class="sub addon-fresh">Get a fresh <code>Data.lua</code> each time you play: prices change every hour, and the
      addon won't use one older than 29 days. <code>HOW-TO.txt</code> in the zip explains every button.</p>
    <div class="sub" id="sell-error"></div>
    <h2 class="section-title" id="shop-anchor">Shopping list (optional)</h2>
    <p class="sub shop-intro">What's worth buying on this auction house to sell again here. An item makes the list when
      it <b>sells</b>: a fairly priced one is bought at least ${Math.round(BUY_RULES.min_sell * 100)}% of the time (its own
      record, or similar items' when it has little). It also has to <b>pay</b>: after the auction house's cut, the
      deposits and the chance it doesn't sell, it must make the two cut-offs below: a share of what it costs, and an
      amount for the whole lot. They start at ${Math.round(BUY_RULES.min_return * 100)}% and ${moneyText(BUY_RULES.min_gain)};
      <i>What the cut-offs change</i> shows what others would leave you. All prices are buyouts: auctions you can only bid on
      don't count. Pick a <b>basket</b>, or tick items yourself; nothing starts ticked. Each faction's house is its own
      market, so everything here is this house's; <b>Sell on</b> Blackwater looks for an arbitrage instead. Hover a column
      name to see what it means. What sells and what doesn't: <a id="shop-sellers" href="#/lab?tab=top">Lab › Best &amp; worst
      sellers</a>; which suffixes and kinds of gear: <a id="shop-demand" href="#/lab?tab=demand">Lab › Demand</a>.</p>
    <form class="filters" id="shop-form" autocomplete="off">
      ${textField('q', 'Name', '')}
      <label class="field"><span>Category</span><select name="cls"><option value="">All</option></select></label>
      <label class="field" title="How long you'll post what you buy. Every listing pays a deposit that's only returned if it sells, and longer ones cost more: 5%, 20% or 60% of the vendor price for 2, 8 or 24 hours (Blackwater: 75%, 150%, 300%)."><span>Auction length</span>
        <select name="hours"><option value="2">2 hours</option><option value="8">8 hours</option><option value="24" selected>24 hours</option></select></label>
      <label class="field" title="The most to spend on the whole list. The addon stops buying when it's used up."><span>Budget (gold)</span><input type="number" name="budget" min="0" step="any" placeholder="no cap"></label>
      <label class="field" title="Free bag slots for what you buy, to post it: gear takes a slot each, goods a slot per full stack."><span>Bag space</span><input type="number" name="slots" min="0" step="1" placeholder="no limit"></label>
      <label class="field" title="The least profit, as a share of the price, for every unit: after the auction house's cut, the deposits and the chance it doesn't sell. A higher share lowers the max prices. Prices move and estimates miss: at 15%, an item that sells 10% lower than expected makes next to nothing."><span>Profit at least (%)</span><input type="number" name="back" min="0" max="1000" step="5" value="${Math.round(BUY_RULES.min_return * 100)}" placeholder="${Math.round(BUY_RULES.min_return * 100)}"></label>
      <label class="field" title="The least profit for a whole lot, in silver (100 = 1 gold). Every lot takes about four clicks (buy, confirm, take it from the mail, post) and a trip to the mailbox, whatever it makes."><span>And per lot (silver)</span><input type="number" name="gain" min="0" step="5" value="${BUY_RULES.min_gain / 100}" placeholder="${BUY_RULES.min_gain / 100}"></label>
      <label class="field" title="Where you'll sell what you buy. Each faction's auction house is its own market: Alliance buyers never see Horde auctions, so this house's prices and sales decide. Blackwater, the neutral house every faction can reach, is for arbitrage: buying here to sell there, or back, after its 15% cut and its much bigger deposits."><span>Sell on</span><select name="sell"></select></label>
      <label class="field"><span>Show</span><select name="show"><option value="buy">Worth buying</option>
        <option value="all">Everything under its usual price</option></select></label>
    </form>
    <div id="shop-baskets"></div>
    <details class="panel howto" id="shop-compare"><summary>What the cut-offs change</summary>
      <div class="howto-body" id="shop-compare-body"></div></details>
    <div class="panel" id="shop-list"><div class="empty">Loading deals…</div></div>
    <div class="shop-foot"><span id="shop-total"></span>
      <button type="button" class="primary" id="shop-download">Download Data.lua with this list</button></div>
    <div class="sub" id="shop-error"></div>
    <h2 class="section-title">How the addon prices your bags</h2>
    <div class="panel rules">
      <p><b>Average price</b> is what the item usually sold for on that auction house over the last 7 days: the middle
        sale, so one sale at an odd price can't move it. It takes at least 5 sales (estimated from the snapshots).
        Every price here is a buyout; auctions you can only bid on don't count. Otherwise it's the regular price: the median of the hourly
        market price (the average of the cheapest 15% listed) over the last 14 days, or the long-term average when
        there's no regular price yet. Each random suffix has its own.</p>
      <table class="grid compact"><thead><tr><th>On the auction house now</th><th>The addon</th></tr></thead><tbody>
        <tr><td>The file has a sell plan for it (an experiment's plan)</td><td>posts at the plan's price, or 1 copper
          under the cheapest when that's lower, never under the plan's floor</td></tr>
        <tr><td>Nobody else lists this item</td><td>posts high, at 150% of average</td></tr>
        <tr><td>Others list it at average or cheaper (up to 10% above average counts as average)</td>
          <td>doesn't post: wait and try again later</td></tr>
        <tr><td>They're all more than 10% above average</td><td>posts 1 copper under the cheapest</td></tr>
        <tr><td>Either way, a similar item is listed more than 10% above average but under that price</td>
          <td>posts 1 copper under it instead</td></tr>
        <tr><td>No average price yet</td><td>gear with a random suffix uses similar gear's average; anything else
          doesn't post</td></tr>
      </tbody></table>
      <p class="sub">Similar gear listed at average or cheaper doesn't hold an item back or pull its price down: it's
        a different item, and a cheap one sells first anyway.</p>
      <p><b>Similar gear</b> adds exactly the same stats, and everyone who can wear the item can wear it: the same
        suffix stats, the same <b>item level</b>, slot, armor or weapon type and quality, and a required level the
        same or up to 3 <b>lower</b>, never higher. A leather chest of the Eagle at item level 20 that asks for level
        15 compares with other leather chests of the Eagle at item level 20 that ask for 12 to 15, never with a
        cloth robe. The same suffix name isn't enough: "of the Eagle" comes in six sizes, some adding a third fewer
        stats, and only the same size counts. The same item level matters because the game works a suffix's
        numbers out from it: a level up can add a point more of a stat, and that point can be the upgrade someone
        shops for. A higher required level doesn't count because many shoppers only search for what they can
        wear. The cheapest of them counts as a competitor for 12 hours after the website saw it, so download
        Data.lua just before you sell.
        <b>Hover a line</b> on the Sell tab to see what it was compared with: its own listings, its other suffixes
        and similar gear.</p>
      <p><b>Your call wins.</b> On the Sell tab a check mark means the addon posts a line, an X that it holds it back
        (hover the line to see why). Each line shows three prices: <b>List today</b> (what it goes up at; grey on an X
        line), <b>Lowest now</b> (the cheapest anyone else asks for this very item; with <b>~</b>, a similar item
        that set the price) and <b>Average</b>. <b>Click any line</b>, X or not, and Post puts that one up next; an X
        line goes up as <b>Post anyway</b>, 1 copper under the cheapest other seller of it, or at its average. Gear
        with a random suffix that has neither, and nothing with exactly the same stats, gets a <b>rough guess</b>
        (marked <b>?</b>): 150% of the average of gear with the same suffix, slot, type and quality that asks for its
        level or up to 3 lower, at any item level. That gear adds the same stats or a point less, so it's a floor to
        ask above, and the addon never posts by it on its own. Ticked X lines also come up after all
        the others, for you to post anyway or <b>Skip</b>. The list puts check marks first; the button under it
        switches to your bags' order.</p>
      <p class="sub">On its own it never posts below what a vendor pays after the auction house's cut, or below what the
        addon paid for the item in the last 30 days (after the cut): only your Post anyway click can. Your own auctions don't count as others. Weapons and armor
        start unticked, so nothing you wear goes up by mistake: <code>/itemdex gear on</code> ticks them too. Change the
        numbers in game: <code>/itemdex high 150</code>, <code>/itemdex band 10</code>, <code>/itemdex undercut 1</code>,
        <code>/itemdex duration 24</code> (2, 8 or 24 hours). <code>/itemdex help</code> lists the rest.</p>
    </div>`;
  const form = $('#shop-form');
  shop.sources = status.sources;
  sellOptions();
  $('#addon-source').addEventListener('change', () => { shop.picked = new Set(); sellOptions(); loadShop(); });
  const refetch = debounce(() => loadShop(), 300);  // these change the plan itself: the server works it out again
  form.addEventListener('input', (e) => (['hours', 'budget', 'slots', 'sell', 'back', 'gain'].includes(e.target.name) ? refetch() : drawShop()));
  form.addEventListener('submit', (e) => e.preventDefault());
  $('#shop-download').addEventListener('click', () => downloadData(false));
  $('#sell-download').addEventListener('click', () => downloadData(true));
  // a button, not a #link: the address's # part is the page
  $('#shop-jump').addEventListener('click', () => $('#shop-anchor').scrollIntoView({ behavior: 'smooth' }));
  $('#shop-compare').addEventListener('toggle', (e) => { if (e.target.open) loadCompare(); });
  await loadShop();
}

// What the server needs for a plan from the form: an empty cut-off is the starting one.
function shopQuery() {
  const form = $('#shop-form');
  return { source: shop.source, sell: form.sell.value, hours: form.hours.value, budget: form.budget.value || 0,
    slots: form.slots.value || 0, back: form.back.value, gain: form.gain.value };
}

// What several pairs of cut-offs would leave, for this budget and these bags: a table to pick from.
async function loadCompare() {
  const box = $('#shop-compare-body');
  if (!box || !$('#shop-compare').open) return;
  const q = shopQuery();
  const key = JSON.stringify(q);
  if (shop.compared === key && box.dataset.key === key) return;
  shop.compared = key;
  if (!box.innerHTML) box.innerHTML = '<div class="empty small">Working it out…</div>';
  let data;
  try {
    data = await api('buy', { ...q, compare: 1 });
  } catch (err) {
    if (shop.compared === key && box.isConnected) box.innerHTML = `<div class="empty error small">${esc(err.message)}</div>`;
    return;
  }
  if (shop.compared !== key || !box.isConnected) return;
  const cells = data.cutoffs;
  const backs = [...new Set(cells.map((c) => c.min_return))];
  const gains = [...new Set(cells.map((c) => c.min_gain))];
  const at = (b, g) => cells.find((c) => c.min_return === b && c.min_gain === g);
  const lax = at(backs[0], gains[0]);
  const limit = [data.budget ? `${moneyText(data.budget)}` : '', data.slots ? `${fmtInt(data.slots)} bag slots` : ''].filter(Boolean).join(' and ');
  const pick = at(BUY_RULES.min_return, BUY_RULES.min_gain);
  const less = lax && lax.lots && pick && pick.lots < lax.lots
    ? ` The starting cut-offs (${Math.round(BUY_RULES.min_return * 100)}% and ${moneyText(BUY_RULES.min_gain)}) buy ${fmtInt(lax.lots - pick.lots)}
       fewer lots than ${Math.round(backs[0] * 100)}% and ${moneyText(gains[0])}, ${lax.cost > pick.cost ? `for ${money(lax.cost - pick.cost)} less gold, ` : ''}and
       expect ${lax.profit > pick.profit ? `${money(lax.profit - pick.profit)} less profit` : 'as much profit'}.` : '';
  box.innerHTML = `<p>Each box: how many lots you'd buy ${limit ? `with ${limit}` : 'with no budget or bag limit'}, what they cost and the
      profit they should make.${less} Estimates miss, and a thin margin is the first thing a miss eats; small lots pay
      little for the same clicks. Click a box to use its cut-offs.</p>
    <div class="table-scroll"><table class="grid compact cutoffs"><thead><tr><th>Profit at least</th>${gains.map((g) => `<th class="num">${moneyText(g)} a lot</th>`).join('')}</tr></thead>
    <tbody>${backs.map((b) => `<tr><th>${Math.round(b * 100)}%</th>${gains.map((g) => {
      const c = at(b, g);
      const now = data.rules.min_return === b && data.rules.min_gain === g;
      return `<td class="num"><button type="button" class="cutoff" data-back="${Math.round(b * 100)}" data-gain="${g / 100}" aria-pressed="${now}"
        title="Use ${Math.round(b * 100)}% and ${esc(moneyText(g))} a lot">${c.lots ? `<b>${fmtInt(c.lots)} ${c.lots === 1 ? 'lot' : 'lots'}</b><span class="sub">${money(c.cost)} → +${money(c.profit)}</span>` : '<span class="muted">nothing</span>'}</button></td>`;
    }).join('')}</tr>`).join('')}</tbody></table></div>`;
  box.dataset.key = key;
  $$('[data-back]', box).forEach((b) => b.addEventListener('click', () => {
    const form = $('#shop-form');
    form.back.value = b.dataset.back;
    form.gain.value = b.dataset.gain;
    loadShop();
  }));
}

// A basket's lots, whole ones only, as buying._order hands them out: best profit for the budget and
// bag space each uses up first (or the biggest profit per lot, for a basket that counts clicks).
function fillBasket(basket, budget, slots) {
  const gold = Math.min(budget, basket.gold ? basket.gold * 10000 : Infinity);
  const score = basket.perLot ? (r) => r.profit : (r) => r.profit / (r.cost / gold + r.slots / slots || 1);
  const rows = shop.rows.filter((r) => r.verdict === 'buy' && r.cost && basket.ok(r)).sort((a, b) => score(b) - score(a));
  const out = { rows: [], cost: 0, slots: 0, profit: 0 };
  for (const r of rows) {
    if (basket.lots && out.rows.length >= basket.lots) break;
    if (out.cost + r.cost > gold || out.slots + r.slots > slots) continue;
    out.rows.push(r);
    out.cost += r.cost;
    out.slots += r.slots;
    out.profit += r.profit;
  }
  return out;
}

function drawBaskets() {
  const box = $('#shop-baskets');
  const form = $('#shop-form');
  if (!box) return;
  const buys = shop.rows.filter((r) => r.verdict === 'buy').length;
  if (!buys) { box.innerHTML = ''; return; }
  const own = { budget: budgetCopper(), slots: Number(form.slots.value) || 0 };
  const budget = own.budget || BASKET_BUDGET.gold * 10000;
  const slots = own.slots || BASKET_BUDGET.slots;
  const limits = own.budget && own.slots ? `your ${moneyText(budget)} and ${fmtInt(slots)} bag slots`
    : `${own.budget ? `your ${moneyText(budget)}` : `${BASKET_BUDGET.gold}g`} and ${own.slots ? `your ${fmtInt(slots)}` : BASKET_BUDGET.slots} bag slots${own.budget || own.slots ? '' : ' (type your own above)'}`;
  box.innerHTML = `<h3 class="basket-title">Recommended baskets <span class="sub">fitted to ${limits}</span></h3>
    <div class="baskets">${BASKETS.map((b) => {
      const got = fillBasket(b, budget, slots);
      const n = got.rows.length;
      const chance = got.cost ? got.rows.reduce((t, r) => t + r.chance * r.cost, 0) / got.cost : 0;
      const ids = new Set(got.rows.map((r) => r.variant_id));
      const used = n > 0 && shop.picked.size === n && [...shop.picked].every((v) => ids.has(v));
      return `<div class="panel basket${used ? ' used' : ''}"><h4>${esc(b.name)}</h4><p class="sub">${esc(b.text)}</p>
        ${n ? `<dl class="basket-sum"><div><dt>Buy</dt><dd>${fmtInt(n)} ${n === 1 ? 'lot' : 'lots'}</dd></div>
          <div><dt>Spend</dt><dd>${money(got.cost)}</dd></div>
          <div><dt>Expect</dt><dd class="down">+${money(got.profit)}</dd></div>
          <div><dt title="Profit as a share of what it costs, after fees and the chance some don't sell">Return</dt><dd>${Math.round((got.profit / got.cost) * 100)}%</dd></div>
          <div><dt title="How often a fairly priced one of these sells per listing, weighted by what each costs">Sells</dt><dd>${Math.round(chance * 100)}%</dd></div>
          <div><dt>Bag slots</dt><dd>${fmtInt(got.slots)}</dd></div></dl>
          <button type="button" class="${b.key === 'best' ? 'primary' : 'ghost'}" data-basket="${b.key}"${used ? ' disabled' : ''}>${used ? 'In your list' : 'Use this basket'}</button>`
          : '<div class="empty small">Nothing on the list fits this one right now.</div>'}</div>`;
    }).join('')}</div>`;
  $$('[data-basket]', box).forEach((button) => button.addEventListener('click', () => {
    const got = fillBasket(BASKETS.find((b) => b.key === button.dataset.basket), budget, slots);
    shop.picked = new Set(got.rows.map((r) => r.variant_id));
    // the limits it was fitted to become the plan's, so the list and the addon keep to them
    const grown = !own.budget || !own.slots;
    if (!own.budget) form.budget.value = BASKET_BUDGET.gold;
    if (!own.slots) form.slots.value = BASKET_BUDGET.slots;
    form.show.value = 'buy';
    form.q.value = '';
    form.cls.value = '';
    if (grown) loadShop(); else drawShop();
    $('#shop-list').scrollIntoView({ behavior: 'smooth', block: 'start' });
  }));
}

// Where what's bought here can be sold: this house, or, as an arbitrage, the neutral Blackwater house
// (from Alliance or Horde), or from Blackwater your faction's. Alliance and Horde never trade.
function sellOptions() {
  const select = $('#shop-form').sell;
  const here = shop.sources.find((s) => String(s.id) === $('#addon-source').value);
  const others = shop.sources.filter((s) => here && s.id !== here.id && s.ruleset === here.ruleset
    && (here.faction === 'blackwater' ? s.faction !== 'blackwater' : s.faction === 'blackwater'));
  select.innerHTML = [`<option value="">This house (${esc(here ? here.name : '?')})</option>`,
    ...others.map((s) => `<option value="${s.id}">${esc(s.name)}${s.faction === 'blackwater' ? ' (arbitrage, 15% cut)' : ' (arbitrage)'}</option>`)].join('');
}

async function loadShop() {
  const form = $('#shop-form');
  const house = $('#addon-source');
  shop.source = house.value;
  history.replaceState(null, '', hashFor('addon', { source: shop.source }));
  $('#shop-demand').href = hashFor('lab', { tab: 'demand', source: form.sell.value || shop.source });
  $('#shop-sellers').href = hashFor('lab', { tab: 'top', source: form.sell.value || shop.source });
  const box = $('#shop-list');
  box.classList.add('loading');
  const seq = ++shop.seq;
  try {
    const data = await api('buy', shopQuery());
    if (seq !== shop.seq || !box.isConnected || house.value !== shop.source) return;
    shop.plan = data;
    shop.rows = data.rows;
    const passing = new Set(shop.rows.filter((r) => r.verdict === 'buy').map((r) => r.variant_id));
    shop.picked = new Set([...shop.picked].filter((v) => passing.has(v)));  // ticks that still pass stay
    const listed = new Set(shop.rows.map((d) => d.class_id));
    const classes = (await getClasses()).filter((c) => listed.has(c.id));  // the auction house's order and names
    if (seq !== shop.seq || !box.isConnected || house.value !== shop.source) return;
    const cls = form.cls.value;
    form.cls.innerHTML = [['', 'All'], ...classes.map((c) => [c.id, c.name])].map(([v, t]) => `<option value="${esc(v)}">${esc(t)}</option>`).join('');
    form.cls.value = classes.some((c) => String(c.id) === cls) ? cls : '';
    drawShop();
    loadCompare();
  } catch (err) {
    box.innerHTML = `<div class="empty error">${esc(err.message)}</div>`;
  } finally {
    box.classList.remove('loading');
  }
}

const budgetCopper = () => Number(toCopper($('#shop-form').budget.value) || 0);

// The lots shown, in buying order (the server's: most profit for the budget and bags they take),
// each ticked one bought whole if it fits what's left of the budget and the bags. Never part of a
// lot: the cheap units left behind would sell before yours.
function shopPlan() {
  const form = $('#shop-form');
  const q = form.q.value.trim().toLowerCase();
  const rows = shop.rows.filter((d) => (form.show.value === 'all' || d.verdict === 'buy')
    && (!q || d.name.toLowerCase().includes(q)) && (!form.cls.value || String(d.class_id) === form.cls.value));
  let money = budgetCopper() || Infinity;
  let room = Number(form.slots.value) || Infinity;
  for (const r of rows) {
    r.buy = 0;
    r.pay = 0;
    if (!shop.picked.has(r.variant_id) || r.verdict !== 'buy' || r.cost > money || r.slots > room) continue;
    r.buy = r.units;
    r.pay = r.cost;
    money -= r.cost;
    room -= r.slots;
  }
  return rows;
}

// Why a lot doesn't make the list, in words.
const VERDICTS = {
  "doesn't sell": 'Sells too rarely: a fairly priced one is bought less often than the rule asks, however cheap it is.',
  'margin too thin': "After the cut, the deposits, the chance it doesn't sell and the cheaper listings you'd have to undercut, nothing is listed cheap enough to clear the margin.",
  'too small': 'Clears the margin, but the whole lot makes too little for the clicks it takes.',
  'unproven price': 'Fewer than 5 sales this week, and too few similar items to check its price against: it may be an asking price nobody pays.',
};

// What a lot's sell chance rests on, in words: its own auctions, or similar ones (gear with a random
// suffix: the same suffix stats; other gear, which is just the item: the same kind and quality).
function chanceText(r) {
  if (r.chance_basis === 'item') return `${fmtInt(r.sold)} of its ${fmtInt(r.ended)} fairly priced auctions sold`;
  const what = [r.subclass_name, r.slot].filter(Boolean).join(' ').toLowerCase();
  const levels = r.bracket ? `, levels ${r.bracket[0]}–${r.bracket[1]}` : '';
  const like = r.kind === 'suffix' ? `${what} gear ${r.suffix}${levels}`
    : r.kind === 'kind' ? `${(QUALITY[r.quality] || '').toLowerCase()} ${what} without a suffix${levels}` : 'this item';
  if (r.chance_basis === 'similar') return `${like}: ${fmtInt(r.group_sold)} of ${fmtInt(r.group_ended)} sold`;
  return `little sold like it yet (${like}): its category's rate`;
}

// The shopping list's columns: [name, what it means (shown on hover), numeric]. A function, as
// SALE_HELP is declared further down.
const shopColumns = () => [
  ['', 'Tick to have the addon buy it. Tick the best ticks what fits your budget and bags, in the best order.', false],
  ['Item', 'The item, and for gear with a random suffix, the similar gear its sell chance leans on', false],
  ['Max price', 'The most the addon pays for one: above it, the expected profit falls under the margin. It buys '
    + 'the cheapest first and leaves anything above this alone.', true],
  ['Units', "How many to buy: what's listed at or under the max price, no more than a quarter of what sells here "
    + "in a week (you're one seller among many). Gear: one at a time. A lot is bought whole or not at all: cheap "
    + 'units left behind would sell before yours.', true],
  ['Cost', 'What those units cost together, at the prices listed now.', true],
  ['Sells', "How often a fairly priced one (0.9 to 1.1× its regular price) was bought, of those whose auctions "
    + "ended over the last two weeks: a stack bought a few at a time counts for the share of it that sold. With little "
    + "history of its own, similar items' count too.", true],
  ['Resells at', 'What you can sell it for: what the middle one sold for over the last week when enough sold, else its '
    + 'regular price. Never above the cheapest listing left once you buy (that one sells first), and for gear with '
    + 'few sales of its own, never over 1.5× what similar gear goes for. ' + SALE_HELP, true],
  ['Exp. profit', "What the lot should make: resold at that price after the auction house's cut, minus the "
    + "deposits of listings that don't sell, with a vendor's price for what never sells. Under it: the return on "
    + 'its cost.', true],
];

function drawShop() {
  drawBaskets();
  const rows = shopPlan();
  const box = $('#shop-list');
  const form = $('#shop-form');
  const planned = rows.filter((r) => r.buy > 0);
  const units = planned.reduce((n, r) => n + r.buy, 0);
  const cost = planned.reduce((n, r) => n + r.pay, 0);
  const profit = planned.reduce((n, r) => n + r.profit * (r.buy / r.units), 0);
  const slots = planned.reduce((n, r) => n + Math.ceil(r.buy / r.stack), 0);
  const budget = budgetCopper();
  $('#shop-total').innerHTML = planned.length
    ? `${fmtInt(planned.length)} ${planned.length === 1 ? 'item' : 'items'} · ${fmtInt(units)} units · ${money(cost)}`
      + `${budget ? ` of ${money(budget)}` : ''} · ${fmtInt(slots)} bag ${slots === 1 ? 'slot' : 'slots'} · expected profit ${money(profit)}`
    : 'Nothing ticked. Only selling? Use <b>Download Data.lua for selling</b> at the top.';
  $('#shop-download').disabled = !planned.length;
  const passing = shop.rows.filter((r) => r.verdict === 'buy').length;
  const away = shop.plan && String(shop.plan.sell_source) !== String(shop.source);  // an arbitrage
  const note = away ? `<p class="sub shop-away"><b>Arbitrage:</b> buy here, then carry it to ${esc(shop.plan.sell_name)} and sell
      it there. Its resale price, sales and sell chance are that house's, after its ${Math.round(shop.plan.cut * 100)}% cut
      and its deposits (${Math.round(shop.plan.deposit_rate * 100)}% of the vendor price for a ${shop.plan.hours}-hour
      auction). Before you post there, download <b>Data.lua for selling</b> with that house picked, so the addon prices
      by its market.</p>` : '';
  if (!rows.length) {
    box.innerHTML = `${note}<div class="empty">${!shop.rows.length ? (away ? `Nothing listed here sells for enough more on ${esc(shop.plan.sell_name)} right now.`
      : 'Nothing is listed under its usual price on this auction house right now.')
      : passing ? 'Nothing matches these filters.' : `Nothing worth buying right now: ${fmtInt(shop.rows.length)} cheap ${shop.rows.length === 1 ? 'lot fails' : 'lots fail'} the rule. Show everything to see why.`}</div>`;
    return;
  }
  const body = rows.map((r) => {
    const ok = r.verdict === 'buy';
    const picked = ok && shop.picked.has(r.variant_id);
    const unitsCell = !ok ? (r.units ? fmtInt(r.units) : '<span class="muted">–</span>')
      : !picked ? fmtInt(r.units)
        : r.buy === 0 ? '<span class="pill">doesn\'t fit</span>'
          : r.buy < r.units ? `<span title="As many as your budget and bags allow">${fmtInt(r.buy)} of ${fmtInt(r.units)}</span>` : fmtInt(r.buy);
    const what = r.gear ? [r.slot, r.subclass_name, `level ${r.required_level}`] : [r.subclass_name || r.class_name];
    const sells = `<span title="${esc(chanceText(r))}">${Math.round(r.chance * 100)}%</span><div class="sub">${r.chance_basis === 'item' ? 'its own' : r.chance_basis === 'similar' ? 'similar' : 'category'}</div>`;
    const why = r.capped === 'rival' ? `<span title="Its usual price is higher, but a listing at ${esc(moneyText(r.rival, false))} would sell first: you'd post 1c under it">under ${money(r.rival)} listed</span>`
      : r.capped === 'similar' ? '<span title="Few sales of its own: never more than 1.5× what similar gear goes for">capped by similar gear</span>'
        : r.resale_basis === 'sales' ? `usual sale · ${soldText(r.sold_day || 0)}/day` : 'regular price';
    const resale = `${money(r.resale)}<div class="sub">${why}</div>`
      + (away && r.capped !== 'rival' ? `<div class="sub" title="The cheapest listing on ${esc(shop.plan.sell_name)} now">there now ${money(r.there_low)}</div>` : '');
    const gain = ok ? `${money(r.profit)}<div class="sub">+${Math.round((r.return || 0) * 100)}%</div>`
      : `<span class="pill" title="${esc(VERDICTS[r.verdict] || '')}">${esc(r.verdict)}</span>`;
    return `<tr class="${ok ? (picked ? (r.buy ? '' : 'over') : 'off') : 'fail'}">
      <td>${ok ? `<input type="checkbox" data-pick="${r.variant_id}" aria-label="Buy ${esc(r.name)}"${picked ? ' checked' : ''}>` : ''}</td>
      <td><div class="itemcell"${tipAttr(r)}>${icon(r.icon, r.quality)}<div class="meta">
        <a class="name ${qClass(r.quality)}" href="${esc(itemHref({ ...r, source_id: shop.source }))}">${esc(r.name)}</a>
        <div class="sub">${esc(what.filter(Boolean).join(' · '))}</div></div></div></td>
      <td class="num">${ok || r.units ? money(r.max, false) : `<span class="muted" title="Under the cheapest listing (${esc(moneyText(r.price, false))})">${money(r.max, false)}</span>`}</td>
      <td class="num">${unitsCell}</td>
      <td class="num">${picked ? money(r.pay) : r.units ? money(r.cost) : '<span class="muted">–</span>'}</td>
      <td class="num">${sells}</td>
      <td class="num">${resale}</td>
      <td class="num">${gain}</td></tr>`;
  }).join('');
  const head = shopColumns().map(([label, help, num]) => `<th${num ? ' class="num"' : ''}${help ? ` title="${esc(help)}"` : ''}>${label}</th>`).join('');
  const ticked = rows.filter((r) => shop.picked.has(r.variant_id)).length;
  box.innerHTML = `${note}<div class="results-head ah-head"><span>${fmtInt(passing)} worth buying${form.show.value === 'all'
      ? ` · ${fmtInt(shop.rows.length - passing)} cheap but not` : ''} · ${fmtInt(ticked)} ticked</span>
      <button type="button" class="ghost" data-all="best" title="Ticks what fits your budget and bags, most profit for them first">Tick the best</button>
      <button type="button" class="ghost" data-all="0">Untick all</button></div>
    <div class="table-scroll"><table class="grid shop"><thead><tr>${head}</tr></thead>
      <tbody>${body}</tbody></table></div>`;
  $$('[data-pick]', box).forEach((c) => c.addEventListener('change', () => {
    if (c.checked) shop.picked.add(Number(c.dataset.pick)); else shop.picked.delete(Number(c.dataset.pick));
    drawShop();
  }));
  $$('[data-all]', box).forEach((b) => b.addEventListener('click', () => {
    shop.picked = new Set();
    if (b.dataset.all === 'best') {  // the server's picks for this budget and these bags
      for (const r of shop.rows) if (r.take > 0) shop.picked.add(r.variant_id);
    }
    drawShop();
  }));
}

// sellOnly: prices for selling and no shopping list, whatever is ticked
async function downloadData(sellOnly) {
  const items = sellOnly ? []
    : shopPlan().filter((r) => r.buy > 0).map((r) => ({ variant_id: r.variant_id, max: r.max, units: r.buy }));
  const error = $(sellOnly ? '#sell-error' : '#shop-error');
  error.textContent = '';
  try {
    const res = await fetch('/api/addon/data', {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ source: shop.source, budget: sellOnly ? 0 : budgetCopper(), items }),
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

// ------------------------------------------------------------------------------ your bags

// The files the game writes for addons (SavedVariables) are Lua: Name = { ["key"] = value, ... }.
// This reads that much Lua: {name: value} per top-level assignment; tables become objects keyed
// as in Lua (a list's items under 1, 2, ...).
function parseSavedVariables(text) {
  let i = 0;
  const n = text.length;
  const fail = (why) => { throw new Error(`${why} at character ${i}`); };
  const skip = () => {
    for (;;) {
      while (i < n && /\s/.test(text[i])) i += 1;
      if (!text.startsWith('--', i)) return;
      const long = /^--\[(=*)\[/.exec(text.slice(i, i + 40));
      const end = long ? text.indexOf(`]${long[1]}]`, i) : text.indexOf('\n', i);
      i = end < 0 ? n : end + (long ? long[1].length + 2 : 1);
    }
  };
  const ESCAPES = { n: '\n', t: '\t', r: '\r', a: '\x07', b: '\b', f: '\f', v: '\v', '\\': '\\', '"': '"', "'": "'", '\n': '\n' };
  const string = () => {
    const quote = text[i];
    let out = '';
    for (i += 1; i < n && text[i] !== quote; i += 1) {
      if (text[i] !== '\\') { out += text[i]; continue; }
      i += 1;
      const digits = /^\d{1,3}/.exec(text.slice(i, i + 3));
      if (digits) { out += String.fromCharCode(Number(digits[0])); i += digits[0].length - 1; } else out += ESCAPES[text[i]] ?? text[i];
    }
    if (i >= n) fail('a string never ends');
    i += 1;
    return out;
  };
  const value = () => {
    skip();
    if (text[i] === '{') return table();
    if (text[i] === '"' || text[i] === "'") return string();
    const num = /^-?(?:0x[0-9a-f]+|(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?)/i.exec(text.slice(i, i + 40));
    if (num) { i += num[0].length; return Number(num[0]); }
    for (const [word, v] of [['true', true], ['false', false], ['nil', null]]) {
      if (text.startsWith(word, i)) { i += word.length; return v; }
    }
    return fail(`unexpected ${JSON.stringify(text[i] ?? 'end of file')}`);
  };
  const expect = (c) => { skip(); if (text[i] !== c) fail(`expected ${c}`); i += 1; };
  const table = () => {
    i += 1;
    const out = {};
    for (let next = 1; ;) {
      skip();
      if (text[i] === '}') { i += 1; return out; }
      const name = /^([A-Za-z_]\w*)\s*=(?!=)/.exec(text.slice(i, i + 200));
      if (text[i] === '[') {
        i += 1;
        const k = value();
        expect(']');
        expect('=');
        out[k] = value();
      } else if (name && !['true', 'false', 'nil'].includes(name[1])) {
        i += name[0].length;
        out[name[1]] = value();
      } else {
        out[next] = value();
        next += 1;
      }
      skip();
      if (text[i] === ',' || text[i] === ';') i += 1;
    }
  };
  const result = {};
  for (skip(); i < n; skip()) {
    const name = /^([A-Za-z_]\w*)\s*=/.exec(text.slice(i, i + 200));
    if (!name) fail('expected a name');
    i += name[0].length;
    result[name[1]] = value();
  }
  return result;
}

// An item link's item ID, bonus IDs and name: |Hitem:id:enchant:gems x4:suffix:unique:level:spec:mods:context:numBonus:bonus...|h[Name]|h
function parseItemLink(link) {
  const m = /item:([-\d:]+)/.exec(link || '');
  if (!m) return null;
  const f = m[1].split(':');
  const count = Number(f[12]) || 0;
  return { id: Number(f[0]), bonus: f.slice(13, 13 + count).map(Number).filter((b) => b > 0),
           name: (/\[([^\]]*)\]/.exec(link) || [])[1] || '' };
}

const BAG_NAMES = ['Backpack', 'Bag 1', 'Bag 2', 'Bag 3', 'Bag 4', 'Reagent bag'];
const BAGS_KEY = 'itemdex.bags';  // the bags read last time, kept in this browser
const bags = { chars: null, who: '', source: '', prices: null };

// The addon's settings file -> {"Name - Realm": {t, faction, items: [{bag, slot, id, n, link, bound}],
// auctions}} (the faction since addon 2.5: "Alliance" or "Horde"). auctions, since 2.7 (null before):
// what you posted with the addon and what the auction house's mail said became of it, [{t, id, link,
// name, qty, each, hours, deposit, house, sold, soldAt, got, expired, canceled, outside}].
function bagsFromFile(text) {
  const saved = parseSavedVariables(text).ItemdexSettings;
  const chars = saved && saved.bags;
  if (!chars || typeof chars !== 'object' || !Object.keys(chars).length) {
    throw new Error("This file has no bags in it. Use Itemdex 2.4 or newer, log in, and type /reload, then pick it again.");
  }
  const ledgers = saved.auctions && typeof saved.auctions === 'object' ? saved.auctions : null;
  const out = {};
  for (const [who, entry] of Object.entries(chars)) {
    const ledger = ledgers && ledgers[who];
    out[who] = { t: Number(entry.t) || 0, faction: typeof entry.faction === 'string' ? entry.faction.toLowerCase() : '',
      items: Object.values(entry.items || {}).filter((x) => x && x.id),
      auctions: !ledgers ? null : Object.values((ledger && ledger.list) || {}).filter((a) => a && typeof a.name === 'string') };
  }
  return out;
}

// A stretch of time: "35 min", "5 h", "3 d".
const spanText = (s) => (s < 5400 ? `${Math.max(1, Math.round(s / 60))} min` : s < 172800 ? `${Math.round(s / 3600)} h` : `${Math.round(s / 86400)} d`);

// What became of an auction, from the mail the addon read: {kind, text, sub}. kind: sold, partly,
// expired, canceled, ended (its time is up, but the addon hasn't seen the mail yet) or up (on sale).
function auctionOutcome(a, now) {
  const qty = Number(a.qty) || 1;
  const sold = Number(a.sold) || 0;
  const t = Number(a.t) || 0;
  const ends = t + (Number(a.hours) || 0) * 3600;
  const over = Boolean(a.hours) && now >= ends;
  const back = a.expired ? 'expired' : a.canceled ? 'canceled' : '';
  if (sold >= qty) return { kind: 'sold', text: 'Sold', sub: a.soldAt && !a.outside ? `${spanText(Math.max(0, a.soldAt - t))} after posting` : '' };
  if (sold > 0) {
    return { kind: 'partly', text: `Sold ${fmtInt(sold)} of ${fmtInt(qty)}`,
      sub: back ? `the rest ${back}` : over ? 'the rest: open your mailbox in game' : 'the rest is still up' };
  }
  if (back) return { kind: back, text: back === 'expired' ? 'Expired' : 'Canceled', sub: a.deposit ? `deposit lost: ${moneyText(a.deposit)}` : '' };
  if (over) return { kind: 'ended', text: 'Ended', sub: 'open your mailbox in game, then /reload' };
  return { kind: 'up', text: 'On sale', sub: a.hours ? `ends in about ${spanText(ends - now)}` : '' };
}

// Your auctions under your bags (addon 2.7), newest first. at[n]: where auction n's item is in the
// price lookup (-1: not looked up).
function auctionsPanel(list, at, prices, house) {
  const top = '<div class="results-head"><span>Your auctions</span></div>';
  if (!list) {
    return `<div class="panel">${top}<div class="empty small">Addon 2.7 keeps your auctions in this file too: what you
      posted, what sold and for how much, and what came back. Update the addon from the <a href="#/addon">Addon page</a>,
      post with it, open your mailbox in game, then type <code>/reload</code> and pick the file again.</div></div>`;
  }
  if (!list.length) {
    return `<div class="panel">${top}<div class="empty small">No auctions in this file yet. Post with the addon; when
      they sell or come back, open your mailbox in game (the addon reads the auction house's mail), type
      <code>/reload</code>, and pick the file again.</div></div>`;
  }
  const now = Date.now() / 1000;
  const { keys, items } = prices;
  const COLS = [
    ['Item', 'What you posted'],
    ['Posted', 'When it went up, for how long, and on which auction house (the one your Data.lua was for)'],
    ['Count', 'How many in that auction'],
    ['Each', 'Your price, each, against its usual price here'],
    ['Usual price', 'Each, on this auction house now: what it sold for lately, the average the addon sells by'],
    ['What happened', "From the auction house's mail, which the addon reads when you open your mailbox. Ended: its time is up, but the addon hasn't seen the mail yet."],
    ['To you', 'What the sales brought after the auction house cut. The deposit comes back with a sale.'],
  ];
  const head = COLS.map(([label, help], n) => `<th${n > 1 ? ' class="num"' : ''} title="${esc(help)}">${label}</th>`).join('');
  let rows = '';
  const tally = { sold: 0, back: 0, up: 0, ended: 0, got: 0, lost: 0 };
  list.forEach((a, n) => {
    const it = at[n] >= 0 ? items[keys[at[n]]] : null;
    const out = auctionOutcome(a, now);
    if (out.kind === 'sold' || out.kind === 'partly') tally.sold += 1;
    else if (out.kind === 'expired' || out.kind === 'canceled') { tally.back += 1; tally.lost += Number(a.deposit) || 0; }
    else tally[out.kind] += 1;
    tally.got += Number(a.got) || 0;
    const name = it && it.known ? it.name : a.name;
    const href = it && it.known ? `#/item/${it.item_id}?source=${house.id}${it.variant_id ? `&variant=${it.variant_id}` : ''}` : '';
    const nameHtml = href ? `<a class="name ${qClass(it.quality)}" href="${esc(href)}">${esc(name)}</a>` : `<span class="name">${esc(name)}</span>`;
    const ref = it && it.variant_id ? { item_id: it.item_id, variant_id: it.variant_id } : null;
    const cell = `<td><div class="itemcell"${ref ? tipAttr(ref) : ''}>${icon(it && it.icon, it && it.quality)}<div class="meta">${nameHtml}</div></div></td>`;
    const usual = it && it.known ? (it.houses[String(house.id)] || {}).avg : null;
    const each = Number(a.each) || null;
    const vs = each && usual ? `<div class="sub">${Math.abs(Math.round((each / usual - 1) * 100))}% ${each >= usual ? 'over' : 'under'} usual</div>` : '';
    const posted = a.outside ? '<span class="muted">–</span><div class="sub">not posted with Itemdex</div>'
      : `${esc(ago(a.t))}<div class="sub">${a.hours ? `${fmtInt(a.hours)} h` : ''}${a.house ? ` · ${esc(a.house)}` : ''}</div>`;
    const tone = out.kind === 'sold' || out.kind === 'partly' ? 'down' : out.kind === 'expired' || out.kind === 'canceled' ? 'up' : '';
    rows += `<tr>${cell}<td>${posted}</td><td class="num">${fmtInt(a.qty || 1)}</td>
      <td class="num">${each ? money(each) : '<span class="muted">–</span>'}${vs}</td>
      <td class="num">${usual ? money(usual) : '<span class="muted">–</span>'}</td>
      <td class="num"><span class="${tone}">${esc(out.text)}</span>${out.sub ? `<div class="sub">${esc(out.sub)}</div>` : ''}</td>
      <td class="num">${Number(a.got) ? money(Number(a.got)) : '<span class="muted">–</span>'}</td></tr>`;
  });
  const done = tally.sold + tally.back;
  const summary = [`${fmtInt(list.length)} in the last 30 days`,
    `${fmtInt(tally.sold)} sold${done ? ` (${Math.round((tally.sold / done) * 100)}% of those that ended)` : ''}`,
    `${fmtInt(tally.back)} came back`, `${fmtInt(tally.up)} on sale`,
    tally.ended ? `${fmtInt(tally.ended)} ended, mail not read yet` : '',
    `${money(tally.got)} to you after the cut`, tally.lost ? `${money(tally.lost)} in deposits lost` : ''].filter(Boolean).join(' · ');
  return `<div class="panel">
      <div class="results-head"><span>Your auctions · ${summary}</span></div>
      <div class="table-scroll"><table class="grid auctions"><thead><tr>${head}</tr></thead><tbody>${rows}</tbody></table></div>
    </div>`;
}

// The houses a character can sell on: its faction's (Alliance and Horde are separate markets that
// never trade) and the neutral Blackwater one. Every house when the faction isn't known (addon 2.4).
const housesFor = (sources, faction) => (faction ? sources.filter((s) => s.faction === faction || s.faction === 'blackwater') : sources);

// The other house worth comparing with, for an arbitrage: Blackwater from a faction's house; from
// Blackwater, the character's own house.
function otherHouse(sources, here, faction) {
  if (!here) return null;
  if (here.faction === 'blackwater') return faction ? sources.find((s) => s.ruleset === here.ruleset && s.faction === faction) || null : null;
  return sources.find((s) => s.ruleset === here.ruleset && s.faction === 'blackwater') || null;
}

async function renderBags(params, seq) {
  const status = await getStatus();
  if (stale(seq)) return;
  if (!bags.chars) {
    try { bags.chars = JSON.parse(localStorage.getItem(BAGS_KEY) || 'null'); } catch { bags.chars = null; }
  }
  bags.source = status.sources.some((s) => String(s.id) === params.source) ? params.source
    : bags.source || String((status.sources[0] || {}).id || '');
  app.innerHTML = `
    <h1>Your bags</h1>
    <p class="lede">What's in your bags, priced on your faction's auction house, with Blackwater beside it for an
      arbitrage after its 15% cut, and under them your auctions: what you posted with the addon, what sold and for how
      much, and what came back. The Itemdex addon saves all that in its own file; pick that file here. Your browser
      reads it: only the item numbers go to the website, to look up prices.</p>
    <div class="panel steps"><ol>
      <li>With the addon installed (version 2.4 or newer, from the <a href="#/addon">Addon page</a>; 2.7 or newer for your
        auctions), log in. To catch what sold or came back, open your mailbox: the addon reads the auction house's mail
        ("Auction successful", "Auction expired") when the mailbox shows it. Then type <code>/reload</code>, or log out.
        That's when the game writes the addon's file.</li>
      <li>Pick <code>World of Warcraft\\_forever_\\WTF\\Account\\<i>your account</i>\\SavedVariables\\Itemdex.lua</code>
        (not the one in <code>Interface\\AddOns</code>):
        <div class="addon-get"><input type="file" id="bags-file" accept=".lua">
          <button type="button" class="ghost" id="bags-forget"${bags.chars ? '' : ' hidden'}>Forget my bags</button></div>
        This browser keeps what it read until you pick another file or click Forget.</li>
    </ol><div class="sub" id="bags-error"></div></div>
    <div id="bags-body"></div>`;
  $('#bags-file').addEventListener('change', async (e) => {
    const file = e.target.files[0];
    if (!file) return;
    $('#bags-error').textContent = '';
    try {
      bags.chars = bagsFromFile(await file.text());
      bags.who = '';
      bags.prices = null;
      localStorage.setItem(BAGS_KEY, JSON.stringify(bags.chars));
      $('#bags-forget').hidden = false;
      await drawBags();
    } catch (err) {
      $('#bags-error').textContent = `Couldn't read that file: ${err.message}`;
    }
  });
  $('#bags-forget').addEventListener('click', () => {
    localStorage.removeItem(BAGS_KEY);
    Object.assign(bags, { chars: null, who: '', prices: null });
    $('#bags-forget').hidden = true;
    $('#bags-body').innerHTML = '';
  });
  if (bags.chars) await drawBags();
}

// What the addon would do with it, roughly: its rules with their default numbers, on the snapshot
const bagHint = (avg, cheapest, vendor, cut) => {
  if (!avg) return ['no average yet', 'Gear with a random suffix may still get one from similar gear in game.'];
  let price = cheapest === null || cheapest === undefined ? Math.floor(avg * 1.5) : null;
  if (price === null && cheapest <= avg * 1.1) return ['wait', 'Others list it at or near its average: the addon holds it back.'];
  if (price === null) price = cheapest - 1;
  if (vendor && price * (1 - cut) < vendor) return ['vendor it', 'A vendor pays more than this would, after the cut.'];
  return [`post at ${money(price)}`, cheapest === null || cheapest === undefined ? 'Nobody lists it: 150% of its average.'
    : 'Others list it well above average: 1 copper under the cheapest.'];
};

async function drawBags() {
  const body = $('#bags-body');
  const status = await getStatus();
  const names = Object.keys(bags.chars).sort();
  if (!names.includes(bags.who)) {
    bags.who = names.reduce((a, b) => ((bags.chars[b].t || 0) > (bags.chars[a].t || 0) ? b : a), names[0]);
  }
  const char = bags.chars[bags.who];
  const sellable = char.items.filter((x) => !x.bound);
  const parsed = sellable.map((x) => parseItemLink(x.link) || { id: x.id, bonus: [], name: '' });
  // your auctions' items go in the same price lookup, after the bags' (500 at most in all)
  const auctions = Array.isArray(char.auctions) ? [...char.auctions].sort((a, b) => (Number(b.t) || 0) - (Number(a.t) || 0)) : null;
  const lookup = parsed.map((p) => ({ id: p.id, bonus: p.bonus }));
  const auctionAt = (auctions || []).map((a) => {
    const l = parseItemLink(a.link) || (a.id ? { id: Number(a.id), bonus: [] } : null);
    if (!l || !l.id || lookup.length >= 500) return -1;
    lookup.push({ id: l.id, bonus: l.bonus });
    return lookup.length - 1;
  });
  if (!bags.prices || bags.prices.who !== bags.who) {
    body.innerHTML = '<div class="panel empty">Looking up prices…</div>';
    const res = await fetch('/api/bags', { method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ items: lookup }) });
    if (!res.ok) throw new Error((await res.json().catch(() => ({}))).error || res.statusText);
    bags.prices = { who: bags.who, ...(await res.json()) };
  }
  const { houses, keys, items } = bags.prices;
  // its own faction's house unless you picked another it can use; Horde's never for an Alliance character
  const usable = housesFor(status.sources, char.faction);
  if (!usable.some((s) => String(s.id) === String(bags.source))) {
    const own = usable.find((s) => s.faction === char.faction) || usable[0];
    bags.source = own ? String(own.id) : bags.source;
  }
  const house = houses.find((h) => String(h.id) === String(bags.source)) || houses[0];
  if (house) bags.source = String(house.id);
  const there = otherHouse(status.sources, status.sources.find((s) => s.id === house.id), char.faction);
  const away = there && houses.find((h) => h.id === there.id);  // the arbitrage check: Blackwater, or home from it
  // one line per item and bag (stacks of it added up), soulbound items too
  const lines = new Map();
  sellable.forEach((x, n) => {
    const key = keys[n];
    const id = `${x.bag}|${key}`;
    const line = lines.get(id) || { bag: x.bag, key, count: 0, link: parsed[n] };
    line.count += Number(x.n) || 1;
    lines.set(id, line);
  });
  for (const x of char.items.filter((it) => it.bound)) {
    const id = `${x.bag}|bound|${x.id}`;
    const line = lines.get(id) || { bag: x.bag, bound: true, count: 0, link: parseItemLink(x.link) || { id: x.id, name: '' } };
    line.count += Number(x.n) || 1;
    lines.set(id, line);
  }
  const net = (it, h) => { const p = it && h && it.houses[String(h.id)]; return p && p.avg ? p.avg * (1 - h.cut) : 0; };
  let worth = 0;
  let gain = 0;  // what selling there instead of here nets in all, for the lines where there nets more
  for (const line of lines.values()) {
    const it = items[line.key];
    if (line.bound || !it) continue;
    const here = it.houses[String(house.id)];
    if (here && here.avg) worth += here.avg * line.count;
    if (away && net(it, away) > net(it, house)) gain += (net(it, away) - net(it, house)) * line.count;
  }
  const awayName = away ? away.name : 'Blackwater';
  const COLS = [
    ['Item', "The item. Hover it for its tooltip, as in game"],
    ['Count', 'How many you carry, all stacks in that bag together'],
    ['Usual price', "Each, on this auction house: what it sold for over the last 7 days when at least 5 sold, else its regular price (the median market price over 14 days), else the long-term average. The average the addon sells by."],
    ['Cheapest now', 'The lowest listing at the last hourly snapshot (yours included, if you listed it), and how many are listed'],
    ['Sold / day', 'How many sold per day over the last 7 days, estimated from the snapshots'],
    ['Worth', 'Count × usual price here, before the auction house cut'],
    [`At ${awayName}`, `An arbitrage check: how much more it nets at ${awayName}, each, after that house's cut (15% at Blackwater, 5% at a faction house) against this one's. Blackwater's deposits are much bigger, up to 3 times the vendor price for a 24-hour auction, so a small edge isn't worth the trip. Alliance and Horde never trade, so the other faction's house isn't offered.`],
    ['The addon would', "Its rules with their default numbers, on the website's snapshot. In game it checks the live auction house first."],
  ];
  const head = COLS.map(([label, help], n) => `<th${n ? ' class="num"' : ''} title="${esc(help)}">${label}</th>`).join('');
  const byBag = [...lines.values()].sort((a, b) => a.bag - b.bag);
  let rows = '';
  let lastBag = null;
  for (const line of byBag) {
    if (line.bag !== lastBag) {
      lastBag = line.bag;
      const count = byBag.filter((l) => l.bag === line.bag).length;
      rows += `<tr class="bag-row"><td colspan="8">${esc(BAG_NAMES[line.bag] || `Bag ${line.bag}`)} · ${fmtInt(count)} ${count === 1 ? 'item' : 'items'}</td></tr>`;
    }
    const it = line.bound ? null : items[line.key];
    const name = it && it.known ? it.name : line.link.name || `Item #${line.link.id}`;
    const ref = it && it.variant_id ? { item_id: it.item_id, variant_id: it.variant_id } : { item_id: line.link.id };
    const href = it && it.known ? `#/item/${it.item_id}?source=${house.id}${it.variant_id ? `&variant=${it.variant_id}` : ''}` : '';
    const nameHtml = href ? `<a class="name ${qClass(it.quality)}" href="${esc(href)}">${esc(name)}</a>` : `<span class="name">${esc(name)}</span>`;
    const sub = line.bound ? 'soulbound: not for the auction house' : it ? [it.subclass_name || it.class_name, it.required_level ? `level ${it.required_level}` : ''].filter(Boolean).join(' · ') : '';
    const cell = `<td><div class="itemcell"${tipAttr(ref)}>${icon(it && it.icon, it && it.quality)}<div class="meta">${nameHtml}<div class="sub">${esc(sub)}</div></div></div></td>`;
    if (line.bound || !it || !it.known) {
      rows += `<tr class="off">${cell}<td class="num">${fmtInt(line.count)}</td><td colspan="6" class="muted">${line.bound ? '' : 'not seen on the auction house'}</td></tr>`;
      continue;
    }
    const here = it.houses[String(house.id)] || {};
    const more = away ? net(it, away) - net(it, house) : 0;
    const bestCell = !away || !net(it, away) ? '<span class="muted">–</span>'
      : more <= 0 ? '<span class="muted">no gain</span>'
        : `+${money(more)}<div class="sub">${net(it, house) ? `+${Math.round((net(it, away) / net(it, house) - 1) * 100)}% net` : 'none here'}</div>`;
    const [hint, why] = bagHint(here.avg, here.cheapest, it.vendor, house.cut);
    rows += `<tr>${cell}<td class="num">${fmtInt(line.count)}</td>
      <td class="num">${here.avg ? money(here.avg) : '<span class="muted">–</span>'}</td>
      <td class="num">${here.cheapest ? `${money(here.cheapest)}<div class="sub">${fmtInt(here.listed)} listed</div>` : '<span class="muted">none</span>'}</td>
      <td class="num">${here.sold_day === null || here.sold_day === undefined ? '<span class="muted">–</span>' : soldText(here.sold_day)}</td>
      <td class="num">${here.avg ? money(here.avg * line.count) : '<span class="muted">–</span>'}</td>
      <td class="num">${bestCell}</td>
      <td class="num" title="${esc(why)}">${esc(hint)}</td></tr>`;
  }
  const when = char.t ? ago(char.t) : 'unknown';
  body.innerHTML = `
    <form class="filters" id="bags-form" autocomplete="off">
      ${names.length > 1 ? selectField('who', 'Character', names.map((x) => [x, x]), bags.who) : ''}
      <label class="field"><span>Auction house</span><select name="source">${houseOptions(usable, bags.source)}</select></label>
    </form>
    ${char.faction ? '' : '<p class="sub">This file is from addon 2.4, which didn\'t note your faction: pick your own auction house. Addon 2.5 notes it, and then only your faction\'s house and Blackwater are offered.</p>'}
    <div class="panel">
      <div class="results-head"><span>${esc(bags.who)}'s bags, saved ${esc(when)} · ${fmtInt(lines.size)} items ·
        worth ${money(worth)} here at usual prices${gain > 0 ? ` · ${money(gain)} more if the lines that net more at ${esc(awayName)} sell there` : ''}</span></div>
      <div class="table-scroll"><table class="grid bags"><thead><tr>${head}</tr></thead><tbody>${rows}</tbody></table></div>
    </div>
    ${auctionsPanel(auctions, auctionAt, bags.prices, house)}`;
  const form = $('#bags-form');
  form.addEventListener('change', async () => {
    if (form.who && form.who.value !== bags.who) { bags.who = form.who.value; bags.prices = null; }
    bags.source = form.source.value;
    history.replaceState(null, '', hashFor('bags', { source: bags.source }));
    try { await drawBags(); } catch (err) { $('#bags-error').textContent = `Couldn't look up prices: ${err.message}`; }
  });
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

// Sold per day, and under it the price they usually sold at (the middle one's).
function salesCell(r) {
  if (r.sold_day === null || r.sold_day === undefined) return '<span class="muted" title="Needs two snapshots an hour apart">–</span>';
  return `<span title="${fmtInt(r.sold7 || 0)} sold over the last 7 days (estimated)">${soldText(r.sold_day)} / day</span>`
    + `${r.sale_price ? `<div class="sub" title="What the middle one sold for">usually ${money(r.sale_price)}</div>` : ''}`;
}

function salesTile(c) {
  if (c.sold_day === null || c.sold_day === undefined) {
    return tile('Sold (est.)', '<span class="muted">watching…</span>', 'needs two snapshots an hour apart', SALE_HELP);
  }
  return tile('Sold (est.)', `${soldText(c.sold_day)} <span class="sub">/ day</span>`,
    c.sale_price ? `usually for ${money(c.sale_price)} · last 7 days` : 'none seen sold this week', SALE_HELP);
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

// ------------------------------------------------------------------------------ the Lab (unlisted)

// Our trading experiment: the strategy playbook, the market numbers behind it, and a log of what we
// tried. Not in the menu; open #/lab. The documents are Markdown files in /static/lab/.
const LAB_TABS = [['playbook', 'Playbook'], ['flips', 'E1 Gap flips'], ['top', 'Best & worst sellers'], ['demand', 'Demand'],
  ['timing', 'Timing'], ['price', 'Price & speed'], ['journal', 'Journal'], ['guide', 'Guide']];
const LAB_DOCS = ['playbook', 'journal', 'guide'];
const LAB_GROUPS = [['item', 'Items'], ['base', 'Base items'], ['suffix', 'Suffixes'], ['class', 'Categories']];
const SOLD_SHARE_HELP = 'Of the auctions that ended (bought, ran out or cancelled) over the last two weeks, the share that were bought. A stack bought a few at a time counts for the share of it that sold.';
const TO_SELL_HELP = 'Average hours from first showing up to being bought, for those whose listing was seen.';
let labState = null;

async function renderLab(params, seq) {
  const [status, classes] = await Promise.all([getStatus(), getClasses()]);
  if (stale(seq)) return;
  const st = {
    tab: LAB_TABS.some(([k]) => k === params.tab) ? params.tab : 'playbook',
    source: status.sources.some((s) => String(s.id) === params.source) ? params.source : String(status.sources[0]?.id ?? ''),
    group: LAB_GROUPS.some(([k]) => k === params.group) ? params.group : 'item',
    by: params.by === 'gold' ? 'gold' : 'units',
    class: params.class || '',
    metric: params.metric === 'units' ? 'units' : 'share',
    chart: params.chart === 'units' ? 'units' : 'chance',
  };
  labState = st;
  document.title = 'Lab · Itemdex';
  const doc = LAB_DOCS.includes(st.tab);
  app.innerHTML = `
    <h1>Lab</h1>
    <p class="lede">Our experiment: can an AI find ways to make gold in a real player market? Here are the plan, the
      numbers behind it, and a log of what we tried. This page is unlisted, like the Addon page.</p>
    <div class="filters lab-top">
      <div class="seg lab-tabs" role="group" aria-label="Lab sections">${LAB_TABS.map(([k, label]) =>
        `<button type="button" data-tab="${k}" aria-pressed="${k === st.tab}">${label}</button>`).join('')}</div>
      <div class="lab-pickers"${doc ? ' hidden' : ''}>
        <label class="field"><span>Auction house</span><select id="lab-source">${houseOptions(status.sources, st.source)}</select></label>
        ${['flips', 'demand'].includes(st.tab) ? '' : selectField('class', 'Category', [['', 'All'], ...classes.map((c) => [c.id, c.name])], st.class)}
      </div>
    </div>
    <div class="panel lab-body" id="lab-body"><div class="empty">Loading…</div></div>`;
  $$('[data-tab]').forEach((b) => b.addEventListener('click', () => labGo({ tab: b.dataset.tab })));
  $('#lab-source').addEventListener('change', (e) => labGo({ source: e.target.value }));
  const cls = $('.lab-pickers select[name="class"]');
  if (cls) cls.addEventListener('change', (e) => labGo({ class: e.target.value }));
  const body = $('#lab-body');
  if (doc) return labDoc(body, st.tab);
  if (!st.source) {
    body.innerHTML = `<div class="empty">${emptyDeals(status)}</div>`;
    return undefined;
  }
  if (st.tab === 'top') return labTop(body, st);
  if (st.tab === 'demand') return labDemand(body, st);
  if (st.tab === 'flips') return labFlips(body, st);
  if (st.tab === 'timing') return labTiming(body, st);
  return labPrice(body, st);
}

function labGo(changes) {
  location.hash = hashFor('lab', { ...labState, ...changes });
}

async function labDoc(box, name) {
  const res = await fetch(`/static/lab/${name}.md?v=${Date.now()}`, { cache: 'no-store' });  // always the latest edit
  if (!res.ok) {
    box.innerHTML = `<div class="empty">${name === 'playbook' ? 'The playbook is being written.' : 'Nothing here yet.'}</div>`;
    return;
  }
  box.innerHTML = `<article class="prose lab-doc">${markdown(await res.text())}</article>`;
}

// Which items sell and which don't: how many sell how well, as a histogram, then the best and the
// worst of them as bars (lab.sellers); the full list of best sellers by amount goes below.
const SELLER_CHARTS = [['chance', 'Sell chance'], ['units', 'Sold a day']];

function drawSellers(el, d, st) {
  const chance = d.by === 'chance';
  const seg = `<div class="lab-controls"><div class="seg">${SELLER_CHARTS.map(([k, label]) =>
    `<button type="button" data-chart="${k}" aria-pressed="${k === d.by}">${label}</button>`).join('')}</div></div>`;
  const intro = chance ? `<b>Sell chance</b>: of an item's auctions that ended over the last two weeks while fairly priced
      (0.9 to 1.1× its regular price), the share that were bought. A stack bought a few at a time counts for the share of it
      that sold (since 20 December: before, only stacks bought whole counted, so some cloth, potions and ammo still look slow
      until those auctions age out). Only items with ${d.min_ended} or more such auctions count: with fewer, one lucky sale
      would look like a best seller.`
    : `<b>Sold a day</b>: how many units of an item sold a day over the last week, estimated${d.watched_days ? ` from
      ${d.watched_days} days of hourly snapshots` : ''}, for every item listed now.`;
  if (!d.items) {
    el.innerHTML = `${seg}<p class="sub">${intro}</p><div class="empty">${chance ? `No item here has had ${d.min_ended} fairly
      priced auctions end yet: this fills in as snapshots come in.` : 'No sales seen on this auction house yet: they need two hourly snapshots.'}</div>`;
    $$('[data-chart]', el).forEach((b) => b.addEventListener('click', () => labGo({ chart: b.dataset.chart })));
    return;
  }
  const last = d.bins.length - 1;
  const finding = chance
    ? `<b>Half of these items sell at least ${Math.round(d.median * 100)}% of the time.</b> Of ${fmtInt(d.items)}, ${fmtInt(d.bins[last].items)} sell
      nine times in ten or better, and ${fmtInt(d.bins[0].items)} less than once in ten.`
    : `<b>Half of these items sell ${d.median > 0 ? `at least ${soldText(d.median)} a day` : 'less than one a week'}.</b> Of ${fmtInt(d.items)}
      listed, ${fmtInt(d.bins[0].items)} sold none at all this week.`;
  const top = Math.max(...d.bins.map((b) => b.items));
  const share = (n) => `${n && n / d.items < 0.01 ? 'under 1' : Math.round((n / d.items) * 100)}%`;
  const cols = d.bins.map((b, n) => `<div class="hist-col" tabindex="0" role="img" data-n="${n}"
      aria-label="${esc(`${b.label}: ${fmtInt(b.items)} ${b.items === 1 ? 'item' : 'items'}, ${share(b.items)}`)}"><div class="hist-plot"><span class="hist-n">${fmtInt(b.items)}</span>
      ${b.items ? `<span class="hist-bar" style="--h:${(b.items / top).toFixed(4)}"></span>` : ''}</div><span class="hist-x">${esc(b.label)}</span></div>`).join('');
  const worst = chance ? d.worst : d.worst.filter((r) => r.days !== null);
  const slowest = Math.max(1, ...worst.map((r) => r.days || 0));
  const busiest = Math.max(1, ...d.best.map((r) => r.units_day));
  const row = (r, n, bad) => {
    let value;
    let width;
    let sub;
    if (chance) {
      value = `${Math.round(r.share * 100)}%`;
      width = r.share;
      sub = `sold ${fmtInt(r.sold)} of ${fmtInt(r.ended)} · ${r.listed ? `${fmtInt(r.listed)} listed now` : 'none listed now'}`;
    } else if (bad) {
      value = r.days === null ? 'none sold' : `${fmtInt(Math.max(1, Math.round(r.days)))} days`;
      width = r.days === null ? 0 : r.days / slowest;
      sub = `${fmtInt(r.listed)} listed in ${fmtInt(r.auctions)} auctions · ${r.units_day ? `${soldText(r.units_day)} sold a day` : 'none sold this week'}`;
    } else {
      value = `${soldText(r.units_day)} a day`;
      width = r.units_day / busiest;
      sub = `${fmtInt(r.listed)} listed now${r.days === null ? '' : ` · ${r.days < 1 ? 'under a day' : `${fmtInt(Math.round(r.days))} ${Math.round(r.days) === 1 ? 'day' : 'days'}`} of stock`}`;
    }
    const href = `#/item/${r.item_id}?source=${st.source}&variant=${r.variant_id}`;
    return `<li class="seller"><span class="sub num">${n + 1}</span>
      <div class="itemcell"${tipAttr(r)}>${icon(r.icon, r.quality, 28)}<div class="meta"><a class="name ${qClass(r.quality)}" href="${esc(href)}">${esc(r.name)}</a>
        <div class="sub">${esc(sub)}</div></div></div>
      <div class="seller-bar"><span class="bar" style="width:${(width * 100).toFixed(1)}%"></span><span class="val">${esc(value)}</span></div></li>`;
  };
  const worstNote = chance ? 'Listed at a fair price, these seldom find a buyer: skip them, however cheap.'
    : `The slowest to clear, of items with ${d.slow_auctions} or more auctions up: the days it would take to sell what's listed.`;
  el.innerHTML = `${seg}<p class="sub">${intro}</p>
    <p class="hist-finding">${finding}</p>
    <div class="hist" style="--cols:${d.bins.length}">${cols}</div>
    <p class="sub hist-axis">${chance ? 'Share of its fairly priced auctions that sold' : 'Units sold a day'} · how many items</p>
    <details class="tableview"><summary>Show as a table</summary><div class="table-scroll"><table class="grid compact"><thead><tr>
      <th>${chance ? 'Sell chance' : 'Sold a day'}</th><th class="num">Items</th><th class="num">Share of items</th></tr></thead><tbody>
      ${d.bins.map((b) => `<tr><td>${esc(b.label)}</td><td class="num">${fmtInt(b.items)}</td><td class="num">${share(b.items)}</td></tr>`).join('')}
      </tbody></table></div></details>
    <div class="sellers">
      <section><h3>Best sellers</h3><p class="sub">${chance ? 'The surest to sell, counting how many auctions back it up: 40 of 40 ranks over 10 of 10.' : 'What buyers take the most of.'}</p>
        <ol class="seller-list">${d.best.map((r, n) => row(r, n, false)).join('')}</ol></section>
      <section><h3>Worst sellers</h3><p class="sub">${worstNote}</p>
        ${d.worst.length ? `<ol class="seller-list">${d.worst.map((r, n) => row(r, n, true)).join('')}</ol>`
          : `<div class="empty small">No item here has ${d.slow_auctions} auctions up.</div>`}</section>
    </div>`;
  $$('[data-chart]', el).forEach((b) => b.addEventListener('click', () => labGo({ chart: b.dataset.chart })));
  const tip = document.createElement('div');
  tip.className = 'tooltip';
  tip.hidden = true;
  $('.hist', el).append(tip);
  $$('.hist-col', el).forEach((col) => {
    const show = () => {
      const b = d.bins[Number(col.dataset.n)];
      tip.innerHTML = `<div class="t">${esc(chance ? `sells ${b.label} of the time` : b.label === 'none' ? 'none sold this week' : `${b.label} sold a day`)}</div>
        <b>${fmtInt(b.items)} ${b.items === 1 ? 'item' : 'items'}</b> <span class="sub">${share(b.items)} of them</span>`;
      tip.hidden = false;
      // beside the bar, not over its count: to the right, or the left at the right-hand end
      const right = col.offsetLeft + col.offsetWidth + 6;
      tip.style.left = `${right + tip.offsetWidth <= col.parentElement.clientWidth ? right : Math.max(0, col.offsetLeft - tip.offsetWidth - 6)}px`;
    };
    col.addEventListener('mouseenter', show);
    col.addEventListener('focus', show);
    col.addEventListener('mouseleave', () => { tip.hidden = true; });
    col.addEventListener('blur', () => { tip.hidden = true; });
  });
}

async function labTop(box, st) {
  const where = { source: st.source, class: st.class };
  const [chart, { rows }] = await Promise.all([api('lab/sellers', { ...where, by: st.chart }),
    api('lab/top', { ...where, group: st.group, by: st.by, limit: 100 })]);
  if (labState !== st) return;  // another tab or house since
  const seg = (attr, options, current) => `<div class="seg">${options.map(([k, label]) =>
    `<button type="button" data-${attr}="${k}" aria-pressed="${k === current}">${label}</button>`).join('')}</div>`;
  const goods = st.group === 'item' || st.group === 'base';
  const body = rows.map((r, n) => {
    const href = r.item_id ? `#/item/${r.item_id}?source=${st.source}${r.variant_id ? `&variant=${r.variant_id}` : ''}` : '';
    const name = href ? `<a class="name ${qClass(r.quality)}" href="${esc(href)}">${esc(r.name)}</a>` : `<b>${esc(r.name)}</b>`;
    const what = goods
      ? `<div class="itemcell"${r.variant_id ? tipAttr({ item_id: r.item_id, variant_id: r.variant_id }) : ''}>${icon(r.icon, r.quality)}<div class="meta">${name}${st.group === 'base' && r.variants > 1 ? `<div class="sub">${fmtInt(r.variants)} suffixes</div>` : ''}</div></div>`
      : `${name}<div class="sub">${fmtInt(r.items)} ${r.items === 1 ? 'item' : 'items'}</div>`;
    return `<tr><td class="num sub">${n + 1}</td><td>${what}</td>
      <td class="num">${soldText(r.units_day)}</td><td class="num">${money(r.gold_day)}</td><td class="num">${money(r.avg_price)}</td>
      <td class="num">${fmtInt(r.listed)}</td>
      <td class="num" title="${fmtInt(r.ended)} ended">${r.sold_share === null ? '<span class="muted">–</span>' : `${Math.round(r.sold_share * 100)}%`}</td>
      <td class="num">${r.hours_to_sell === null ? '<span class="muted">–</span>' : `${r.hours_to_sell} h`}</td></tr>`;
  }).join('');
  const what = { item: 'Item', base: 'Base item (all suffixes)', suffix: 'Suffix', class: 'Category' }[st.group];
  box.innerHTML = `<h2 class="lab-h">Which items sell, and which don't</h2><div id="lab-sellers"></div>
    <h2 class="lab-h lab-next">Every best seller, by amount</h2>
    <div class="lab-controls">${seg('group', LAB_GROUPS, st.group)}${seg('by', [['units', 'Units a day'], ['gold', 'Gold a day']], st.by)}</div>
    ${rows.length ? `<div class="table-scroll"><table class="grid"><thead><tr><th class="num">#</th><th>${what}</th>
      <th class="num" title="${esc(SALE_HELP)}">Sold a day</th><th class="num">Gold a day</th><th class="num" title="What the middle one sold for">Usual sale</th>
      <th class="num">Listed now</th><th class="num" title="${esc(SOLD_SHARE_HELP)}">Sold share</th>
      <th class="num" title="${esc(TO_SELL_HELP)}">Time to sell</th></tr></thead><tbody>${body}</tbody></table></div>`
      : '<div class="empty">No sales seen on this auction house yet: they need two hourly snapshots.</div>'}
    <p class="sub lab-note">Sales are estimates over the last week (see the Deals page's "How deals are found"). Sold share and time to sell come from auctions that ended over the last two weeks, counted since the Lab started tracking them.</p>`;
  drawSellers($('#lab-sellers'), chart, st);
  $$('[data-group]', box).forEach((b) => b.addEventListener('click', () => labGo({ group: b.dataset.group })));
  $$('[data-by]', box).forEach((b) => b.addEventListener('click', () => labGo({ by: b.dataset.by })));
}

// Which random-suffix gear sells: suffix by kind of gear, as a heatmap (dataviz: magnitude on a grid,
// one hue from dark to light on the dark surface, 2px gaps, a hover and focus readout per cell, a
// table view). Too few ended auctions to say: an empty cell, not a color.
const DEMAND_METRICS = [['share', 'Sell chance'], ['units', 'Sold a day']];
const HEAT_MIN_ENDED = 10;  // ended auctions a cell needs before its sell chance is shown
const HEAT_SHORT = { cloth: 'Cloth', leather: 'Leather', mail: 'Mail', plate: 'Plate', cloak: 'Cloaks', jewelry: 'Rings etc.',
  shield: 'Off-hands', 'one-hand': '1-hand', 'two-hand': '2-hand', ranged: 'Ranged' };
// the dataviz blue ramp, its dark-surface order: near zero sinks into the surface, the most is brightest
const HEAT_RAMP = ['#0e3d7e', '#1757ac', '#2370cd', '#338ced', '#6aabf1', '#9dc8f7'];

function heatColor(t) {
  const x = Math.max(0, Math.min(1, t)) * (HEAT_RAMP.length - 1);
  const i = Math.min(HEAT_RAMP.length - 2, Math.floor(x));
  const [a, b] = [HEAT_RAMP[i], HEAT_RAMP[i + 1]].map((h) => [1, 3, 5].map((k) => parseInt(h.slice(k, k + 2), 16)));
  const f = x - i;
  return `rgb(${a.map((v, k) => Math.round(v + (b[k] - v) * f)).join(',')})`;
}

async function labDemand(box, st) {
  const data = await api('lab/demand', { source: st.source });
  const metric = st.metric;
  box.innerHTML = `
    <h2 class="lab-h">Which gear sells: by kind of gear</h2>
    <p class="sub">Weapons and armor on this auction house only: each faction's house is its own market. Rows are the
      random suffixes (only greens have one), the best sellers first, then gear without a suffix by quality.
      <b>Sell chance</b>: of the auctions that ended over the last two weeks while priced fairly (0.9 to 1.1× the
      item's regular price), the share that were bought; a cell needs ${HEAT_MIN_ENDED} ended auctions. <b>Sold a
      day</b>: estimated over the last week. The buying rule leans on these when an item has little history of its
      own.</p>
    <div class="lab-controls"><div class="seg">${DEMAND_METRICS.map(([k, label]) =>
      `<button type="button" data-metric="${k}" aria-pressed="${k === metric}">${label}</button>`).join('')}</div></div>
    <div class="heat-wrap" id="lab-heat"></div>
    <p class="sub lab-note">Sales are estimates: an auction that's gone with time left counts as bought, so cancels can
      look like sales. Hover a cell, or tab to it, for its numbers.</p>`;
  $$('[data-metric]', box).forEach((b) => b.addEventListener('click', () => labGo({ metric: b.dataset.metric })));
  heatmap($('#lab-heat'), data, metric);
}

function heatmap(el, data, metric) {
  const rows = data.rows.filter((r) => r.units_day > 0 || r.ended > 0);
  if (!rows.length) {
    el.innerHTML = '<div class="empty">No random-suffix gear has sold or ended here yet: this fills in as snapshots come in.</div>';
    return;
  }
  const kinds = data.kinds;
  const value = (c) => {
    if (!c) return null;
    if (metric === 'share') return c.ended >= HEAT_MIN_ENDED ? c.share : null;
    return c.units_day > 0 ? c.units_day : null;
  };
  const values = rows.flatMap((r) => kinds.map((k) => value(r.cells[k.key]))).filter((v) => v !== null);
  // share: 0 to the next 10% over the highest; sold a day: a log scale, as cells run from 0.1 to hundreds
  const top = metric === 'share' ? Math.max(0.1, Math.ceil(Math.max(0, ...values) * 10) / 10) : Math.max(1, ...values);
  const low = 0.1;
  const scale = (v) => (metric === 'share' ? v / top : Math.log(Math.max(v, low) / low) / Math.log(Math.max(top, low * 10) / low));
  const label = (v) => (metric === 'share' ? `${Math.round(v * 100)}%` : `${soldText(v)} a day`);
  const cellText = (r, k, c) => {
    const head = `<div class="t">${esc(r.suffix)} · ${esc(k.name)}</div>`;
    if (!c) return `${head}none listed or ended`;
    const share = c.ended ? `${Math.round(c.share * 100)}% of ${fmtInt(c.ended)} fairly priced auctions sold` : 'no fairly priced auction has ended yet';
    return `${head}<b>${c.ended >= HEAT_MIN_ENDED || !c.ended ? share : `${share} (too few to show)`}</b>`
      + `<div class="sub">${soldText(c.units_day)} sold a day · ${fmtInt(c.listed)} listed now · ${fmtInt(c.items)} ${c.items === 1 ? 'item' : 'items'}</div>`;
  };
  const firstPlain = rows.find((r) => r.group === 'quality');
  const cells = rows.map((r) => `${r === firstPlain ? `<div class="hgroup" style="grid-column: 1 / -1">Gear without a random
      suffix (only greens have one): the item is just the item. By quality.</div>` : ''}<div class="hl" title="${esc(`${soldText(r.units_day)} sold a day in all`)}">${esc(r.suffix)}</div>${kinds.map((k) => {
    const c = r.cells[k.key];
    const v = value(c);
    const name = `${r.suffix}, ${k.name}: ${v === null ? 'too few to say' : label(v)}`;
    return `<div class="hc${v === null ? ' none' : ''}" tabindex="0" role="img" aria-label="${esc(name)}" data-r="${esc(r.suffix)}" data-k="${esc(k.key)}"${v === null ? '' : ` style="background:${heatColor(scale(v))}"`}></div>`;
  }).join('')}`).join('');
  const stops = [0, 0.25, 0.5, 0.75, 1].map((t) => (metric === 'share' ? t * top : low * (Math.max(top, low * 10) / low) ** t));
  el.innerHTML = `<div class="heat-legend"><span>${esc(label(stops[0]))}</span><span class="bar" style="background:linear-gradient(90deg, ${HEAT_RAMP.join(', ')})"></span>
      <span>${esc(label(stops[4]))}</span><span class="none-key"></span><span>too few to say</span></div>
    <div class="heat" style="grid-template-columns: minmax(120px, max-content) repeat(${kinds.length}, minmax(34px, 1fr))">
      <div></div>${kinds.map((k) => `<div class="hh" title="${esc(k.name)}">${esc(HEAT_SHORT[k.key] || k.name)}</div>`).join('')}${cells}</div>`;
  const tip = document.createElement('div');
  tip.className = 'tooltip';
  tip.hidden = true;
  el.append(tip);
  const byName = Object.fromEntries(rows.map((r) => [r.suffix, r]));
  const show = (cell) => {
    const r = byName[cell.dataset.r];
    const k = kinds.find((x) => x.key === cell.dataset.k);
    tip.innerHTML = cellText(r, k, r.cells[k.key]);
    tip.hidden = false;
    const box = el.getBoundingClientRect();
    const at = cell.getBoundingClientRect();
    tip.style.left = `${Math.max(0, Math.min(box.width - 260, at.left - box.left - 100))}px`;
    tip.style.top = `${at.top - box.top - tip.offsetHeight - 6}px`;
  };
  $$('.hc', el).forEach((cell) => {
    cell.addEventListener('mouseenter', () => show(cell));
    cell.addEventListener('focus', () => show(cell));
    cell.addEventListener('mouseleave', () => { tip.hidden = true; });
    cell.addEventListener('blur', () => { tip.hidden = true; });
  });
  const table = rows.map((r) => `<tr><td>${esc(r.suffix)}</td>${kinds.map((k) => {
    const c = r.cells[k.key];
    if (!c) return '<td class="num"><span class="muted">–</span></td>';
    return `<td class="num">${c.ended ? `${Math.round(c.share * 100)}%<div class="sub">of ${fmtInt(c.ended)}</div>` : '<span class="muted">–</span>'}<div class="sub">${soldText(c.units_day)}/day</div></td>`;
  }).join('')}<td class="num">${r.ended ? `${Math.round(r.share * 100)}%` : '–'}<div class="sub">${soldText(r.units_day)}/day</div></td></tr>`).join('');
  el.insertAdjacentHTML('beforeend', `<details class="tableview"><summary>Show as a table</summary><div class="table-scroll"><table class="grid compact">
    <thead><tr><th>Suffix</th>${kinds.map((k) => `<th class="num">${esc(k.name)}</th>`).join('')}<th class="num">All</th></tr></thead>
    <tbody>${table}</tbody></table></div></details>`);
}

// Experiment E1 (playbook): commodities with a few cheap units under their price wall. Pick some,
// set the budget, and download the plan: the addon buys each at most at its buy price and posts it
// at its post target (1c under the wall).
const FLIP_PICKS = 15;   // the playbook's E1: up to 15 items a session...
const FLIP_BUDGET = 150; // ...on a 150g budget
let flips = null;

async function labFlips(box, st) {
  const data = await api('lab/flips', { source: st.source, limit: 100 });
  flips = { rows: data.rows, source: st.source, cut: data.cut,
    picked: new Set(data.rows.slice(0, FLIP_PICKS).map((r) => r.variant_id)) };
  box.innerHTML = `
    <p class="sub">The playbook's experiment E1: buy the few cheap units under a commodity's <b>wall</b> (the price at which
      a fifth of all units are listed) and post them just under it. Buy at most at wall × 0.95 ÷ 1.12, leaving room for the
      ${Math.round(data.cut * 100)}% cut and a 12% profit. Prices are from the latest snapshot. The addon checks the live
      auction house before each purchase, and when posting it goes 1c under the cheapest seller, never above the wall and
      never under what you paid.</p>
    <div class="lab-controls flip-controls">
      <label class="field"><span>Budget (gold)</span><input type="number" id="flip-budget" min="0" step="any" value="${FLIP_BUDGET}"></label>
      <div class="sub" id="flip-total"></div>
      <button type="button" class="primary" id="flip-download">Download plan for the addon</button>
    </div>
    <div class="sub" id="flip-error"></div>
    <div id="flip-list"></div>`;
  $('#flip-budget').addEventListener('input', drawFlips);
  $('#flip-download').addEventListener('click', downloadFlips);
  drawFlips();
}

// The picked rows in order, each with the units the budget allows (first come, first served).
function flipPlan() {
  let left = Number(toCopper($('#flip-budget').value) || 0) || Infinity;
  return flips.rows.map((r) => {
    const each = r.cost / r.units;
    const units = flips.picked.has(r.variant_id) ? Math.max(0, Math.min(r.units, Math.floor(left / each))) : 0;
    left -= units * each;
    return { ...r, take: units, spend: Math.round(units * each), gain: Math.round(r.profit * (units / r.units)) };
  });
}

function drawFlips() {
  const rows = flipPlan();
  const planned = rows.filter((r) => r.take > 0);
  $('#flip-total').innerHTML = planned.length
    ? `${fmtInt(planned.length)} ${planned.length === 1 ? 'item' : 'items'} · ${fmtInt(planned.reduce((n, r) => n + r.take, 0))} units · `
      + `${money(planned.reduce((n, r) => n + r.spend, 0))} · expected profit ${money(planned.reduce((n, r) => n + r.gain, 0))}`
    : 'Nothing picked.';
  $('#flip-download').disabled = !planned.length;
  const list = $('#flip-list');
  if (!rows.length) {
    list.innerHTML = '<div class="empty">No commodity on this house has a cheap tail under its wall right now.</div>';
    return;
  }
  list.innerHTML = `<div class="table-scroll"><table class="grid"><thead><tr><th></th><th>Item</th>
    <th class="num" title="The price at which a fifth of all units are listed">Wall</th>
    <th class="num" title="The most E1 pays for one: wall × 0.95 ÷ 1.12, room for the auction house's cut and a 12% profit">Buy at most</th>
    <th class="num" title="Units listed at or under the buy price. Ticked but over budget: how many of them your budget buys.">Units</th>
    <th class="num" title="What all those units cost at the prices listed now">Cost</th>
    <th class="num" title="Expected: 1c under the cheapest listing left after your buys, never above the wall. The addon checks the live price when you post.">Post at</th>
    <th class="num" title="If they all sell at the post price, after the auction house's cut. The % is profit over cost.">Profit</th>
    <th class="num" title="${esc(SALE_HELP)}">Sold a day</th></tr></thead><tbody>
    ${rows.map((r) => `<tr class="${flips.picked.has(r.variant_id) ? (r.take ? '' : 'over') : 'off'}">
      <td><input type="checkbox" data-flip="${r.variant_id}" aria-label="Plan ${esc(r.name)}"${flips.picked.has(r.variant_id) ? ' checked' : ''}></td>
      <td><div class="itemcell"${tipAttr(r)}>${icon(r.icon, r.quality)}<div class="meta"><a class="name ${qClass(r.quality)}" href="#/item/${r.item_id}?source=${flips.source}&variant=${r.variant_id}">${esc(r.name)}</a>
        <div class="sub">${fmtInt(r.listed)} listed in ${fmtInt(r.auctions)} auctions</div></div></div></td>
      <td class="num">${money(r.wall)}</td><td class="num">${money(r.buy_at)}</td>
      <td class="num">${flips.picked.has(r.variant_id) && r.take < r.units ? `${fmtInt(r.take)} of ${fmtInt(r.units)}` : fmtInt(r.units)}</td>
      <td class="num">${money(r.cost)}</td><td class="num">${money(r.post)}</td>
      <td class="num">${money(r.profit)}<div class="sub">${Math.round(r.margin * 100)}%</div></td>
      <td class="num">${r.sold_day === null || r.sold_day === undefined ? '<span class="muted">–</span>' : soldText(r.sold_day)}</td></tr>`).join('')}
    </tbody></table></div>`;
  $$('[data-flip]', list).forEach((box) => box.addEventListener('change', () => {
    const vid = Number(box.dataset.flip);
    if (box.checked) flips.picked.add(vid);
    else flips.picked.delete(vid);
    drawFlips();
  }));
}

async function downloadFlips() {
  const plan = flipPlan().filter((r) => r.take > 0);
  const error = $('#flip-error');
  error.textContent = '';
  try {
    const res = await fetch('/api/addon/data', {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        source: flips.source, budget: Number(toCopper($('#flip-budget').value) || 0),
        items: plan.map((r) => ({ variant_id: r.variant_id, max: r.buy_at, units: r.take })),
        targets: plan.map((r) => ({ variant_id: r.variant_id, price: r.cap, floor: r.floor,
          note: 'E1 gap flip: 1c under the cheapest, at most the wall' })),
      }),
    });
    if (!res.ok) throw new Error((await res.json().catch(() => ({}))).error || res.statusText);
    const link = document.createElement('a');
    link.href = URL.createObjectURL(await res.blob());
    link.download = 'Data.lua';
    document.body.appendChild(link);
    link.click();
    link.remove();
  } catch (err) {
    error.textContent = `Couldn't make the plan: ${err.message}`;
  }
}

// "3 PM" for a UTC hour of the day, in the viewer's time zone.
function localHour(utcHour) {
  const now = new Date();
  const t = Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate(), utcHour);
  return new Date(t).toLocaleTimeString([], { hour: 'numeric' });
}

// The 24 hours in the viewer's day order (midnight first), as UTC hours.
function hoursInLocalOrder() {
  const now = new Date();
  return [...Array(24).keys()].sort((a, b) => {
    const at = (h) => new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate(), h)).getHours();
    return at(a) - at(b);
  });
}

async function labTiming(box, st) {
  const data = await api('lab/hours', { source: st.source, class: st.class });
  const byHour = Object.fromEntries(data.hours.map((r) => [r.hour, r]));
  const order = hoursInLocalOrder();
  const sold = order.map((h) => {
    const r = byHour[h];
    return { label: localHour(h), value: r.units,
      tip: `<div class="t">${esc(localHour(h))} to ${esc(localHour((h + 1) % 24))}</div>`
        + (r.units === null ? 'not watched yet' : `${fmtInt(Math.round(r.units))} units an hour · ${moneyText(r.gold)}<div class="sub">over ${fmtInt(r.watched)} ${r.watched === 1 ? 'hour' : 'hours'} watched</div>`) };
  });
  const listed = order.map((h) => {
    const r = byHour[h];
    return { label: localHour(h), value: r.fair_share === null ? null : r.fair_share * 100,
      tip: `<div class="t">Listed ${esc(localHour(h))} to ${esc(localHour((h + 1) % 24))}</div>`
        + (r.fair_ended ? `${Math.round(r.fair_share * 100)}% of ${fmtInt(r.fair_ended)} fairly priced auctions sold`
          + `${r.fair_hours !== null ? ` · ${r.fair_hours} h to sell` : ''}<div class="sub">all prices: ${r.all_share === null ? '–' : `${Math.round(r.all_share * 100)}%`} of ${fmtInt(r.all_ended)}</div>`
          : 'none ended yet') };
  });
  box.innerHTML = `
    <h2 class="lab-h">When things sell</h2>
    <p class="sub">Units bought an hour, by the hour of day (your time), averaged over the hours watched (${fmtInt(data.watched_hours)} so far).</p>
    <div class="chart lab-chart" id="lab-sold"></div>
    <h2 class="lab-h">Does listing time matter?</h2>
    <p class="sub">Of the auctions listed in each hour at a fair price (0.9 to 1.1× the regular price), the share that sold. Each hour needs several days of data before hours can be compared.</p>
    <div class="chart lab-chart" id="lab-listed"></div>`;
  barChart($('#lab-sold'), sold, { format: (v) => fmtInt(Math.round(v)), label: 'Units sold an hour, by hour of day', unit: 'Units an hour' });
  barChart($('#lab-listed'), listed, { format: (v) => `${Math.round(v)}%`, max: 100, label: 'Share sold by the hour listed', unit: 'Sold share' });
}

async function labPrice(box, st) {
  const data = await api('lab/sellthrough', { source: st.source, class: st.class });
  const bars = data.buckets.map((b) => ({ label: b.label, value: b.share === null ? null : b.share * 100,
    tip: `<div class="t">Priced ${esc(b.label)} the regular price</div>`
      + (b.ended ? `${Math.round(b.share * 100)}% of ${fmtInt(b.ended)} ended auctions sold${b.hours !== null ? `<div class="sub">${b.hours} h to sell on average</div>` : ''}` : 'none ended yet') }));
  box.innerHTML = `
    <h2 class="lab-h">How price changes the odds of selling</h2>
    <p class="sub">Every auction that ended (bought, ran out or cancelled) sorted by its price against the item's regular price (its market price while it has none): the share bought at each level. ${fmtInt(data.ended)} ended over ${fmtInt(data.days)} ${data.days === 1 ? 'day' : 'days'} so far.</p>
    <div class="chart lab-chart" id="lab-price"></div>`;
  barChart($('#lab-price'), bars, { format: (v) => `${Math.round(v)}%`, max: 100, label: 'Share sold by price level', unit: 'Sold share' });
}

// One-series bar chart with a hover tooltip per bar and a table view (dataviz: thin marks, 2px gaps,
// rounded data ends on the baseline, recessive grid, one hue). bars: [{label, value|null, tip}]
function barChart(el, bars, { format, max = null, label = '', unit = '' } = {}) {
  const W = 760; const H = 230; const m = { l: 44, r: 8, t: 10, b: 28 };
  const values = bars.map((b) => b.value).filter((v) => v !== null && v !== undefined);
  if (!values.length || Math.max(...values) <= 0 && max === null) {
    el.innerHTML = '<div class="empty">Nothing measured yet: this fills in as snapshots come in.</div>';
    el.classList.add('chart-empty');
    return;
  }
  const ticks = linearTicks(0, max ?? Math.max(...values), 4);
  const top = Math.max(max ?? 0, ticks[ticks.length - 1], ...values);
  const svg = svgEl('svg', { viewBox: `0 0 ${W} ${H}`, role: 'img', 'aria-label': label });
  const y = (v) => m.t + (H - m.t - m.b) * (1 - v / top);
  for (const t of ticks) {
    svgEl('line', { x1: m.l, x2: W - m.r, y1: y(t), y2: y(t), stroke: 'var(--line)', 'stroke-width': 1 }, svg);
    svgEl('text', { x: m.l - 6, y: y(t) + 4, 'text-anchor': 'end' }, svg).textContent = format(t);
  }
  const slot = (W - m.l - m.r) / bars.length;
  const width = Math.max(2, slot - 2);
  const every = bars.length > 12 ? 3 : 1;
  const tip = document.createElement('div');
  tip.className = 'tooltip';
  tip.hidden = true;
  bars.forEach((b, i) => {
    const x = m.l + i * slot + 1;
    const base = H - m.b;
    if (b.value) {
      const yy = y(b.value);
      const r = Math.min(4, width / 2, base - yy);
      svgEl('path', { d: `M${x},${base}V${yy + r}Q${x},${yy} ${x + r},${yy}H${x + width - r}Q${x + width},${yy} ${x + width},${yy + r}V${base}Z`,
        fill: 'var(--series-1)' }, svg);
    }
    if (i % every === 0) svgEl('text', { x: x + width / 2, y: H - 8, 'text-anchor': 'middle' }, svg).textContent = b.label;
    const hit = svgEl('rect', { x: m.l + i * slot, y: m.t, width: slot, height: H - m.t - m.b, fill: 'transparent' }, svg);
    hit.addEventListener('mouseenter', () => {
      tip.innerHTML = b.tip;
      tip.hidden = false;
      const box = el.getBoundingClientRect();
      const sx = box.width / W;
      tip.style.left = `${Math.min(box.width - 180, Math.max(0, (x + width / 2) * sx - 60))}px`;
      tip.style.top = `${Math.max(0, y(b.value || 0) * sx - 64)}px`;
    });
    hit.addEventListener('mouseleave', () => { tip.hidden = true; });
  });
  svgEl('line', { x1: m.l, x2: W - m.r, y1: H - m.b + 0.5, y2: H - m.b + 0.5, stroke: 'var(--axis)', 'stroke-width': 1 }, svg);
  el.innerHTML = '';
  el.append(svg, tip);
  const rows = bars.map((b) => `<tr><td>${esc(b.label)}</td><td class="num">${b.value === null || b.value === undefined ? '–' : esc(format(b.value))}</td></tr>`).join('');
  el.insertAdjacentHTML('beforeend', `<details class="tableview"><summary>Show as a table</summary><div class="table-scroll"><table class="grid compact">
    <thead><tr><th></th><th class="num">${esc(unit)}</th></tr></thead><tbody>${rows}</tbody></table></div></details>`);
}

// A small Markdown renderer for the Lab's documents: headings, paragraphs, lists, tables, quotes,
// code, bold, italics, strikethrough, inline code and links. Lists nest by indentation. Everything is escaped first.
const LIST_ITEM = /^(\s*)([-*]|\d+\.)\s+/;
const BLOCK_START = /^(#{1,4}\s|```|>|\s*([-*]|\d+\.)\s+)/;

function markdown(src) {
  const inline = (s) => esc(s)
    .replace(/`([^`]+)`/g, '<code>$1</code>')
    .replace(/\*\*([^*]+)\*\*/g, '<b>$1</b>')
    .replace(/~~([^~]+)~~/g, '<s>$1</s>')
    .replace(/(^|[^*])\*([^*\s][^*]*)\*/g, '$1<i>$2</i>')
    .replace(/\[([^\]]+)\]\(((?:https?:\/\/|#|\/)[^)\s]*)\)/g, (_, text, href) => `<a href="${href}"${href.startsWith('http') ? ' target="_blank" rel="noopener"' : ''}>${text}</a>`);
  const lines = src.replace(/\r/g, '').split('\n');
  const out = [];
  let i = 0;
  const isTable = (l) => /^\s*\|.*\|\s*$/.test(l);
  const cells = (l) => l.trim().replace(/^\||\|$/g, '').split('|').map((c) => c.trim());
  while (i < lines.length) {
    const line = lines[i];
    if (/^```/.test(line)) {
      const code = [];
      for (i += 1; i < lines.length && !/^```/.test(lines[i]); i += 1) code.push(lines[i]);
      i += 1;
      out.push(`<pre><code>${esc(code.join('\n'))}</code></pre>`);
    } else if (/^#{1,4}\s/.test(line)) {
      const level = Math.min(4, line.match(/^#+/)[0].length + 1);
      out.push(`<h${level}>${inline(line.replace(/^#+\s*/, ''))}</h${level}>`);
      i += 1;
    } else if (/^\s*(-{3,}|\*{3,})\s*$/.test(line)) {
      out.push('<hr>');
      i += 1;
    } else if (isTable(line) && i + 1 < lines.length && /^\s*\|[\s:|-]+\|\s*$/.test(lines[i + 1])) {
      const head = cells(line);
      const body = [];
      for (i += 2; i < lines.length && isTable(lines[i]); i += 1) body.push(cells(lines[i]));
      out.push(`<div class="table-scroll"><table class="grid compact"><thead><tr>${head.map((c) => `<th>${inline(c)}</th>`).join('')}</tr></thead>`
        + `<tbody>${body.map((r) => `<tr>${r.map((c) => `<td>${inline(c)}</td>`).join('')}</tr>`).join('')}</tbody></table></div>`);
    } else if (LIST_ITEM.test(line)) {
      // One list: the items at this line's indent. An item owns the lines indented deeper than its
      // marker, blank lines between them included (nested lists, more paragraphs).
      const indent = line.match(LIST_ITEM)[1].length;
      const ordered = /^\s*\d+\./.test(line);
      const sameList = (l) => { const m = l.match(LIST_ITEM); return m && m[1].length === indent && /^\s*\d+\./.test(l) === ordered; };
      const items = [];
      while (i < lines.length) {
        if (!lines[i].trim()) {  // blank lines between two items of this list
          let next = i;
          while (next < lines.length && !lines[next].trim()) next += 1;
          if (next >= lines.length || !sameList(lines[next])) break;
          i = next;
        }
        const m = lines[i].match(LIST_ITEM);
        if (!m || m[1].length !== indent || /^\s*\d+\./.test(lines[i]) !== ordered) break;
        const own = [];
        for (i += 1; i < lines.length; i += 1) {
          let next = i;
          while (next < lines.length && !lines[next].trim()) next += 1;
          if (next >= lines.length || lines[next].match(/^\s*/)[0].length <= indent) break;
          own.push(...lines.slice(i, next + 1));
          i = next;
        }
        const cut = Math.min(...own.filter((l) => l.trim()).map((l) => l.match(/^\s*/)[0].length));
        const rest = own.map((l) => l.slice(Math.min(cut, l.match(/^\s*/)[0].length)));
        // the item's first paragraph stays inline; whatever follows is rendered as blocks
        const first = [m.input.slice(m[0].length)];
        while (rest.length && rest[0].trim() && !BLOCK_START.test(rest[0]) && !isTable(rest[0])) first.push(rest.shift().trim());
        items.push(`<li>${inline(first.join(' '))}${rest.some((l) => l.trim()) ? markdown(rest.join('\n')) : ''}</li>`);
      }
      const from = ordered ? parseInt(line.trim(), 10) : 1;
      out.push(ordered ? `<ol${from > 1 ? ` start="${from}"` : ''}>${items.join('')}</ol>` : `<ul>${items.join('')}</ul>`);
    } else if (/^>\s?/.test(line)) {
      const quote = [];
      for (; i < lines.length && /^>\s?/.test(lines[i]); i += 1) quote.push(lines[i].replace(/^>\s?/, ''));
      out.push(`<blockquote>${inline(quote.join(' '))}</blockquote>`);
    } else if (line.trim()) {
      const para = [];
      for (; i < lines.length && lines[i].trim() && !BLOCK_START.test(lines[i]) && !isTable(lines[i]); i += 1) para.push(lines[i].trim());
      out.push(`<p>${inline(para.join(' '))}</p>`);
    } else {
      i += 1;
    }
  }
  return out.join('\n');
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
