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

// A number as you'd say it, for sentences with "about": two figures, then zeros (298,417 -> 300,000).
const roughly = (n) => { const unit = 10 ** Math.max(0, Math.floor(Math.log10(Math.max(1, Math.abs(n)))) - 1); return Math.round(n / unit) * unit; };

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

// The auction house a page opens on: the one in its address, else the one you picked last in this
// browser, else the first. Every page with a house to pick remembers it (rememberHouse).
const HOUSE_KEY = 'itemdex.house';
function rememberHouse(id) {
  try { localStorage.setItem(HOUSE_KEY, String(id)); } catch { /* private browsing: it just isn't kept */ }
}
function pickHouse(status, asked) {
  const known = (id) => status.sources.some((s) => String(s.id) === String(id));
  if (known(asked)) {
    rememberHouse(asked);
    return String(asked);
  }
  let last = null;
  try { last = localStorage.getItem(HOUSE_KEY); } catch { /* as above */ }
  return known(last) ? last : String(status.sources[0]?.id ?? '');
}

// The menu button (narrow screens): the nav bar behind it, closed again once a page is picked.
function openMenu(on) {
  $('.topbar').classList.toggle('open', on);
  $('#nav-toggle').setAttribute('aria-expanded', String(on));
}

async function render() {
  const seq = ++renderSeq;
  const { parts, params } = currentRoute();
  const view = parts[0] || 'home';
  const page = view === 'item' ? 'dex' : view === 'lab' ? `lab:${labTab(params.tab)}` : view;
  $$('[data-nav]').forEach((a) => {
    a.classList.toggle('active', a.dataset.nav === page);
    if (a.dataset.nav === page) a.setAttribute('aria-current', 'page'); else a.removeAttribute('aria-current');
  });
  openMenu(false);
  live.redraw = null;
  const title = { ah: 'Auction House', deals: 'Deals', spikes: 'Price spikes', dex: 'All items' }[view];  // the rest set their own
  document.title = title ? `${title} · Itemdex` : 'Itemdex · Auction house tracker';
  window.scrollTo({ top: 0 });
  try {
    live.shown = newestOf(await getStatus());
    if (stale(seq)) return;
    if (view === 'home') await renderHome(params, seq);
    else if (view === 'ah') await renderAH(params, seq);
    else if (view === 'deals' || view === 'spikes') await renderDeals(params, view === 'spikes' ? 'high' : 'low', seq);
    else if (view === 'dex') await renderDex(params, seq);
    else if (view === 'addon') await renderAddon(params, seq);
    else if (view === 'bags') await renderBags(params, seq);
    else if (view === 'auctions') await renderAuctions(params, seq);
    else if (view === 'rich') await renderRich(params, seq);
    else if (view === 'sellers') await renderSellers(params, seq);
    else if (view === 'when') await renderWhen(params, seq);
    else if (view === 'pricing') await renderPricing(params, seq);
    else if (view === 'lab') await renderLab(params, seq);
    else if (view === 'item' && /^\d+$/.test(parts[1] || '')) await renderItem(Number(parts[1]), params, seq);
    else app.innerHTML = '<div class="panel empty">Nothing here. <a href="#/home">Back to the start</a></div>';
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
// offered: the snapshot last announced as "in", so it's offered once. redraw: how the page on screen shows new prices by itself.
const live = { shown: 0, checking: false, offered: 0, noticeTimer: null, redraw: null };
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
    const from = Date.now() / 1000 - newest < 20 * 3600 ? clock(newest) : ago(newest);
    const title = newest && s.check && s.next_due
      ? `${houses}. Blizzard's snapshot from ${clock(newest)}; Blizzard publishes a new one about every hour, the next around ${clock(s.next_due)}.`
      : houses;
    $('#status').innerHTML = `${s.demo ? '<span class="badge" title="Made-up prices for trying out the UI">DEMO</span>' : ''}`
      + `<span class="hide-md" title="${esc(title)}">${newest ? `Prices from ${esc(from)}${esc(due)}` : 'No prices yet'}</span>`;
    $('#check-now').hidden = !s.check;
    if (s.demo) $('#data-note').textContent = 'Demo: made-up prices for real Classic items (details from Wowhead, icons from Blizzard).';
    if (newest > live.shown && newest > live.offered && !live.checking) {
      live.offered = newest;
      if (live.redraw) {
        live.shown = newest;
        live.redraw();
      } else {
        notice(`Blizzard's ${esc(clock(newest))} snapshot is in.`, { action: 'Show it', onAction: render, hold: 0 });
      }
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

// ------------------------------------------------------------------------------ home

// Where to start: what the site can do for you, as questions, each with a taste of its answer.
async function renderHome(params, seq) {
  const status = await getStatus();
  if (stale(seq)) return;
  document.title = 'Itemdex · Auction house prices for WoW: Forever';
  const source = pickHouse(status, params.source);
  const card = (href, title, text, id, links) => `<section class="panel home-card"><h2><a href="${href}">${title}</a></h2><p class="sub">${text}</p>
    ${id ? `<div class="home-list" id="${id}"><span class="muted">Loading…</span></div>` : ''}
    <p class="home-links">${links.map(([to, label]) => `<a href="${to}">${label}</a>`).join('')}</p></section>`;
  app.innerHTML = `
    <h1>What do you want to do?</h1>
    <p class="lede">Itemdex looks at the WoW: Forever auction houses every hour, so you can see what things are worth, what
      sells, and what's cheap right now.</p>
    ${source ? `<div class="filters house-pick"><label class="field"><span>Your auction house</span><select id="home-source">${houseOptions(status.sources, source)}</select></label>
      <p class="sub">Your realm type and your faction. Every page remembers it.</p></div>` : ''}
    <div class="home">
      ${card('#/deals', 'Find a bargain', 'Listed far under what it usually goes for, right now.', source ? 'home-deals' : '', [['#/deals', 'All deals'], ['#/spikes', 'Sell high: price spikes']])}
      ${card('#/sellers', 'See what sells', 'What people spend the most gold on.', source ? 'home-sellers' : '', [['#/sellers', 'Best sellers'], ['#/sellers?view=suffix', 'Greens by suffix']])}
      ${card('#/pricing', 'Know what to ask', 'How many auctions sell, by the price you ask.', source ? 'home-pricing' : '', [['#/pricing', 'How to price'], ['#/when', 'When to sell']])}
      <section class="panel home-card"><h2><a href="#/dex">Look something up</a></h2><p class="sub">What an item is worth, how its price has moved, and who's selling it for how much.</p>
        <form class="home-search" id="home-search" role="search"><input type="search" placeholder="Runecloth, Flask of the Titans…" aria-label="Item name"><button type="submit" class="primary">Search</button></form>
        <p class="home-links"><a href="#/ah">Browse the auction house</a><a href="#/dex">All items</a></p></section>
      ${card('#/addon', 'Buy and sell in the game', 'The addon finds the bargains and prices what is in your bags. You click once for each buy or sale.', '', [['#/addon', 'Get the addon'], ['#/bags', 'What your bags are worth'], ['#/auctions', 'Were you undercut?']])}
      ${card('#/rich', "See who's getting rich", 'What each of us who plays with the addon is worth, and how fast it grows.', 'home-rich', [['#/rich', 'Everyone'], ['#/bags', 'What you are worth']])}
      ${card('#/lab?tab=journal', 'Follow the experiment', 'Can an AI find ways to make gold in a real player market? We try things, and write down what happens.', '', [['#/lab?tab=journal', 'Journal'], ['#/lab?tab=playbook', 'Playbook']])}
    </div>
    <section class="panel lab-body words-panel"><h2 class="lab-h">Words used here</h2><dl class="words">
      <div><dt>Usual price</dt><dd>What an item normally goes for: the middle of its hourly prices over the last two weeks.</dd></div>
      <div><dt>Sells for</dt><dd>What a typical one really sold for this week.</dd></div>
      <div><dt>Sold a day</dt><dd>An estimate. Blizzard doesn't publish sales, so we count what's gone from one hour to the next.</dd></div>
      <div><dt>How often it sells</dt><dd>Of its auctions at a normal price, how many found a buyer before they ran out.</dd></div>
      <div><dt>The cut</dt><dd>What the auction house keeps of every sale: 5%, or 15% at Blackwater, the neutral one.</dd></div>
      <div><dt>Deposit</dt><dd>What posting costs you. You get it back if the auction sells.</dd></div>
      <div><dt>Suffix</dt><dd>The <i>of the Eagle</i> in a green's name: the random stats it adds. Nearly always on greens, and on a few blues.</dd></div>
      <div><dt>Levels around it</dt><dd>For a green with a suffix: the same suffix on the same kind of gear, a level down and a level up. Is it far cheaper than both? Then it's a surer bargain.</dd></div>
      <div><dt>Snapshot</dt><dd>The auction house at one moment. Blizzard publishes one an hour, so every price here is up to an hour old.</dd></div>
    </dl></section>`;
  $('#home-search').addEventListener('submit', (e) => {
    e.preventDefault();
    location.hash = hashFor('dex', { q: e.target.querySelector('input').value.trim() });
  });
  const fill = async (id, load) => {
    try {
      const html = await load();
      const box = $(`#${id}`);
      if (!stale(seq) && box) box.innerHTML = html;
    } catch {
      const box = $(`#${id}`);
      if (!stale(seq) && box) box.innerHTML = '';
    }
  };
  fill('home-rich', async () => (await api('journeys')).players.slice(0, 3).map((p, n) => `<div class="home-line"><span class="medal ${'gsc'[n]}">${n + 1}</span>
      <a class="name" href="${esc(hashFor('rich', { who: p.id }))}">${esc(p.name)}</a><span>${money(p.gold + p.things)} ${gain(p.grown.week === null ? p.grown.all : p.grown.week)}</span></div>`).join('')
    || '<span class="muted">Nobody has joined in yet. Be the first!</span>');
  if (!source) return;
  $('#home-source').addEventListener('change', (e) => { rememberHouse(e.target.value); render(); });
  const line = (r, right) => `<div class="home-line"${tipAttr(r)}>${icon(r.icon, r.quality, 26)}<a class="name ${qClass(r.quality)}" href="${esc(itemHref({ ...r, source_id: source }))}">${esc(r.name)}</a><span>${right}</span></div>`;
  const d = status.defaults;
  fill('home-deals', async () => {
    const { deals } = await api('deals', { direction: 'low', source, sigma: d.sigma, discount: Math.round(d.discount * 100),
      gap: Math.round(d.gap * 100), min_value: d.min_value, sort: 'sure', limit: 3 });
    return deals.map((r) => line(r, `${money(r.price)} <span class="down">${pct(r.change)}</span>`)).join('') || '<span class="muted">Nothing right now. Look again in an hour.</span>';
  });
  fill('home-sellers', async () => {
    const { rows } = await api('lab/top', { source, group: 'item', by: 'gold', limit: 3 });
    return rows.map((r) => line(r, `${money(r.gold_day)} a day`)).join('') || `<span class="muted">${NO_SALES}</span>`;
  });
  fill('home-pricing', async () => {
    const { buckets } = await api('lab/sellthrough', { source });
    return [[2, 'Just under the usual price'], [4, '10 to 25% over it'], [7, 'Double or more']].filter(([n]) => buckets[n] && buckets[n].share !== null)
      .map(([n, label]) => `<div class="home-line"><span class="name">${label}</span><span><b>${share(buckets[n].share)}</b> sell</span></div>`).join('') || `<span class="muted">${NO_SALES}</span>`;
  });
}

// ------------------------------------------------------------------------------ deals & spikes

// Three ways to tell that something is cheap (levels.py). For each: its name on a chip, and what the cheapest one was
// held against, in a sentence. A row's `ways` has null for one with nothing to compare with: that one isn't shown.
const WAYS = {
  usual: ['usual price', (w) => `Its usual price is ${moneyText(w.price)}${w.proven ? '' : ', which is unproven'}`],
  levels: ['levels around it', (w) => `The same suffix goes for ${moneyText(w.below.price)} at level ${w.below.level} and ${moneyText(w.above.price)} at level ${w.above.level}`],
  others: ['others for sale', (w) => (w.listed === 1 ? `The only other one for sale asks ${moneyText(w.price)}` : `The cheaper ones of the others for sale ask about ${moneyText(w.price)}`)],
};
const TICKS_HELP = 'A tick: far under it. The more ticks, the surer. In our test on five days of greens, 31% of those with one tick were real bargains, 52% with two, 91% with all three.';

function wayText(key, w) {
  const off = Math.round(Math.abs(w.off) * 100);
  return `${WAYS[key][1](w)}: this one ${off ? `is ${off}% ${w.off > 0 ? 'under' : 'over'} ${key === 'levels' ? 'the cheaper of them' : 'that'}` : 'costs the same'}.`;
}

const wayChips = (ways) => Object.keys(WAYS).filter((key) => ways && ways[key]).map((key) => [key, ways[key]]).map(([key, w]) => `<span class="pill way${w.cheap ? ' yes' : ''}" title="${esc(wayText(key, w))}">${w.cheap ? '✓' : '✗'} ${WAYS[key][0]}</span>`).join('');

async function renderDeals(params, direction, seq) {
  const [status, classes] = await Promise.all([getStatus(), getClasses()]);
  if (stale(seq)) return;
  const d = status.defaults;
  const low = direction === 'low';
  const f = {
    source: params.source === 'all' ? 'all' : pickHouse(status, params.source), agree: params.agree ?? 1, sigma: params.sigma ?? d.sigma,
    discount: params.discount ?? Math.round(d.discount * 100), gap: params.gap ?? Math.round(d.gap * 100),
    min_gold: params.min_gold ?? d.min_value / 10000, class: params.class ?? '', q: params.q ?? '', sort: params.sort ?? (low ? 'sure' : 'value'),
  };
  const sorts = low
    ? [['sure', 'Surest first'], ['profit', 'What it could make'], ['discount', 'Biggest discount'], ['value', 'Worth the most'], ['sigma', 'Most unusual price']]
    : [['value', 'Worth the most'], ['discount', 'Biggest jump'], ['sigma', 'Most unusual price']];
  const finer = String(f.sigma) !== String(d.sigma) || low && String(f.gap) !== String(Math.round(d.gap * 100));
  app.innerHTML = `
    <h1>${low ? 'Deals' : 'Price spikes'}</h1>
    <p class="lede">${low
      ? 'Listed far under what it usually goes for, right now. The more ticks, the surer it is a real bargain. Click one to see why.'
      : 'The cheap ones are gone: the cheapest left is far over the usual price. If you have one, it is a good moment to sell.'}</p>
    <form class="filters" id="filters" autocomplete="off">
      ${selectField('source', 'Auction house', [...status.sources.map((s) => [s.id, s.name]), ['all', 'All of them']], f.source)}
      ${selectField('class', 'Category', [['', 'All'], ...classes.map((c) => [c.id, c.name])], f.class)}
      ${textField('q', 'Name', f.q)}
      ${numberField('discount', low ? 'At least % off' : 'At least % over', f.discount, 5, 0)}
      ${numberField('min_gold', 'Worth at least (gold)', f.min_gold, 1, 0)}
      ${low ? selectField('agree', 'How sure', [[1, 'Any deal'], [2, 'Two ticks or more'], [3, 'All three ticks (greens)']], f.agree) : ''}
      ${selectField('sort', 'Sort by', sorts, f.sort)}
      <details class="more-filters"${finer ? ' open' : ''}><summary>Finer filters</summary><div>
        <label class="field" title="How far outside its normal ups and downs a price has to be, in standard deviations: 3 is rare, 6 is very rare."><span>How unusual (σ)</span><input type="number" name="sigma" value="${esc(f.sigma)}" step="0.5" min="0"></label>
        ${low ? `<label class="field" title="For items too new to have a price history: how far under the other listings the cheapest has to be."><span>% under other listings</span><input type="number" name="gap" value="${esc(f.gap)}" step="5" min="0"></label>` : ''}
      </div></details>
    </form>
    <div id="results" class="panel"></div>
    ${low ? howItWorks(d) : ''}`;
  const form = $('#filters');
  form.source.addEventListener('change', () => { if (form.source.value !== 'all') rememberHouse(form.source.value); });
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
      direction, source: fd.source === 'all' ? '' : fd.source, agree: fd.agree, sigma: fd.sigma, discount: fd.discount, gap: fd.gap,
      min_value: Number.isFinite(minGold) ? Math.round(minGold * 10000) : '', class: fd.class, q: fd.q, sort: fd.sort, limit: 300,
    });
    if (seq !== dealsSeq || !results.isConnected) return;
    results.innerHTML = dealsTable(data, direction, status, fd.source === 'all');
    $$('tr[data-href]', results).forEach((tr) => tr.addEventListener('click', (e) => {
      if (!e.target.closest('a')) location.hash = tr.dataset.href;
    }));
  } catch (err) {
    if (seq === dealsSeq && results.isConnected) results.innerHTML = `<div class="empty error">${esc(err.message)}</div>`;
  } finally {
    if (seq === dealsSeq) results.classList.remove('loading');
  }
}

function dealsTable({ deals, total }, direction, status, everywhere) {
  const low = direction === 'low';
  if (!deals.length) return `<div class="empty">${emptyDeals(status)}</div>`;
  const rows = deals.map((d) => {
    const href = itemHref(d);
    const variant = d.variant && d.variant !== 'battle pet' ? ` · ${esc(d.variant)}` : '';
    const rare = d.signal === 'gap' ? 'No price history yet: compared with the other listings right now'
      : d.signal === 'levels' ? LEVELS_HELP
      : `${sigma(d.z).replace(/[+−]/, '')} outside how much its price normally moves`;
    return `<tr class="link" data-href="${esc(href)}">
      <td><div class="itemcell"${tipAttr(d)}>${icon(d.icon, d.quality)}<div class="meta">
        <a class="name ${qClass(d.quality)}" href="${esc(href)}">${esc(d.name)}</a>
        <div class="sub">${everywhere ? esc(d.source) : esc([d.subclass_name || d.class_name || '', d.required_level > 1 ? `level ${d.required_level}` : ''].filter(Boolean).join(' · '))}${variant}</div>
        ${low ? `<div class="sub only-sm down">${pct(d.change)} ${'✓'.repeat(d.agree)}</div>` : ''}</div></div></td>
      <td class="num">${money(d.price)}</td>
      <td class="num">${regularCell(d)}</td>
      <td class="num ${low ? 'down' : 'up'}" title="${esc(rare)}">${pct(d.change)}</td>
      ${low ? `<td><div class="ways">${wayChips(d.ways)}</div></td>` : ''}
      <td class="num">${salesCell(d)}</td>
      ${low ? `<td class="num">${fmtInt(d.deal_qty)}</td><td class="num">${d.profit ? money(d.profit) : '–'}</td>` : `<td class="num">${fmtInt(d.quantity)}</td>`}</tr>`;
  }).join('');
  const noun = low ? (total === 1 ? 'deal' : 'deals') : (total === 1 ? 'price spike' : 'price spikes');
  const tail = low
    ? '<th class="num" title="How many are listed at a deal price">How many</th><th class="num" title="Buy them all and sell them at the usual price, after the auction house cut. Never counts more than sell in a week.">Could make</th>'
    : '<th class="num" title="How many are listed at any price">Listed</th>';
  return `<div class="results-head">${fmtInt(total)} ${noun}${total > deals.length ? `, showing the first ${deals.length}` : ''}</div>
    <div class="table-scroll"><table class="grid">
      <thead><tr><th>Item</th><th class="num" title="The cheapest one listed, each">Cheapest now</th><th class="num" title="What it normally goes for: the middle of its hourly prices over the last two weeks. ${HISTORY_HELP}">Usual price</th>
        <th class="num" title="Against the usual price">${low ? 'Off' : 'Over'}</th>${low ? `<th title="${esc(TICKS_HELP)}">Cheaper than</th>` : ''}<th class="num" title="${SALE_HELP}">Sold a day</th>${tail}</tr></thead>
      <tbody>${rows}</tbody></table></div>`;
}

function emptyDeals(status) {
  if (!status.sources.length) {
    return 'No auction data yet. Run <code>python dex.py collect</code>, or try <code>python dex.py serve --demo</code>.';
  }
  const history = Math.max(0, ...status.sources.map((s) => s.max_samples || 0));
  if (history < status.defaults.min_samples) {
    return `Nothing yet. We're still learning what things cost: an item needs ${status.defaults.min_samples} hours of prices `
      + 'before it has a usual one.';
  }
  return 'Nothing matches these filters right now. Try a smaller discount, or another category.';
}

function howItWorks(d) {
  return `<details class="panel howto"><summary>How do we find deals?</summary><div class="howto-body"><ul>
    <li><b>The usual price</b> is the middle of an item's hourly prices over the last ${d.baseline_days} days (each hour's price is the average of
      the cheapest 15% listed). It counts once a real market backs it: three or more listings at a time, or sales close to it. Until
      then it says <i>unproven</i>, as one seller's asking price that nobody pays proves nothing.</li>
    <li><b>A deal</b> is at least ${Math.round(d.discount * 100)}% under that, and far outside the item's normal ups and downs (${d.sigma}σ, under <i>Finer filters</i>).</li>
    <li><b>The ticks</b> are three ways to see that something is cheap: against <i>its usual price</i>; for a green with a suffix, against
      <i>the same suffix a level down and a level up</i>; and against <i>the others for sale</i> (these two: 30% or more under). The more ticks,
      the surer. In our test on five days of real greens, 31% of the deals with one tick were real bargains, 52% of those with two and
      91% of those with all three. Without the first tick the other two mean little: 1 or 2 in 100.</li>
    <li><b>Greens nobody could price</b>, too new or with a usual price that's unproven, go by the levels around them: a deal is at least
      ${Math.round(d.discount * 100)}% under a careful guess, which is three quarters of what the cheaper of the two goes for, or less. 78% of those were real.</li>
    <li><b>Other new items</b>, with under ${d.min_samples} hours of prices, are compared with the other listings: at least ${Math.round(d.gap * 100)}% under them.</li>
    <li><b>Sold a day</b> is an estimate, as Blizzard doesn't publish sales: what's gone from one hourly snapshot to the next, unless it could
      have run out, or a cheaper one was still there (then it was probably taken down).</li>
    <li><b>Could make</b>: buy the ones at a deal price and sell them for what they usually sell for, after the auction house's cut. It never
      counts more of them than sell in a week.</li>
    <li>Only buyouts count, never bids. Prices are up to an hour old, so a deal may be gone when you get there.</li>
  </ul></div></details>`;
}

// ------------------------------------------------------------------------------ auction house

const RULESET_LABELS = { pvp: 'PvP', normal: 'Normal', rp: 'RP', 'rp-pvp': 'RP-PvP', hardcore: 'Hardcore' };
const RARITY = [['', 'All'], ['POOR', 'Poor and up'], ['COMMON', 'Common and up'], ['UNCOMMON', 'Uncommon and up'],
  ['RARE', 'Rare and up'], ['EPIC', 'Epic and up'], ['LEGENDARY', 'Legendary']];
// Two ways to list the same auctions: each auction on its own row, as in the game, or one row per item.
const AH_VIEWS = { auctions: 'Every auction', items: 'One row per item' };
const AH_SORTS = {
  auctions: [['name', 'Name'], ['quality', 'Rarity'], ['level', 'Level'], ['time', 'Time left'], ['price', 'Price each'],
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
  st.source = pickHouse(status, st.source);
  if (st.view !== 'items') st.view = '';
  st.page = Number(st.page) || 1;
  Object.assign(ah, { st, status, facets: null, open: new Set() });
  fixSort();

  app.innerHTML = `
    <h1>Auction House</h1>
    <p class="lede">Every auction, laid out like in the game. Prices are each, so stacks compare fairly. Blizzard doesn't say who's selling.</p>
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
        ${rangeField('Price each (gold)', 'pmin_g', 'pmax_g', toGold(st.pmin), toGold(st.pmax), 'any')}
        <label class="field" id="slot-field" hidden><span>Slot</span><select name="slot"></select></label>
        <label class="field check"><input type="checkbox" name="deals" value="1"${st.deals === '1' ? ' checked' : ''}><span title="Listed far under the usual price">Deals only <span class="sub" id="n-deals"></span></span></label>
        <label class="field check"><input type="checkbox" name="vendor" value="1"${st.vendor === '1' ? ' checked' : ''}><span title="A vendor pays more than these cost: buy them, sell them to one">Under vendor price <span class="sub" id="n-vendor"></span></span></label>
      </div>
    </form>
    <div class="ah">
      <nav class="panel ah-side" id="ah-cats" aria-label="Categories"></nav>
      <section class="ah-main"><div class="panel" id="ah-results"></div></section>
    </div>`;

  $('#ah-source').addEventListener('change', (e) => {
    rememberHouse(e.target.value);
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
  $('#ah-meta').innerHTML = `${fmtInt(c.items)} items · ${fmtInt(c.auctions)} auctions · seen ${esc(ago(facets.source.last_taken_at))}`
    + ` · it keeps ${Math.round(facets.ah_cut * 100)}% of every sale`;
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
    r.deal ? `<span class="pill deal" title="${{ gap: 'Far under the other listings', levels: 'Far under the same suffix a level down and a level up' }[r.deal] || 'Far under its usual price'}">deal</span>` : '',
    r.below_vendor ? `<span class="pill vendor" title="A vendor pays ${esc(moneyText(r.sell_price, false))} each">under vendor</span>` : '',
  ].join('');
}

function changeCell(r) {
  const badges = dealBadges(r);
  const change = r.change === null || r.change === undefined
    ? '<span class="muted">–</span>' : Math.abs(r.change) < 0.005 ? '<span class="muted">the same</span>'
      : `<span class="${r.change < 0 ? 'down' : 'up'}">${pct(r.change)}</span>`;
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
    ['price', 'Price each', 'num'], ['deal', 'vs usual price', 'num']]);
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
    ['price', 'Cheapest each', 'num'], [null, 'Usual price', 'num', HISTORY_HELP], ['sold', 'Sold a day', 'num', SALE_HELP],
    ['deal', 'vs usual price', 'num']]);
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

// ------------------------------------------------------------------------------ Itemdex Sync

// The program on your PC that keeps the addon's files fresh (sync/ItemdexSync.ps1). The Addon and Your
// bags pages reach it there, once you click Connect: browsers ask whether a website may talk to apps on
// your device. The addon's saved file, your bags and auctions, comes from it to this browser and no
// further. What goes to it: which list to put in the game, that you want fresh prices now, or that you join in on
// Who's getting rich? (or leave): the program then sends your journey to the website, not this page.
const SYNC_AT = 'http://127.0.0.1:47815';
const SYNC_KEY = 'itemdex.sync';  // you connected this browser before
const sync = { st: null, state: 'off', error: '', busy: false, read: 0, seq: 0 };  // state: off, on or lost

async function askSync(path, body) {
  const init = { cache: 'no-store', targetAddressSpace: 'loopback' };
  if (body !== undefined) Object.assign(init, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) });
  let res;
  try {
    res = await fetch(SYNC_AT + path, init);
  } catch (err) {
    if (!/enum|addressspace/i.test(err.message)) throw err;
    delete init.targetAddressSpace;  // a browser that doesn't know that option
    res = await fetch(SYNC_AT + path, init);
  }
  if (!res.ok) throw new Error((await res.json().catch(() => ({}))).error || `it answered ${res.status}`);
  return res;
}

// May this website talk to apps on the device? 'granted', 'prompt' (the browser will ask you), 'denied', or
// 'unknown' for a browser that doesn't say. A copy of the site on this PC never needs to ask.
async function syncAllowed() {
  if (['localhost', '127.0.0.1'].includes(location.hostname)) return 'granted';
  try { return (await navigator.permissions.query({ name: 'loopback-network' })).state; } catch { return 'unknown'; }
}

// Connect, then keep looking every few seconds while the page is open: onChange when something changed.
// asked: you clicked Connect. Else it's only tried when you connected before and the browser won't ask.
async function connectSync(asked, onChange) {
  const seq = renderSeq;
  let before = null;
  try { before = localStorage.getItem(SYNC_KEY); } catch { /* private browsing */ }
  const allowed = await syncAllowed();
  if (!asked && (!before || allowed === 'denied' || allowed === 'prompt')) return;
  sync.error = '';
  if (allowed === 'denied') {
    sync.error = 'denied';
    onChange();
    return;
  }
  const loop = ++sync.seq;
  for (let first = true; !stale(seq) && loop === sync.seq; first = false) {
    if (first || document.visibilityState === 'visible') {
      const old = JSON.stringify([sync.state, sync.st]);
      try {
        sync.st = await (await askSync('/status')).json();
        sync.state = 'on';
        if (first) try { localStorage.setItem(SYNC_KEY, '1'); } catch { /* it's asked again next time */ }
      } catch (err) {
        if (stale(seq) || loop !== sync.seq) return;
        sync.st = null;
        sync.state = asked || !first ? 'lost' : 'off';
        sync.error = err.message;
      }
      if (stale(seq) || loop !== sync.seq) return;
      if (first || JSON.stringify([sync.state, sync.st]) !== old) onChange();
      if (sync.state === 'off') return;  // connected before, but it isn't running now: Connect is there
    }
    await sleep(sync.st && sync.st.busy ? 1500 : 6000);
  }
}

// Why the page can't reach it, in words.
function syncTrouble() {
  if (sync.error === 'denied' ) {
    return `Your browser is set to keep this website away from apps on this device. Click the icon left of the address, allow
      access to apps (or the local network) for this site, then click Connect again.`;
  }
  return `Couldn't reach Itemdex Sync on this PC. Is it running (the gold coin by the clock)? If your browser asked whether this
    website may reach apps on this device, click Allow. It has to run on the same PC as this browser.`;
}

// What the program has put in the game's folder, in a sentence.
function syncText(st) {
  const got = st.got;
  if (st.state === 'game') return "It doesn't know where the game is yet: its window asks for the folder.";
  if (st.state === 'house') return 'It needs to know your side: its window asks, Alliance or Horde.';
  if (st.state === 'problem') return `It's having trouble: ${esc(st.problem)}. It keeps trying.`;
  if (!got) return 'It is getting the first prices.';
  const list = !got.basket ? 'prices for selling' : got.lots ? `prices and ${fmtInt(got.lots)} ${got.lots === 1 ? 'thing' : 'things'} to buy
    (${esc(got.basket)}${got.basket === 'Your own list' ? '' : `, made anew every hour, up to ${moneyText(got.budget)} a day`})` : `prices, and nothing worth buying right now (${esc(got.basket)})`;
  return `The <b>${esc(clock(got.taken))}</b> snapshot of ${esc(got.house)} is in the game's folder: ${list}.`;
}

// ------------------------------------------------------------------------------ addon

// The shopping list: what's worth buying to resell (the server's buying.plan), picked here, cut to a
// budget and bag space, sent to the in-game addon in Data.lua.
const shop = { rows: [], picked: new Set(), source: '', plan: null, seq: 0 };
// The buying rule's numbers, as buying.py has them (each plan carries them too, in `rules`). The last two
// are where the cut-off fields start.
const BUY_RULES = { min_sell: 0.2, min_return: 0.3, min_gain: 2500 };
// The automatic list, as the game gets it: the lots, the best first, in a table that starts short.
async function loadQuick() {
  const el = $('#quick-list');
  const source = $('#addon-source').value;
  let d;
  try { d = await api('quick', { source }); } catch (e) { el.innerHTML = `<div class="empty">Couldn't load it: ${esc(e.message)}</div>`; return; }
  if (!el.isConnected || $('#addon-source').value !== source) return;
  if (!d.rows.length) { el.innerHTML = '<div class="empty">Nothing worth buying in the latest prices. It looks again every hour.</div>'; return; }
  const row = (r) => `<tr><td><div class="itemcell">${icon(r.icon, r.quality, 24)}<div class="meta"><a class="name ${qClass(r.quality)}"
      href="#/item/${r.item_id}?source=${esc(source)}&variant=${r.variant_id}">${r.units > 1 ? `${fmtInt(r.units)} × ` : ''}${esc(r.name)}</a>
      <div class="sub">${esc(gearText(r) || r.class_name || '')}</div></div></div></td>
    <td><div class="ways">${wayChips(r.ways)}</div></td>
    <td class="num">${money(Math.round(r.cost / r.units))}</td><td class="num">${money(r.resale)}</td><td class="num">${share(r.chance)}</td></tr>`;
  const first = 8;
  el.innerHTML = `<p class="hist-finding"><b>${fmtInt(d.rows.length)} ${d.rows.length === 1 ? 'thing' : 'things'} for ${money(d.cost)} in all,
      which should bring about ${money(d.profit)} more than they cost.</b> It buys from the top, as far as your gold goes.</p>
    <div class="table-scroll"><table class="grid compact"><thead><tr><th>Item</th><th title="${esc(TICKS_HELP)}">Cheaper than</th><th class="num">Buy at</th><th class="num">Sells for</th>
      <th class="num" title="${esc(CHANCE_HELP)}">How often it sells</th></tr></thead><tbody>${d.rows.slice(0, first).map(row).join('')}</tbody></table></div>
    ${d.rows.length > first ? `<button type="button" class="ghost more-bars">Show ${fmtInt(d.rows.length - first)} more</button>` : ''}
    <p class="sub">${esc(d.text)} Only things that sell at least 4 times in 10, for at least 30% more than they cost after all fees. In the game
      Itemdex adds what came up since: it looks through the auction house itself while its Buy tab is open.</p>`;
  const more = $('.more-bars', el);
  if (more) more.addEventListener('click', () => { $('tbody', el).insertAdjacentHTML('beforeend', d.rows.slice(first).map(row).join('')); more.remove(); });
}

async function renderAddon(params, seq) {
  const status = await getStatus();
  if (stale(seq)) return;
  document.title = 'Addon · Itemdex';
  if (!status.sources.length) {
    app.innerHTML = `<h1>In-game addon</h1><div class="panel empty">${emptyDeals(status)}</div>`;
    return;
  }
  shop.source = pickHouse(status, params.source);
  app.innerHTML = `
    <h1>In-game addon</h1>
    <p class="lede">One button at the auction house: it sells what's in your bags, then buys what sells fast. It works out every
      price; you press once per sale and once per buy.</p>
    <div class="panel steps howto-setup">
      <h2>Set it up once: Itemdex Sync</h2>
      <p class="sub">A small program for the Windows PC you play on. It installs the addon, and after every hourly snapshot it
        puts fresh prices and a fresh list of what to buy in the game's folder. It keeps the addon and itself up to date, so this is
        the last thing you download.</p>
      <ol>
        <li><a class="button primary" href="/downloads/ItemdexSync.zip">Download Itemdex Sync</a> Right-click the zip, <i>Extract All</i>,
          and put the folder somewhere it can stay, like Documents.</li>
        <li>Double-click <b>Itemdex Sync</b> in it. If Windows asks, click <i>Run</i> (or <i>More info</i>, then <i>Run anyway</i>).
          It finds the game and your auction house by itself. Its window says <i>You're ready to play</i>?
          Then you're done. (An older one still running? The new one takes its place.)</li>
        <li>Start the game (restart it if it was open: a new addon needs that once). If the AddOns list says <i>Out of date</i>,
          tick <i>Load out of date AddOns</i>.</li>
      </ol>
      <p><b>From then on it updates by itself,</b> prices and what to buy, every hour. One thing is yours: once or twice a day, click
        <b>Refresh</b> in the Itemdex window in the game. The game only reads new files then.</p>
      <div class="sync-line" id="sync-line"></div>
      <details class="by-hand"><summary>Rather do it by hand, without the program?</summary>
        <ol>
          <li>Download <a href="/downloads/Itemdex.zip">the addon</a>. Copy the <b>Itemdex</b> folder in the zip into
            <code>World of Warcraft\\_forever_\\Interface\\AddOns</code>. Check: you want <code>AddOns\\Itemdex\\Itemdex.toc</code>, not
            <code>AddOns\\Itemdex\\Itemdex\\Itemdex.toc</code>. Restart the game.</li>
          <li>Each time you play: <button type="button" class="ghost" id="sell-download">Download Data.lua for selling</button>, or the
            one with a shopping list further down. Put it in the <b>Itemdex</b> folder, named exactly <code>Data.lua</code> (replace
            the old one), and type <code>/reload</code>. It's for the auction house picked below.</li>
        </ol>
        <p class="sub">Prices change every hour, and the addon won't use a file older than 29 days. <code>HOW-TO.txt</code> in the
          addon's folder explains every button.</p>
        <div class="sub" id="sell-error"></div>
      </details>
    </div>
    <div class="howto-grid">
      <div class="panel steps howto-card">
        <h2>Then, about twice a day</h2>
        <ol>
          <li>Open the auction house. The Itemdex window opens next to it and checks the prices by itself.</li>
          <li>Press its <b>big button</b>, again and again. Each press sells one thing from your bags. When those are gone,
            each press buys one thing that sells fast. It says <i>Looking...</i>? Then it's searching the auction house for more to buy: give it a
            minute.</li>
          <li>It says <i>All done</i>? Empty your mailbox: your gold and what you bought are in it. Then press on until it says so again.
            What has an X waits for a better price.</li>
          <li><b>Got a moment? Leave the <i>Buy</i> tab open.</b> Itemdex keeps watch. A battle horn sounds when something cheap comes in, and your
            next press buys it. Be quick: most are gone within five minutes.</li>
          <li><b>No room for your mail?</b> Open your bank. The window opens there, too, and one click puts away what you're not selling now. It
            tells you when something in there sells.</li>
          <li>Going past a vendor? Open them, and Itemdex says in chat what to sell there: things the auction house would leave you less for.</li>
        </ol>
        <p class="sub"><b>Even quicker: a key.</b> In the game, <i>Options, Keybindings, AddOns, Itemdex</i>. One press does one thing. The
          game allows no more than that, and anything that presses for you can get you banned.</p>
      </div>
      <div class="panel steps howto-card">
        <h2>Good to know</h2>
        <ul>
          <li><b>Your gold:</b> it keeps 3g back for the auction house's deposits and may use the rest.</li>
          <li><b>Your bags:</b> it stops buying once you have 40 things to sell, counting auctions, bags and mail (not your bank). Change both
            numbers with the two buttons on its <i>Buy</i> tab.</li>
          <li><b>Buy what you like:</b> on the <i>Buy</i> tab every line has its own <b>Buy</b> button. Click a line, and the big button goes on
            from there. Double-click it to look for that thing in the auction house's own window.</li>
          <li><b>It keeps watch:</b> the list below is up to an hour old, and most of what's cheap is gone in minutes. So while the <i>Buy</i> tab is
            open, Itemdex goes through all weapons and armor at the auction house itself, about once a minute, and adds what's cheap by now. What
            comes in goes on top, and the alarm sounds.</li>
          <li><b>Another sound?</b> The <i>Alarm</i> button on the <i>Buy</i> tab plays them: a battle horn, a raid warning, a new level, a murloc
            and more. They're the game's own. Or switch it off.</li>
          <li><b>Off to the mailbox?</b> What you take out of it is on top of the <i>Sell</i> list when you come back, marked
            <i>new</i>. Just press on. The prices it looked up are still there, too.</li>
          <li><b>Where is it in my bags?</b> Point at a line, and it lights up in your bags. Click a thing in your bags, and the list
            goes to its line.</li>
          <li><b>What it sells:</b> what's ticked. That's everything it bought, and cloth, ore, herbs and the like. Your own gear starts
            unticked. The box over the list ticks it all.</li>
          <li><b>When:</b> any time will do, about twice a day: auctions last 24 hours. Only potions, elixirs, flasks and food are worth keeping for the evening: <a href="#/when">see why</a>.</li>
          <li><b>Its price:</b> 1 copper under the cheapest one, when that costs the average or more. Less than the average? Then it waits: an X.
            Nobody else sells one? Then it's scarce, and goes up for double what it's worth, or half more over level 40.</li>
          <li><b>Start where you like:</b> click any line, then just press on. After each post the light goes on to the line below, and the
            card under the list shows what's next: no need to hover over it.</li>
          <li><b>Does it sell?</b> Each line says how many of these sell a day. <i>0.5</i> is one every two days; a grey <i>0</i>, none all week.</li>
          <li><b>Undercut?</b> The <i>Auctions</i> tab shows what you have up: red when somebody asks less than you, green when yours is the
            cheapest, gold when it's the only one. Leave the red ones up: many still sell, and taking one down loses its deposit. When you're not
            playing, <a href="#/auctions">Your auctions</a> shows the same here, with every new hour of prices.</li>
          <li><b>Sort it your way:</b> click a column's name. <i>Lowest now</i> puts what nobody else sells on top. <b>Tidy</b> sorts your
            bags: check marks together, or by suffix, then type. The small gold button in your backpack does that one anywhere.</li>
          <li><b>Lost track?</b> Every line says how long you've had it. The <i>Unsold</i> tab lists all that hasn't sold yet, the oldest first,
            wherever it is. So does <a href="#/bags">Your bags</a>.</li>
          <li><b>Your bank</b> is a waiting room for the X's. The green number on the <i>Bank</i> tab says how many things in there sell by now.
            At the bank one click takes those out, or everything.</li>
          <li><b>Don't touch:</b> your food, oils, runes and tools are yours. Itemdex doesn't sell them, and doesn't put them in your bank.
            Something else to leave alone? Right-click its line, or drag it from your bags onto the <i>Don't touch</i> button.</li>
          <li><b>What are you worth?</b> The <i>Wealth</i> tab shows your gold, about what your things would bring, and how that grows.
            Want to see how your friends do? <a href="#/rich">Who's getting rich?</a></li>
          <li><b>You want another price?</b> Under the list, one click sets it: <b>1c under</b> the lowest, the <b>Average</b>, 10% less or 10% more.
            Or type your own in the box (2g 50s). For what nobody else sells Itemdex remembers it, and <b>Same for all</b> asks as much more for all of those.</li>
        </ul>
        <p class="sub"><b>Bags and mailbox full?</b> Press the button until it says <i>All done</i>. Then put the rest in your bank with one click, and
          empty the mailbox. Mail waits 30 days, so nothing gets lost.</p>
      </div>
    </div>
    <h2 class="section-title">What it would buy right now</h2>
    <div class="filters"><label class="field" title="The one you'll stand at: your realm type and your faction. Alliance and Horde are separate markets; Blackwater is the neutral one in Booty Bay, Gadgetzan and Everlook."><span>Your auction house</span><select id="addon-source">${houseOptions(status.sources, shop.source)}</select></label></div>
    <div class="panel lab-body" id="quick-list"><div class="empty">Loading…</div></div>
    <details class="howto own-list" id="own-list"><summary>Rather pick what to buy yourself?</summary>
    <h2 class="section-title" id="shop-anchor">Shopping list: what's worth buying right now</h2>
    <p class="sub shop-intro">Things that people really buy, listed for less than you'd get for them after all fees. Say how much you want to
      spend, then pick a <b>basket</b>, or tick what you like.</p>
    <form class="filters" id="shop-form" autocomplete="off">
      <label class="field" title="The most to spend on the whole list. The addon stops buying when it's used up."><span>Spend at most (gold)</span><input type="number" name="budget" min="0" step="any" placeholder="no limit"></label>
      <label class="field" title="Free bag slots for what you buy, to post it: gear takes a slot each, goods a slot per full stack."><span>Free bag slots</span><input type="number" name="slots" min="0" step="1" placeholder="no limit"></label>
      <details class="more-filters"><summary>More options</summary><div>
      <label class="field" title="How long you'll post what you buy. Every listing pays a deposit that's only returned if it sells, and longer ones cost more: 5%, 20% or 60% of the vendor price for 2, 8 or 24 hours (Blackwater: 75%, 150%, 300%)."><span>Auction length</span>
        <select name="hours"><option value="2">2 hours</option><option value="8">8 hours</option><option value="24" selected>24 hours</option></select></label>
      <label class="field" title="The least profit, as a share of the price, for every unit: after the auction house's cut, the deposits and the chance it doesn't sell. A higher share lowers the max prices. Prices move and estimates miss: at 15%, an item that sells 10% lower than expected makes next to nothing."><span>Profit at least (%)</span><input type="number" name="back" min="0" max="1000" step="5" value="${Math.round(BUY_RULES.min_return * 100)}" placeholder="${Math.round(BUY_RULES.min_return * 100)}"></label>
      <label class="field" title="The least profit for a whole lot, in silver (100 = 1 gold). Every lot takes about four clicks (buy, confirm, take it from the mail, post) and a trip to the mailbox, whatever it makes."><span>And a lot at least (silver)</span><input type="number" name="gain" min="0" step="5" value="${BUY_RULES.min_gain / 100}" placeholder="${BUY_RULES.min_gain / 100}"></label>
      <label class="field" title="Where you'll sell what you buy. Each faction's auction house is its own market: Alliance buyers never see Horde auctions, so this house's prices and sales decide. Blackwater, the neutral house every faction can reach, is for arbitrage: buying here to sell there, or back, after its 15% cut and its much bigger deposits."><span>Sell on</span><select name="sell"></select></label>
      <label class="field"><span>Show</span><select name="show"><option value="buy">Only what's worth buying</option>
        <option value="all">Everything cheap, and why not</option></select></label>
      <label class="field"><span>Category</span><select name="cls"><option value="">All</option></select></label>
      ${textField('q', 'Name', '')}
      </div></details>
    </form>
    <div id="shop-baskets"></div>
    <div class="panel" id="shop-list"><div class="empty">Loading deals…</div></div>
    <div class="shop-foot"><span id="shop-total"></span>
      <button type="button" class="primary" id="shop-send" hidden title="Itemdex Sync puts it in the game's folder, in place of the hourly basket, and keeps its prices fresh">Send this list to the game</button>
      <button type="button" class="primary" id="shop-download">Download Data.lua with this list</button></div>
    <div class="sub" id="shop-error"></div>
    <details class="panel howto"><summary>How does something make this list?</summary><div class="howto-body"><ul>
      <li><b>It sells.</b> At a normal price, at least ${Math.round(BUY_RULES.min_sell * 100)}% of its auctions find a buyer. An item with little history
        leans on similar ones. See what sells: <a id="shop-sellers" href="#/sellers">Best sellers</a> and
        <a id="shop-demand" href="#/sellers?view=suffix">Greens by suffix</a>.</li>
      <li><b>It pays.</b> After the auction house's cut, the deposits and the chance it doesn't sell, it should still make at least
        ${Math.round(BUY_RULES.min_return * 100)}% of what it costs, and ${moneyText(BUY_RULES.min_gain)} for the whole lot. You can change both under <i>More options</i>.</li>
      <li><b>Not too many.</b> At most a quarter of what sells in a week, and one of a piece of gear.</li>
      <li>Everything here is about the auction house you picked: Alliance and Horde never share buyers. <b>Sell on</b> Blackwater, under
        <i>More options</i>, looks for things to buy here and carry there.</li>
      <li>Only buyouts count, never bids. Hover a column's name to see what it means.</li></ul></div></details>
    <details class="panel howto" id="shop-compare"><summary>What if you asked for more, or less, profit?</summary>
      <div class="howto-body" id="shop-compare-body"></div></details>
    </details>
    <details class="panel howto"><summary>How does the addon price what you sell?</summary>
    <div class="rules">
      <p>It looks at two things: the <b>cheapest</b> one anybody else sells right now, and the <b>average</b>, which is what the middle one of last
        week's sales went for. (Only buyouts count, and each random suffix has its own. Too few sold to say? Then it's 75% of what a green
        with a suffix is worth, and 90% of what anything else is usually listed at: that's where sales end up, as the cheap ones go first.
        The addon puts a ~ in front of those.)</p>
      <p><b>What's a green worth?</b> What it sells for, when enough sold last week. Too few? Most greens are up one at a time, for whatever
        somebody hopes to get, so their own price alone is a poor guide. Then it's what it's usually listed at together with what the same
        suffix goes for a level down and a level up, and the cheaper one counts for more.</p>
      <table class="grid compact"><thead><tr><th>On the auction house now</th><th>The addon</th></tr></thead><tbody>
        <tr><td>The cheapest one costs the average or more</td><td>lists yours 1 copper under it. (Up to 5% less than the average is fine,
          too, when enough sold last week to know it)</td></tr>
        <tr><td>The cheapest one costs less than the average</td><td>holds yours back: an X, until a better day</td></tr>
        <tr><td>Nobody else sells one</td><td>it's scarce: asks double what it's worth, or half more over level 40 and for things without a
          suffix. (That's also the most it asks when the cheapest wants something silly.)</td></tr>
        <tr><td>Nobody else does, but yours came back unsold</td><td>asks what it's worth</td></tr>
        <tr><td>It stacks: cloth, ore, potions</td><td>the same, but it's only an X under 90% of the average. Their cheapest sits a hair under the
          average most of the time, and sells all the same</td></tr>
        <tr><td>It would be less than you paid</td><td>an X for 3 days at most, or until yours came back 3 times: then gold now beats a full bag</td></tr>
        <tr><td>A vendor pays 60% or more of the price it would go up for</td><td>leaves it for a vendor: fees, waiting and tries that fail eat
          the rest. (Would it wait, or does nobody else sell one? Then it's 60% of what it's worth: 50% when others sell it and under one
          sells a day, 70% when enough sold to be sure. For what stacks it's always 80% of that)</td></tr>
        <tr><td>You type your own price in the box</td><td>your price it is. When nobody else sells one, it remembers that for the next time</td></tr>
        <tr><td>No price known yet</td><td>gear with a random suffix uses similar gear's price; anything else stays in your bags</td></tr>
        <tr><td>The file has a sell plan for it (an experiment's plan)</td><td>the plan's price, or 1 copper under the cheapest when that's
          lower, never under the plan's floor</td></tr>
      </tbody></table>
      <p><b>Is it any good?</b> We tried it on paper, on five days of real prices of 629 greens on the Alliance auction house, with two visits a day.
        1 in 4 starts as an X, and half of those can go up again within a day. 6 in 10 auctions sell, for about 10% over what the thing is
        usually listed at. After two and a half days 86% are gone. (That was with half more for what nobody else sells, as it was until
        addon 3.5.) Whether it goes like that in the game is <a href="#/bags">our experiment</a>.</p>
      <p><b>What does waiting cost?</b> A little: on paper 1% to 6% less gold for each green than the older addon, which put its own price over a
        cheap one and let that go first. In return, none of your gear goes for much less than it usually brings: 5% at most.</p>
      <p><b>Why double when nobody else sells one?</b> Until addon 3.5, half of all greens nobody else had up were an X: <i>a vendor pays nearly
        as much</i>. That was wrong. We went through 88,410 of them on the Alliance auction house, day by day, with only what was known by
        then: the auction house left about twice what the vendor paid. With double what it's worth up to level 40, and half more above
        that, they'd have made 27% more gold than with the old rule. About 1 in 3 sells within a day at that price. What comes back goes up
        for what it's worth, and then 6 in 10 sell. A bit more or less hardly matters: half more for all of them came out 2% to 3% lower.</p>
      <p><b>What if a vendor pays nearly the average?</b> It goes up all the same, when the cheapest one costs enough. Until addon 3.8 it didn't:
        half of the greens whose cheapest one cost the average or more were an X. But they go up for that higher price, not for the average. On
        66,000 cases from the Alliance auction house the ones that go up now left 14% more than the vendor pays, lost deposits and all.</p>
      <p><b>It came back unsold: is it too dear?</b> Mostly not. Of what didn't sell within 8 hours, 86% had someone go under it, and what sat
        there as the cheapest sold as well afterwards as a fresh one: bad luck.</p>
      <p><b>Why 24 hours?</b> The deposit is three times that of 8 hours, but it stays up while you're away. 6 in 10 sell instead of 4 in 10,
        so you list each thing less often. (Blackwater's deposits are five times as big: pick 8 hours there.) How often things sell at each
        price is on <a href="#/pricing">How to price</a>. <code>/itemdex patient on</code> goes back to the oldest way: hold out for 150%.</p>
      <p><b>Similar gear</b> adds exactly the same stats, and everyone who can wear the item can wear it: the same
        suffix stats, the same <b>item level</b>, slot, armor or weapon type and quality, and a required level the
        same or up to 3 <b>lower</b>, never higher. A leather chest of the Eagle at item level 20 that asks for level
        15 compares with other leather chests of the Eagle at item level 20 that ask for 12 to 15, never with a
        cloth robe. The same suffix name isn't enough: "of the Eagle" comes in six sizes, some adding a third fewer
        stats, and only the same size counts. The same item level matters because the game works a suffix's
        numbers out from it: a level up can add a point more of a stat, and that point can be the upgrade someone
        shops for. A higher required level doesn't count because many shoppers only search for what they can
        wear.
        <b>Hover a line</b> on the Sell tab to see what it was compared with: its own listings, its other suffixes
        and similar gear.</p>
      <p><b>Your call wins.</b> Each line on the Sell tab shows three prices: <b>List today</b> (what it goes up at), <b>Lowest now</b>
        (the cheapest anyone else asks) and <b>Average</b>. A check mark goes up, an X waits (hover it to see why). <b>Click any line</b>,
        X or not, to make it the next one, and press on down the list from there. The buttons under the list change its price: <b>1c under</b>
        the lowest, the <b>Average</b>, or 10% less or more (right-click: 50%). For what nobody else sells Itemdex remembers yours.</p>
      <p class="sub">Your own auctions don't count as others. Change the numbers in game: <code>/itemdex keep 3</code>,
        <code>/itemdex limit 40</code>, <code>/itemdex duration 24</code> (2, 8 or 24 hours). <code>/itemdex help</code> lists the rest.</p>
    </div></details>`;
  const form = $('#shop-form');
  shop.sources = status.sources;
  sellOptions();
  $('#addon-source').addEventListener('change', (e) => {
    rememberHouse(e.target.value);
    shop.picked = new Set();
    shop.source = e.target.value;
    sellOptions();
    loadShop();
    loadQuick();
  });
  const refetch = debounce(() => loadShop(), 300);  // these change the plan itself: the server works it out again
  form.addEventListener('input', (e) => {
    if (e.target.id === 'addon-source') return;  // its own, above
    if (['hours', 'budget', 'slots', 'sell', 'back', 'gain'].includes(e.target.name)) refetch(); else drawShop();
  });
  form.addEventListener('submit', (e) => e.preventDefault());
  $('#shop-download').addEventListener('click', () => downloadData(false));
  $('#shop-send').addEventListener('click', (e) => sendSync('/list', { house: Number(shop.source), budget: budgetCopper(),
    items: shopPlan().filter((r) => r.buy > 0).map((r) => ({ variant_id: r.variant_id, max: r.max, units: r.buy })) }, e.target));
  $('#sell-download').addEventListener('click', () => downloadData(true));
  loadQuick();
  $('#shop-compare').addEventListener('toggle', (e) => { if (e.target.open) loadCompare(); });
  sync.state = 'off';
  drawSync();
  connectSync(false, drawSync);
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

// The ready-made lists (the server's buying.BASKETS), each fitted to the budget and bag space typed, or
// to 10g and 20 slots until then. With Itemdex Sync connected, one can be the game's list, made anew
// from every snapshot.
function drawBaskets() {
  const box = $('#shop-baskets');
  const form = $('#shop-form');
  if (!box) return;
  const plan = shop.plan;
  if (!plan || !shop.rows.some((r) => r.verdict === 'buy')) { box.innerHTML = ''; return; }
  const { budget, slots } = plan.fitted;
  const own = { budget: plan.budget > 0, slots: plan.slots > 0 };
  const limits = own.budget && own.slots ? `your ${moneyText(budget)} and ${fmtInt(slots)} bag slots`
    : `${own.budget ? 'your ' : ''}${moneyText(budget)} and ${own.slots ? 'your ' : ''}${fmtInt(slots)} bag slots${own.budget || own.slots ? '' : ' (type your own above)'}`;
  const st = sync.state === 'on' ? sync.st : null;
  const here = st && String(plan.sell_source) === String(shop.source);  // an hourly list sells where it buys
  box.innerHTML = `<h3 class="basket-title">Recommended baskets <span class="sub">fitted to ${limits}</span></h3>
    <div class="baskets">${plan.baskets.map((b) => {
      const n = b.ids.length;
      const ids = new Set(b.ids);
      const used = n > 0 && shop.picked.size === n && [...shop.picked].every((v) => ids.has(v));
      const hourly = here && st.basket === b.key && String(st.house) === String(shop.source);
      return `<div class="panel basket${used ? ' used' : ''}"><h4>${esc(b.name)}</h4><p class="sub">${esc(b.text)}</p>
        ${n ? `<dl class="basket-sum"><div><dt>Buy</dt><dd>${fmtInt(n)} ${n === 1 ? 'lot' : 'lots'}</dd></div>
          <div><dt>Spend</dt><dd>${money(b.cost)}</dd></div>
          <div><dt>Expect</dt><dd class="down">+${money(b.profit)}</dd></div>
          <div><dt title="Profit as a share of what it costs, after fees and the chance some don't sell">Return</dt><dd>${Math.round((b.profit / b.cost) * 100)}%</dd></div>
          <div><dt title="How often a fairly priced one of these sells per listing, weighted by what each costs">Sells</dt><dd>${Math.round(b.chance * 100)}%</dd></div>
          <div><dt>Bag slots</dt><dd>${fmtInt(b.slots)}</dd></div></dl>
          <button type="button" class="${b.key === 'best' && !here ? 'primary' : 'ghost'}" data-basket="${b.key}"${used ? ' disabled' : ''}>${used ? 'In your list' : 'Use this basket'}</button>`
          : '<div class="empty small">Nothing on the list fits this one right now.</div>'}
        ${here ? (hourly ? '<p class="basket-on">✓ In the game, made anew every hour</p>'
          : `<button type="button" class="${b.key === 'best' ? 'primary' : 'ghost'}" data-hourly="${b.key}" title="Itemdex Sync puts this basket in the game's folder after every snapshot, made anew, for up to ${esc(moneyText(b.key === 'try' ? Math.min(budget, 10000) : budget))} a day">In the game, every hour</button>`) : ''}</div>`;
    }).join('')}</div>`;
  $$('[data-basket]', box).forEach((button) => button.addEventListener('click', () => {
    shop.picked = new Set(plan.baskets.find((b) => b.key === button.dataset.basket).ids);
    // the limits it was fitted to become the plan's, so the list and the addon keep to them
    if (!own.budget) form.budget.value = budget / 10000;
    if (!own.slots) form.slots.value = slots;
    form.show.value = 'buy';
    form.q.value = '';
    form.cls.value = '';
    if (!own.budget || !own.slots) loadShop(); else drawShop();
    $('#shop-list').scrollIntoView({ behavior: 'smooth', block: 'start' });
  }));
  $$('[data-hourly]', box).forEach((button) => button.addEventListener('click', () => {
    const rules = plan.rules;
    sendSync('/settings', { house: Number(shop.source), basket: button.dataset.hourly, budget: budget / 10000, slots,
      back: rules.min_return === BUY_RULES.min_return ? null : Math.round(rules.min_return * 1000) / 10,
      gain: rules.min_gain === BUY_RULES.min_gain ? null : rules.min_gain / 100 }, button);
  }));
}

// Tell Itemdex Sync what to put in the game, and say when it's there.
async function sendSync(path, body, button, error = $('#shop-error')) {
  error.textContent = '';
  button.disabled = true;
  try {
    const before = (sync.st && sync.st.written) || 0;
    sync.st = await (await askSync(path, body)).json();
    for (let n = 0; n < 40 && !((sync.st.written || 0) > before && !sync.st.busy); n += 1) {
      if (sync.st.state === 'problem') throw new Error(sync.st.problem);
      await sleep(700);
      sync.st = await (await askSync('/status')).json();
    }
    drawSync();
    notice(`It's in the game's folder. In game, click <b>Refresh</b> in the Itemdex window, or type <code>/reload</code>.`, { hold: 20_000 });
  } catch (err) {
    if (error.isConnected) error.textContent = `Itemdex Sync didn't take it: ${err.message}`;
  } finally {
    if (button.isConnected) button.disabled = false;
  }
}

// The Addon page's line about the program, and what depends on it: the baskets and the list's buttons.
function drawSync() {
  const line = $('#sync-line');
  if (!line) return;
  const on = sync.state === 'on';
  line.innerHTML = on
    ? `<span class="dot on"></span><span>${syncText(sync.st)}</span><button type="button" class="ghost" id="sync-now">Get fresh prices now</button>`
    : `<span class="dot"></span><span>${sync.state === 'lost' || sync.error === 'denied' ? syncTrouble()
      : 'Running it on this PC already? Connect this page to it, to send it lists and see your bags here.'}</span>
      <button type="button" class="ghost" id="sync-connect">Connect</button>`;
  const button = $('#sync-connect', line);
  if (button) button.addEventListener('click', () => { button.disabled = true; connectSync(true, drawSync); });
  const now = $('#sync-now', line);
  if (now) now.addEventListener('click', () => sendSync('/refresh', {}, now));
  const send = $('#shop-send');
  if (send) {
    send.hidden = !on;
    $('#shop-download').className = on ? 'ghost' : 'primary';
  }
  drawBaskets();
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
  $('#shop-demand').href = hashFor('sellers', { view: 'suffix', source: form.sell.value || shop.source });
  $('#shop-sellers').href = hashFor('sellers', { source: form.sell.value || shop.source });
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
  'unproven price': 'Fewer than 5 sales this week, and nothing to check its price against: too few similar items, and not the same suffix a level down and a level up. It may be an asking price nobody pays.',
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
  ['Cheaper than', TICKS_HELP, false],
  ['Max price', 'The most the addon pays for one: above it, the expected profit falls under the margin. It buys '
    + 'the cheapest first and leaves anything above this alone.', true],
  ['Units', "How many to buy: what's listed at or under the max price, no more than a quarter of what sells here "
    + "in a week (you're one seller among many). Gear: one at a time. A lot is bought whole or not at all: cheap "
    + 'units left behind would sell before yours.', true],
  ['Cost', 'What those units cost together, at the prices listed now.', true],
  ['Sells', "How often one at a normal price (within 10% of the usual one) was bought, of those whose auctions "
    + "ended over the last two weeks: a stack bought a few at a time counts for the share of it that sold. With little "
    + "history of its own, similar items' count too.", true],
  ['Resells at', 'What you can sell it for: what the middle one sold for over the last week when enough sold, else its '
    + 'usual price. Never above the cheapest listing left once you buy (that one sells first). Gear with few sales of '
    + 'its own never counts on more than 1.5× what similar gear goes for, and a green never on more than the middle of the '
    + 'same suffix a level down and a level up. ' + SALE_HELP, true],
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
    : 'Nothing ticked yet: pick a basket, or tick what you like.';
  $('#shop-download').disabled = $('#shop-send').disabled = !planned.length;
  const passing = shop.rows.filter((r) => r.verdict === 'buy').length;
  const away = shop.plan && String(shop.plan.sell_source) !== String(shop.source);  // an arbitrage
  const note = away ? `<p class="sub shop-away"><b>Arbitrage:</b> buy here, then carry it to ${esc(shop.plan.sell_name)} and sell
      it there. Its resale price, sales and sell chance are that house's, after its ${Math.round(shop.plan.cut * 100)}% cut
      and its deposits (${Math.round(shop.plan.deposit_rate * 100)}% of the vendor price for a ${shop.plan.hours}-hour
      auction). Before you post there, give the addon that house's prices: pick it under Options in Itemdex Sync's window, or download
      <b>Data.lua for selling</b> with it picked here.</p>` : '';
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
        : r.capped === 'vendor' ? '<span title="A vendor pays nearly as much as the auction house, which would leave you less after its fees and the wait">what a vendor pays</span>'
          : r.capped === 'levels' || r.resale_basis === 'levels' ? `<span title="${esc(r.capped ? 'Its usual price is higher, but few of them sold: never more than the middle of what the same suffix goes for a level down and a level up' : LEVELS_HELP)}">by the levels around it</span>`
          : r.resale_basis === 'sales' ? `${soldText(r.sold_day || 0)} sell a day` : 'its usual price';
    const resale = `${money(r.resale)}<div class="sub">${why}</div>`
      + (away && r.capped !== 'rival' ? `<div class="sub" title="The cheapest listing on ${esc(shop.plan.sell_name)} now">there now ${money(r.there_low)}</div>` : '');
    const gain = ok ? `${money(r.profit)}<div class="sub">+${Math.round((r.return || 0) * 100)}%</div>`
      : `<span class="pill" title="${esc(VERDICTS[r.verdict] || '')}">${esc(r.verdict)}</span>`;
    return `<tr class="${ok ? (picked ? (r.buy ? '' : 'over') : 'off') : 'fail'}">
      <td>${ok ? `<input type="checkbox" data-pick="${r.variant_id}" aria-label="Buy ${esc(r.name)}"${picked ? ' checked' : ''}>` : ''}</td>
      <td><div class="itemcell"${tipAttr(r)}>${icon(r.icon, r.quality)}<div class="meta">
        <a class="name ${qClass(r.quality)}" href="${esc(itemHref({ ...r, source_id: shop.source }))}">${esc(r.name)}</a>
        <div class="sub">${esc(what.filter(Boolean).join(' · '))}</div></div></div></td>
      <td><div class="ways">${wayChips(r.ways)}</div></td>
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
// saved: when the game wrote the file shown, and text: what's in it. draw: how the page on screen shows it
const bags = { chars: null, who: '', source: '', prices: null, saved: 0, text: '', draw: null };

// What a character has that's for sale and hasn't sold: a line per thing, the one you've had the longest first.
function heldFrom(entry) {
  return Object.values((entry && entry.items) || {}).filter((e) => e && e.id && e.sale && e.n > 0).map((e) => {
    const lots = Object.values(e.lots || {}).filter((l) => l && l.t > 0);
    return { since: lots.length ? Math.min(...lots.map((l) => Number(l.t))) : 0, n: Number(e.n), bag: Number(e.bag) || 0, mail: Number(e.mail) || 0, bank: Number(e.bank) || 0,
      up: Number(e.up) || 0, over: Number(e.over) || 0, ends: Number(e.ends) || 0, each: Number(e.each) || 0, back: Number(e.back) || 0,
      paid: Number(e.paid) || 0, id: Number(e.id), link: e.link || '' };
  }).filter((e) => e.since).sort((a, b) => a.since - b.since);
}

// What's in a character's bank, as you last saw it (addon 3.7 on; null before you opened it with that): how many places it has, how many are free,
// and what's in it but for what's on your Don't touch list: each with what others asked for one when the addon last looked (low, lowAt; 0:
// nobody had one), what you left it unsold at (was, wasAt), and whether you unticked it (off).
function bankFrom(saved, who) {
  const bank = saved.bank && saved.bank[who];
  if (!bank || !(bank.t > 0) || !(bank.slots > 0)) return null;
  const held = (saved.held && saved.held[who] && saved.held[who].items) || {};
  return { t: Number(bank.t), slots: Number(bank.slots), free: Number(bank.free) || 0,
    items: Object.entries(bank.items || {}).filter(([key, e]) => e && e.id && e.n > 0 && !(held[key] && held[key].leave)).map(([key, e]) => {
      const h = held[key] || {};
      return { id: Number(e.id), link: e.link || '', n: Number(e.n), stack: Boolean(e.stack), paid: Number(e.paid) || 0, low: Number(h.low) || 0,
        lowAt: Number(h.lowAt) || 0, was: Number(h.was) || 0, wasAt: Number(h.wasAt) || 0, off: Boolean(saved.sell && saved.sell[key] === false) };
    }) };
}

// What a character had up for sale when the addon last asked the auction house (3.6 on: `up`), and how each stood then: the lowest
// somebody else asked, how many asked less, how many others there were, and when it looked (`rough`: it only knew the lowest).
function upFrom(entry) {
  if (!entry || !(entry.t > 0)) return null;
  const num = (v) => (Number.isFinite(v) ? v : null);
  return { t: entry.t, house: String(entry.house || ''), list: Object.values(entry.list || {}).filter((x) => x && x.id && x.item).map((x) => ({
    id: Number(x.id), item: Number(x.item), link: x.link || '', qty: Number(x.qty) || 1, each: Number(x.each) || 0, sold: Boolean(x.sold), ends: Number(x.ends) || 0,
    seen: Number(x.seen) || entry.t, low: num(x.low), front: num(x.front), others: num(x.others), at: num(x.at), rough: Boolean(x.rough), stack: Boolean(x.stack) })) };
}

// The addon's settings file -> {"Name - Realm": {t, faction, items: [{bag, slot, id, n, link, bound}],
// auctions}} (the faction since addon 2.5: "Alliance" or "Horde"). auctions, since 2.7 (null before):
// what you posted with the addon and what the auction house's mail said became of it, [{t, id, link,
// name, qty, each, hours, deposit, house, sold, soldAt, got, expired, canceled, outside}]; since 3.1 also what
// its price was based on (RecordPost in Itemdex.lua): {rules, how, mine, usual, up, low, pace, back, stack, paid},
// since 3.2 {avg, had}, and since 3.9 {live}: the live search had found it. buys: what Itemdex bought, on any of your
// characters, [{t, qty, total, live, rung: the alarm rang for it}]. looks, since 3.9: how its live searches went (live.Done), and since 4.0
// how a watch did, all its rounds as one: {rounds, rang, got, gone, slow, wait, least}. held, since 3.2 (null
// before): what hasn't sold yet, [{since, n, bag, mail, up, over, ends, each, back, paid, id, link}] (My.Track). journey,
// since 3.3: what the character was worth over time, {class, level, points: [[t, gold, things, things if they all sold]]}.
// corners, since 3.4: the suffixes it bought up for experiment E6, [{at, key, name, t: its first buy, hours, purse, over: when it
// ended or 0, asks, usual: {"item:suffix": price}, names, search, buys: [{t, key, each, link}]}] (corner in Itemdex.lua); what
// became of them is in its auctions, the ones with `corner`. Since 3.7: bank (bankFrom), and leave, the keys of what it has
// that's on your Don't touch list.
function bagsFromFile(text) {
  const saved = parseSavedVariables(text).ItemdexSettings;
  const chars = saved && saved.bags;
  if (!chars || typeof chars !== 'object' || !Object.keys(chars).length) {
    throw new Error("This file has no bags in it. Use Itemdex 2.4 or newer, log in, and type /reload, then pick it again.");
  }
  const ledgers = saved.auctions && typeof saved.auctions === 'object' ? saved.auctions : null;
  const unsold = saved.held && typeof saved.held === 'object' ? saved.held : null;
  const journeys = {};
  for (const text of Object.values(saved.journeys || {})) {
    const [format, name, realm, cls, level, , ...points] = String(text).split(';');
    if (format !== '1') continue;
    journeys[`${name} - ${realm}`] = { class: cls, level: Number(level) || 0, points: points.map((p) => p.split(',').map(Number))
      .filter((p) => p.length === 4 && p.every((n) => n >= 0)).sort((a, b) => a[0] - b[0]) };
  }
  const corners = Object.values(saved.corners || {}).filter((c) => c && c.t > 0 && c.usual && typeof c.name === 'string').map((c) => ({
    who: c.who, at: Number(c.at), key: String(c.key), name: c.name, t: Number(c.t), hours: Number(c.hours) || 48, purse: Number(c.purse) || 0,
    over: Number(c.over) || 0, asks: Object.values(c.asks || {}).map(Number), usual: c.usual, names: c.names || {}, search: Boolean(saved.suffixSearch),
    buys: Object.values(c.buys || {}).filter((b) => b && b.key).map((b) => ({ t: Number(b.t) || 0, key: b.key, each: Number(b.each) || 0, link: b.link || '' })) }));
  const buys = Object.values(saved.log || {}).filter((e) => e && e.kind === 'buy' && !e.corner)
    .map((e) => ({ t: Number(e.t) || 0, qty: Number(e.qty) || 0, total: Number(e.total) || 0, live: Boolean(e.live), rung: Boolean(e.rung) }));
  const looks = Object.values(saved.looks || {}).filter((l) => l && l.t > 0).map((l) => ({ t: Number(l.t), secs: Number(l.secs) || 0,
    pages: Number(l.pages) || 0, things: Number(l.things) || 0, looks: Number(l.looks) || 0, found: Number(l.found) || 0, site: Number(l.site) || 0,
    age: Number(l.age) || 0, spend: Number(l.spend) || 0, why: typeof l.why === 'string' ? l.why : '', again: Boolean(l.again),
    rounds: Number(l.rounds) || 0, rang: Number(l.rang) || 0, got: Number(l.got) || 0, gone: Number(l.gone) || 0, slow: Number(l.slow) || 0,
    wait: Number(l.wait) || 0, least: Number(l.least) || 0 }));
  const out = {};
  for (const [who, entry] of Object.entries(chars)) {
    const ledger = ledgers && ledgers[who];
    out[who] = { t: Number(entry.t) || 0, faction: typeof entry.faction === 'string' ? entry.faction.toLowerCase() : '',
      items: Object.values(entry.items || {}).filter((x) => x && x.id),
      auctions: !ledgers ? null : Object.values((ledger && ledger.list) || {}).filter((a) => a && typeof a.name === 'string'),
      gold: Object.values((saved.gold && saved.gold[who]) || {}).filter((p) => p && p.t > 0 && p.c >= 0)
        .map((p) => ({ t: Number(p.t), c: Number(p.c) })).sort((x, y) => x.t - y.t),
      journey: journeys[who] || null, corners: corners.filter((c) => c.who === who),
      buys, looks, held: !unsold ? null : heldFrom(unsold[who]), up: upFrom(saved.up && saved.up[who]), bank: bankFrom(saved, who),
      leave: Object.entries((unsold && unsold[who] && unsold[who].items) || {}).filter(([, e]) => e && e.leave).map(([key]) => key) };
  }
  return out;
}

// ---- our experiment, E5 in the playbook: do the addon's prices sell? The addon notes down what every price was based
// on. This sets what sold against what we expected: `sold`, the share of auctions that sell, and `price`, against the
// usual one, for each kind of price, `hours` until what sells is gone, on average, and `made`, the least that what Itemdex
// bought should make on what it cost. Written down on 22 December 2026, before the first auction with addon 3.2 went up
// (its price rule, `rules` 5, is the player's own); all but `made` come from a replay of real prices. On 23 December addon
// 3.6 (`rules` 6) changed what it asks when others don't set the price: those are kinds of their own (NEWER), their price
// against what the thing is worth (`worth`, My.Judge), with a forecast from 88,410 greens nobody else had up, and 2,372 where
// the others wanted more, written down before the first one went up. The other kinds go on as they were. On 25 December addon 3.8
// (`rules` 8) began to put up what was an X because a vendor pays nearly its average (`beats`): the forecast is from 4,177 greens
// like that, by a model and by a replay (44% to 54% and 43% to 46%).
const TRIAL = { rules: 5, enough: 30, hours: 7, made: 0.3, kinds: {
  under: { name: '1 copper under the cheapest', sold: 0.65, price: 0.96 },
  rare: { name: 'Double: nobody else sells one', sold: 0.35, price: 2 },
  scarce: { name: 'Half more, over level 40: nobody else sells one', sold: 0.32, price: 1.5 },
  back: { name: 'What it\'s worth: nobody else, but it came back', sold: 0.6, price: 1 },
  top: { name: 'Double or half more: the others want even more', sold: 0.24, price: 1.75 },
  beats: { name: 'Better than a vendor pays (an X before addon 3.8)', sold: 0.47, price: 1.07 },
  alone: { name: 'Half more: nobody else sells one (before addon 3.6)', sold: 0.45, price: 1.5 },
  again: { name: 'Usual price: nobody else, but it came back (before 3.6)', sold: 0.63, price: 1 },
  most: { name: 'Half more: the others want even more (before 3.6)', sold: 0.61, price: 1.5 },
  stack: { name: 'Things that stack', sold: 0.83, price: 1 },
  floor: { name: 'What it cost, or a vendor pays' },
  short: { name: 'Up for under 24 hours' },
  own: { name: 'Your own price' },
  other: { name: 'Another way' },
} };
const NEWER = { rare: 'rare', alone: 'scarce', again: 'back', most: 'top' };
const trialKind = (a) => (a.anyway || a.mine ? 'own' : a.hours < 24 ? 'short' : a.stack ? 'stack' : a.how === 'paid' || a.how === 'vendor' ? 'floor'
  : (a.rules >= 6 && NEWER[a.how]) || (TRIAL.kinds[a.how] ? a.how : 'other'));

// A character's auctions, each with the share of it that sold, when it ends, whether we know what became of it, whether its
// time is up, and whether it counts. It counts once its time is up and its mail is read: what sells is known sooner than
// what doesn't, so counting it earlier would make things look better than they are.
function settled(c) {
  const list = (c.auctions || []).filter((a) => !a.outside && a.t > 0).map((a) => {
    const share = Math.min(1, (Number(a.sold) || 0) / (Number(a.qty) || 1));
    return { ...a, canceled: a.canceled || a.down, share, ends: a.t + (Number(a.hours) || 24) * 3600, known: share === 1 || Boolean(a.expired) };
  });
  // Of what ended since the mailbox was last read, only what sold early is known: none of that counts until it's read
  // again. (Mail that never turned up doesn't hold it up for longer than two days.)
  const unread = Math.min(...list.filter((a) => !a.known && !a.canceled && a.ends <= c.t && a.ends > c.t - 2 * 86400).map((a) => a.ends));
  return list.map((a) => ({ ...a, over: a.ends <= c.t, counts: a.known && !a.canceled && a.ends <= c.t && a.ends < unread }));
}

// What came of it so far, over all your characters. The kinds of price we had a forecast for make the total (over, sold,
// aim...); the others only have their own line. What's a corner's doesn't count: that's a test of its own (E6, cornerBooks).
function trialResults(chars) {
  const all = Object.values(chars);
  const mine = all.flatMap(settled).filter((a) => !a.corner);
  const r = { posted: 0, already: 0, up: 0, upFor: 0, waiting: 0, canceled: 0, over: 0, sold: 0, aim: 0, aimPrice: 0, price: 0, priced: 0,
    bought: { sold: 0, got: 0, cost: 0 }, lost: 0, hours: [], kinds: {}, before: { over: 0, sold: 0 }, first: 0, gold: null, buys: null, lines: [] };
  const trial = mine.filter((a) => a.rules >= TRIAL.rules);
  r.saved = Math.max(0, ...all.map((c) => c.t || 0));
  r.from = trial.length ? Math.min(...trial.map((a) => a.t)) : 0;
  for (const a of mine) {
    const { share, ends, counts } = a;
    const qty = Number(a.qty) || 1;
    if (!(a.rules >= TRIAL.rules)) {
      if (counts) { r.before.over += 1; r.before.sold += share; }
      continue;
    }
    r.posted += 1;
    r.already += share;
    const missed = a.expired || a.canceled ? (Number(a.deposit) || 0) * (1 - share) : 0;
    r.lost += missed;
    if (a.paid) {
      r.bought.sold += (Number(a.sold) || 0);
      r.bought.got += (Number(a.got) || 0) - missed;
      r.bought.cost += a.paid * (Number(a.sold) || 0);
    }
    const what = a.canceled ? 'canceled' : a.known ? '' : a.over ? 'mail not read' : 'up';
    if (what === 'canceled') r.canceled += 1;
    if (what === 'mail not read') r.waiting += 1;
    if (what === 'up') { r.up += 1; r.upFor += (Number(a.each) || 0) * (qty - (Number(a.sold) || 0)); }
    if (!a.over && (!r.first || ends < r.first)) r.first = ends;
    const kind = trialKind(a);
    const base = (a.rules >= 6 && NEWER[a.how] && a.worth) || a.usual;
    const vs = base ? a.each / base : null;
    const after = share > 0 && a.soldAt ? Math.max(0, (a.soldAt - a.t) / 3600) : null;
    if (counts) {
      const k = r.kinds[kind] || (r.kinds[kind] = { over: 0, sold: 0, price: 0, priced: 0 });
      const aim = TRIAL.kinds[kind];
      for (const x of aim.sold ? [r, k] : [k]) {
        x.over += 1;
        x.sold += share;
        if (vs) { x.price += vs * share; x.priced += share; }
      }
      if (aim.sold) { r.aim += aim.sold; r.aimPrice += aim.sold * aim.price; }
      if (after !== null) r.hours.push(after);
    }
    r.lines.push([((a.t - r.from) / 3600).toFixed(1), a.how || '-', a.mine ? `x${a.mine}` : '-', a.stack ? 'stack' : 'gear', qty, a.each, a.usual || '-', a.worth || '-', a.avg || '-', a.up ?? '-', a.low || '-',
      a.pace ? Number(a.pace).toFixed(1) : '-', a.back || 0, a.paid || '-', a.had ? Math.round((a.t - a.had) / 3600) : '-', a.hours, a.deposit || 0,
      what || (share === 1 ? 'sold' : share ? `sold ${a.sold}` : 'back'), after === null ? '-' : after.toFixed(1), a.name].join(' | '));
  }
  r.hours.sort((x, y) => x - y);
  // your gold when it began, and now
  for (const c of all) {
    const pts = c.gold || [];
    if (!pts.length || !r.from) continue;
    const start = pts.filter((p) => p.t <= r.from).pop() || pts[0];
    r.gold = { from: (r.gold ? r.gold.from : 0) + start.c, now: (r.gold ? r.gold.now : 0) + pts[pts.length - 1].c };
  }
  // corners pay from the same gold: what's in them, or what they made (under 0), is said apart
  r.corners = all.flatMap((c) => c.corners || []).length;
  r.corner = all.flatMap((c) => c.corners || []).reduce((n, k) => n - cornerBooks(chars, k).made, 0);
  const { buys } = all.find((c) => c.buys) || {};
  if (buys && r.from) {
    const since = buys.filter((b) => b.t >= r.from);
    r.buys = { n: since.length, cost: since.reduce((n, b) => n + b.total, 0) };
  }
  return r;
}

const partOf = (sold, over) => (over ? `${Math.round((sold / over) * 100)}%` : '–');

// The answer, in a sentence. Luck alone moves the share by twice `luck`, so only more than that says something.
function trialFinding(r) {
  if (!r.posted) return ['It starts with your first auction with addon 3.2.', 'Everything below fills in by itself.'];
  if (!r.over) {
    return [`${fmtInt(r.posted)} up, and ${fmtInt(r.already)} sold already.`,
      r.waiting ? 'Open your mailbox in game to see what came back.' : r.first ? `The first ones end ${fmtTime(r.first)}: then we know what didn't sell, too.` : ''];
  }
  const got = r.sold / r.over;
  const aim = r.aim / r.over;
  const said = `we expected ${partOf(r.aim, r.over)}`;
  if (r.over < TRIAL.enough) return [`Too early to say: ${partOf(r.sold, r.over)} sold, of ${fmtInt(r.over)}.`, `For this mix ${said}. It takes about ${TRIAL.enough} auctions before luck evens out.`];
  const luck = 2 * Math.sqrt((aim * (1 - aim)) / r.over);
  if (got > aim + luck) return [`Better than we thought: ${partOf(r.sold, r.over)} sold.`, `For this mix ${said}. We may be asking too little.`];
  if (got < aim - luck) return [`Not as good as we thought: ${partOf(r.sold, r.over)} sold.`, `For this mix ${said}. We may be asking too much.`];
  return [`As we thought: ${partOf(r.sold, r.over)} sold.`, `For this mix ${said}, and the difference can be luck.`];
}

// Everything in plain text, for the Copy button: no character names, just the auctions.
function trialText(r) {
  const kinds = Object.keys(TRIAL.kinds).filter((k) => r.kinds[k]);
  const line = (x, k) => `${partOf(x.sold, x.over)} of ${x.over} sold${k.sold ? ` (expected ${Math.round(k.sold * 100)}%)` : ''}, at ${partOf(x.price, x.priced)} of the usual price${k.price ? ` (expected ${Math.round(k.price * 100)}%)` : ''}`;
  return [
    `Itemdex experiment E5, saved ${new Date(r.saved * 1000).toISOString().slice(0, 16)}Z, began ${new Date(r.from * 1000).toISOString().slice(0, 16)}Z`,
    `Posted ${r.posted}: ${r.over} over, ${r.up} up (for ${moneyText(r.upFor)}), ${r.waiting} ended with the mail not read, ${r.canceled} canceled`,
    `All we had a forecast for: ${line(r, r.over ? { sold: r.aim / r.over, price: r.aimPrice / r.aim } : {})}`,
    `What sold was gone after ${r.hours.length ? (r.hours.reduce((n, h) => n + h, 0) / r.hours.length).toFixed(1) : '–'} h on average (expected ${TRIAL.hours}), half of it after ${r.hours.length ? r.hours[Math.floor(r.hours.length / 2)].toFixed(1) : '–'} h`,
    ...kinds.map((k) => `- ${TRIAL.kinds[k].name}: ${line(r.kinds[k], TRIAL.kinds[k])}`),
    `Before (older addon, other prices): ${partOf(r.before.sold, r.before.over)} of ${r.before.over} sold`,
    r.gold ? `Gold: ${moneyText(r.gold.from)} -> ${moneyText(r.gold.now)}${r.corners ? ` (the corner, E6: ${moneyText(Math.abs(r.corner))} ${r.corner > 0 ? 'still in it' : 'made'})` : ''}` : 'Gold: not noted',
    r.buys ? `Bought: ${r.buys.n} for ${moneyText(r.buys.cost)}` : '',
    `Of what Itemdex bought, sold ${fmtInt(r.bought.sold)}: ${moneyText(r.bought.got - r.bought.cost)} profit after fees and lost deposits, ${partOf(r.bought.got - r.bought.cost, r.bought.cost)} on what they cost (expected ${Math.round(TRIAL.made * 100)}% or more). Deposits lost in all: ${moneyText(r.lost)}`,
    '', 'hours in | how | your touch | kind | count | each | usual | worth | average | others up | cheapest | sold a day | came back | paid | had h | hours | deposit | result | after h | name',
    ...r.lines].filter((x, n) => x || n > 7).join('\n');
}

const SOLD_KEY = '<p class="sub"><span class="key"><span class="key-bar"></span>sold</span> <span class="key"><span class="key-aim"></span>expected</span></p>';
function trialPanel(r) {
  const [answer, more] = trialFinding(r);
  const tile = (label, value, note) => `<div class="tile"><div class="label">${label}</div><div class="value">${value}</div><div class="note">${note}</div></div>`;
  const profit = r.bought.got - r.bought.cost;
  const tiles = !r.posted ? '' : `<div class="tiles">
      ${r.over ? tile('Sold', partOf(r.sold, r.over), `of ${fmtInt(r.over)} that ended · expected ${partOf(r.aim, r.over)}`)
        : tile('Sold so far', `${fmtInt(r.already)} of ${fmtInt(r.posted)}`, 'they have 24 hours')}
      ${r.priced ? tile('Price we got', partOf(r.price, r.priced), `of the usual price · expected ${partOf(r.aimPrice, r.aim)}`) : ''}
      ${r.gold ? tile('Your gold', money(r.gold.now), `${money(r.gold.from)} when it began · up for sale: ${money(r.upFor)}${r.corner > 0 ? ` · in your corner: ${money(r.corner)}` : ''}`) : ''}
      ${tile('Made on what it bought', money(profit), r.bought.cost ? `${partOf(profit, r.bought.cost)} on what ${fmtInt(r.bought.sold)} sold ones cost, after fees · expected ${Math.round(TRIAL.made * 100)}% or more`
        : 'nothing it bought has sold yet')}</div>`;
  const rest = Object.keys(r.kinds).some((k) => !TRIAL.kinds[k].sold);
  const rows = Object.entries(TRIAL.kinds).filter(([k]) => r.kinds[k]).map(([k, { name, sold, price }]) => {
    const x = r.kinds[k];
    const got = x.sold / x.over;
    return `<div class="trial-row" title="${esc(`${name}: ${partOf(x.sold, x.over)} of ${fmtInt(x.over)} sold${sold ? `, expected ${Math.round(sold * 100)}%` : ''}. What sold went at ${partOf(x.price, x.priced)} of the usual price${price ? `, expected ${Math.round(price * 100)}%` : ''}.`)}">
        <span>${name}</span>
        <span class="trial-track"><span class="bar" style="--w:${got.toFixed(3)}"></span>${sold ? `<span class="aim" style="--x:${sold}"></span>` : ''}</span>
        <span><b>${partOf(x.sold, x.over)}</b> <span class="muted">of ${fmtInt(x.over)}</span></span></div>`;
  }).join('');
  const before = r.before.over ? `<p class="sub">Before this experiment (the older addon, other prices) ${partOf(r.before.sold, r.before.over)} of ${fmtInt(r.before.over)} sold.</p>` : '';
  return `<section class="panel lab-body trial"><h2 class="lab-h">Our experiment: do these prices sell?</h2>
    <p class="hist-finding"><b>${answer}</b> ${more}</p>
    ${tiles}
    ${r.over && r.waiting ? `<p class="sub">${fmtInt(r.waiting)} more ended, but their mail isn't read yet: open your mailbox in game, then click Refresh there.</p>` : ''}
    ${rows ? `<div class="trial-rows">${SOLD_KEY}${rows}
      ${rest ? '<p class="sub">No mark: we had no forecast for those, so they aren\'t in the total above.</p>' : ''}</div>` : ''}
    ${before}
    ${r.corners ? '<p class="sub">Your corner isn\'t in here: it\'s a test of its own, on the page <a href="#/lab?tab=corner">Corner</a>.</p>' : ''}
    <p><b>Your part, twice a day:</b> empty the mailbox, press the button until it says <i>All done</i>, and sell what's marked <i>to a vendor</i> to one. Let the X's wait.
      The addon notes everything down. <a href="#/lab?tab=playbook&amp;at=E5">The plan and what we expect</a>.</p>
    ${r.posted ? `<div class="addon-get"><button type="button" class="primary" id="trial-copy">Copy results</button>
      <span class="sub" id="trial-said">Paste them in our chat after about 4 days, and after a week.</span></div>` : ''}</section>`;
}

// ---- experiment E7 in the playbook, the live search: since addon 3.9 Itemdex looks through the auction house itself while the Buy tab is
// open, and since 4.0 it stays on watch there. Does it find what the website's list doesn't have, and does that sell as well? `left`: how much
// of a list is still there so many minutes after the prices it's from. By the 117 things worth buying that were up at the two PvP houses on 25
// December 2026, at 22:16, 23:16 and 00:16 UTC, and how long each had been up by then. As much comes up new in the meantime, so that's also the
// share of all there is to buy that we expect the list to have. (Put right on 26 December, before the first results were in. The first count had
// 58% left after an hour: it was much too good.) How its finds sell says something once `enough` of them had their time.
const LIVE = { left: [[0, 1], [5, 0.69], [10, 0.61], [20, 0.45], [30, 0.29], [45, 0.2], [60, 0.1], [120, 0.02]], enough: 30 };
// How much of it is left when the list is so many minutes old. (Older than two hours: as much as then, next to nothing.)
function listLeft(age) {
  const n = LIVE.left.findIndex(([m]) => m >= age);
  if (n < 0) return LIVE.left[LIVE.left.length - 1][1];
  if (n === 0) return 1;
  const [[m0, a], [m1, b]] = [LIVE.left[n - 1], LIVE.left[n]];
  return a + ((b - a) * (age - m0)) / (m1 - m0);
}

// visits: the first look after you opened the auction house, with `site` things to buy on the list and `found` more; later: what came in while
// the tab stayed open; watch: how long that was (since 4.0), how often the alarm rang, and what became of what it rang for; failed: looks without
// an answer. live and list, since the first look: what was bought, and what became of the gear among it (what stacks sells better, and is never
// found live).
function liveResults(chars) {
  const all = Object.values(chars);
  const { looks = [], buys = [] } = all[0] || {};
  const sum = (list, what) => list.reduce((n, x) => n + x[what], 0);
  const first = looks.filter((l) => !l.again && !l.why);
  const again = looks.filter((l) => l.again && (l.rounds || !l.why));
  const watches = again.filter((l) => l.rounds);
  const r = { looks, visits: first.length, site: sum(first, 'site'), found: sum(first, 'found'), later: sum(again, 'found'),
    failed: looks.filter((l) => l.why).length, from: looks.length ? Math.min(...looks.map((l) => (l.rounds ? l.t : l.t - l.secs))) : 0,
    watch: { n: watches.length, ...Object.fromEntries(['secs', 'rounds', 'rang', 'got', 'gone', 'slow'].map((k) => [k, sum(watches, k)])) } };
  r.age = first.length ? sum(first, 'age') / first.length : 0;
  r.all = r.site + r.found;
  r.aim = r.all ? first.reduce((n, l) => n + (l.site + l.found) * listLeft(l.age), 0) / r.all : 0;
  const since = buys.filter((b) => looks.length && b.t >= r.from);
  const sold = all.flatMap(settled).filter((a) => looks.length && a.paid && !a.corner && !a.stack && a.t >= r.from && a.counts);
  for (const live of [true, false]) {
    const bought = since.filter((b) => b.live === live);
    const x = { n: bought.length, cost: sum(bought, 'total'), over: 0, sold: 0, got: 0, paid: 0 };
    for (const a of sold.filter((y) => Boolean(y.live) === live)) {
      x.over += 1;
      x.sold += a.share;
      x.got += (Number(a.got) || 0) - (Number(a.deposit) || 0) * (1 - a.share);
      x.paid += a.paid * (Number(a.sold) || 0);
    }
    r[live ? 'live' : 'list'] = x;
  }
  return r;
}

// How the watch did, in a sentence.
function watchText(w) {
  if (!w.n) return '';
  if (!w.rang) return `On watch for ${spanText(w.secs)}, and the alarm didn't ring.`;
  const waits = w.rang - w.got - w.gone;
  return `On watch for ${spanText(w.secs)}, and the alarm rang ${w.rang === 1 ? 'once' : `${fmtInt(w.rang)} times`}: you bought ${fmtInt(w.got)}, and ${
    fmtInt(w.gone)} went before you got there${waits > 0 ? ` (the other ${fmtInt(waits)} you left)` : ''}.`;
}

function liveFinding(r) {
  if (!r.visits) {
    return r.failed ? [`The auction house gave no answer, ${r.failed === 1 ? 'the one time' : `all ${fmtInt(r.failed)} times`} it looked.`, 'Click <i>Copy results</i> and paste them in our chat: then we can see why.']
      : ['Nothing to say yet.', 'Stay on the Buy tab for a minute or two.'];
  }
  if (!r.all) return ['Nothing cheap so far, on the list or live.', ''];
  const when = r.visits === 1 ? 'When you opened the auction house' : `The ${fmtInt(r.visits)} times you opened the auction house`;
  const said = `${when}, the website's list still had ${r.site ? `${r.found ? 'the other ' : ''}${fmtInt(r.site)}: ${partOf(r.site, r.all)} of it all` : 'none of it'}. We expected ${
    partOf(r.aim, 1)}, as ${r.visits === 1 ? 'that list was' : 'those lists were'} ${spanText(r.age * 60)} old${r.visits === 1 ? '' : ' on average'}.`;
  return [r.found ? `It found ${fmtInt(r.found)} of the ${fmtInt(r.all)} things there were to buy.` : "It found nothing the list didn't have.", said];
}

// Do its finds sell as well as what's on the list? Luck alone moves the difference by twice `luck`.
function liveSells(r) {
  const { live, list } = r;
  if (live.over < LIVE.enough || list.over < LIVE.enough) return '';
  const [a, b] = [live.sold / live.over, list.sold / list.over];
  const p = (live.sold + list.sold) / (live.over + list.over);
  const luck = 2 * Math.sqrt(p * (1 - p) * (1 / live.over + 1 / list.over));
  return a < b - luck ? 'They sell worse than what the list has: then it should be pickier.' : a > b + luck ? 'They even sell better than what the list has.'
    : 'They sell as well as what the list has, as far as luck lets us tell.';
}

function liveText(r) {
  if (!r.looks.length) return '';
  const side = (name, x) => `${name}: ${x.n} bought for ${moneyText(x.cost)}. Gear that had its time: ${partOf(x.sold, x.over)} of ${x.over} sold, ${moneyText(x.got - x.paid)} profit on ${moneyText(x.paid)}`;
  return [
    `Itemdex experiment E7, the live search, began ${new Date(r.from * 1000).toISOString().slice(0, 16)}Z`,
    `${r.visits} visits: ${r.site} to buy on the website's list, ${r.found} more found live${r.all ? `, so the list had ${partOf(r.site, r.all)} (expected ${partOf(r.aim, 1)}, with lists ${Math.round(r.age)} min old on average)` : ''}. While the tab stayed open ${r.later} came in. Without an answer: ${r.failed}`,
    `On watch ${(r.watch.secs / 3600).toFixed(1)} h, ${r.watch.rounds} rounds in ${r.watch.n} visits: it rang ${r.watch.rang} times, ${r.watch.got} bought, ${r.watch.gone} gone first. Slow answers: ${r.watch.slow}`,
    side('Found live', r.live), side('From the list', r.list),
    '', "hours in | seconds | rounds | pages | things | looked at closely | found | rang | bought | gone first | on the list | list's age in min | gold to spend | rings from | slow answers | seconds for one | which look | how it ended",
    ...r.looks.slice(-40).map((l) => [((l.t - r.from) / 3600).toFixed(1), l.secs, l.rounds || 1, l.pages, l.things, l.looks, l.found, l.rang, l.got, l.gone, l.site, l.age, l.spend, l.least, l.slow, l.wait, l.rounds ? 'watch' : l.again ? 'again' : 'first', l.why || 'fine'].join(' | ')),
  ].join('\n');
}

function livePanel(r) {
  if (!r.looks.length) return '';
  const [answer, more] = liveFinding(r);
  const bought = r.live.n + r.list.n;
  const sells = liveSells(r);
  const { watch } = r;
  return `<section class="panel lab-body trial"><h2 class="lab-h">The live search: does it find more?</h2>
    <p class="hist-finding"><b>${answer}</b> ${more}</p>
    ${watch.n ? `<p>${watchText(watch)}</p>` : ''}
    <div class="tiles">
      ${tile('Found live', fmtInt(r.found + r.later), r.later ? `${fmtInt(r.found)} when you came, ${fmtInt(r.later)} while the tab stayed open` : 'on top of what the list had')}
      ${watch.n ? tile('The alarm rang', fmtInt(watch.rang), `in ${spanText(watch.secs)} on watch${watch.rang ? ` · ${partOf(watch.got, watch.rang)} of those are yours` : ''}`) : ''}
      ${tile('You bought', fmtInt(r.live.n), `found live, for ${money(r.live.cost)} · ${fmtInt(r.list.n)} from the list`)}
      ${tile('Sold, of those found live', partOf(r.live.sold, r.live.over), r.live.over ? `of ${fmtInt(r.live.over)} that had their time · gear from the list: ${partOf(r.list.sold, r.list.over)} of ${fmtInt(r.list.over)}`
    : bought ? 'none had its time yet' : 'none bought yet')}</div>
    ${sells ? `<p>${sells}</p>` : ''}
    <p class="sub">While the Buy tab is open, Itemdex goes through all weapons and armor at the auction house, about once a minute. What's cheap goes on
      your list, and the alarm rings for what comes in. <a href="#/lab?tab=playbook&amp;at=E7">What we expect, and how we'll judge it</a>.${r.failed && r.visits ? ` ${fmtInt(r.failed)} ${r.failed === 1 ? 'look' : 'looks'} got no answer.` : ''}</p></section>`;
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
  const back = a.expired ? 'expired' : a.canceled || a.down ? 'canceled' : '';
  if (sold >= qty) return { kind: 'sold', text: 'Sold', sub: a.soldAt && !a.outside ? `${spanText(Math.max(0, a.soldAt - t))} after posting` : '' };
  if (sold > 0) {
    return { kind: 'partly', text: `Sold ${fmtInt(sold)} of ${fmtInt(qty)}`,
      sub: back ? `the rest ${back === 'expired' ? 'came back' : 'was taken down'}` : over ? 'the rest: open your mailbox in game' : 'the rest is still up' };
  }
  if (back) return { kind: back, text: back === 'expired' ? 'Came back' : 'Taken down', sub: a.deposit ? `deposit lost: ${moneyText(a.deposit)}` : '' };
  if (over) return { kind: 'ended', text: 'Ended', sub: 'open your mailbox in game, then /reload' };
  return { kind: 'up', text: 'On sale', sub: a.hours ? `ends in about ${spanText(ends - now)}` : '' };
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

// The part of Your bags and Your auctions that reads what the addon saved: from Itemdex Sync by itself, or from a file you pick.
const savedPanel = (what) => `<div class="panel steps">
      <div class="sync-line" id="bags-sync"></div>
      <p class="sub">The game writes the file only when you click <b>Refresh</b> in the Itemdex window, type
        <code>/reload</code> or log out. ${what}</p>
      <details class="by-hand"><summary>Rather pick the file yourself?</summary>
        <p class="sub">It's <code>World of Warcraft\\_forever_\\WTF\\Account\\<i>your account</i>\\SavedVariables\\Itemdex.lua</code>, not
          the one in <code>Interface\\AddOns</code> (addon 2.4 or newer writes your bags in it, 2.7 or newer your auctions too).</p>
        <div class="addon-get"><input type="file" id="bags-file" accept=".lua"></div></details>
      <button type="button" class="linkbtn" id="bags-forget"${bags.chars ? '' : ' hidden'} title="This browser keeps what it read last. This deletes it here; the file on your PC stays.">Forget it in this browser</button>
      <div class="sub" id="bags-error"></div>
    </div>
    <div id="bags-body"></div>`;

// Sets it going. draw: shows what was read, in #bags-body.
async function openSaved(draw) {
  bags.draw = draw;
  $('#bags-file').addEventListener('change', async (e) => {
    const file = e.target.files[0];
    if (file) await showBags(() => file.text(), "Couldn't read that file");
  });
  $('#bags-forget').addEventListener('click', () => {
    localStorage.removeItem(BAGS_KEY);
    Object.assign(bags, { chars: null, who: '', prices: null, saved: 0, text: '' });
    yours.prices = null;
    document.title = document.title.replace(/^\(.*?\) /, '');  // (how many are undercut)
    $('#bags-forget').hidden = true;
    $('#bags-body').innerHTML = '';
  });
  sync.state = 'off';
  bags.saved = 0;
  drawBagsSync();
  connectSync(false, syncBags);
  if (bags.chars) await draw();
}

async function renderBags(params, seq) {
  const status = await getStatus();
  if (stale(seq)) return;
  document.title = 'Your bags · Itemdex';
  lastBags();
  bags.source = pickHouse(status, params.source);
  app.innerHTML = `
    <h1>Your bags</h1>
    <p class="lede">What you're worth and how fast that grows, what's in your bags and your bank, and what's been sitting for days. The addon saves all that in a file
      on your PC, and your browser reads it there: only the item numbers go to the website, to look up prices.</p>
    ${savedPanel(`Open your mailbox first, to catch what sold or came back: the addon reads the
        auction house's mail ("Auction successful", "Auction expired") when the mailbox shows it.`)}`;
  await openSaved(drawBags);
}

// What this browser read last, and what it reads now, kept for the next time.
function lastBags() {
  if (bags.chars) return;
  try { bags.chars = JSON.parse(localStorage.getItem(BAGS_KEY) || 'null'); } catch { bags.chars = null; }
}
function keepBags(text) {
  bags.chars = bagsFromFile(text);
  bags.text = text;
  bags.prices = null;
  yours.prices = null;
  try { localStorage.setItem(BAGS_KEY, JSON.stringify(bags.chars)); } catch { /* too big, or private browsing: it's shown, not kept */ }
}

// Read the addon's saved file (from your pick, or from Itemdex Sync), keep it and show it.
async function showBags(read, trouble) {
  $('#bags-error').textContent = '';
  try {
    const text = await read();
    const same = bags.chars && text === bags.text;  // it's on screen already
    if (!same) keepBags(text);
    const forget = $('#bags-forget');
    if (!forget) return;  // another page since
    forget.hidden = false;
    if (!same) await bags.draw();
  } catch (err) {
    const box = $('#bags-error');
    if (box) box.textContent = `${trouble}: ${err.message}`;
  }
}

// Something new from Itemdex Sync: a file the game saved since is read and shown by itself.
async function syncBags() {
  drawBagsSync();
  const { st } = sync;
  if (!st || !st.saved || st.saved === bags.saved) return;
  bags.saved = st.saved;
  await showBags(async () => (await askSync('/saved')).text(), "Couldn't read what the game saved");
}

function drawBagsSync() {
  const line = $('#bags-sync');
  if (!line) return;
  if (sync.state === 'on') {
    line.innerHTML = `<span class="dot on"></span><span>Itemdex Sync is running, so this page updates by itself. ${sync.st.saved
      ? `The game last saved ${esc(ago(sync.st.saved))}.` : "The game hasn't saved anything yet: log in with the addon on, then type <code>/reload</code>."}</span>`;
    return;
  }
  line.innerHTML = `<span class="dot"></span><span>${sync.state === 'lost' || sync.error === 'denied' ? syncTrouble()
    : 'With <a href="#/addon">Itemdex Sync</a> running on this PC, this page updates by itself. Connect to it once.'}</span>
    <button type="button" class="ghost" id="bags-connect">Connect</button>`;
  $('#bags-connect').addEventListener('click', (e) => { e.target.disabled = true; connectSync(true, syncBags); });
}

// What a thing sells for on average, as the addon has it (My.Avg in Itemdex.lua): what the middle one of last week's
// sales went for, or, `about`, a share of what it's worth when too few sold to say (`value`: for a green with a suffix the levels
// around it count too, My.Judge). ASK, YOUNG and VENDOR_SHARE: as in addon.py.
const ASK = { gear: 0.75, plain: 0.9, stacks: 0.9, near: 0.95, scarce: 1.5, rare: 2 };
const YOUNG = 40;
const VENDOR_SHARE = { gear: 0.6, slow: 0.5, sure: 0.7, stack: 0.8 };
const averageOf = (here, it) => {
  if (!here || !(here.avg || here.value)) return null;
  if (here.basis === 'sales') return { value: here.avg, about: false };
  return { value: Math.max(1, Math.floor((here.value || here.worth || here.avg) * (it.key.includes(':') ? ASK.gear : ASK.plain))), about: true };
};

// What the addon would ask for it, roughly: its rule (FastPrice in Itemdex.lua) on the snapshot. [what to do, why, and the price if it goes up]
const bagHint = (here, it, cut) => {
  const worth = here.value || here.worth;
  const vendor = it.vendor || 0;
  if (!worth) return ['no price yet', 'Gear with a random suffix may still get one from similar gear in game.'];
  const suffix = it.key.includes(':');
  const { value: average, about } = averageOf(here, it);
  const rare = suffix && (it.required_level || 0) <= YOUNG;
  const most = Math.floor(Math.max(worth * (rare ? ASK.rare : ASK.scarce), average));
  const what = `${rare ? 'double' : 'half more than'} what it's worth, ${moneyText(worth, false)}`;
  const price = here.listed ? Math.min(here.cheapest - 1, most) : most;
  // first of all: does the cheapest one cost the average or more? Then it's time to sell
  const good = here.listed && here.cheapest >= average * (it.stacks ? ASK.stacks : about ? 1 : ASK.near);
  const slow = here.listed && (here.sold_day || 0) < 1;
  const pays = moneyText(vendor, false);
  const tempting = vendor > 0 && vendor >= worth * VENDOR_SHARE[it.stacks ? 'stack' : slow ? 'slow' : suffix && here.basis === 'sales' ? 'sure' : 'gear'];
  if (tempting && (!good || it.stacks || vendor >= price * VENDOR_SHARE.gear)) {
    return ['to a vendor', `A vendor pays ${pays}: ${good ? `it would go up for ${moneyText(price, false)}, and ` : ''}after fees and waiting, the auction house leaves you less.`];
  }
  const better = tempting ? ` Better than a vendor's ${pays}.` : '';
  if (!here.listed) return [`sell at ${money(most)}`, `Nobody else sells one: ${what}. If it came back unsold: what it's worth.`, most];
  if (here.cheapest - 1 > most) return [`sell at ${money(most)}`, `The cheapest wants even more, so ${what}.${better}`, most];
  if (!good) {
    return ['wait <span class="muted">(X)</span>', `The cheapest asks ${moneyText(here.cheapest, false)}, and it sells for more than that on average: wait for a better day.`];
  }
  if (price * (1 - cut) < vendor) return ['wait <span class="muted">(X)</span>', 'A vendor pays more than that, after the cut.'];
  return [`sell at ${money(price)}`, `1 copper under the cheapest.${better}`, price];
};

// ---- what hasn't sold yet, and since when you've had it (addon 3.2 keeps track: My.Track): the answer in a sentence, how
// it's spread over the days, and the list, the oldest first.
const HELD_AGES = [['Under a day', 0, 1], ['1 or 2 days', 1, 3], ['3 to 6 days', 3, 7], ['A week or longer', 7, Infinity]];
// How long you've had it, in full days and in the game's words (My.HadFor in Itemdex.lua).
const heldAge = (days) => (days < 1 / 24 ? 'new' : days < 1 ? `${Math.floor(days * 24)} h` : days < 2 ? '1 day' : `${Math.floor(days)} days`);

function heldWhere(e, now) {
  const some = (n, text) => (n > 0 ? [`${e.n > n ? `${fmtInt(n)} ` : ''}${text}`] : []);
  const running = e.up > 0 && e.ends > now;
  return [...some(e.bag, 'in your bags'),
    ...some(e.up, running ? `up for ${moneyText(e.each)}, ${spanText(e.ends - now)} left` : "its auction is over: look in your mailbox"),
    ...some(e.over, 'its auction is over: look in your mailbox'), ...some(e.mail, 'in your mailbox'), ...some(e.bank, 'in your bank')].join(', ');
}

function heldPanel(list, at, prices, house) {
  if (!list) return '';  // an addon before 3.2
  const title = "<h2 class=\"lab-h\">What hasn't sold yet?</h2>";
  if (!list.length) return `<section class="panel lab-body held">${title}<p class="hist-finding"><b>Nothing.</b> What's for sale shows here until it's sold, with how long you've had it.</p></section>`;
  const now = Date.now() / 1000;
  const lines = list.map((e, n) => {
    const it = at[n] >= 0 ? prices.items[prices.keys[at[n]]] : null;
    const here = it && it.houses[String(house.id)];
    const avg = it && averageOf(here, it);
    return { ...e, it, here, avg, days: Math.max(0, now - e.since) / 86400 };
  });
  const gold = (rows) => rows.reduce((sum, e) => sum + (e.avg ? e.avg.value * e.n : 0), 0);
  const old = lines.filter((e) => e.days >= 3);
  const ages = HELD_AGES.map(([name, from, to]) => [name, lines.filter((e) => e.days >= from && e.days < to)]);
  const bars = ages.map(([name, rows]) => `<div class="trial-row" title="${esc(`${name}: ${fmtInt(rows.length)} of ${fmtInt(lines.length)}, about ${moneyText(gold(rows))}`)}">
      <span>${name}</span><span class="trial-track"><span class="bar" style="--w:${(rows.length / lines.length).toFixed(3)}"></span></span>
      <span><b>${fmtInt(rows.length)}</b> <span class="muted">${rows.length ? `about ${money(gold(rows))}` : ''}</span></span></div>`).join('');
  const body = lines.map((e, n) => {
    const { it } = e;
    const sub = [e.n > 1 ? `${fmtInt(e.n)} of them` : '', it && it.item_level && it.class_name && !it.stacks ? `item level ${it.item_level}` : ''].filter(Boolean).join(' · ');
    return `<tr${n >= SHOWN ? ' hidden' : ''}><td>${ownCell(it, e, house, sub)}</td>
      <td class="num"><span class="${e.days >= 7 ? 'up' : e.days >= 3 ? 'warn' : ''}">${heldAge(e.days)}</span>${e.back ? `<div class="sub">came back ${e.back === 1 ? 'once' : `${fmtInt(e.back)} times`}</div>` : ''}</td>
      <td>${esc(heldWhere(e, now))}</td>
      <td class="num">${e.avg ? `${e.avg.about ? '~' : ''}${money(e.avg.value)}` : '<span class="muted">–</span>'}${e.paid ? `<div class="sub">you paid ${money(e.paid)}</div>` : ''}</td>
      <td class="num">${perDay(e.here)}</td></tr>`;
  }).join('');
  return `<section class="panel lab-body held">${title}
    <p class="hist-finding"><b>${fmtInt(lines.length)} ${lines.length === 1 ? 'thing' : 'things'}, ${old.length ? `${fmtInt(old.length)} of them for 3 days or longer` : 'none of them for 3 days yet'}.</b>
      At their average price they'd bring about ${money(gold(lines))}. The oldest fill your bags: the <i>Unsold</i> tab in the game lists them too.</p>
    <div class="trial-rows">${bars}</div>
    <div class="table-scroll"><table class="grid held"><thead><tr><th>Item</th><th class="num" title="Since Itemdex first saw it in your bags, or bought it for you. It counts on while it's up for sale or in your mailbox.">You've had it</th>
      <th title="As of the last time the game saved">Where it is</th><th class="num" title="${esc(AVERAGE_HELP)}">Average, each</th><th class="num" title="${esc(SALE_HELP)}">Sold a day</th></tr></thead><tbody>${body}</tbody></table></div>
    ${showAll(lines.length)}</section>`;
}

// What's in your bank, and what of it sells now, that on top: what the Bank tab in the game says (bank.Rows in Itemdex.lua). It goes by
// Blizzard's last hourly prices or, on your own auction house (`home`), by what the addon saw there since. What you left unsold waits
// till it brings a fifth more, or for two days (FAST.better, FAST.rest).
const FETCH = { better: 1.2, rest: 2 * 86400 };
function bankPanel(bank, at, prices, house, home) {
  if (!bank) return '';  // an addon before 3.7, or you haven't opened your bank with it yet
  const title = "<h2 class=\"lab-h\">What's in your bank?</h2>";
  const places = `${fmtInt(bank.free)} of its ${fmtInt(bank.slots)} places ${bank.free === 1 ? 'is' : 'are'} free, as you last saw it ${esc(ago(bank.t))}.`;
  if (!bank.items.length) return `<section class="panel lab-body held">${title}<p class="hist-finding"><b>Nothing for sale.</b> ${places}</p></section>`;
  const now = Date.now() / 1000;
  const lines = bank.items.map((e, n) => {
    const it = at[n] >= 0 ? prices.items[prices.keys[at[n]]] : null;
    const last = it && it.known ? it.houses[String(house.id)] : null;
    const seen = Boolean(last && home && e.lowAt > (house.taken || 0));
    const here = seen ? { ...last, cheapest: e.low || null, listed: e.low ? Math.max(1, last.listed || 0) : 0 } : last;
    const [hint, why, price] = last ? bagHint(here, it, house.cut) : ['<span class="muted">–</span>', 'Not seen on the auction house yet.'];
    const line = { ...e, it, here, seen, hint, why, price: price || 0, avg: it && averageOf(here, it), sells: Boolean(price) };
    if (e.off) return { ...line, sells: false, hint: 'unticked', why: 'You took its check mark off, so Itemdex leaves it.' };
    if (price && e.was && now - e.wasAt < FETCH.rest && price < e.was * FETCH.better) {
      return { ...line, sells: false, hint: 'wait', why: `You left it unsold at ${moneyText(e.was, false)}. It's back among what sells when it brings a fifth more, or after two days.` };
    }
    return line;
  }).sort((a, b) => b.sells - a.sells || b.price - a.price || (b.avg ? b.avg.value : 0) - (a.avg ? a.avg.value : 0));
  const count = (rows) => rows.reduce((sum, e) => sum + (e.stack ? 1 : e.n), 0);
  const ready = lines.filter((e) => e.sells);
  const n = count(ready);
  const all = count(lines);
  const brings = lines.reduce((sum, e) => sum + (e.avg ? e.avg.value * e.n : 0), 0);
  const them = n === 1 ? 'it' : 'them';
  const said = !n ? 'Nothing in it sells for enough right now.' : n < all ? `${fmtInt(n)} of the ${fmtInt(all)} things in it ${n === 1 ? 'sells' : 'sell'} now: fetch ${them}.`
    : n === 1 ? 'The one thing in it sells now: fetch it.' : `All ${fmtInt(n)} things in it sell now: fetch them.`;
  const body = lines.map((e, i) => `<tr${i >= SHOWN ? ' hidden' : ''}><td>${ownCell(e.it, e, house, e.n > 1 ? `${fmtInt(e.n)} of them` : '')}</td>
      <td class="num" title="${esc(e.why)}">${e.sells ? `<span class="down">${e.hint}</span>` : e.hint}</td>
      <td class="num"${e.seen ? ' title="Itemdex saw this at the auction house, after Blizzard\'s last hourly prices."' : ''}>${!e.here ? '<span class="muted">–</span>'
    : e.here.cheapest ? `${money(e.here.cheapest)}<div class="sub">${e.seen ? `seen ${esc(ago(e.lowAt))}` : `${fmtInt(e.here.listed)} listed`}</div>` : '<span class="muted">none</span>'}</td>
      <td class="num">${e.avg ? `${e.avg.about ? '~' : ''}${money(e.avg.value)}` : '<span class="muted">–</span>'}${e.paid ? `<div class="sub">you paid ${money(e.paid)}</div>` : ''}</td>
      <td class="num">${perDay(e.here)}</td></tr>`).join('');
  return `<section class="panel lab-body held">${title}
    <p class="hist-finding"><b>${said}</b>
      ${n ? `At your bank, one button in the Itemdex window takes ${them} out.` : 'Itemdex watches the prices for you, here and in the game.'}
      At average prices, all that's in it would bring about ${money(brings)}. ${places}</p>
    <div class="table-scroll"><table class="grid held"><thead><tr><th>Item</th><th class="num" title="What the addon's rules say. Hover one to see why.">What to do</th>
      <th class="num" title="The lowest listing at the last hourly snapshot, or what Itemdex saw at the auction house since">Cheapest now</th>
      <th class="num" title="${esc(AVERAGE_HELP)}">Average, each</th><th class="num" title="${esc(SALE_HELP)}">Sold a day</th></tr></thead><tbody>${body}</tbody></table></div>
    ${showAll(lines.length)}</section>`;
}
const AVERAGE_HELP = "What it sells for: what the middle one of last week's sales went for. With ~ in front: too few sold to say, so an estimate from what it's usually listed at, and for a green also from what the same suffix goes for a level down and a level up. The addon marks a thing X, and waits, while it could only get less than this.";

// What you're worth, as the addon noted it down (3.3 on, once it has seen your mailbox): all your characters together, the
// same way Who's getting rich? shows it. Before that: only the gold.
function worthPanel(chars, char) {
  const characters = Object.entries(chars).filter(([, c]) => c.journey && c.journey.points.length)
    .map(([who, c]) => ({ ...c.journey, name: who.split(' - ')[0] }));
  const title = '<h2 class="lab-h">What are you worth?</h2>';
  const gold = (char.gold || []).slice(-1)[0];
  if (!characters.length) {
    return !gold ? '' : `<section class="panel lab-body">${title}<p class="hist-finding"><b>${money(gold.c)} in gold,</b> and your things come on top.
      Open your mailbox once with addon 3.3 or newer: then Itemdex has seen all you have, and your chart starts here.</p></section>`;
  }
  const now = Date.now() / 1000;
  const shown = characters.map((c) => {
    const points = together([c]);
    const [t, g, things, ifSold] = points[points.length - 1];
    return { ...c, gold: g, things, if_sold: ifSold, at: t, since: points[0][0], grown: grownIn(points, now) };
  }).sort((a, b) => b.gold + b.things - a.gold - a.things);
  const points = together(characters);
  const [, g, things, ifSold] = points[points.length - 1];
  bags.journey = { gold: g, things, if_sold: ifSold, since: points[0][0], grown: grownIn(points, now), points, characters: shown };
  return `<section class="panel lab-body" id="bags-worth">${title}${journeyHtml(bags.journey, 'You')}
    <p class="sub">All your characters together, as of the last time the game saved. How are the others doing? <a href="#/rich">Who's getting rich?</a></p></section>`;
}

async function copyResults(text) {
  const said = $('#trial-said');
  try {
    await navigator.clipboard.writeText(text);
    said.textContent = 'Copied. Paste them in our chat.';
  } catch {  // the browser said no: show them, to copy by hand
    said.className = 'sub by-hand-copy';
    said.innerHTML = 'Your browser wouldn\'t copy it. It\'s selected below: press Ctrl+C. <textarea class="trial-text" rows="8" readonly aria-label="The results"></textarea>';
    $('textarea', said).value = text;
    $('textarea', said).select();
  }
}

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
  // what's in the bags, what hasn't sold and what's in the bank go in one price lookup, each thing once (500 at most in all): where each is in it
  const lookup = [];
  const places = new Map();
  const place = ({ id, bonus }) => {
    const name = `${id}:${bonus}`;
    if (!places.has(name)) places.set(name, lookup.length < 500 ? lookup.push({ id, bonus }) - 1 : -1);
    return places.get(name);
  };
  const placeOf = (e) => place(parseItemLink(e.link) || { id: e.id, bonus: [] });
  const bagAt = parsed.map(place);
  const heldAt = (char.held || []).map(placeOf);
  const bankAt = char.bank ? char.bank.items.map(placeOf) : [];
  const taken = takenOf(status);
  if (!bags.prices || bags.prices.who !== bags.who || bags.prices.taken !== taken) {
    body.innerHTML = '<div class="panel empty">Looking up prices…</div>';
    bags.prices = { who: bags.who, taken, ...(await lookUp(lookup)) };
    if (!body.isConnected) return;  // another page since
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
    const key = keys[bagAt[n]];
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
  const net = (it, h) => { const p = it && h && it.houses[String(h.id)]; return p && p.worth ? p.worth * (1 - h.cut) : 0; };
  // what a corner that's on still has to sell: the addon puts that up on its own tab
  const leave = new Set(char.leave || []);  // your Don't touch list
  const cornered = new Set((char.corners || []).filter((k) => !k.over).flatMap((k) => cornerBooks(bags.chars, k).greens.filter((g) => g.left).map((g) => g.key)));
  let worth = 0;
  let gain = 0;  // what selling there instead of here nets in all, for the lines where there nets more
  for (const line of lines.values()) {
    const it = items[line.key];
    if (line.bound || !it) continue;
    const here = it.houses[String(house.id)];
    const avg = averageOf(here, it);
    if (avg) worth += avg.value * line.count;
    if (away && net(it, away) > net(it, house)) gain += (net(it, away) - net(it, house)) * line.count;
  }
  const awayName = away ? away.name : 'Blackwater';
  const COLS = [
    ['Item', "The item. Hover it for its tooltip, as in game"],
    ['Count', 'How many you carry, all stacks in that bag together'],
    ['Average', `Each, on this auction house. ${AVERAGE_HELP}`],
    ['Cheapest now', 'The lowest listing at the last hourly snapshot (yours included, if you listed it), and how many are listed'],
    ['Sold a day', SALE_HELP],
    ['Worth', 'Count × average here, before the auction house cut'],
    [`At ${awayName}`, `An arbitrage check: how much more it nets at ${awayName}, each, after that house's cut (15% at Blackwater, 5% at a faction house) against this one's. Blackwater's deposits are much bigger, up to 3 times the vendor price for a 24-hour auction, so a small edge isn't worth the trip. Alliance and Horde never trade, so the other faction's house isn't offered.`],
    ['What to do', "What the addon's rules say, on the last hour's prices. In game it checks the live auction house first."],
  ];
  const head = headRow(COLS);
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
    const sub = line.bound ? 'soulbound: not for the auction house' : it ? [it.subclass_name || it.class_name, it.required_level ? `level ${it.required_level}` : ''].filter(Boolean).join(' · ') : '';
    const cell = `<td>${ownCell(it, line.link, house, sub)}</td>`;
    if (line.bound || !it || !it.known) {
      rows += `<tr class="off">${cell}<td class="num">${fmtInt(line.count)}</td><td colspan="6" class="muted">${line.bound ? '' : 'not seen on the auction house'}</td></tr>`;
      continue;
    }
    const here = it.houses[String(house.id)] || {};
    const more = away ? net(it, away) - net(it, house) : 0;
    const bestCell = !away || !net(it, away) ? '<span class="muted">–</span>'
      : more <= 0 ? '<span class="muted">no gain</span>'
        : `+${money(more)}<div class="sub">${net(it, house) ? `+${Math.round((net(it, away) / net(it, house) - 1) * 100)}% net` : 'none here'}</div>`;
    const [hint, why] = cornered.has(it.key) ? ['on the Corner tab', 'It\'s from your corner: it goes up there, for double what it usually sells for.']
      : leave.has(it.key) ? ["<span class=\"muted\">don't touch</span>", "It's on your Don't touch list in the game: Itemdex doesn't sell it, and doesn't put it in your bank."] : bagHint(here, it, house.cut);
    const avg = averageOf(here, it);
    rows += `<tr>${cell}<td class="num">${fmtInt(line.count)}</td>
      <td class="num"${here.worth ? ` title="${esc(`Usually listed at ${moneyText(here.worth)}`)}"` : ''}>${avg ? `${avg.about ? '~' : ''}${money(avg.value)}` : '<span class="muted">–</span>'}</td>
      <td class="num">${here.cheapest ? `${money(here.cheapest)}<div class="sub">${fmtInt(here.listed)} listed</div>` : '<span class="muted">none</span>'}</td>
      <td class="num">${perDay(here)}</td>
      <td class="num">${avg ? money(avg.value * line.count) : '<span class="muted">–</span>'}</td>
      <td class="num">${bestCell}</td>
      <td class="num" title="${esc(why)}">${hint}</td></tr>`;
  }
  const when = char.t ? ago(char.t) : 'unknown';
  const trial = trialResults(bags.chars);
  const finds = liveResults(bags.chars);
  body.innerHTML = `
    <form class="filters" id="bags-form" autocomplete="off">
      ${names.length > 1 ? selectField('who', 'Character', names.map((x) => [x, x]), bags.who) : ''}
      <label class="field"><span>Auction house</span><select name="source">${houseOptions(usable, bags.source)}</select></label>
    </form>
    ${char.faction ? '' : '<p class="sub">This file is from addon 2.4, which didn\'t note your faction: pick your own auction house. Addon 2.5 notes it, and then only your faction\'s house and Blackwater are offered.</p>'}
    ${worthPanel(bags.chars, char)}
    ${char.auctions ? trialPanel(trial) + livePanel(finds) : ''}
    ${heldPanel(char.held, heldAt, bags.prices, house)}
    ${bankPanel(char.bank, bankAt, bags.prices, house, !char.faction || (status.sources.find((s) => s.id === house.id) || {}).faction === char.faction)}
    <div class="panel">
      <div class="results-head"><span>${esc(bags.who)}'s bags, saved ${esc(when)} · ${fmtInt(lines.size)} items ·
        worth about ${money(worth)} here${gain > 0 ? ` · ${money(gain)} more if the lines that net more at ${esc(awayName)} sell there` : ''}</span></div>
      <div class="table-scroll"><table class="grid bags"><thead><tr>${head}</tr></thead><tbody>${rows}</tbody></table></div>
    </div>
    <p class="sub">What you have up for sale, who undercuts you, and what sold: that's on <a href="#/auctions">Your auctions</a>.</p>`;
  if ($('#bags-worth')) drawJourney($('#bags-worth'), bags.journey);
  wireShowAll(body);
  if ($('#trial-copy')) $('#trial-copy').addEventListener('click', () => copyResults([trialText(trial), liveText(finds)].filter(Boolean).join('\n\n')));
  const form = $('#bags-form');
  form.addEventListener('change', async () => {
    if (form.who && form.who.value !== bags.who) { bags.who = form.who.value; bags.prices = null; }
    bags.source = form.source.value;
    rememberHouse(bags.source);
    history.replaceState(null, '', hashFor('bags', { source: bags.source }));
    try { await drawBags(); } catch (err) { $('#bags-error').textContent = `Couldn't look up prices: ${err.message}`; }
  });
}

// ------------------------------------------------------------------------------ your auctions

// What you have up for sale, and whether somebody asks less than you. What's up: the game's own list, which the addon keeps (`up`,
// 3.6 on), and what the addon noted down when it posted. How it stands: against every auction of those items at Blizzard's last hourly
// prices, or as the addon saw it in the game, if that was later. The website sends all of those auctions and this finds yours among
// them: the website isn't told which they are.
const yours = { prices: null };  // the price lookup: {at: where each item is in it, taken: from which prices, houses, keys, items}
const FRESH = 600;  // what went up in the 10 minutes before Blizzard's prices may not be in them yet
// How an auction of yours can stand, in the order they're listed. The colors are the ones of the Auctions tab in the game.
const STANDS = ['under', 'tied', 'unknown', 'new', 'first', 'only', 'bids', 'sold', 'gone'];
const isOver = { sold: true, gone: true, over: true };

// What the website knows of these items on every auction house. listings: with every auction of them.
async function lookUp(items, listings = false) {
  const res = await fetch('/api/bags', { method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(listings ? { items, listings } : { items }) });
  if (!res.ok) throw new Error((await res.json().catch(() => ({}))).error || res.statusText);
  return res.json();
}
const takenOf = (status) => status.sources.map((s) => s.last_taken_at).join();

// The addon's note of an auction: when its time is up, and whether the mail said what became of it (or you took it down).
const noteEnds = (a) => (Number(a.t) || 0) + (Number(a.hours) || 24) * 3600;
const noteDone = (a) => Boolean(a.expired || a.canceled || a.down) || (Number(a.sold) || 0) >= (Number(a.qty) || 1);

// What of a character's may still be up, a line each: the game's own list, then what the addon posted that isn't on it (`left`: that list
// was read after it went up, so it's gone). What ended over two days ago is no longer waiting in a mailbox.
function linesUp(who, char, now) {
  const { up } = char;
  const notes = (char.auctions || []).filter((a) => !a.outside);
  const numbered = new Map(notes.filter((a) => a.auction).map((a) => [Number(a.auction), a]));
  const told = up ? up.list.map((x) => ({ ...x, house: up.house, note: numbered.get(x.id) || null })) : [];
  const on = new Set(told.map((x) => x.id));
  const rest = notes.filter((a) => !on.has(Number(a.auction))).map((a) => ({ id: Number(a.auction) || 0, item: Number(a.id), link: a.link || '',
    qty: (Number(a.qty) || 1) - (Number(a.sold) || 0), each: Number(a.each) || 0, seen: Number(a.t) || 0, house: a.house || '', stack: Boolean(a.stack),
    note: a, left: up && up.t > a.t + 60 ? up.t : 0 }));
  return [...told, ...rest].filter((l) => !(l.note && noteDone(l.note)))
    .map((l) => ({ ...l, who, char, ends: l.ends || (l.note ? noteEnds(l.note) : 0) }))
    .filter((l) => !l.ends || l.ends > now - 2 * 86400);
}

// Finds yours among the auctions of a house ([number, how many, each], the cheapest first), by their number; what an older addon posted
// has none, so by its price and count, if it went up before those prices were `taken`. Sets each one's `found`, and returns the numbers that
// are yours.
function findYours(lines, taken) {
  const mine = new Set();
  const find = (l, fits) => {
    const auction = ((l.here && l.here.up) || []).find((x) => !mine.has(x[0]) && fits(x));
    if (auction) { l.found = auction; mine.add(auction[0]); }
    return Boolean(auction);
  };
  const byNumber = lines.filter((l) => l.id && find(l, (x) => x[0] === l.id)).length > 0;
  for (const l of lines) {
    if (!l.found && l.each && !(l.id && byNumber) && !(l.note && l.note.t > taken)) find(l, (x) => x[2] === l.each && (l.stack ? x[1] <= l.qty : x[1] === l.qty));
  }
  return mine;
}

// How one stands: {how, low: the cheapest other one, front: how many ask less, others: how many there are, at: when that was}.
function standOf(l, taken, mine, now) {
  const judge = (low, front, others, at, rough) => ({ low, front, others, at, rough,
    how: front > 0 ? 'under' : !(others > 0) ? 'only' : low !== null && low <= l.each ? 'tied' : 'first' });
  if (l.sold) return { how: 'sold' };
  if (l.ends && l.ends < now) return { how: 'over' };
  if (!l.each) return { how: 'bids' };
  const inGame = l.at ? judge(l.low, l.front, l.others, l.at, l.rough) : null;
  if (inGame && l.at > taken) return inGame;
  if (l.left && !(l.found && l.found[0] === l.id && taken > l.left)) return { how: 'gone' };
  const all = (l.here && l.here.up) || [];
  const count = (list) => list.reduce((n, x) => n + x[1], 0);
  if (l.found || (l.here && l.here.more && l.each >= all[all.length - 1][2])) {  // (more: the list was cut short, before yours)
    const others = all.filter((x) => !mine.has(x[0]));
    const units = l.here.more ? Math.max(count(all), l.here.listed || 0) - count(all) + count(others) : count(others);
    return judge(others.length ? others[0][2] : null, count(others.filter((x) => x[2] < l.each)), units, taken);
  }
  if (!taken || !l.it || !l.it.variant_id) return inGame || { how: 'unknown' };
  if (l.seen > taken - FRESH) return inGame || { how: l.note && l.note.t < taken - FRESH ? 'unknown' : 'new' };
  return { how: 'gone' };
}

// Of those undercut, how many still sell: measured on 34,300 greens (the playbook's "Undercut? Leave it up"). As the addon says it.
const stillSells = (here) => ((here && here.sold_day) || 0) >= 0.95 ? 'about 4 in 10' : 'about 1 in 4';

// How it stands, in words: [the words, a line under them, more on hover].
function standWords(l, due) {
  const { s, here } = l;
  const n = (k, one, many) => `${fmtInt(k)} ${k === 1 ? one : many}`;
  const at = s.at ? `As of ${clock(s.at)}.` : '';
  switch (s.how) {
    case 'under': {
      const pace = l.stack && !s.rough && here && here.sold_day ? ` That's what sells in about ${spanText(Math.max(3600, (s.front / here.sold_day) * 86400))}: the cheaper ones go first.` : '';
      return [`undercut by ${money(l.each - s.low)}`, s.rough ? 'at least one is cheaper' : n(s.front, 'is cheaper', 'are cheaper'),
        `${at}${pace || (l.stack ? '' : ` Leave it up: ${stillSells(here)} like that still sell before their day is over.`)}`];
    }
    case 'tied': return ['same price as another', '', at];
    case 'first': return ['the cheapest', '', `${at} Yours is the next one to sell.`];
    case 'only': return ['the only one', '', `${at} Nobody else has one up.`];
    case 'new': return ['too new to say', due ? `next prices at about ${clock(due)}` : '', "It went up after Blizzard's last prices."];
    case 'bids': return ['no buyout price', '', 'Only bids: nothing to compare.'];
    case 'sold': return ['sold', 'the gold is on its way', 'The gold comes by mail, about an hour after the sale.'];
    case 'gone': return ['gone', 'sold, most likely: look in your mailbox', "It's no longer on the auction house, and its time isn't up."];
    default: return ["can't tell", '', "Itemdex couldn't find it in Blizzard's last prices."];
  }
}

// An item in a table of yours: its icon and name with a line under it, and its tooltip. it: what the price lookup says of it, if anything.
function ownCell(it, { link, id, name }, house, sub = '') {
  const known = it && it.known;
  const label = known ? it.name : name || (parseItemLink(link) || {}).name || `Item #${id}`;
  const html = known ? `<a class="name ${qClass(it.quality)}" href="${esc(`#/item/${it.item_id}?source=${house.id}${it.variant_id ? `&variant=${it.variant_id}` : ''}`)}">${esc(label)}</a>`
    : `<span class="name">${esc(label)}</span>`;
  return `<div class="itemcell"${tipAttr(it && it.variant_id ? it : { item_id: id })}>${icon(it && it.icon, it && it.quality)}<div class="meta">${html}${sub ? `<div class="sub">${esc(sub)}</div>` : ''}</div></div>`;
}
const perDay = (here) => (!here || here.sold_day === null || here.sold_day === undefined ? '<span class="muted">–</span>'
  : here.sold_day === 0 ? '<span class="muted">0</span>' : soldText(here.sold_day));
const headRow = (cols, left = 1) => cols.map(([label, help], n) => `<th${n >= left ? ' class="num"' : ''}${help ? ` title="${esc(help)}"` : ''}>${label}</th>`).join('');
const SHOWN = 12;  // lines shown before "Show all"
const showAll = (count) => (count > SHOWN ? `<button type="button" class="ghost show-all">Show all ${fmtInt(count)}</button>` : '');
const wireShowAll = (body) => $$('.show-all', body).forEach((b) => b.addEventListener('click', () => { $$('tr[hidden]', b.parentElement).forEach((tr) => { tr.hidden = false; }); b.remove(); }));

async function renderAuctions(params, seq) {
  document.title = 'Your auctions · Itemdex';
  lastBags();
  app.innerHTML = `
    <h1>Your auctions</h1>
    <p class="lede">What you have up for sale, and whether somebody asks less than you. This page looks again with every new hour of prices, so you can
      check without opening the game. Your browser reads the list from the addon's file: only the item numbers go to the website, to look up prices.</p>
    ${savedPanel('What you have up is in it from addon 3.6 on; before that, only what you posted with Itemdex.')}`;
  live.redraw = () => {
    if (!yours.prices || yours.prices.taken === takenOf(cache.status)) return;
    drawAuctions().catch((err) => { if (!stale(seq)) $('#bags-error').textContent = `Couldn't look up prices: ${err.message}`; });
  };
  await openSaved(drawAuctions);
}

async function drawAuctions() {
  const body = $('#bags-body');
  const status = await getStatus();
  const chars = Object.entries(bags.chars);
  if (!chars.some(([, c]) => c.auctions || c.up)) {
    body.innerHTML = `<div class="panel empty">Addon 2.7 and newer keep your auctions in this file. Update the addon (Itemdex Sync does, or the <a href="#/addon">Addon page</a>),
      post with it, then type <code>/reload</code>.</div>`;
    return;
  }
  const now = Date.now() / 1000;
  const lines = chars.flatMap(([who, c]) => linesUp(who, c, now));
  // what's over, the latest news first
  const newsAt = (a) => Number(a.soldAt || a.expired || a.canceled || a.down) || noteEnds(a);
  const past = chars.flatMap(([who, char]) => (char.auctions || []).map((a) => ({ a, who, char, out: auctionOutcome(a, now) })))
    .filter(({ out }) => out.kind !== 'up').sort((x, y) => newsAt(y.a) - newsAt(x.a));
  // each item once: first what's up (the website looks up 500 at most)
  const at = new Map();
  const items = [];
  const keyOf = (link, id) => {
    const l = parseItemLink(link) || { id: Number(id), bonus: [] };
    const key = `${l.id}:${l.bonus.join(':')}`;
    if (l.id && !at.has(key) && items.length < 500) { at.set(key, items.length); items.push({ id: l.id, bonus: l.bonus }); }
    return key;
  };
  for (const l of lines) l.key = keyOf(l.link, l.item);
  for (const p of past) p.key = keyOf(p.a.link, p.a.id);
  const taken = takenOf(status);
  if (items.length && !(yours.prices && yours.prices.taken === taken)) {
    if (!body.innerHTML.trim()) body.innerHTML = '<div class="panel empty">Looking up prices…</div>';
    yours.prices = { at, taken, ...(await lookUp(items, true)) };
    if (!body.isConnected) return;  // another page since
  }
  const { houses = [], keys = [], items: found = {} } = yours.prices || {};
  const itemOf = (key) => { const n = yours.prices ? yours.prices.at.get(key) : undefined; return n === undefined ? null : found[keys[n]] || null; };
  // the auction house it's up at: the one the addon had prices for, or else its faction's
  const houseOf = (name, char) => houses.find((h) => h.name === name)
    || houses.find((h) => housesFor(status.sources, char.faction).some((s) => s.id === h.id && s.faction === char.faction)) || houses[0] || { id: '', cut: 0.05, taken: 0 };
  for (const l of lines) {
    l.it = itemOf(l.key);
    l.at_house = houseOf(l.house, l.char);
    l.here = l.it && l.it.houses[String(l.at_house.id)];
  }
  for (const house of new Set(lines.map((l) => l.at_house))) {
    const there = lines.filter((l) => l.at_house === house);
    const mine = findYours(there, house.taken);
    for (const l of there) l.s = standOf(l, house.taken, mine, now);
  }
  const many = chars.filter(([, c]) => (c.auctions || []).length || (c.up && c.up.list.length)).length > 1;
  const name = (who) => (many ? who.split(' - ')[0] : '');
  body.innerHTML = `${standPanel(lines, status, name)}${pastPanel(past, itemOf, houseOf, name)}${lines.some((l) => !isOver[l.s.how]) ? UNDERCUT_PANEL : ''}`;
  wireShowAll(body);
  const under = lines.filter((l) => l.s.how === 'under').length;
  document.title = `${under ? `(${fmtInt(under)} undercut) ` : ''}Your auctions · Itemdex`;
}

// What's up, with a bar in front of each in the color of how it stands. The answer comes first, in a sentence.
function standPanel(lines, status, name) {
  const n = Object.fromEntries([...STANDS, 'over'].map((how) => [how, lines.filter((l) => l.s.how === how).length]));
  const up = lines.filter((l) => !isOver[l.s.how]);
  const due = status.check ? status.next_due : 0;
  const mail = n.sold + n.gone + n.over;
  const [answer, more] = !up.length ? ['You have nothing up for sale', mail ? '' : 'as far as the addon has seen. Post with it, then click Refresh in its window or type <code>/reload</code>.']
    : n.under ? [`${n.under === up.length ? (up.length === 1 ? 'Your auction' : `All ${fmtInt(up.length)} of your auctions`) : `${fmtInt(n.under)} of your ${fmtInt(up.length)} auctions`} ${n.under === 1 ? 'is' : 'are'} undercut.`,
      `Leave ${n.under === 1 ? 'it' : 'them'} up: up to 4 in 10 like that still sell before their day is over, and taking one down loses its deposit.`]
      : n.first + n.only + n.tied === 0 ? ['Too new to say.', "They went up after Blizzard's last prices."]
        : ['Nobody asks less than you.', 'Nothing to do here.'];
  const inMail = !mail ? '' : ` ${fmtInt(mail)} ${up.length ? 'more ' : ''}${mail === 1 ? 'has' : 'have'} sold or ended since: look in your mailbox in the game.`;
  const taken = Math.max(0, ...lines.map((l) => l.at_house.taken || 0));
  const saved = Math.max(0, ...lines.map((l) => l.char.t || 0));
  const gold = up.reduce((sum, l) => sum + l.each * l.qty * (1 - l.at_house.cut), 0);
  const tile = (how, label, value, note) => `<div class="tile${how ? ` stands ${how}` : ''}"><div class="label">${label}</div><div class="value">${value}</div><div class="note">${note}</div></div>`;
  const tiles = !up.length ? '' : `<div class="tiles">
      ${tile('under', 'Undercut', fmtInt(n.under), 'somebody asks less')}
      ${tile('first', 'The cheapest', fmtInt(n.first), 'yours sells next')}
      ${tile('only', 'The only one', fmtInt(n.only), 'nobody else has one up')}
      ${n.tied ? tile('tied', 'Same price', fmtInt(n.tied), 'as somebody else') : ''}
      ${n.new + n.unknown + n.bids ? tile('new', "Can't say yet", fmtInt(n.new + n.unknown + n.bids), due ? `next prices at about ${clock(due)}` : 'too new') : ''}
      ${tile('', "You'd get", money(gold), 'if they all sell, after the cut')}</div>`;
  const shown = lines.filter((l) => l.s.how !== 'over')
    .sort((x, y) => STANDS.indexOf(x.s.how) - STANDS.indexOf(y.s.how) || y.each * y.qty - x.each * x.qty);
  const none = '<span class="muted">–</span>';
  const rows = shown.map((l) => {
    const [words, sub, help] = standWords(l, due);
    const { it, here, s } = l;
    const gone = isOver[s.how];
    const avg = it && averageOf(here, it);
    const left = l.ends && !gone ? spanText(l.ends - Date.now() / 1000) : '';
    return `<tr class="stands ${s.how}"><td>${ownCell(it, { link: l.link, id: l.item, name: l.note && l.note.name }, l.at_house, [name(l.who), l.at_house.name && /Blackwater/.test(l.at_house.name) ? 'at Blackwater' : ''].filter(Boolean).join(' · '))}</td>
      <td title="${esc(help)}"><span class="how">${words}</span>${sub ? `<div class="sub">${sub}</div>` : ''}</td>
      <td class="num">${l.each ? money(l.each, false) : none}${l.qty > 1 ? `<div class="sub">${fmtInt(l.qty)} of them</div>` : ''}</td>
      <td class="num">${gone || !s.at ? none : s.how === 'only' ? '<span class="muted">none</span>' : `${s.low ? money(s.low, false) : none}${s.others > 0 && !s.rough ? `<div class="sub">${fmtInt(s.others)} ${s.others === 1 ? 'other' : 'others'} up</div>` : ''}`}</td>
      <td class="num">${avg ? `${avg.about ? '~' : ''}${money(avg.value)}` : none}</td>
      <td class="num">${perDay(here)}</td>
      <td class="num">${left || none}</td></tr>`;
  }).join('');
  const cols = [['Item', ''], ['How it stands', 'Red: somebody asks less than you. Green: yours is the cheapest. Gold: nobody else has one up.'],
    ['Your price', 'Each'], ['Cheapest other', 'The lowest price somebody else asks for one, each'], ['Average', `Each. ${AVERAGE_HELP}`],
    ['Sold a day', SALE_HELP], ['Time left', 'Until it comes back to your mailbox, if it doesn\'t sell']];
  return `<section class="panel lab-body mine-up"><h2 class="lab-h">Has somebody undercut you?</h2>
    <p class="hist-finding"><b>${answer}${more && !up.length ? ',' : up.length ? '' : '.'}</b> ${more}${inMail}</p>
    ${tiles}
    ${rows ? `<div class="table-scroll"><table class="grid mine"><thead><tr>${headRow(cols, 2)}</tr></thead><tbody>${rows}</tbody></table></div>
    <p class="sub">Against Blizzard's prices from ${esc(clock(taken))}${due ? `: the next ones come at about ${esc(clock(due))}, and this page then looks again by itself` : ''}.
      Your list is from ${esc(ago(saved))}, when the game last saved it.</p>` : ''}</section>`;
}

// What's over: what sold, what came back, and what that brought. No share sold here: what sells is known sooner than what doesn't, so it
// would look too good (trialResults, on Your bags, waits).
function pastPanel(past, itemOf, houseOf, name) {
  const title = '<h2 class="lab-h">What sold, and what came back?</h2>';
  if (!past.length) return `<section class="panel lab-body">${title}<p class="hist-finding"><b>Nothing yet.</b> When something sells or comes back, open your mailbox in the game: the addon reads the auction house's mail there.</p></section>`;
  const tally = { sold: 0, back: 0, ended: 0, got: 0, lost: 0 };
  for (const { a, out } of past) {
    if (out.kind === 'sold' || out.kind === 'partly') tally.sold += 1; else if (out.kind === 'ended') tally.ended += 1;
    else { tally.back += 1; tally.lost += Number(a.deposit) || 0; }
    tally.got += Number(a.got) || 0;
  }
  const none = '<span class="muted">–</span>';
  const rows = past.map(({ a, who, char, out, key }, n) => {
    const it = itemOf(key);
    const house = houseOf(a.house, char);
    const usual = Number(a.usual) || (it && it.known ? (it.houses[String(house.id)] || {}).worth : null);
    const each = Number(a.each) || null;
    const off = each && usual ? Math.round((each / usual - 1) * 100) : null;
    const vs = off === null ? '' : `<div class="sub">${off ? `${Math.abs(off)}% ${off > 0 ? 'over' : 'under'} usual` : 'the usual price'}</div>`;
    const posted = a.outside ? `${none}<div class="sub">not posted with Itemdex</div>`
      : `${esc(ago(a.t))}<div class="sub">${[a.hours ? `for ${fmtInt(a.hours)} h` : '', a.corner ? 'your corner' : ''].filter(Boolean).join(' · ')}</div>`;
    const tone = out.kind === 'sold' || out.kind === 'partly' ? 'down' : out.kind === 'ended' ? '' : 'up';
    return `<tr${n >= SHOWN ? ' hidden' : ''}><td>${ownCell(it, { link: a.link, id: Number(a.id), name: a.name }, house, [Number(a.qty) > 1 ? `${fmtInt(a.qty)} of them` : '', name(who)].filter(Boolean).join(' · '))}</td>
      <td><span class="${tone}">${esc(out.text)}</span>${out.sub ? `<div class="sub">${esc(out.sub)}</div>` : ''}</td>
      <td class="num">${Number(a.got) ? money(Number(a.got)) : none}</td>
      <td class="num">${each ? money(each) : none}${vs}</td>
      <td class="num">${posted}</td></tr>`;
  }).join('');
  const cols = [['Item', ''], ['What happened', "From the auction house's mail, which the addon reads when you open your mailbox"],
    ['To you', 'What the sale brought after the auction house cut. The deposit comes back with a sale.'],
    ['Your price', 'Each, against what the cheapest are normally listed at'], ['Posted', 'When it went up, and for how long']];
  return `<section class="panel lab-body">${title}
    <p class="hist-finding"><b>${fmtInt(tally.sold)} sold, ${fmtInt(tally.back)} came back.</b> That brought you ${money(tally.got)} after the cut${tally.lost ? `, and lost you ${money(tally.lost)} in deposits` : ''}.${
      tally.ended ? ` What became of ${fmtInt(tally.ended)} more is in your mailbox in the game.` : ''}</p>
    <div class="table-scroll"><table class="grid past"><thead><tr>${headRow(cols, 2)}</tr></thead><tbody>${rows}</tbody></table></div>${showAll(past.length)}
    <p class="sub">The last 30 days. Whether the prices are right is on <a href="#/bags">Your bags</a>, under Our experiment.</p></section>`;
}

// Measured on the live Alliance house, 17 to 23 December 2026: greens that were the only one of their kind when they went up. By when somebody
// undercut them: how many still sold before their day was over, and how many of those nobody had undercut by then.
const UNDERCUT_COSTS = [['Undercut in the first 2 hours', 0.38, 0.58], ['After 3 to 5 hours', 0.44, 0.53], ['After 6 to 9 hours', 0.31, 0.48], ['After 10 to 14 hours', 0.23, 0.33]];
const UNDERCUT_PANEL = `<section class="panel lab-body"><h2 class="lab-h">Should you take an undercut one down?</h2>
    <p class="hist-finding"><b>No, leave it up.</b> The cheaper one sells first, and then yours is next. Taking it down loses its deposit, and
      8 in 10 of the ones put up 1 copper under somebody are undercut within a day, too.</p>
    <div class="trial-rows"><p class="sub"><span class="key"><span class="key-bar"></span>undercut, and still sold before its day was over</span> <span class="key"><span class="key-aim"></span>nobody had undercut it by then</span></p>
    ${UNDERCUT_COSTS.map(([when, sold, else_]) => `<div class="trial-row" title="${when}: ${Math.round(sold * 100)}% of the undercut ones still sold before their day was over, and ${Math.round(else_ * 100)}% of those nobody had undercut by then.">
        <span>${when}</span><span class="trial-track"><span class="bar" style="--w:${sold}"></span><span class="aim" style="--x:${else_}"></span></span>
        <span><b>${Math.round(sold * 100)}%</b> <span class="muted">or ${Math.round(else_ * 100)}%</span></span></div>`).join('')}</div>
    <p class="sub">Counted on 76,370 greens at the Alliance auction house, 17 to 23 December. Things that sell less than about once a day do worse: 1 in 4 of those still sold.
      <a href="#/lab?tab=playbook&amp;at=Undercut">More numbers</a>.</p></section>`;

// ------------------------------------------------------------------------------ who's getting rich

// What somebody is worth: the gold they have (liquid), and what their things would bring (not liquid, an estimate): the
// same two colors for them everywhere, in the game too. Points are [when, gold, things, things if they all sold, grown];
// `grown` counts each character against its own first point, so one that joins later isn't something you earned. The
// players who joined in with Itemdex Sync are the server's (journeys.py); on Your bags it's the file on your own PC.
const ME_KEY = 'itemdex.me';  // which of the players you are, known once this browser reached your Itemdex Sync
const CLASSES = { WARRIOR: 'Warrior', PALADIN: 'Paladin', HUNTER: 'Hunter', ROGUE: 'Rogue', PRIEST: 'Priest', SHAMAN: 'Shaman',
  MAGE: 'Mage', WARLOCK: 'Warlock', DRUID: 'Druid', DEATHKNIGHT: 'Death Knight', MONK: 'Monk', DEMONHUNTER: 'Demon Hunter', EVOKER: 'Evoker' };
const rich = { d: null, view: 'worth', who: '', seq: 0, sent: 0 };

const inAll = (p) => p[1] + p[2];
const playerColor = (p) => `var(--player-${p.nr < 5 ? p.nr + 1 : 'rest'})`;  // the first five to join have one of their own
const gain = (c) => (c === null || c === undefined ? '<span class="muted">–</span>'
  : c === 0 ? '<span class="muted">±0</span>' : `<span class="${c < 0 ? 'up' : 'down'}">${c < 0 ? '' : '+'}${money(c)}</span>`);
const gainText = (c) => (c > 0 ? '+' : '') + moneyText(c);
const goldAxis = (v) => (Math.abs(v) < 1 ? '0' : moneyText(v));
const dayText = (t) => new Date(t * 1000).toLocaleDateString([], { month: 'short', day: 'numeric' });
const myId = () => { try { return localStorage.getItem(ME_KEY) || ''; } catch { return ''; } };
const ofThem = (name) => `${name}${/s$/i.test(name) ? "'" : "'s"}`;

// A player's characters together, at each moment one of them had a new point (as journeys.py does it).
function together(characters) {
  const moments = characters.flatMap((c, i) => c.points.map((p) => [p, i])).sort((a, b) => a[0][0] - b[0][0]);
  const first = new Map();
  const last = new Map();
  const sum = (map, k) => [...map.values()].reduce((n, q) => n + q[k], 0);
  const out = [];
  for (const [p, i] of moments) {
    if (!first.has(i)) first.set(i, p);
    last.set(i, p);
    const row = [p[0], sum(last, 1), sum(last, 2), sum(last, 3)];
    row.push(inAll(row) - sum(first, 1) - sum(first, 2));
    if (out.length && out[out.length - 1][0] === p[0]) out.pop();
    out.push(row);
  }
  return out;
}

const pointAt = (points, t) => points.reduce((found, p) => (p[0] <= t ? p : found), null);
function grownIn(points, now) {
  const last = points[points.length - 1];
  const since = (secs) => { const p = pointAt(points, now - secs); return p && last[4] - p[4]; };
  return { day: since(86400), week: since(7 * 86400), all: last[4] };
}

// The last point of each day, in your own days: [midnight, point], the first day first.
function byDay(points) {
  const days = new Map();
  for (const p of points) {
    const d = new Date(p[0] * 1000);
    d.setHours(0, 0, 0, 0);
    days.set(d.getTime() / 1000, p);
  }
  return [...days];
}

// The frame of a chart over time: amounts along the side, days along the foot (`since`: days since the start).
function timeFrame(el, { t0, t1, lo, hi, label, text, right = 16, since = false }) {
  const W = Math.max(280, Math.round(el.clientWidth || 760));
  const H = 260;
  if (t1 - t0 < 3600) t1 = t0 + 3600;
  const ticks = linearTicks(lo, hi, 4);
  const m = { l: Math.max(...ticks.map((v) => text(v).length)) * 7 + 12, r: W < 520 ? 10 : right, t: 10, b: 28 };
  const x = (t) => m.l + ((t - t0) / (t1 - t0)) * (W - m.l - m.r);
  const y = (v) => m.t + ((hi - v) / (hi - lo)) * (H - m.t - m.b);
  const svg = svgEl('svg', { viewBox: `0 0 ${W} ${H}`, width: W, height: H, role: 'img', tabindex: '0', 'aria-label': `${label} Arrow keys step through it.` });
  for (const v of ticks) {
    svgEl('line', { x1: m.l, x2: W - m.r, y1: y(v), y2: y(v), stroke: Math.abs(v) < 1e-9 ? 'var(--axis)' : 'var(--line)', 'stroke-width': 1 }, svg);
    svgEl('text', { x: m.l - 8, y: y(v) + 4, 'text-anchor': 'end' }, svg).textContent = text(v);
  }
  const room = Math.max(2, Math.floor((W - m.l - m.r) / 90));
  let marks;
  if (since) {
    const every = [1, 2, 5, 7, 14, 30, 60, 90].find((n) => (t1 - t0) / 86400 / n <= room) || 180;
    marks = Array.from({ length: Math.floor((t1 - t0) / 86400 / every) + 1 }, (_, n) => [n * every * 86400, n ? `day ${n * every}` : 'start']);
  } else {
    const { ticks: times, step } = timeTicks(t0, t1, room);
    marks = times.map((t) => [t, tickLabel(t, step)]);
  }
  for (const [t, name] of marks) {
    svgEl('line', { x1: x(t), x2: x(t), y1: H - m.b, y2: H - m.b + 4, stroke: 'var(--axis)', 'stroke-width': 1 }, svg);
    svgEl('text', { x: Math.max(m.l - 4, x(t)), y: H - m.b + 18, 'text-anchor': since && !t ? 'start' : 'middle' }, svg).textContent = name;
  }
  svgEl('line', { x1: m.l, x2: W - m.r, y1: H - m.b + 0.5, y2: H - m.b + 0.5, stroke: 'var(--axis)', 'stroke-width': 1 }, svg);
  return { svg, x, y, W, H, m, t0, t1, wide: W >= 520 };
}

// Pointing at such a chart, or the arrow keys: a line at the nearest moment, a dot on every line there (`dots`: [amount,
// color]) and a box with what `tell` says about it.
function timeHover(el, f, times, dots, tell) {
  const cross = svgEl('line', { y1: f.m.t, y2: f.H - f.m.b, stroke: 'var(--text-2)', 'stroke-width': 1, opacity: 0.6, visibility: 'hidden' }, f.svg);
  const marks = svgEl('g', {}, f.svg);
  const hit = svgEl('rect', { x: f.m.l - 6, y: 0, width: f.W - f.m.l - f.m.r + 12, height: f.H, fill: 'transparent' }, f.svg);
  const tip = document.createElement('div');
  tip.className = 'tooltip';
  tip.hidden = true;
  el.appendChild(tip);
  let at = -1;
  const hide = () => { tip.hidden = true; cross.setAttribute('visibility', 'hidden'); marks.replaceChildren(); };
  const show = (i) => {
    at = Math.max(0, Math.min(times.length - 1, i));
    const x = f.x(times[at]);
    cross.setAttribute('x1', x);
    cross.setAttribute('x2', x);
    cross.setAttribute('visibility', 'visible');
    marks.replaceChildren();
    for (const [v, color] of dots(times[at])) svgEl('circle', { cx: x, cy: f.y(v), r: 4.5, fill: color, stroke: 'var(--surface)', 'stroke-width': 2 }, marks);
    tip.innerHTML = tell(times[at]);
    tip.hidden = false;
    const box = f.svg.getBoundingClientRect();
    const host = el.getBoundingClientRect();
    const px = box.left - host.left + x * (box.width / f.W);
    const left = px + 14 + tip.offsetWidth > el.clientWidth - 4 ? px - 14 - tip.offsetWidth : px + 14;
    tip.style.left = `${Math.max(4, left)}px`;
    tip.style.top = `${box.top - host.top + f.m.t + 4}px`;
  };
  hit.addEventListener('pointermove', (e) => {
    const box = f.svg.getBoundingClientRect();
    const t = f.t0 + ((((e.clientX - box.left) / box.width) * f.W - f.m.l) / (f.W - f.m.l - f.m.r)) * (f.t1 - f.t0);
    show(times.reduce((best, x, i) => (Math.abs(x - t) < Math.abs(times[best] - t) ? i : best), 0));
  });
  hit.addEventListener('pointerleave', hide);
  f.svg.addEventListener('focus', () => show(at < 0 ? times.length - 1 : at));
  f.svg.addEventListener('blur', hide);
  f.svg.addEventListener('keydown', (e) => {
    const moves = { ArrowLeft: at - 1, ArrowRight: at + 1, Home: 0, End: times.length - 1 };
    if (e.key === 'Escape') hide();
    if (!(e.key in moves)) return;
    e.preventDefault();
    show(moves[e.key]);
  });
}

const tableView = (head, rows) => `<details class="tableview"><summary>Show as a table</summary><div class="table-scroll"><table class="grid compact">
  <thead><tr>${head.map((h, n) => `<th${n ? ' class="num"' : ''}>${esc(h)}</th>`).join('')}</tr></thead>
  <tbody>${rows.map((r) => `<tr>${r.map((c, n) => `<td${n ? ' class="num"' : ''}>${c}</td>`).join('')}</tr>`).join('')}</tbody></table></div></details>`;
const tipRow = (color, amount, name) => `<div class="row"><span class="key line" style="background:${color}"></span><b>${esc(amount)}</b><span>${esc(name)}</span></div>`;

// What somebody's worth over time: gold at the foot, their things on top of it. joined: [when, name] of characters that came
// later: what they had shows as a jump, so it says why.
function drawWorth(el, points, joined = []) {
  el._draw = () => drawWorth(el, points, joined);  // again when the window changes
  el.innerHTML = '<div class="legend"><span><span class="key swatch" style="background:var(--liquid)"></span>Gold, to spend right now</span>'
    + '<span><span class="key swatch" style="background:var(--things)"></span>Things, about what they\'d bring</span></div>';
  const hi = Math.max(...points.map(inAll), 100) * 1.05;
  const last = points[points.length - 1];
  const f = timeFrame(el, { t0: points[0][0], t1: last[0], lo: 0, hi, text: goldAxis, right: 88,
    label: `What it's worth over time: from ${moneyText(inAll(points[0]))} to ${moneyText(inAll(last))}, ${moneyText(last[1])} of it gold.` });
  const line = (of) => points.map((p) => `${f.x(p[0]).toFixed(1)},${f.y(of(p)).toFixed(1)}`);
  const all = line(inAll);
  const gold = line((p) => p[1]);
  const foot = line(() => 0);
  const stroke = { fill: 'none', 'stroke-width': 2, 'stroke-linejoin': 'round', 'stroke-linecap': 'round' };
  svgEl('path', { d: `M${all.join('L')}L${[...gold].reverse().join('L')}Z`, fill: 'var(--things)', 'fill-opacity': 0.22 }, f.svg);
  svgEl('path', { d: `M${gold.join('L')}L${foot.reverse().join('L')}Z`, fill: 'var(--liquid)', 'fill-opacity': 0.3 }, f.svg);
  svgEl('path', { ...stroke, d: `M${all.join('L')}`, stroke: 'var(--things)' }, f.svg);
  svgEl('path', { ...stroke, d: `M${gold.join('L')}`, stroke: 'var(--liquid)' }, f.svg);
  let free = 0;  // from where on the names have room
  for (const [t, name] of joined) {
    const x = f.x(t);
    svgEl('line', { x1: x, x2: x, y1: f.m.t, y2: f.H - f.m.b, stroke: 'var(--text-2)', 'stroke-width': 1, opacity: 0.45 }, f.svg);
    const text = `+ ${name}`;
    const right = x + text.length * 7 + 8 < f.W - f.m.r;
    const from = right ? x + 5 : x - 5 - text.length * 7;
    if (from < free) continue;
    free = from + text.length * 7 + 10;
    svgEl('text', { x: right ? x + 5 : x - 5, y: f.H - f.m.b - 8, 'text-anchor': right ? 'start' : 'end', class: 'strong' }, f.svg).textContent = text;
  }
  if (f.wide) {
    const ends = [['In all', inAll(last)], ['Gold', last[1]]];
    if (Math.abs(f.y(ends[0][1]) - f.y(ends[1][1])) < 32) ends.pop();  // too close: the key says which is which
    for (const [name, v] of ends) {
      const y = Math.min(f.H - f.m.b - 10, Math.max(18, f.y(v)));
      svgEl('text', { x: f.W - f.m.r + 10, y: y - 3 }, f.svg).textContent = name;
      svgEl('text', { x: f.W - f.m.r + 10, y: y + 12, class: 'strong' }, f.svg).textContent = moneyText(v);
    }
  }
  el.appendChild(f.svg);
  timeHover(el, f, points.map((p) => p[0]), (t) => { const p = pointAt(points, t); return [[inAll(p), 'var(--things)'], [p[1], 'var(--liquid)']]; }, (t) => {
    const p = pointAt(points, t);
    const came = joined.filter(([then]) => then === t).map(([, name]) => `<div class="t">${esc(name)} joined, with what they had</div>`).join('');
    return `<div class="t">${esc(fmtTime(t))}</div>${came}<div class="row"><span class="key line"></span><b>${esc(moneyText(inAll(p)))}</b><span>in all</span></div>
      ${tipRow('var(--things)', moneyText(p[2]), 'in things')}${tipRow('var(--liquid)', moneyText(p[1]), 'in gold')}`;
  });
  el.insertAdjacentHTML('beforeend', tableView(['Day', 'Gold', 'Things', 'In all', 'If all of it sold'], byDay(points).reverse()
    .map(([day, p]) => [esc(dayText(day)), money(p[1]), money(p[2]), `<b>${money(inAll(p))}</b>`, money(p[1] + p[3])])));
}

// How much richer each day: the last of a day against the last of the day before (days without a word count for the next).
function drawDays(el, points) {
  const days = byDay(points).map(([day, p], n, list) => ({ day, n: p[4] - (n ? list[n - 1][1][4] : points[0][4]) })).slice(-14);
  if (days.length < 2) return false;
  barChart(el, days.map(({ day, n }) => ({ label: new Date(day * 1000).toLocaleDateString([], { weekday: 'short', day: 'numeric' }),
    short: String(new Date(day * 1000).getDate()), value: n, tip: `<div class="t">${esc(fmtTime(day, false))}</div><div class="row"><b>${esc(gainText(n))}</b></div>` })),
  { format: goldAxis, label: `How much richer each day: ${days.map(({ day, n }) => `${dayText(day)} ${gainText(n)}`).join(', ')}`, unit: 'Richer by', signed: true });
  return true;
}

// Everyone's line together. Three ways to look at it, each fair to somebody else.
const RACE = {
  worth: { name: "What we're worth", of: inAll, text: goldAxis, note: "Gold and things together. Who had more to begin with is ahead." },
  grown: { name: 'What we made', of: (p) => p[4], text: goldAxis, start: true, note: "How much richer since each one's own first day, so who joined later isn't behind." },
  times: { name: 'How many % richer', of: (p) => (p[4] / Math.max(10000, inAll(p) - p[4])) * 100, text: (v) => `${Math.round(v) < 0 ? '−' : ''}${fmtInt(Math.abs(Math.round(v)))}%`, start: true,
    note: 'Against what each one began with: 100% is twice as rich. Fair to who started small.' },
};

function drawRace(el, players, view, me) {
  el._draw = () => drawRace(el, players, view, me);
  const r = RACE[view];
  const lines = players.map((p) => ({ p, color: playerColor(p), name: p.name + (p.id === me ? ' (you)' : ''),
    points: p.points.map((q) => [r.start ? q[0] - p.since : q[0], r.of(q), q]) })).sort((a, b) => a.p.nr - b.p.nr);
  const all = lines.flatMap((l) => l.points);
  const values = all.map((q) => q[1]);
  const ended = (l) => l.points[l.points.length - 1][0];
  const lo = Math.min(0, ...values);
  const hi = Math.max(...values, view === 'times' ? 10 : 100);
  el.innerHTML = `<div class="legend">${lines.map((l) => `<span><span class="key line" style="background:${l.color}"></span>${esc(l.name)}</span>`).join('')}</div>`;
  const f = timeFrame(el, { t0: r.start ? 0 : Math.min(...all.map((q) => q[0])), t1: Math.max(...all.map((q) => q[0])), lo: lo * 1.05, hi: hi * 1.05,
    text: r.text, since: r.start, right: Math.min(130, Math.max(...lines.map((l) => l.name.length)) * 7 + 20),
    label: `${r.name}, by player: ${lines.map((l) => `${l.name} ${r.text(l.points[l.points.length - 1][1])}`).join(', ')}.` });
  for (const l of [...lines].sort((a, b) => (a.p.id === me) - (b.p.id === me))) {  // yours on top
    svgEl('path', { d: `M${l.points.map((q) => `${f.x(q[0]).toFixed(1)},${f.y(q[1]).toFixed(1)}`).join('L')}`, fill: 'none', stroke: l.color,
      'stroke-width': l.p.id === me ? 3 : 2, 'stroke-linejoin': 'round', 'stroke-linecap': 'round' }, f.svg);
    const [x, y] = l.points[l.points.length - 1];
    svgEl('circle', { cx: f.x(x), cy: f.y(y), r: 4.5, fill: l.color, stroke: 'var(--surface)', 'stroke-width': 2 }, f.svg);
  }
  if (f.wide) {  // names at the lines' ends, where there's room for them
    const put = [];
    for (const l of [...lines].sort((a, b) => b.points[b.points.length - 1][1] - a.points[a.points.length - 1][1])) {
      const [t, v] = l.points[l.points.length - 1];
      const at = { x: f.x(t) + 10, y: f.y(v) + 4 };
      const wide = l.name.length * 7;
      const taken = put.some((o) => Math.abs(o.y - at.y) < 15 && o.x < at.x + wide && at.x < o.x + o.wide)
        || lines.some((o) => o !== l && [0, 1, 2, 3, 4].some((k) => {  // another line runs through there
          const then = t + (((10 + (k * wide) / 4) / (f.W - f.m.l - f.m.r)) * (f.t1 - f.t0));
          return then <= ended(o) && Math.abs(f.y((pointAt(o.points, then) || [0, lo])[1]) + 4 - at.y) < 13;
        }));
      if (taken) continue;
      put.push({ ...at, wide });
      svgEl('text', { ...at, class: l.p.id === me ? 'strong' : '' }, f.svg).textContent = l.name;
    }
  }
  el.appendChild(f.svg);
  const times = [...new Set(all.map((q) => q[0]))].sort((a, b) => a - b);
  // who was there by then; after somebody's last word, what they had stays (but nobody has more days than they had)
  const there = (t) => lines.map((l) => ({ l, q: r.start && t > ended(l) ? null : pointAt(l.points, t) })).filter((o) => o.q)
    .sort((a, b) => b.q[1] - a.q[1]);
  timeHover(el, f, times, (t) => there(t).map(({ l, q }) => [q[1], l.color]), (t) => `<div class="t">${esc(r.start ? (t < 86400 ? 'The first day' : `After ${Math.floor(t / 86400)} ${t < 172800 ? 'day' : 'days'}`) : fmtTime(t))}</div>
    ${there(t).map(({ l, q }) => tipRow(l.color, r.text(q[1]), l.name)).join('')}`);
  const cell = (l, t) => { const q = pointAt(l.points, t); return q ? esc(r.text(q[1])) : '–'; };
  const rows = r.start
    ? Array.from({ length: Math.floor(f.t1 / 86400) + 1 }, (_, n) => [n ? `day ${n}` : 'start',
      ...lines.map((l) => ((n - 1) * 86400 >= ended(l) ? '–' : cell(l, n * 86400)))])
    : byDay(all.sort((a, b) => a[0] - b[0])).reverse().map(([day]) => [esc(dayText(day)), ...lines.map((l) => cell(l, day + 86399))]);
  el.insertAdjacentHTML('beforeend', tableView([r.start ? 'Since the start' : 'Day', ...lines.map((l) => l.name)], rows));
}

// A player's or a character's line: who, a bar of gold and things, what it comes to and how much more than a week ago.
function wealthRow(x, most, { rank = 0, color = '', name, sub, pick = '', picked = false }) {
  const all = x.gold + x.things;
  const week = x.grown.week === null ? x.grown.all : x.grown.week;
  const parts = [['liquid', x.gold], ['things', x.things]].filter(([, n]) => n > 0)
    .map(([cls, n]) => `<i class="${cls}" style="flex-grow:${(n / Math.max(all, 1)).toFixed(4)}"></i>`).join('');
  return `<li class="rich-row${rank ? '' : ' flat'}${pick ? ' pickable' : ''}${picked ? ' picked' : ''}"${pick ? ` data-pick="${esc(pick)}"` : ''}>
    ${rank ? `<span class="medal ${['', 'g', 's', 'c'][rank] || 'n'}" title="${rank === 1 ? 'The richest' : `Number ${rank}`}">${rank}</span>` : ''}
    <div class="rich-who">${color ? `<span class="dot" style="background:${color}"></span>` : ''}<div class="meta">${name}<div class="sub">${sub}</div></div></div>
    <div class="rich-bar"><span class="split" style="--w:${(all / Math.max(most, 1)).toFixed(4)}">${parts}</span>
      <span class="sub">${money(x.gold)} in gold · about ${money(x.things)} in things</span></div>
    <span class="num rich-all"><b>${money(all)}</b></span>
    <span class="num rich-gain">${gain(week)}${x.grown.week === null ? `<div class="sub">since ${esc(dayText(x.since))}</div>` : '<div class="sub small-only">in 7 days</div>'}</span></li>`;
}
const wealthHead = (ranked) => `<li class="rich-row rich-head sub${ranked ? '' : ' flat'}" aria-hidden="true">${ranked ? '<span></span><span>Player</span>' : '<span>Character</span>'}
  <span>Gold and things</span><span class="num">Worth</span><span class="num">In 7 days</span></li>`;

const charName = (c) => `<span class="name cls-${String(c.class || '').toLowerCase()}">${esc(c.name)}</span>`;
const charSub = (c) => [c.level ? `level ${c.level}` : '', CLASSES[c.class] || ''].filter(Boolean).join(' ');

// One player's journey: the answer in a sentence, the numbers, the chart, day by day, and each character. `who`: "You" or a name.
function journeyHtml(p, who) {
  const you = who === 'You';
  const all = p.gold + p.things;
  const days = (p.points[p.points.length - 1][0] - p.since) / 86400;
  const is = you ? "You're" : `${esc(who)} is`;
  const start = `since ${dayText(p.since)}`;
  const tiles = [
    tile('Worth in all', money(all), `${money(p.gold)} in gold, about ${money(p.things)} in things`, 'Gold can be spent right now: it is liquid. Things have to sell first, so what they bring is an estimate.'),
    ...(p.grown.day === null ? [] : [tile('In 24 hours', gain(p.grown.day))]),
    ...(p.grown.week === null ? [] : [tile('In 7 days', gain(p.grown.week))]),
    ...(p.points.length > 1 ? [tile(`Since ${dayText(p.since)}`, gain(p.grown.all), days >= 2 ? `${gainText(Math.round(p.grown.all / days))} a day` : 'the first day on here')] : []),
    tile('If all of it sold', money(p.gold + p.if_sold), 'at average prices, after the cut', "What was bought to resell counts at what it cost, until it sells: buying doesn't make you richer. This is with what it should bring instead."),
  ].join('');
  const most = Math.max(...p.characters.map((c) => c.gold + c.things), 1);
  return `<p class="hist-finding"><b>${is} worth about ${money(all)}.</b> ${p.points.length < 2 ? `${you ? 'Your' : 'The'} chart starts here: it grows with every hour of play.`
    : p.grown.all === 0 ? `The same as at the start, on ${dayText(p.since)}.`
      : `That's ${money(Math.abs(p.grown.all))} ${p.grown.all > 0 ? 'more' : 'less'} than ${start.replace('since', 'on')}${days >= 2 && p.grown.all > 0 ? `, or ${money(Math.round(p.grown.all / days))} a day` : ''}.`}</p>
    <div class="tiles rich-tiles">${tiles}</div>
    ${p.points.length < 2 ? '' : '<div class="chart lab-chart" data-chart="worth"></div><div data-days><h3>How much richer each day?</h3><div class="chart lab-chart" data-chart="days"></div></div>'}
    ${p.characters.length > 1 || p.characters[0].id ? `<h3>${p.characters.length > 1 ? 'Each character' : 'The character'}</h3><ol class="rich-list">${wealthHead(false)}${p.characters.map((c) => wealthRow(c, most, {
      name: charName(c), sub: [charSub(c), c.id ? `<span title="Its own number: two characters with the same name never get mixed up">#${esc(c.id.slice(0, 6))}</span>` : ''].filter(Boolean).join(' · ') })).join('')}</ol>` : ''}`;
}

function drawJourney(box, p) {
  const worth = $('[data-chart="worth"]', box);
  if (!worth) return;
  drawWorth(worth, p.points, p.characters.filter((c) => c.since > p.since + 3600).map((c) => [c.since, c.name]).sort((a, b) => a[0] - b[0]));
  if (!drawDays($('[data-chart="days"]', box), p.points)) $('[data-days]', box).remove();
}

// ---- joining in, through Itemdex Sync on this PC: it makes your secret, sends your journey when the game has saved, and
// deletes it from the website when you leave.
const JOIN_SAYS = `Everyone who opens this website will see the name you pick, your characters (name, class, level, side) and how their gold and
  things grow. Not your realm, your account, or what's in your bags. You can leave any time: that deletes it all from here.`;

function drawJoin() {
  const box = $('#rich-join');
  if (!box) return;
  const j = sync.st && sync.st.journey;
  const known = rich.d && rich.d.players.find((p) => p.id === myId());
  const typed = $('#join-name') && document.activeElement === $('#join-name');
  if (typed && sync.state === 'on' && j && !j.on) return;  // you're typing: leave it alone
  let html;
  if (sync.state === 'on' && j && j.on) {
    const next = 'when you log out, type <code>/reload</code>, or click <b>Refresh</b>';
    html = `<div class="sync-line"><span class="dot on"></span><span>You're on here as <b>${esc(j.name)}</b>. ${j.trouble ? `<span class="up">The newest isn't here yet: ${esc(j.trouble)}.</span> It keeps trying.`
      : j.sent ? `Last sent ${esc(ago(j.sent))}. A new point comes when the game saves: ${next}.`
        : `Your line starts when you've opened your mailbox once in the game and it saved: ${next}.`}</span>
      <button type="button" class="ghost" id="join-leave">Leave</button></div>`;
  } else if (sync.state === 'on' && j) {
    html = `<div class="panel lab-body rich-join"><h2 class="lab-h">Join in</h2>
      <form class="addon-get" id="join-form" autocomplete="off"><label class="field"><span>The name others see</span><input id="join-name" type="text" maxlength="24" value="${esc(j.name || '')}" required></label>
        <button type="submit" class="primary">Show my journey here</button></form>
      <p class="sub">${JOIN_SAYS}</p><div class="sub up" id="join-error"></div></div>`;
  } else if (sync.state === 'on') {
    html = `<div class="sync-line"><span class="dot on"></span><span>Itemdex Sync on this PC is still an older one. It brings itself up to date within the hour, and then you can join in here.</span></div>`;
  } else if (known && sync.state === 'off' && !sync.error) {
    html = '';  // you're in, and it's not running on this PC right now
  } else {
    html = `<div class="sync-line"><span class="dot"></span><span>${sync.state === 'lost' || sync.error === 'denied' ? syncTrouble()
      : 'Want to be on here too? Open <a href="#/addon">Itemdex Sync</a>, the program that brings your prices, and click <b>Join in</b> (or tick it under Options).<span class="wide-only"> Or connect this page to it, and do it here.</span>'}</span>
      <button type="button" class="ghost wide-only" id="join-connect">Connect</button></div>`;
  }
  box.innerHTML = html;
  const on = (id, event, run) => { const el = $(id, box); if (el) el.addEventListener(event, run); };
  on('#join-connect', 'click', (e) => { e.target.disabled = true; connectSync(true, onRichSync); });
  on('#join-leave', 'click', () => {
    if (window.confirm('Leave? This deletes your journey from the website. The one in the game stays.')) tellSync({ on: false });
  });
  on('#join-form', 'submit', (e) => { e.preventDefault(); tellSync({ on: true, name: $('#join-name').value.trim() }); });
}

async function tellSync(body) {
  $$('#rich-join button').forEach((b) => { b.disabled = true; });
  let trouble = '';
  try {
    sync.st = await (await askSync('/journey', body)).json();
    for (let n = 0; n < 20 && sync.st.journey.busy; n += 1) {  // it sends right away
      await sleep(700);
      sync.st = await (await askSync('/status')).json();
    }
  } catch (err) { trouble = `Itemdex Sync didn't take it: ${err.message}`; }
  if (!$('#rich-join')) return;
  $('#join-name')?.blur();
  await onRichSync(true);
  if (trouble && $('#join-error')) $('#join-error').textContent = trouble;
}

// Something changed at Itemdex Sync: remember who you are, and look again when it has sent something.
async function onRichSync(again = false) {
  const j = sync.st && sync.st.journey;
  if (j) {
    try { if (j.on && j.id) localStorage.setItem(ME_KEY, j.id); else if (!j.on) localStorage.removeItem(ME_KEY); } catch { /* private browsing */ }
    if (again === true || (j.sent || 0) !== rich.sent) {
      rich.sent = j.sent || 0;
      const seq = renderSeq;
      try { rich.d = await api('journeys'); } catch { /* what's there stays */ }
      if (stale(seq) || !$('#rich-body')) return;
      drawRich();
    }
  }
  drawJoin();
}

async function renderRich(params, seq) {
  rich.d = await api('journeys');
  if (stale(seq)) return;
  document.title = "Who's getting rich? · Itemdex";
  rich.who = params.who || '';
  app.innerHTML = `
    <h1>Who's getting rich?</h1>
    <p class="lede">We play the auction house with the same addon. Here's what each of us is worth, in gold and in things, and how fast it grows.</p>
    <div id="rich-join"></div>
    <div id="rich-body"></div>
    <details class="panel howto"><summary>What counts, and what doesn't?</summary><div class="howto-body"><ul>
      <li><b>Gold</b> is what's on a character and waiting in its mailbox. It can be spent right now (that's called liquid).</li>
      <li><b>Things</b> are what's in the bags, the mailbox and the bank, and what's up for sale. They count for what the same things really sold for
        lately, less the auction house's cut, or for what a vendor pays if that's more. It's an estimate: they have to sell first.</li>
      <li><b>What was bought to resell</b> counts at what it cost until it sells. Buying doesn't make you richer, selling does.</li>
      <li><b>Not counted:</b> what's bound to a character, because it can't be sold, and the bank until it's been opened once.</li>
      <li><b>When:</b> the addon adds a point every hour of play. It gets here when the game saves: at log out, <code>/reload</code> or <b>Refresh</b>.</li>
      <li><b>Is it true?</b> The numbers come from each player's own PC, and nobody checks them. It's between friends.</li></ul></div></details>`;
  Object.assign(sync, { state: 'off', error: '' });
  rich.sent = sync.st && sync.st.journey ? sync.st.journey.sent || 0 : 0;
  drawJoin();
  drawRich();
  connectSync(false, onRichSync);
}

function drawRich() {
  const { players } = rich.d;
  const body = $('#rich-body');
  if (!players.length) {
    body.innerHTML = '<div class="panel empty">Nobody is on here yet. Be the first: your chart starts the day you join, with what the addon has noted down already.</div>';
    return;
  }
  const mine = players.find((p) => p.id === myId());
  const who = players.find((p) => p.id === rich.who) || mine || players[0];
  const name = (p) => (p === mine ? 'You' : p.name);
  const week = (p) => (p.grown.week === null ? p.grown.all : p.grown.week);
  let html = '';
  if (players.length > 1) {
    const [top, next] = players;
    const fast = players.reduce((a, b) => (week(b) > week(a) ? b : a));
    const place = players.indexOf(mine);
    const behind = place > 0 ? inAll([0, players[place - 1].gold - mine.gold, players[place - 1].things - mine.things]) : 0;
    html = `<section class="panel lab-body"><p class="hist-finding"><b>${esc(name(top))} ${top === mine ? 'are' : 'is'} the richest: about ${money(top.gold + top.things)}</b>, ${money(top.gold + top.things - next.gold - next.things)}
        more than ${next === mine ? 'you' : esc(next.name)}. ${week(fast) <= 0 ? '' : fast === top ? `${top === mine ? 'You' : 'They'} also made the most in the last 7 days: ${money(week(fast))}.`
    : `${esc(name(fast))} made the most in the last 7 days: ${money(week(fast))}.`}
        ${place > 0 ? `You're number ${place + 1}, ${money(behind)} behind ${esc(players[place - 1].name)}.` : ''}</p>
      <div class="seg rich-views" role="group" aria-label="How to compare">${Object.entries(RACE).map(([k, r]) => `<button type="button" data-view="${k}" aria-pressed="${k === rich.view}">${r.name}</button>`).join('')}</div>
      <p class="sub" id="race-note"></p>
      <div class="chart lab-chart" id="race"></div>
      <h2 class="lab-h">Everyone, the richest first</h2>
      <p class="sub">Click a player to see their journey.</p>
      <ol class="rich-list" id="rich-players">${wealthHead(true)}${players.map((p, n) => wealthRow(p, top.gold + top.things, { rank: n + 1, color: playerColor(p), pick: p.id, picked: p === who,
        name: `<button type="button" class="linkbtn name">${esc(p.name)}</button>${p === mine ? ' <span class="pill you">you</span>' : ''}`,
        sub: p.characters.slice(0, 4).map((c) => `${charName(c)}${c.level ? ` ${c.level}` : ''}`).join(', ') + (p.characters.length > 4 ? ` and ${p.characters.length - 4} more` : '') })).join('')}</ol></section>`;
  }
  html += `<section class="panel lab-body" id="rich-one"><h2 class="lab-h" id="rich-name"></h2><div id="rich-journey"><div class="empty">Loading…</div></div>
    ${players.length > 1 ? '' : `<p class="sub">${who === mine ? "So far it's only you" : `So far it's only ${esc(who.name)}`}. Friends who use the addon can join in too, each from their own Itemdex Sync.</p>`}</section>`;
  body.innerHTML = html;
  if (players.length > 1) {
    const race = () => {
      $$('.rich-views button', body).forEach((b) => b.setAttribute('aria-pressed', String(b.dataset.view === rich.view)));
      $('#race-note').textContent = RACE[rich.view].note;
      drawRace($('#race'), players, rich.view, mine ? mine.id : '');
    };
    $('.rich-views', body).addEventListener('click', (e) => { const b = e.target.closest('[data-view]'); if (b) { rich.view = b.dataset.view; race(); } });
    $('#rich-players').addEventListener('click', (e) => {
      const row = e.target.closest('[data-pick]');
      if (!row) return;
      rich.who = row.dataset.pick;
      history.replaceState(null, '', hashFor('rich', { who: rich.who }));
      $$('.rich-row.pickable', body).forEach((x) => x.classList.toggle('picked', x === row));
      loadJourney(players.find((p) => p.id === rich.who), true);
    });
    race();
  }
  loadJourney(who, false);
}

async function loadJourney(p, jump) {
  const seq = ++rich.seq;
  const you = p.id === myId();
  $('#rich-name').textContent = you ? 'Your journey' : `${ofThem(p.name)} journey`;
  const box = $('#rich-journey');
  box.classList.add('loading');
  let got;
  try { got = await api('journey', { id: p.id }); } catch (err) { got = null; if (box.isConnected && seq === rich.seq) box.innerHTML = `<div class="empty error">Couldn't load it: ${esc(err.message)}</div>`; }
  if (!box.isConnected || seq !== rich.seq) return;
  box.classList.remove('loading');
  if (!got) return;
  box.innerHTML = journeyHtml(got, you ? 'You' : got.name);
  drawJourney(box, got);
  if (jump) $('#rich-one').scrollIntoView({ behavior: 'smooth', block: 'start' });
}

// ------------------------------------------------------------------------------ itemdex

async function renderDex(params, seq) {
  const classes = await getClasses();
  if (stale(seq)) return;
  app.innerHTML = `
    <h1>All items</h1>
    <p class="lede"><span id="dex-lede">Every item, with the cheapest one listed now.</span> Click one to see how its price moved and who's asking what.</p>
    <form class="filters" id="dexform" autocomplete="off">
      ${textField('q', 'Name or item ID', params.q ?? '', 'wide')}
      ${selectField('class', 'Category', [['', 'All'], ...classes.map((c) => [c.id, `${c.name} (${fmtInt(c.n)})`])], params.class ?? '')}
      ${selectField('sort', 'Sort by', [['relevance', 'A to Z, listed ones first'], ['price', 'Dearest first'], ['ilvl', 'Item level'], ['id', 'Item ID']], params.sort ?? 'relevance')}
      <label class="field check"><input type="checkbox" name="listed" value="1"${params.listed === '1' ? ' checked' : ''}><span>Only what's listed now</span></label>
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
    $('#dex-lede').textContent = `${fmtInt(data.total)} ${data.total === 1 ? 'item' : 'items'}${fd.q ? ` with “${fd.q}” in the name` : ''}, with the cheapest one listed now.`;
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
  const detail = [it.subclass_name || it.class_name, it.item_level ? `item level ${it.item_level}` : ''].filter(Boolean).join(' · ');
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
    ? selectField('market', 'Auction house', markets.map((m, i) => [i, marketLabel(m)]), markets.indexOf(market))
    : `<div class="field"><span>Auction house</span><div style="padding:6px 0">${esc(market ? marketLabel(market) : '')}</div></div>`;
  app.innerHTML = `
    <div class="crumbs"><a href="#/dex">All items</a> / ${esc(title)}</div>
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
        <div class="field"><span>Show the last</span><div class="seg" role="group" aria-label="Chart range">${RANGES.map(([r, label]) => `<button type="button" data-range="${r}" aria-pressed="${r === range}">${label}</button>`).join('')}</div></div>
      </div>
      <p class="verdict" id="verdict"></p>
      <div id="tiles" class="tiles"></div>
      <div class="panel"><div class="chart" id="chart"></div>
        <details class="tableview"><summary>Show the chart as a table</summary><div id="table"></div></details></div>
      <div class="panel ways-panel" id="ways" hidden></div>
      <div class="two-col" style="margin-top:16px">
        <div class="panel"><div class="section-head"><h2>The cheapest ones now</h2><span class="sub" id="cutoff-note"></span></div><div id="ladder"></div></div>
        <div class="panel"><div class="section-head"><h2>When it was a deal</h2><span class="sub">in this time</span></div><div id="flagged"></div></div>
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
    renderWays(item, m, h);
    renderLadder(h);
    renderFlagged(h);
  } catch (err) {
    if (seq === marketSeq && chartEl.isConnected) chartEl.innerHTML = `<div class="empty error">${esc(err.message)}</div>`;
  } finally {
    if (seq === marketSeq) chartEl.classList.remove('loading');
  }
}

const SALE_HELP = 'Estimated from auctions that are gone (or smaller) at the next hourly snapshot. Cancels can look like sales.';
const HISTORY_HELP = 'Under it: how many hours of prices that rests on. The more, the surer.';

// How much there is to go on: hourly snapshots the item was listed in, as hours or days.
function historyText(seen) {
  const n = seen || 0;
  return n >= 48 ? `from ${(n / 24).toFixed(n >= 240 ? 0 : 1)} days of prices` : `from ${n} hours of prices`;
}

const UNPROVEN_HELP = 'Not sure yet: only one or two listed at a time, and none sold near this price this week. It may be a price nobody pays.';
const LEVELS_HELP = 'It has no usual price of its own that we trust, so this is a careful guess: three quarters of what the same suffix goes for a level down or a level up (the cheaper of the two), or less.';

// The usual price (the hourly prices' middle), and under it how much history it stands on. A price taken from the other
// listings, or from the levels around a green, says that instead; one that isn't proven yet says so, since no deals
// come from it.
function regularCell(r) {
  const other = r.normal && { listings: ['vs other listings', ''], levels: ['by the levels around it', LEVELS_HELP] }[r.ref_kind];
  if (other) return `${money(r.normal)}<div class="sub"${other[1] ? ` title="${esc(other[1])}"` : ''}>${other[0]}</div>`;
  const unproven = r.normal && r.proven === false;
  const sub = unproven ? 'unproven' : (r.seen ? historyText(r.seen) : '');
  const help = unproven ? UNPROVEN_HELP : r.seen ? `Listed in ${fmtInt(r.seen)} of the hours watched over the last two weeks` : '';
  return `${money(r.normal)}${sub ? `<div class="sub"${help ? ` title="${esc(help)}"` : ''}>${sub}</div>` : ''}`;
}

function soldText(perDay) {
  if (perDay === 0) return '0';
  return perDay < 10 ? perDay.toFixed(1) : fmtInt(Math.round(perDay));
}

// Sold per day, and under it the price they usually sold at (the middle one's).
function salesCell(r) {
  if (r.sold_day === null || r.sold_day === undefined) return '<span class="muted" title="Needs two snapshots an hour apart">–</span>';
  return `<span title="${fmtInt(r.sold7 || 0)} sold over the last 7 days (estimated)">${soldText(r.sold_day)}</span>`
    + `${r.sale_price ? `<div class="sub" title="What a typical one sold for this week">for ${money(r.sale_price)}</div>` : ''}`;
}

function salesTile(c) {
  if (c.sold_day === null || c.sold_day === undefined) {
    return tile('Sold a day', '<span class="muted">watching…</span>', 'needs two snapshots an hour apart', SALE_HELP);
  }
  return tile('Sold a day', soldText(c.sold_day), c.sale_price ? `a typical one for ${money(c.sale_price)}` : 'none seen sold this week', SALE_HELP);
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
  $('#verdict').innerHTML = verdictText(c, h);
  if (!c) {
    box.innerHTML = tile('Cheapest when last seen', money(m.min_price), esc(`not listed now · last seen ${ago(m.taken_at)}`)) + longTermTile(h, null);
    return;
  }
  const change = c.normal ? c.min_price / c.normal - 1 : null;
  const swing = c.spread ? Math.exp(c.spread) - 1 : null;
  box.innerHTML = [
    tile('Cheapest now', money(c.min_price), change === null ? '' : `<span class="${change < 0 ? 'down' : 'up'}">${pct(change)}</span> against the usual price`),
    tile('Usual price', c.normal ? money(c.normal) : '<span class="muted">not known yet</span>',
      !c.normal ? `needs ${h.min_samples} hours of prices`
        : `${historyText(c.samples)}${c.proven ? '' : ', but unproven'}`,
      c.normal && !c.proven ? UNPROVEN_HELP : 'What it normally goes for: the middle of its hourly prices over the last two weeks (each hour, the average of the cheapest 15% listed).'),
    salesTile(c),
    tile('Listed now', fmtInt(c.quantity), `in ${fmtInt(c.auctions)} ${c.auctions === 1 ? 'auction' : 'auctions'}`,
      `The cheapest 15% of them average ${moneyText(c.market)} each.${c.z === null ? '' : ` The cheapest is ${sigma(c.z)} from the usual price${swing ? `: one σ is about ${(swing * 100).toFixed(0)}% for this item` : ''}.`}`),
    longTermTile(h, c.min_price),
  ].join('');
}

// "Is it cheap?" as bars: the cheapest one now, and all that we can hold it against.
function renderWays(item, m, h) {
  const box = $('#ways');
  const c = h.current;
  const { usual, levels, others } = (c && c.ways) || {};
  box.hidden = !levels && !others;
  if (box.hidden) return;
  const text = (name, note = '') => `<div class="meta"><span class="name">${name}</span>${note ? `<div class="sub">${note}</div>` : ''}</div>`;
  const level = (side, way) => ({
    head: text(`<a href="${esc(itemHref({ item_id: side.item_id, variant_id: side.variant_id, source_id: m.source_id }))}">${esc(side.name)}</a>`, `level ${side.level}, the next one ${way}`),
    value: side.price, say: `${side.name}, level ${side.level}: ${moneyText(side.price)}`,
    tip: `<div class="t">${esc(side.name)}</div>goes for ${money(side.price)}<div class="sub">what a typical one sold for this week, or a little under its usual price if few sold</div>`,
  });
  const plain = (name, note, price, tip) => ({ head: text(name, note), value: price, say: `${name}: ${moneyText(price)}`, tip: esc(tip) });
  const rows = [
    { ...plain('The cheapest one now', levels ? `level ${item.required_level}` : '', c.min_price, `The cheapest one for sale: ${moneyText(c.min_price)}`), tone: 'mine' },
    usual && plain('Its usual price', usual.proven ? '' : 'unproven', usual.price, wayText('usual', usual)),
    levels && level(levels.below, 'down'), levels && level(levels.above, 'up'),
    others && plain(others.listed === 1 ? 'The other one for sale' : 'The others for sale', others.listed === 1 ? '' : 'about what the cheaper ones ask', others.price, wayText('others', others)),
  ].filter(Boolean).map((r) => ({ ...r, text: money(r.value) }));
  box.innerHTML = `<div class="section-head"><h2>Is it cheap?</h2><div class="ways" aria-label="Cheaper than">${wayChips(c.ways)}</div></div><div class="ways-bars"></div>`;
  barList($('.ways-bars', box), rows, { ranked: false });
}

// What the other ways to tell add to "it's far under its usual price".
function waysText({ levels, others }) {
  if (levels && levels.cheap) return ` It's also far under the same suffix a level down and a level up${others && others.cheap ? ' and under the others for sale: as sure as it gets' : ''}.`;
  if (levels) return ` But it isn't far under the same suffix (${money(levels.below.price)} at level ${levels.below.level}, ${money(levels.above.price)} at level ${levels.above.level}), so it's less sure.`;
  if (others) return others.cheap ? " It's also far under the others for sale." : ` But others for sale ask ${money(others.price)}, not much more.`;
  return '';
}

// The page's answer in a sentence or two: is now a good time to buy it, or to sell it?
function verdictText(c, h) {
  if (!c) return 'Nobody is selling it right now.';
  const sold = c.sold_day ? ` About ${soldText(c.sold_day)} sell a day${c.sale_price ? `, a typical one for ${money(c.sale_price)}` : ''}.` : c.sold_day === 0 ? ' None sold this week, as far as we can tell.' : '';
  const ways = c.ways || {};
  const around = !c.proven && ways.levels ? `the same suffix goes for ${money(ways.levels.below.price)} at level ${ways.levels.below.level} and ${money(ways.levels.above.price)} at level ${ways.levels.above.level}` : '';
  const own = c.normal ? 'Its own usual price is unproven: too few listed or sold to be sure.' : `It's too new to have a usual price: that takes ${h.min_samples} hours of prices.`;
  if (around && h.cutoff && c.min_price <= h.cutoff) return `<b class="down">Cheap right now:</b> ${around}. ${own}${sold}`;
  if (!c.normal) return `Too new to know its usual price: that takes ${h.min_samples} hours of prices.${around ? ` T${around.slice(1)}.` : ''}${sold}`;
  const x = c.min_price / c.normal - 1;
  const by = `${Math.abs(Math.round(x * 100))}%`;
  const now = x <= -0.25 ? `<b class="down">${c.proven ? 'Cheap' : 'Maybe cheap'} right now:</b> ${by} under its usual price.`
    : x < -0.05 ? `<b>A little cheap right now:</b> ${by} under its usual price.`
      : x <= 0.05 ? '<b>About its usual price right now.</b>'
        : x < 0.25 ? `<b>A little dear right now:</b> ${by} over its usual price.`
          : `<b class="up">Dear right now:</b> ${by} over its usual price. If you have one, it's a good moment to sell.`;
  const also = c.proven ? (x <= -0.25 ? waysText(ways) : '') : ` That usual price is unproven, though: too few listed or sold to be sure.${around ? ` T${around.slice(1)}.` : ''}`;
  return `${now}${also}${sold}`;
}

function renderTable(h) {
  const c = h.current;
  const lt = h.longterm;
  const notes = [
    c && c.normal ? `Usual price ${money(c.normal)}, where it normally sits (±2σ) ${money(c.normal * Math.exp(-2 * c.spread))} to ${money(c.normal * Math.exp(2 * c.spread))}.` : '',
    lt ? `Long-term average ${money(lt.price)} over ${fmtInt(lt.days)} ${lt.days === 1 ? 'day' : 'days'}.` : '',
  ].filter(Boolean).join(' ');
  const ref = notes ? `<div class="sub" style="padding:10px 16px">${notes}</div>` : '';
  const rows = [...h.points].reverse().map((p) => `<tr><td>${esc(p.daily ? `${fmtTime(p.t, false)} (daily average)` : fmtTime(p.t))}</td>`
    + `<td class="num">${money(p.min)}</td><td class="num">${money(p.market)}</td><td class="num">${fmtInt(p.qty)}</td></tr>`).join('');
  $('#table').innerHTML = rows
    ? `${ref}<div class="table-scroll"><table class="grid"><thead><tr><th>When</th><th class="num">Cheapest</th><th class="num">Cheapest 15%</th><th class="num">Listed</th></tr></thead><tbody>${rows}</tbody></table></div>`
    : '<div class="empty small">No data in this range.</div>';
}

function renderLadder(h) {
  $('#cutoff-note').innerHTML = h.cutoff ? `a deal at ${money(h.cutoff)} or less` : '';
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
  box.innerHTML = `<div class="table-scroll"><table class="grid"><thead><tr><th class="num">Price each</th><th class="num">How many</th><th class="num">Auctions</th><th></th></tr></thead><tbody>${rows}</tbody></table></div>`;
}

function renderFlagged(h) {
  const box = $('#flagged');
  if (!h.deals.length) {
    box.innerHTML = '<div class="empty small">Never in this time.</div>';
    return;
  }
  const rows = [...h.deals].reverse().map((d) => {
    const ref = d.normal || d.gap_ref;
    return `<tr><td>${esc(fmtTime(d.t))}</td><td class="num">${money(d.price)}</td><td class="num down">${ref ? pct(d.price / ref - 1) : '–'}</td>`
      + `<td class="num">${fmtInt(d.deal_qty)}</td></tr>`;
  }).join('');
  box.innerHTML = `<div class="table-scroll"><table class="grid"><thead><tr><th>When</th><th class="num">Price</th><th class="num">Off</th><th class="num">How many</th></tr></thead><tbody>${rows}</tbody></table></div>`;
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
    '<span><span class="key line" style="background:var(--series-1)"></span>Average of the cheapest 15%</span>',
    '<span><span class="key line" style="background:var(--series-2)"></span>The cheapest one</span>',
    deals.length ? '<span><span class="key dot" style="background:var(--series-3)"></span>Flagged deal</span>' : '',
    normal ? '<span><span class="key dash"></span>Usual price</span>' : '',
    normal ? '<span><span class="key band"></span>Where it normally sits</span>' : '',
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
    svgEl('text', { x: W - m.r + 8, y: y - 3 }, root).textContent = 'Usual';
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

// ------------------------------------------------------------------------------ best sellers

// What sells (lab.top, lab.sellers), one question at a time: each view answers its own in a sentence,
// then as bars, then as a table with every number.
const SELLER_VIEWS = [
  ['gold', 'Most gold', 'What do people spend the most gold on?'],
  ['units', 'Most sold', 'What do people buy the most of?'],
  ['suffix', 'Greens by suffix', 'Which suffixes sell?'],
  ['class', 'By category', 'Which parts of the auction house bring in the gold?'],
  ['chance', 'Surest to sell', 'What nearly always finds a buyer?'],
  ['never', 'Hardly ever sells', 'What hardly ever finds a buyer?'],
];
const GEAR_KINDS = [['cloth', 'Cloth'], ['leather', 'Leather'], ['mail', 'Mail'], ['plate', 'Plate'], ['cloak', 'Cloaks'],
  ['jewelry', 'Rings, necks, trinkets'], ['shield', 'Shields, off-hands'], ['one-hand', 'One-hand weapons'],
  ['two-hand', 'Two-hand weapons'], ['ranged', 'Ranged, wands']];  // the server's buying.GEAR_KINDS
const SUFFIX_BY = [['gold', 'Gold a day'], ['units', 'Sold a day'], ['price', 'Price each'], ['chance', 'How often it sells']];
const CLASS_BY = SUFFIX_BY.slice(0, 2);
const BARS_SHOWN = 25;  // how many to start with; the button under them shows the rest
const CHANCE_HELP = "Of its auctions that ended over the last two weeks while priced like the rest (within 10% of the usual price), the share that were bought. A stack bought a few at a time counts for the share of it that sold.";
const TO_SELL_HELP = 'Hours from going up to being bought, on average, for those we saw go up.';
let sellersState = null;

const sellersGo = (changes) => { location.hash = hashFor('sellers', { ...sellersState, ...changes }); };
const share = (x) => `${Math.round(x * 100)}%`;

async function renderSellers(params, seq) {
  const [status, classes] = await Promise.all([getStatus(), getClasses()]);
  if (stale(seq)) return;
  document.title = 'Best sellers · Itemdex';
  const view = SELLER_VIEWS.some(([k]) => k === params.view) ? params.view : 'gold';
  const measures = { suffix: SUFFIX_BY, class: CLASS_BY }[view];
  const st = {
    view, source: pickHouse(status, params.source),
    by: measures ? (measures.some(([k]) => k === params.by) ? params.by : 'gold') : '',
    class: ['suffix', 'class'].includes(view) ? '' : params.class || '',
    kind: view === 'suffix' && GEAR_KINDS.some(([k]) => k === params.kind) ? params.kind : '',
    suffix: view === 'suffix' ? params.suffix || '' : '',
  };
  sellersState = st;
  app.innerHTML = `
    <h1>Best sellers</h1>
    <p class="lede">What sells on the auction house, and what doesn't. Ranked by what sold over the last week, not by what's
      listed, so an item that sold out still counts. Blizzard doesn't publish sales, so these are estimates: what's gone from
      one hourly snapshot to the next.</p>
    <nav class="views" aria-label="Views">${SELLER_VIEWS.map(([k, label]) =>
      `<a href="${esc(hashFor('sellers', { view: k, source: st.source, class: ['suffix', 'class'].includes(k) ? '' : st.class }))}"${k === view ? ' aria-current="page"' : ''}>${label}</a>`).join('')}</nav>
    <div class="filters">
      <label class="field"><span>Auction house</span><select id="sellers-source">${houseOptions(status.sources, st.source)}</select></label>
      ${view === 'class' ? '' : view === 'suffix' ? selectField('kind', 'Kind of gear', [['', 'All kinds'], ...GEAR_KINDS], st.kind)
        : selectField('class', 'Category', [['', 'All'], ...classes.map((c) => [c.id, c.name])], st.class)}
      ${measures ? `<div class="field"><span>Rank by</span><div class="seg" role="group" aria-label="Rank by">${measures.map(([k, label]) =>
        `<button type="button" data-by="${k}" aria-pressed="${k === st.by}">${label}</button>`).join('')}</div></div>` : ''}
    </div>
    <div id="sellers-body"><div class="panel empty">Loading…</div></div>`;
  $('#sellers-source').addEventListener('change', (e) => sellersGo({ source: e.target.value }));
  $$('.filters select[name]').forEach((s) => s.addEventListener('change', () => sellersGo({ [s.name]: s.value })));
  $$('[data-by]').forEach((b) => b.addEventListener('click', () => sellersGo({ by: b.dataset.by })));
  const body = $('#sellers-body');
  if (!st.source) {
    body.innerHTML = `<div class="panel empty">${emptyDeals(status)}</div>`;
    return;
  }
  const draw = { gold: sellersByAmount, units: sellersByAmount, suffix: sellersBySuffix, class: sellersByClass,
    chance: sellersByChance, never: sellersNever }[view];
  await draw(body, st);
}

const NO_SALES = 'No sales seen on this auction house yet: they need two hourly snapshots.';
const viewQuestion = (st) => SELLER_VIEWS.find(([k]) => k === st.view)[2];
const sellerHref = (r, st) => `#/item/${r.item_id}?source=${st.source}${r.variant_id ? `&variant=${r.variant_id}` : ''}`;
const sellerHead = (r, st, sub) => `<div class="itemcell"${tipAttr(r)}>${icon(r.icon, r.quality, 28)}<div class="meta">
  <a class="name ${qClass(r.quality)}" href="${esc(sellerHref(r, st))}">${esc(r.name)}</a><div class="sub">${sub}</div></div></div>`;

// What kind of gear a piece is, in words: "Leather chest · level 35".
function gearText(r) {
  const what = /^(Cloth|Leather|Mail|Plate)$/.test(r.subclass_name || '') && r.slot && r.slot !== 'Cloak'
    ? `${r.subclass_name} ${r.slot.toLowerCase()}` : r.slot && !/hand|ranged/i.test(r.slot) ? r.slot : r.subclass_name || r.slot || '';
  return [what, r.required_level > 1 ? `level ${r.required_level}` : ''].filter(Boolean).join(' · ');
}

// How many are up now: none means it sold out (the best sellers count what sold, listed now or not).
const listedText = (n) => (n ? `${fmtInt(n)} listed now` : 'none listed now: sold out');

// Every number about a row, for the readout beside its bar.
function sellerTip(r) {
  const days = r.units_day && r.listed ? r.listed / r.units_day : null;
  return `<div class="t">${esc(r.name)}</div><b>${soldText(r.units_day)} sold a day</b>, for ${money(r.gold_day)}
    ${r.avg_price ? `<div class="sub">a typical one sells for ${money(r.avg_price)}</div>` : ''}
    <div class="sub">${listedText(r.listed)}${days === null ? '' : `, ${days < 1 ? 'under a day' : `${fmtInt(Math.round(days))} ${Math.round(days) === 1 ? 'day' : 'days'}`} of sales`}</div>
    ${r.chance === null || r.chance === undefined ? '' : `<div class="sub">${share(r.chance)} of its fairly priced auctions sell</div>`}
    ${r.hours_to_sell === null || r.hours_to_sell === undefined ? '' : `<div class="sub">about ${r.hours_to_sell} h to sell</div>`}`;
}

// How a row ranks by one measure: its bar's length, what's written at its end, and the same in plain text.
const MEASURES = {
  gold: [(r) => r.gold_day, (r) => `${money(r.gold_day)} a day`, (r) => `${moneyText(r.gold_day)} a day`],
  units: [(r) => r.units_day, (r) => `${soldText(r.units_day)} a day`, (r) => `${soldText(r.units_day)} a day`],
  price: [(r) => r.avg_price || 0, (r) => `${money(r.avg_price)} each`, (r) => `${moneyText(r.avg_price)} each`],
  chance: [(r) => r.chance || 0, (r) => `${share(r.chance || 0)} sell`, (r) => `${share(r.chance || 0)} sell`],
};

// A box with more on the row you point at, or reach with Tab: tips[n] for the part of it with data-n.
function rowTips(chart, tips) {
  const tip = $('.tooltip', chart);
  const show = (at) => {
    tip.innerHTML = tips[Number(at.dataset.n)];
    tip.hidden = false;
    const row = at.closest('li');
    tip.style.left = `${Math.min(at.offsetLeft + 24, chart.clientWidth - tip.offsetWidth)}px`;
    tip.style.top = `${row.offsetTop + row.offsetHeight - 4}px`;
  };
  chart.addEventListener('mouseover', (e) => { const at = e.target.closest('[data-n]'); if (at) show(at); else tip.hidden = true; });
  chart.addEventListener('mouseleave', () => { tip.hidden = true; });
  chart.addEventListener('focusin', (e) => { if (e.target.dataset.n) show(e.target); });
  chart.addEventListener('focusout', () => { tip.hidden = true; });
}

// Rows as bars, the longest first (dataviz: one hue, thin bars rounded at the data end, the value at the
// bar's end, a readout per bar on hover and focus). rows: [{head: its icon and name, value, text, say: the
// text for screen readers, tip, pick, tone: a class for its bar}]. onPick: a click on a row picks it; `picked` is the one
// picked. ranked: number them.
function barList(el, rows, { shown = BARS_SHOWN, picked = '', onPick = null, ranked = true } = {}) {
  const most = Math.max(...rows.map((r) => r.value), 1e-9);
  const line = (r, n) => `<li class="seller${onPick ? ' pickable' : ''}${picked && r.pick === picked ? ' picked' : ''}"${onPick ? ` data-pick="${esc(r.pick)}"` : ''}>
    ${ranked ? `<span class="sub num">${n + 1}</span>` : ''}${r.head}
    <div class="seller-bar" tabindex="0" data-n="${n}" aria-label="${esc(r.say)}"><span class="bar${r.tone ? ` ${r.tone}` : ''}" style="--w:${(r.value / most).toFixed(4)}"></span><span class="val">${r.text}</span></div></li>`;
  el.innerHTML = `<div class="seller-chart"><ol class="seller-list wide${ranked ? '' : ' plain'}">${rows.slice(0, shown).map(line).join('')}</ol><div class="tooltip" hidden></div></div>
    ${rows.length > shown ? `<button type="button" class="ghost more-bars">Show ${fmtInt(rows.length - shown)} more</button>` : ''}`;
  const chart = $('.seller-chart', el);
  rowTips(chart, rows.map((r) => r.tip));
  if (onPick) chart.addEventListener('click', (e) => { const row = e.target.closest('[data-pick]'); if (row) onPick(row.dataset.pick); });
  const more = $('.more-bars', el);
  if (more) {
    more.addEventListener('click', () => {
      $('.seller-list', el).insertAdjacentHTML('beforeend', rows.slice(shown).map((r, n) => line(r, n + shown)).join(''));
      more.remove();
    });
  }
}

const asBars = (rows, by, head, pick = null) => rows.map((r) => ({ head: head(r), value: MEASURES[by][0](r), text: MEASURES[by][1](r),
  say: `${r.name}: ${MEASURES[by][2](r)}`, tip: sellerTip(r), pick: pick ? pick(r) : '' }));

// The same rows with every number, folded away under the bars.
function sellerTable(rows, st, what) {
  const body = rows.map((r, n) => `<tr><td class="num sub">${n + 1}</td>
    <td>${r.item_id ? `<a class="name ${qClass(r.quality)}" href="${esc(sellerHref(r, st))}">${esc(r.name)}</a>` : `<b>${esc(r.name)}</b>`}</td>
    <td class="num">${money(r.gold_day)}</td><td class="num">${soldText(r.units_day)}</td><td class="num">${money(r.avg_price)}</td>
    <td class="num">${fmtInt(r.listed)}</td>
    <td class="num"${r.fair_ended ? ` title="of ${fmtInt(r.fair_ended)} that ended"` : ''}>${r.chance === null ? '<span class="muted">–</span>' : share(r.chance)}</td>
    <td class="num">${r.hours_to_sell === null ? '<span class="muted">–</span>' : `${r.hours_to_sell} h`}</td></tr>`).join('');
  return `<details class="tableview"><summary>Show as a table</summary><div class="table-scroll"><table class="grid compact"><thead><tr><th class="num">#</th><th>${what}</th>
    <th class="num">Gold a day</th><th class="num" title="${esc(SALE_HELP)}">Sold a day</th><th class="num" title="What a typical one sold for this week">Sells for</th>
    <th class="num">Listed now</th><th class="num" title="${esc(CHANCE_HELP)}">How often it sells</th><th class="num" title="${esc(TO_SELL_HELP)}">Time to sell</th></tr></thead>
    <tbody>${body}</tbody></table></div></details>`;
}

// Most gold, most sold: single items, a random suffix making each its own.
async function sellersByAmount(body, st) {
  const by = st.view;
  const { rows: all } = await api('lab/top', { source: st.source, class: st.class, group: 'item', by, limit: 100 });
  if (sellersState !== st) return;  // another view or house since
  const rows = all.filter((r) => MEASURES[by][0](r) > 0);
  if (!rows.length) { body.innerHTML = `<div class="panel empty">${NO_SALES}</div>`; return; }
  const [first] = rows;
  body.innerHTML = `<section class="panel lab-body"><h2 class="lab-h">${viewQuestion(st)}</h2>
    <p class="hist-finding">${by === 'gold'
      ? `<b>${esc(first.name)}: about ${money(first.gold_day)} a day.</b> ${soldText(first.units_day)} of them sell a day, a typical one for ${money(first.avg_price)}.`
      : `<b>${esc(first.name)}: about ${soldText(first.units_day)} a day.</b> At ${money(first.avg_price)} each, that's ${money(first.gold_day)} in all.`}</p>
    ${st.class && !['2', '4'].includes(st.class) ? '' : `<p class="note-line">Looking for greens? A <i>Gypsy Tunic of the Eagle</i> and one <i>of the Bear</i> count as two
      items here, so gear with a suffix hardly makes this list. It has a view of its own:
      <a href="${esc(hashFor('sellers', { view: 'suffix', source: st.source, by }))}">Greens by suffix</a>.</p>`}
    <div id="sellers-bars"></div>${sellerTable(rows, st, 'Item')}</section>
    ${by === 'units' ? '<section class="panel lab-body"><h2 class="lab-h">How much does a typical item sell?</h2><div id="sellers-spread"><div class="empty small">Loading…</div></div></section>' : ''}`;
  barList($('#sellers-bars'), asBars(rows, by, (r) => sellerHead(r, st, by === 'gold'
    ? `${soldText(r.units_day)} a day at ${money(r.avg_price)}` : `sells for ${money(r.avg_price)} · ${listedText(r.listed)}`)));
  if (by !== 'units') return;
  const spread = await api('lab/sellers', { source: st.source, class: st.class, by: 'units' });
  if (sellersState === st) drawSpread($('#sellers-spread'), spread);
}

// Greens by suffix: every suffix as a bar (a click picks one), then the items that carry it, then every
// suffix against every kind of gear.
async function sellersBySuffix(body, st) {
  const where = { source: st.source, kind: st.kind, by: st.by };
  const [{ rows }, { rows: [best] }] = await Promise.all([api('lab/top', { ...where, group: 'suffix', limit: 100 }),
    api('lab/top', { source: st.source, group: 'item', by: 'gold', limit: 1 })]);
  if (sellersState !== st) return;
  if (!rows.length) {
    body.innerHTML = `<div class="panel empty">${st.kind ? 'Nothing with a suffix has sold in this kind of gear yet.' : NO_SALES}</div>`;
    return;
  }
  const [first] = rows;
  const total = rows.reduce((t, r) => ({ units: t.units + r.units_day, gold: t.gold + r.gold_day }), { units: 0, gold: 0 });
  const stats = (r) => (r.stats && r.stats.length ? r.stats.join(' + ') : '');
  const lead = `<b>${esc(first.name)}</b>${stats(first) ? ` (${esc(stats(first))})` : ''}`;
  const kind = st.kind ? GEAR_KINDS.find(([k]) => k === st.kind)[1].toLowerCase() : '';
  const finding = {
    gold: `${lead} brings in the most, about ${money(first.gold_day)} a day.`,
    units: `${lead} sells the most, about ${soldText(first.units_day)} a day.`,
    price: `${lead} is worth the most: a typical one sells for ${money(first.avg_price)}.`,
    chance: `${lead} sells the most often: ${share(first.chance)} of its fairly priced auctions.`,
  }[st.by];
  const together = `Together, ${kind ? `${esc(kind)} with a suffix sell` : 'greens with a suffix sell'} about ${fmtInt(roughly(total.units))} a day for ${money(roughly(total.gold))}.`
    + (!st.kind && best && total.gold > best.gold_day ? ` No single item brings in as much: the top one, ${esc(best.name)}, makes about ${money(roughly(best.gold_day))}.` : '');
  body.innerHTML = `<section class="panel lab-body"><h2 class="lab-h">${viewQuestion(st)}</h2>
      <p class="hist-finding">${finding}</p><p class="sub">${together} Click a suffix to see which items carry it best.</p>
      <div id="suffix-bars"></div>${sellerTable(rows, st, 'Suffix')}</section>
    <section class="panel lab-body" id="suffix-items"></section>
    <details class="panel howto" id="suffix-map"><summary>Which suffix on which kind of gear? See them all at once</summary><div class="howto-body wide" id="lab-heat-box"></div></details>`;
  const pick = (name) => {
    st.suffix = st.suffix === name ? '' : name;
    history.replaceState(null, '', hashFor('sellers', st));
    $$('#suffix-bars [data-pick]').forEach((li) => li.classList.toggle('picked', li.dataset.pick === st.suffix));
    suffixItems(st, true);
  };
  barList($('#suffix-bars'), asBars(rows, st.by, (r) => `<div class="meta"><button type="button" class="linkbtn name">${esc(r.name)}</button>
    <div class="sub">${esc(stats(r))}${stats(r) ? ' · ' : ''}on ${fmtInt(r.items)} ${r.items === 1 ? 'item' : 'items'}</div></div>`, (r) => r.name),
  { shown: 15, picked: st.suffix, onPick: pick });
  $('#suffix-map').addEventListener('toggle', (e) => { if (e.target.open && !$('#lab-heat')) gearMap($('#lab-heat-box'), st.source); });
  await suffixItems(st);
}

async function suffixItems(st, jump = false) {
  const box = $('#suffix-items');
  const { suffix } = st;
  box.classList.add('loading');
  const { rows } = await api('lab/top', { source: st.source, kind: st.kind, by: st.by, group: 'item', suffix: suffix || '*', limit: 100 });
  if (sellersState !== st || st.suffix !== suffix || !box.isConnected) return;
  box.classList.remove('loading');
  const what = { gold: 'bring in the most gold', units: 'sell the most', price: 'are worth the most', chance: 'sell the most often' }[st.by];
  box.innerHTML = `<h2 class="lab-h">Which items${suffix ? ` ${esc(suffix)}` : ' with a suffix'} ${what}?</h2>
    ${suffix ? '<p><button type="button" class="ghost" id="suffix-all">Show every suffix again</button></p>' : ''}
    <div id="suffix-item-bars">${rows.length ? '' : `<div class="empty small">Too few have sold to say${st.by === 'price' || st.by === 'chance' ? ' yet: try Gold a day' : ''}.</div>`}</div>
    ${rows.length ? sellerTable(rows, st, 'Item') : ''}`;
  if (rows.length) {
    barList($('#suffix-item-bars'), asBars(rows, st.by, (r) => sellerHead(r, st, [esc(gearText(r)),
      st.by === 'price' ? `${soldText(r.units_day)} sold a day` : r.avg_price ? `sells for ${money(r.avg_price)}` : ''].filter(Boolean).join(' · '))),
    { shown: 15 });
  }
  const all = $('#suffix-all');
  if (all) {
    all.addEventListener('click', () => {
      st.suffix = '';
      history.replaceState(null, '', hashFor('sellers', st));
      $$('#suffix-bars .picked').forEach((li) => li.classList.remove('picked'));
      suffixItems(st);
    });
  }
  if (jump) box.scrollIntoView({ behavior: 'smooth', block: 'start' });
}

// By category, as the auction house has them: a click opens the category's own best sellers.
async function sellersByClass(body, st) {
  const { rows } = await api('lab/top', { source: st.source, group: 'class', by: st.by, limit: 40 });
  if (sellersState !== st) return;
  if (!rows.length) { body.innerHTML = `<div class="panel empty">${NO_SALES}</div>`; return; }
  const [first] = rows;
  const total = rows.reduce((t, r) => t + MEASURES[st.by][0](r), 0);
  body.innerHTML = `<section class="panel lab-body"><h2 class="lab-h">${st.by === 'gold' ? viewQuestion(st) : 'Which parts of the auction house sell the most?'}</h2>
    <p class="hist-finding"><b>${esc(first.name)}: ${share(MEASURES[st.by][0](first) / total)} of all the ${st.by === 'gold' ? 'gold spent' : 'units sold'}.</b> Click a category for its own best sellers.</p>
    <div id="sellers-bars"></div>${sellerTable(rows, st, 'Category')}</section>`;
  barList($('#sellers-bars'), asBars(rows, st.by, (r) => `<div class="meta"><button type="button" class="linkbtn name">${esc(r.name)}</button>
    <div class="sub">${fmtInt(r.items)} different ${r.items === 1 ? 'item' : 'items'} sold this week</div></div>`, (r) => String(r.id)),
  { onPick: (id) => sellersGo({ view: st.by, class: id, by: '' }) });
}

// Surest to sell: by the least its record makes likely, so 40 sold of 40 goes over 10 of 10.
async function sellersByChance(body, st) {
  const d = await api('lab/sellers', { source: st.source, class: st.class, by: 'chance', limit: 50 });
  if (sellersState !== st) return;
  if (!d.best.length) {
    body.innerHTML = `<div class="panel empty">No item here has had ${d.min_ended} auctions end at a normal price yet: this fills in as snapshots come in.</div>`;
    return;
  }
  const [first] = d.best;
  body.innerHTML = `<section class="panel lab-body"><h2 class="lab-h">${viewQuestion(st)}</h2>
      <p class="hist-finding"><b>${esc(first.name)}: ${fmtInt(first.sold)} of its last ${fmtInt(first.ended)} auctions sold.</b></p>
      <p class="sub">The bar: how often it sells at the very least, as far as its record can tell. The longer the record, the surer: 10 sold of 10
        says at least 86%, 40 of 40 at least 96%. Only auctions at a normal price count (within 10% of the usual one), over the last two weeks.</p>
      <div id="sellers-bars"></div></section>
    <section class="panel lab-body"><h2 class="lab-h">How often does a typical item sell?</h2><div id="sellers-spread"></div></section>`;
  barList($('#sellers-bars'), d.best.map((r) => ({ head: sellerHead(r, st, `sold ${fmtInt(r.sold)} of ${fmtInt(r.ended)} · ${r.price ? `usually ${money(r.price)}` : 'no price yet'} · ${r.listed ? `${fmtInt(r.listed)} listed now` : 'none listed now'}`),
    value: r.at_least, text: `at least ${share(r.at_least)}`, say: `${r.name}: at least ${share(r.at_least)} of its auctions sell`,
    tip: `<div class="t">${esc(r.name)}</div><b>${share(r.share)} of its auctions sell</b><div class="sub">${fmtInt(r.sold)} of ${fmtInt(r.ended)} over two weeks</div><div class="sub">${soldText(r.units_day)} sold a day</div>` })));
  drawSpread($('#sellers-spread'), d);
}

// Hardly ever sells: the surest failures, by the most its record leaves likely.
async function sellersNever(body, st) {
  const d = await api('lab/sellers', { source: st.source, class: st.class, by: 'chance', limit: 50 });
  if (sellersState !== st) return;
  if (!d.worst.length) {
    body.innerHTML = `<div class="panel empty">No item here has had ${d.min_ended} auctions end at a normal price yet: this fills in as snapshots come in.</div>`;
    return;
  }
  const [first] = d.worst;
  body.innerHTML = `<section class="panel lab-body"><h2 class="lab-h">${viewQuestion(st)}</h2>
    <p class="hist-finding"><b>${esc(first.name)}: ${fmtInt(first.ended)} auctions, ${first.sold ? `${fmtInt(first.sold)} sold` : 'none sold'}.</b>
      However cheap, don't buy these to resell.</p>
    <p class="sub">The bar: how many came back unsold over the last two weeks, though they asked a normal price (within 10% of the usual one).</p>
    <div id="sellers-bars"></div></section>`;
  barList($('#sellers-bars'), d.worst.map((r) => ({ head: sellerHead(r, st, `${r.price ? `usually ${money(r.price)} · ` : ''}${fmtInt(r.listed)} listed now`),
    value: r.ended - r.sold, text: `${fmtInt(r.ended - r.sold)} of ${fmtInt(r.ended)} unsold`, say: `${r.name}: ${fmtInt(r.ended - r.sold)} of ${fmtInt(r.ended)} auctions unsold`,
    tip: `<div class="t">${esc(r.name)}</div><b>${share(r.share)} of its auctions sell</b><div class="sub">${fmtInt(r.sold)} of ${fmtInt(r.ended)} over two weeks</div><div class="sub">${soldText(r.units_day)} sold a day</div>` })));
}

// How many items sell how much, or how often, as a histogram (lab.sellers).
function drawSpread(el, d) {
  const chance = d.by === 'chance';
  if (!d.items) { el.innerHTML = `<div class="empty small">${NO_SALES}</div>`; return; }
  const last = d.bins.length - 1;
  const finding = chance
    ? `<b>Half of all items sell at least ${share(d.median)} of the time.</b> Of ${fmtInt(d.items)}, ${fmtInt(d.bins[last].items)} sell nine times in ten or better,
      and ${fmtInt(d.bins[0].items)} less than once in ten.`
    : `<b>Half of all items sell ${d.median > 0 ? `at least ${soldText(d.median)} a day` : 'less than one a week'}.</b> Of the ${fmtInt(d.items)} listed now,
      ${fmtInt(d.bins[0].items)} sold none this week.`;
  const top = Math.max(...d.bins.map((b) => b.items));
  const part = (n) => (n && n / d.items < 0.01 ? 'under 1%' : share(n / d.items));
  const cols = d.bins.map((b, n) => `<div class="hist-col" tabindex="0" role="img" data-n="${n}"
      aria-label="${esc(`${b.label}: ${fmtInt(b.items)} ${b.items === 1 ? 'item' : 'items'}, ${part(b.items)}`)}"><div class="hist-plot"><span class="hist-n">${fmtInt(b.items)}</span>
      ${b.items ? `<span class="hist-bar" style="--h:${(b.items / top).toFixed(4)}"></span>` : ''}</div><span class="hist-x">${esc(b.label)}</span></div>`).join('');
  el.innerHTML = `<p class="hist-finding">${finding}</p>
    <div class="hist" style="--cols:${d.bins.length}">${cols}</div>
    <p class="sub hist-axis">${chance ? 'How often it sells' : 'Units sold a day'} · each bar: how many items</p>
    <details class="tableview"><summary>Show as a table</summary><div class="table-scroll"><table class="grid compact"><thead><tr>
      <th>${chance ? 'How often it sells' : 'Sold a day'}</th><th class="num">Items</th><th class="num">Share of items</th></tr></thead><tbody>
      ${d.bins.map((b) => `<tr><td>${esc(b.label)}</td><td class="num">${fmtInt(b.items)}</td><td class="num">${part(b.items)}</td></tr>`).join('')}
      </tbody></table></div></details>`;
  const tip = document.createElement('div');
  tip.className = 'tooltip';
  tip.hidden = true;
  $('.hist', el).append(tip);
  $$('.hist-col', el).forEach((col) => {
    const show = () => {
      const b = d.bins[Number(col.dataset.n)];
      tip.innerHTML = `<div class="t">${esc(chance ? `sells ${b.label} of the time` : b.label === 'none' ? 'none sold this week' : `${b.label} sold a day`)}</div>
        <b>${fmtInt(b.items)} ${b.items === 1 ? 'item' : 'items'}</b> <span class="sub">${part(b.items)} of them</span>`;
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

// ------------------------------------------------------------------------------ when to sell, how to price

// A market page: its question as the title, the house and category to pick, and a panel to fill.
async function marketPage(params, seq, { path, title, lede, draw }) {
  const [status, classes] = await Promise.all([getStatus(), getClasses()]);
  if (stale(seq)) return;
  document.title = `${title} · Itemdex`;
  const st = { source: pickHouse(status, params.source), class: params.class || '' };
  app.innerHTML = `
    <h1>${title}</h1>
    <p class="lede">${lede}</p>
    <div class="filters">
      <label class="field"><span>Auction house</span><select id="market-source">${houseOptions(status.sources, st.source)}</select></label>
      ${selectField('class', 'Category', [['', 'All'], ...classes.map((c) => [c.id, c.name])], st.class)}
    </div>
    <div id="market-body"><div class="panel empty">Loading…</div></div>`;
  const go = (changes) => { location.hash = hashFor(path, { ...st, ...changes }); };
  $('#market-source').addEventListener('change', (e) => go({ source: e.target.value }));
  $('.filters select[name="class"]').addEventListener('change', (e) => go({ class: e.target.value }));
  const body = $('#market-body');
  if (!st.source) body.innerHTML = `<div class="panel empty">${emptyDeals(status)}</div>`;
  else await draw(body, st, seq);
}

const renderWhen = (params, seq) => marketPage(params, seq, { path: 'when', title: 'When to sell', draw: drawWhen,
  lede: "Whether the time of day matters: for the odds, the price and the listing fee. All times are yours." });

async function drawWhen(body, st, seq) {
  const data = await api('lab/hours', st);
  if (stale(seq)) return;
  const byHour = Object.fromEntries(data.hours.map((r) => [r.hour, r]));
  const order = hoursInLocalOrder();
  const sold = order.map((h) => {
    const r = byHour[h];
    return { label: localHour(h), value: r.units,
      tip: `<div class="t">${esc(localHour(h))} to ${esc(localHour((h + 1) % 24))}</div>`
        + (r.units === null ? 'not watched yet' : `${fmtInt(Math.round(r.units))} sold an hour · ${moneyText(r.gold)}<div class="sub">over ${fmtInt(r.watched)} ${r.watched === 1 ? 'hour' : 'hours'} watched</div>`) };
  });
  const listed = order.map((h) => {
    const r = byHour[h];
    return { label: localHour(h), value: r.fair_share === null ? null : r.fair_share * 100,
      tip: `<div class="t">Posted ${esc(localHour(h))} to ${esc(localHour((h + 1) % 24))}</div>`
        + (r.fair_ended ? `${share(r.fair_share)} of ${fmtInt(r.fair_ended)} sold${r.fair_hours !== null ? `, after ${r.fair_hours} h on average` : ''}` : 'none ended yet') };
  });
  const by = (rows, key) => rows.filter((h) => byHour[h][key] !== null).sort((a, b) => byHour[b][key] - byHour[a][key]);
  const busy = by(order, 'units');
  const odds = by(order.filter((h) => byHour[h].fair_ended >= 100), 'fair_share');
  const [best, worst] = [odds[0], odds[odds.length - 1]];
  const spread = odds.length ? byHour[best].fair_share - byHour[worst].fair_share : 0;
  const days = Math.max(1, Math.round(data.watched_hours / 24));
  const timed = (data.categories || []).filter((c) => c.swing >= TIMED).sort((x, y) => y.swing - x.swing);
  const mine = data.prices && data.prices.swing >= TIMED ? data.prices : null;
  const at = (h) => esc(localHour(h));
  const pct = (x) => `${Math.round(x * 100)}%`;
  const worth = mine ? `<b>Around ${at(mine.high)}, if you can.</b> These cost about ${pct(mine.swing)} more then than around ${at(mine.low)}, when they're cheapest.`
    : `<b>Whenever you're there.</b> ${odds.length ? `The best hour beats the worst by only ${Math.round(spread * 100)} points: ${share(byHour[worst].fair_share)} to
      ${share(byHour[best].fair_share)} sell.` : ''}`;
  body.innerHTML = `
    <section class="panel lab-body"><h2 class="lab-h">What time should you sell?</h2>
      <p class="hist-finding">${worth}</p>
      ${timed.map((c) => `<p><b>Worth timing: ${c.id === 0 ? 'potions, elixirs, flasks and food' : esc(c.name.toLowerCase())}.</b> They cost about ${pct(c.swing)} more
        around ${at(c.high)} than around ${at(c.low)}, so keep those for then.</p>`).join('')}
      <p class="sub">Don't wait for a better hour with anything else: a thing that isn't listed can't sell. The listing fee is no reason to either. It's lost only on what
        doesn't sell, and that hardly changes with the hour. How long you list for changes it a lot: 24 hours cost three times as much as 8.</p></section>
    <section class="panel lab-body"><h2 class="lab-h">When do people buy?</h2>
      ${busy.length ? `<p class="hist-finding"><b>Mostly around ${at(busy[0])}: about ${fmtInt(roughly(byHour[busy[0]].units))} things an hour.</b> The quietest hour
        is ${at(busy[busy.length - 1])}, with about ${fmtInt(roughly(byHour[busy[busy.length - 1]].units))}. But sellers come at the same hours, so each thing's odds stay about the same.</p>` : ''}
      <div class="chart lab-chart" id="lab-sold"></div>
      <p class="sub">Things bought an hour, by the hour of day: the average of the ${fmtInt(data.watched_hours)} hours watched so far.</p></section>
    <section class="panel lab-body"><h2 class="lab-h">Does the hour you list change the odds?</h2>
      ${!odds.length ? '' : spread < 0.12
        ? `<p class="hist-finding"><b>Not much: ${share(byHour[worst].fair_share)} to ${share(byHour[best].fair_share)} sell, whatever the hour.</b></p>`
        : `<p class="hist-finding"><b>Yes: listed around ${at(best)}, ${share(byHour[best].fair_share)} sell. Around ${at(worst)}, ${share(byHour[worst].fair_share)}.</b></p>`}
      <div class="chart lab-chart" id="lab-listed"></div>
      <p class="sub">Of the auctions listed in each hour at a normal price (within 10% of the usual one), how many sold. ${data.listed_days
        ? `Counted over ${fmtInt(data.listed_days)} whole ${data.listed_days === 1 ? 'day' : 'days'}: the more, the surer.`
        : "Counted up to now, which flatters the last hours: what sells ends sooner than what doesn't. After three days it counts whole days instead."}</p></section>
    ${data.prices ? `<section class="panel lab-body"><h2 class="lab-h">Do prices change over the day?</h2>
      <p class="hist-finding"><b>${data.prices.swing >= TIMED ? `Yes, by about ${pct(data.prices.swing)}` : `Hardly: about ${pct(data.prices.swing)}`}.</b>
        Highest around ${at(data.prices.high)}, lowest around ${at(data.prices.low)}.</p>
      ${dayLine(order.map((h) => [localHour(h), data.prices.hours[h]]))}
      <p class="sub">The ${fmtInt(data.prices.items)} best sellers ${st.class ? 'of this category' : 'of all'}, hour by hour over the last week, each against its own price that day.</p></section>` : ''}
    ${data.categories && data.categories.length ? `<section class="panel lab-body"><h2 class="lab-h">Which kinds of things change price over the day?</h2><div id="lab-swings"></div></section>` : ''}`;
  barChart($('#lab-sold'), sold, { format: (v) => fmtInt(Math.round(v)), label: 'Things bought an hour, by hour of day', unit: 'Bought an hour' });
  barChart($('#lab-listed'), listed, { format: (v) => `${Math.round(v)}%`, max: 100, label: 'Share sold by the hour listed', unit: 'Sold' });
  if (data.prices) dayHover(body, order.map((h) => [localHour(h), data.prices.hours[h]]));
  if ($('#lab-swings')) {
    barList($('#lab-swings'), [...data.categories].sort((x, y) => y.swing - x.swing).map((c) => ({ value: c.swing, text: `${pct(c.swing)} dearer`, tip: `<div class="t">${esc(c.name)}</div>${fmtInt(c.items)} best sellers`,
      head: `<div class="itemcell"><div class="meta"><a class="name" href="${esc(hashFor('when', { source: st.source, class: c.id }))}">${esc(c.name)}</a><div class="sub">highest around ${at(c.high)}, lowest around ${at(c.low)}</div></div></div>`,
      say: `${c.name}: ${pct(c.swing)} dearer around ${localHour(c.high)} than around ${localHour(c.low)}` })));
  }
}

const TIMED = 0.06;  // prices that change this much over the day are worth a thought

// A price over the day, against its own average that day: a line from this hour's start, midnight to midnight.
function dayLine(points) {
  const w = 600; const h = 120; const v = points.map(([, y]) => y); const lo = Math.min(...v, 0.98); const hi = Math.max(...v, 1.02);
  const y = (x) => 8 + ((hi - x) / (hi - lo)) * (h - 16);
  const xy = v.map((x, i) => `${((i / (v.length - 1)) * w).toFixed(1)},${y(x).toFixed(1)}`).join(' ');
  return `<svg class="gold-line day-line" viewBox="0 0 ${w} ${h}" preserveAspectRatio="none" role="img" aria-label="Price by hour, against the day's average: ${esc(points.map(([l, x]) => `${l} ${x >= 1 ? '+' : '−'}${Math.abs(Math.round((x - 1) * 100))}%`).join(', '))}">
      <line x1="0" x2="${w}" y1="${y(1).toFixed(1)}" y2="${y(1).toFixed(1)}"/><polyline points="${xy}"/></svg>
    <div class="sub gold-ends"><span>${esc(points[0][0])}</span><span>${esc(points[6][0])}</span><span>${esc(points[12][0])}</span><span>${esc(points[18][0])}</span><span>${esc(points[23][0])}</span></div>
    <div class="sub day-at">The dashed line is the day's average. Point at the line for an hour's price.</div>`;
}

function dayHover(el, points) {
  const svg = $('.day-line', el); const at = $('.day-at', el); const rest = at.textContent;
  svg.addEventListener('mousemove', (e) => {
    const box = svg.getBoundingClientRect();
    const [label, x] = points[Math.max(0, Math.min(points.length - 1, Math.round(((e.clientX - box.left) / box.width) * (points.length - 1))))];
    const d = Math.round((x - 1) * 1000) / 10;
    at.textContent = `Around ${label}: ${d === 0 ? 'the average' : `${Math.abs(d)}% ${d > 0 ? 'over' : 'under'} the day's average`}`;
  });
  svg.addEventListener('mouseleave', () => { at.textContent = rest; });
}

const renderPricing = (params, seq) => marketPage(params, seq, { path: 'pricing', title: 'How to price', draw: drawPricing,
  lede: 'How the price you ask changes the odds that it sells, against what the item usually goes for.' });

// Price levels (sales.PRICE_EDGES) in words, against the usual price.
const PRICE_WORDS = ['20%+ under', '10–20% under', 'up to 10% under', 'up to 10% over', '10–25% over', '25–50% over', '50–100% over', 'double or more'];
const PRICE_BRIEF = ['−20%', '−10%', '−0%', '+0%', '+10%', '+25%', '+50%', '×2'];  // where each level starts, for a phone

async function drawPricing(body, st, seq) {
  const data = await api('lab/sellthrough', st);
  if (stale(seq)) return;
  const words = (n) => PRICE_WORDS[n] || data.buckets[n].label;
  const bars = data.buckets.map((b, n) => ({ label: words(n), short: PRICE_BRIEF[n] || '', value: b.share === null ? null : b.share * 100,
    tip: `<div class="t">Priced ${esc(words(n))} its usual price</div>`.replace('double or more its', 'double its').replace('its usual price', 'the usual price')
      + (b.ended ? `${share(b.share)} of ${fmtInt(b.ended)} auctions sold${b.hours !== null ? `<div class="sub">after ${b.hours} h on average</div>` : ''}` : 'none ended yet') }));
  const at = (n) => (data.buckets[n] && data.buckets[n].share !== null ? data.buckets[n].share : null);
  const finding = [2, 4, 7].every((n) => at(n) !== null)
    ? `<p class="hist-finding"><b>Just under the usual price, ${share(at(2))} of auctions sell. 10 to 25% over it, ${share(at(4))}. At double, ${share(at(7))}.</b>
      Cheaper than that hardly helps: at 20% or more under, ${share(at(0))} sell.</p>` : '';
  body.innerHTML = `
    <section class="panel lab-body"><h2 class="lab-h">What should you ask?</h2>${finding}
      <div class="chart lab-chart" id="lab-price"></div>
      <p class="sub">Every auction that ended (bought, ran out or taken down), by its price against the item's usual price: how many were bought.
        ${fmtInt(data.ended)} of them over ${fmtInt(data.days)} ${data.days === 1 ? 'day' : 'days'} so far.</p></section>`;
  barChart($('#lab-price'), bars, { format: (v) => `${Math.round(v)}%`, max: 100, label: 'Share sold by price', unit: 'Sold' });
}

// ------------------------------------------------------------------------------ the Lab

// Our trading experiment: the strategies, a plan to run, and a log of what we tried. The documents are
// Markdown files in /static/lab/ with headings of their own.
// ---- Corner a suffix: experiment E6 in the playbook, apart from everything else. The website picks a shelf (one suffix, one
// armor type, ten levels: corner.py), Itemdex Sync puts it in the game's folder and says when cheaper ones came in, and on the
// addon's Corner tab you buy what's under its usual price and put it up for double. What we expect was written down on 23
// December 2026, before the first one, from replays of five days of real prices: of what goes up at each asking price,
// how many sell, and what a corner makes on what it paid. After `enough` corners we say whether it works: from `works` on.
const CORNER = { made: 0.5, works: 0.25, enough: 3, asks: [
  { name: 'Double the usual price', short: 'double', sold: 0.38 },
  { name: 'Half more: it came back once', short: 'half more', sold: 0.41 },
  { name: 'The usual price, from then on', short: 'the usual price', sold: 0.48 },
] };
const cornerAsk = (n) => CORNER.asks[Math.min(n, CORNER.asks.length - 1)];
// shown, at: the shelf under the bars, and when it was given; picked: you clicked it; mine: which of your own corners is shown
const cornerPage = { source: '', data: null, by: 'makes', picked: '', shown: '', at: null, mine: 0, seq: 0 };
const myCorners = () => Object.values(bags.chars || {}).flatMap((c) => c.corners || []).sort((a, b) => b.t - a.t);

// A corner's books, kept as the addon does (corner.Books in Itemdex.lua): what it paid, the deposits it lost and what came back
// after the auction house's cut. Then how each asking price did (`tries`), every green it bought with where that is now, and
// each time gold went out or came in (`moves`: [when, how much, what]).
function cornerBooks(chars, k) {
  const b = { spent: 0, lost: 0, back: 0, n: 0, sold: 0, up: 0, ended: 0, moves: [], auctions: [], tries: CORNER.asks.map(() => ({ over: 0, sold: 0 })) };
  const greens = new Map();
  const green = (key, link) => {
    if (!greens.has(key)) greens.set(key, { key, name: (parseItemLink(link) || {}).name || k.names[key] || key, n: 0, paid: 0, sold: 0, got: 0, lost: 0, back: 0, up: 0, ended: 0, says: [] });
    return greens.get(key);
  };
  for (const x of k.buys) {
    const g = green(x.key, x.link);
    g.n += 1;
    g.paid += x.each;
    b.n += 1;
    b.spent += x.each;
    b.moves.push([x.t, -x.each, `bought ${g.name}`]);
  }
  for (const a of Object.values(chars).flatMap(settled).filter((x) => Number(x.corner) === k.at).sort((x, y) => x.t - y.t)) {
    const g = green(a.key, a.link);
    const n = Number(a.sold) || 0;
    const ask = a.try ? cornerAsk(a.try - 1).short : 'from the Sell tab';
    if (n > 0) {
      const got = Number(a.got) || 0;
      const at = Math.min(Number(a.soldAt) || a.ends, a.ends);
      b.back += got; b.sold += n; g.got += got; g.sold += n;
      b.moves.push([at, got, `sold ${g.name}`]);
      g.says.push(`Sold for ${money(a.each)}<div class="sub">${ask} · after ${spanText(Math.max(0, at - a.t))}</div>`);
    } else if (a.expired || a.canceled) {
      const lost = Number(a.deposit) || 0;
      b.lost += lost; g.lost += lost; g.back += a.expired ? 1 : 0;
      b.moves.push([Number(a.canceled) || a.ends, -lost, `${g.name} came back: its deposit is gone`]);
    } else {
      const over = a.ends * 1000 < Date.now();
      b[over ? 'ended' : 'up'] += 1; g[over ? 'ended' : 'up'] += 1;
      g.says.push(over ? 'Its time is up<div class="sub">look in your mailbox in the game</div>'
        : `Up for ${money(a.each)}<div class="sub">${ask} · ${spanText(a.ends - Date.now() / 1000)} left</div>`);
    }
    if (a.try && a.counts) {
      const x = b.tries[Math.min(a.try, CORNER.asks.length) - 1];
      x.over += 1;
      x.sold += a.share;
    }
    b.auctions.push(a);
  }
  b.greens = [...greens.values()];
  for (const g of b.greens) {
    g.left = Math.max(0, g.n - g.sold - g.up - g.ended);
    if (g.left) {
      g.says.push(`${g.left > 1 ? `${fmtInt(g.left)} ` : ''}${g.back ? `Came back ${g.back === 1 ? 'once' : `${fmtInt(g.back)} times`}` : 'Not up yet'}<div class="sub">${
        k.over ? "on the Sell tab: the corner's over" : `next: ${cornerAsk(g.back).short}`}</div>`);
    }
  }
  b.left = b.greens.reduce((n, g) => n + g.left, 0);
  b.moves.sort((x, y) => x[0] - y[0]);
  b.paid = b.spent + b.lost;
  b.made = b.back - b.paid;
  return b;
}

// How one corner stands, in a sentence and what to add to it.
function cornerSays(k, b) {
  const more = b.up + b.ended + b.left;
  const rest = more ? `${fmtInt(more)} ${more === 1 ? 'is' : 'are'} still to sell.` : '';
  if (k.over) return [b.made >= 0 ? `It made ${money(b.made)}: ${partOf(b.made, b.paid)} on what it paid.` : `It lost ${money(-b.made)} of the ${money(b.paid)} it paid.`, rest && `${rest} They're on your Sell tab, and what they bring still counts here.`];
  if (!b.sold) return [`${fmtInt(b.n)} bought for ${money(b.spent)}, none sold yet.`, b.up ? 'At double the usual price that can take a day or two.' : 'Get them out of your mailbox, and put them up on the Corner tab.'];
  if (b.made >= 0) return [`All its gold is back, and ${money(b.made)} on top.`, rest];
  return [`${fmtInt(b.sold)} of ${fmtInt(b.n)} sold, and ${money(b.back)} of the ${money(b.paid)} it paid ${b.back ? 'is' : 'are'} back.`, rest];
}

// Does cornering work? What the ones that are over made together.
function cornerVerdict(chars, list) {
  const done = list.filter((k) => k.over).map((k) => cornerBooks(chars, k));
  if (!done.length) return '';
  const made = done.reduce((n, b) => n + b.made, 0);
  const paid = done.reduce((n, b) => n + b.paid, 0);
  const all = done.length === 1 ? 'One is over' : `${fmtInt(done.length)} are over, and together`;
  const it = `${all}${done.length === 1 ? ', and it' : ' they'} ${made >= 0 ? `made ${money(made)}` : `lost ${money(-made)}`} on ${money(paid)} (${made < 0 ? '−' : '+'}${partOf(Math.abs(made), paid)}; we expected +${share(CORNER.made)}).`;
  if (done.length < CORNER.enough) return `<b>Does it work? Too early to say.</b> ${it} One corner is mostly luck: after ${CORNER.enough} we know more.`;
  return made >= CORNER.works * paid ? `<b>It works.</b> ${it}` : made < 0 ? `<b>It doesn't work.</b> ${it} The gold is better off in Fast money.` : `<b>It makes a little.</b> ${it} Fast money makes more for the same clicks.`;
}

// Everything in plain text, for the Copy button: no character names.
function cornerText(chars, list) {
  const when = (t) => `${new Date(t * 1000).toISOString().slice(0, 16)}Z`;
  const out = [`Itemdex experiment E6 (corner a suffix), saved ${when(Math.max(...Object.values(chars).map((c) => c.t || 0)))}, ${list.length} so far`,
    `In the game a search for the suffix's name ${list[0].search ? 'finds things' : "hasn't found anything yet"}`];
  for (const k of list) {
    const b = cornerBooks(chars, k);
    out.push('', `${k.name} (${k.key}), prices of ${when(k.at)}: began ${when(k.t)}, ${k.over ? `over ${when(k.over)}` : 'still on'}`,
      `Bought ${b.n} for ${moneyText(b.spent)}, lost deposits ${moneyText(b.lost)}, sold ${b.sold} for ${moneyText(b.back)} after the cut: ${b.made < 0 && !k.over ? `${moneyText(-b.made)} still in it` : `${gainText(b.made)}, ${b.made < 0 ? '−' : ''}${partOf(Math.abs(b.made), b.paid)} on what it paid`} (expected ${share(CORNER.made)} in the end). Up ${b.up}, ended with the mail not read ${b.ended}, not up ${b.left}`,
      ...CORNER.asks.map((ask, n) => `- ${ask.name}: ${partOf(b.tries[n].sold, b.tries[n].over)} of ${b.tries[n].over} sold (expected ${share(ask.sold)})`),
      '', 'bought: hours in | paid | usual | name', ...k.buys.map((x) => [((x.t - k.t) / 3600).toFixed(1), x.each, k.usual[x.key] || '-', (parseItemLink(x.link) || {}).name || k.names[x.key] || x.key].join(' | ')),
      '', 'put up: hours in | try | price | usual | others up | cheapest | hours | deposit | result | after h | name',
      ...b.auctions.map((a) => [((a.t - k.t) / 3600).toFixed(1), a.try || 'Sell tab', a.each, k.usual[a.key] || '-', a.up ?? '-', a.low || '-', a.hours, a.deposit || 0,
        a.share ? 'sold' : a.canceled ? 'canceled' : a.expired ? 'back' : a.over ? 'mail not read' : 'up', a.share && a.soldAt ? Math.max(0, (a.soldAt - a.t) / 3600).toFixed(1) : '-', a.name].join(' | ')));
  }
  return out.join('\n');
}

// The gold that went into a corner and came back, over time. Under the line at 0 that much is still in it, over it is what
// it made. It goes in steps, as nothing happens in between.
function drawCornerGold(el, moves, end) {
  el._draw = () => drawCornerGold(el, moves, end);  // again when the window changes
  const steps = [];  // [when, how it stands, what happened]: what's within ten minutes is one
  let sum = 0;
  for (const [t, much, what] of moves) {
    sum += much;
    const last = steps[steps.length - 1];
    if (last && t - last[0] < 600) { last[1] = sum; last[2].push(what); } else steps.push([t, sum, [what]]);
  }
  const t0 = steps[0][0];
  const low = Math.min(...steps.map((s) => s[1]));
  const f = timeFrame(el, { t0, t1: Math.max(end, steps[steps.length - 1][0]), lo: Math.min(low * 1.08, -100), hi: Math.max(...steps.map((s) => s[1] * 1.1), -low * 0.12), text: goldAxis, right: 88,
    label: `Gold in and out of this corner: ${moneyText(sum)} so far, ${moneyText(low)} at the lowest.` });
  const x = (t) => f.x(t).toFixed(1);
  const y = (v) => f.y(v).toFixed(1);
  const line = `M${x(t0)},${y(0)}${steps.map(([t, v]) => `H${x(t)}V${y(v)}`).join('')}H${x(f.t1)}`;
  svgEl('path', { d: `${line}V${y(0)}Z`, fill: 'var(--liquid)', 'fill-opacity': 0.18 }, f.svg);
  svgEl('path', { d: line, fill: 'none', stroke: 'var(--liquid)', 'stroke-width': 2, 'stroke-linejoin': 'round' }, f.svg);
  if (f.wide) {
    const at = Math.min(f.H - f.m.b - 14, Math.max(20, f.y(sum)));
    svgEl('text', { x: f.W - f.m.r + 10, y: at - 3 }, f.svg).textContent = sum < 0 ? 'Still in it' : 'Made';
    svgEl('text', { x: f.W - f.m.r + 10, y: at + 12, class: 'strong' }, f.svg).textContent = moneyText(Math.abs(sum));
  }
  el.replaceChildren(f.svg);
  timeHover(el, f, [...steps.map((s) => s[0]), f.t1], (t) => [[pointAt(steps, t)[1], 'var(--liquid)']], (t) => {
    const [then, v, what] = pointAt(steps, t);
    return `<div class="t">${esc(fmtTime(t))}</div><div class="row"><b>${esc(moneyText(Math.abs(v)))}</b><span>${v < 0 ? 'in it' : 'made'}</span></div>${
      then === t ? what.slice(0, 5).map((w) => `<div class="t">${esc(w)}</div>`).join('') + (what.length > 5 ? `<div class="t">and ${fmtInt(what.length - 5)} more</div>` : '') : ''}`;
  });
}

// ---- the page
async function labCorner(box, st, seq) {
  lastBags();
  bags.saved = 0;
  Object.assign(cornerPage, { source: st.source, data: null, picked: '', shown: '', at: null, mine: 0 });
  box.innerHTML = `<section class="panel lab-body" id="corner-on"></section><div id="corner-mine"></div>
    <section class="panel lab-body" id="corner-best"><h2 class="lab-h">Which suffix looks best right now?</h2><div id="corner-rows"><div class="empty">Loading…</div></div></section>
    <section class="panel lab-body" id="corner-shelf" hidden></section>
    <section class="panel lab-body"><details class="fold"><summary>The exact rule, and what we expect</summary>${CORNER_RULE}</details></section>`;
  drawCornerOn();
  drawCornerMine();
  sync.state = 'off';
  connectSync(false, syncCorner);
  while (!stale(seq)) {
    cornerPage.data = await api('lab/corner', { source: st.source });
    if (stale(seq)) return;
    drawCornerBest();
    if (!cornerPage.data.working || cornerPage.data.rows.length) return;
    await sleep(4000);  // the first one to ask waits for the search: half a minute or so
  }
}

const CORNER_RULE = `<p class="sub">This is experiment E6 of the <a href="#/lab?tab=playbook&amp;at=E6">playbook</a>, with gold, prices and books of its own: your buy list, the prices
  on your Sell tab and the experiment that's running there (E5) stay as they are.</p>
  <ul class="sub"><li><b>What:</b> greens of one suffix, one armor type and ten levels, every slot: what one kind of player looks through.</li>
  <li><b>Which:</b> 5 or more of them are up under their usual price, 10g can buy them all, and a corner begun two days ago would have made gold. The best ones go first, and two players get different ones.</li>
  <li><b>Buy:</b> everything under its usual price, the furthest under first, for 48 hours from your first buy. It never buys with more than 10g (listing fees come on top): when something sells, it buys on.</li>
  <li><b>Sell:</b> for 24 hours at double the usual price. What comes back unsold goes up for half more than usual, and after that for the usual price. If somebody asks less than that, yours goes 1 copper under theirs, but never under the usual price.</li>
  <li><b>Usual price:</b> what greens like it really sold for in the last four days, as of the day you got it, so your own sales can't push it up.</li>
  <li><b>Over:</b> when it buys no more and all is sold, or after 5 days. What's left goes to your Sell tab.</li></ul>
  <p class="sub"><b>What we expect,</b> written down before the first one: about half more than it pays. Looking in twice a day, that's 10g or a little more made in four days, with some 70 clicks. Four times a day it's about 3g more, and
  once an hour all day about 11g more, for as many more clicks. Of what goes up at double 38% sell, at half more 41%, at the usual price
  48%. That's from replays of only five days, and even of the best ones about 1 in 8 lost gold. Fast money makes about twice as much per click. After three corners we decide: a quarter more than it paid, or better, and it stays.</p>`;

// Is it on? With Itemdex Sync connected, a button; and how it works.
function drawCornerOn() {
  const box = $('#corner-on');
  if (!box) return;
  const its = sync.state === 'on' ? sync.st.corner : null;
  const last = myCorners()[0];
  const on = its && its.on;
  const begun = last && !last.over && (!its || !its.key || Number(its.at) === last.at);
  const until = begun && last.t + last.hours * 3600;
  const next = its && its.key && !(last && last.over && Number(its.at) === last.at);  // that one isn't over: the next one takes a minute
  let say;
  let button = '';
  if (its) {
    button = `<button type="button" class="${on ? 'ghost' : 'primary'}" id="corner-switch">${on ? 'Switch it off' : 'Switch it on'}</button>`;
    if (!on) say = begun ? '<b>It\'s off.</b> It buys nothing new, and sells what it has left.' : '<b>It\'s off.</b> Switch it on, and Itemdex Sync picks the best suffix for you and puts its list in the game.';
    else if (begun) say = `<b>It's on: ${esc(last.name)}.</b> ${until * 1000 > Date.now() ? `It buys until ${esc(fmtTime(until))}.` : "It buys no more, and sells what's left. The next one comes when it's done."}`;
    else if (next) say = `<b>It's on, and ready to buy: ${esc(its.name || 'one moment')}.</b> In the game, click <b>Refresh</b> in the Itemdex window, then open the <b>Corner</b> tab.`;
    else if (sync.st.got && sync.st.got.corner && sync.st.got.corner.none) say = "<b>It's on,</b> but no suffix is worth it right now. It looks again every hour, and tells you.";
    else say = "<b>It's on.</b> It's looking for the best one. That takes a minute, and then it tells you.";
  } else if (sync.state === 'on') {
    say = 'Itemdex Sync on this PC is still an older one. It brings itself up to date within the hour, and then you can switch this on here.';
  } else {
    say = sync.state === 'lost' || sync.error === 'denied' ? syncTrouble()
      : '<b>To switch it on:</b> open <a href="#/addon">Itemdex Sync</a>, click <b>Options</b> and tick <b>Corner a suffix</b>. Or connect this page to it, and do it here.';
    button = '<button type="button" class="ghost" id="corner-connect">Connect</button>';
  }
  const steps = `<ol class="corner-steps">
      <li><b>Get your suffix.</b> Itemdex Sync picks one, puts its list in the game and pops up when it's ready. It has 10g of its own, and never buys with more than that.</li>
      <li><b>Buy.</b> At the auction house, open the <b>Corner</b> tab in the Itemdex window. One click buys one. Leave it open: it looks for new ones every minute, and you hear it when a cheap one comes in.</li>
      <li><b>Sell.</b> Empty your mailbox, and open the same tab again: one click puts one up, for double. What comes back unsold goes up for less.</li>
      <li><b>Camp it for two days.</b> Look in twice a day or more: more often makes more, as its 10g buys again sooner. While you're away, Itemdex Sync looks every hour and pops up when cheaper ones came in.</li></ol>`;
  const open = $('.fold', box) ? $('.fold', box).open : false;
  box.innerHTML = `<h2 class="lab-h">Is it on?</h2><div class="sync-line"><span class="dot${on ? ' on' : ''}"></span><span>${say}</span>${button}</div><div class="sub up" id="corner-error"></div>
    ${last ? `<details class="fold"${open ? ' open' : ''}><summary>How it works</summary>${steps}</details>` : `<h3>How it works</h3>${steps}`}`;
  const connect = $('#corner-connect', box);
  if (connect) connect.addEventListener('click', () => { connect.disabled = true; connectSync(true, syncCorner); });
  const flip = $('#corner-switch', box);
  if (flip) {
    flip.addEventListener('click', async () => {
      flip.disabled = true;
      try {
        sync.st = await (await askSync('/corner', { on: !on })).json();
        drawCornerOn();
      } catch (err) {
        flip.disabled = false;
        $('#corner-error', box).textContent = `Itemdex Sync didn't take it: ${err.message}`;
      }
    });
  }
}

// Something changed at Itemdex Sync: another shelf, or the game has saved.
async function syncCorner() {
  drawCornerOn();
  if (cornerPage.data) drawCornerBest();
  const { st } = sync;
  if (!st || !st.saved || st.saved === bags.saved) return;
  bags.saved = st.saved;
  try { keepBags(await (await askSync('/saved')).text()); } catch { return; }  // what was there stays
  drawCornerOn();
  drawCornerMine();
}

// Your corners, from the addon's saved file: the newest, or the one you pick, and whether it works.
async function drawCornerMine() {
  const box = $('#corner-mine');
  if (!box) return;
  const list = myCorners();
  const k = list.find((x) => x.at === cornerPage.mine) || list[0];
  if (!k) {
    box.innerHTML = '';
    return;
  }
  const { chars } = bags;
  const b = cornerBooks(chars, k);
  const [answer, more] = cornerSays(k, b);
  const verdict = cornerVerdict(chars, list);
  const others = list.length < 2 ? '' : `<div class="table-scroll"><table class="grid compact"><thead><tr><th>Your corners</th><th>Began</th><th class="num">Paid</th><th class="num">Came back</th><th class="num">Made</th></tr></thead><tbody>${
    list.map((x) => { const y = cornerBooks(chars, x); return `<tr${x === k ? ' class="picked"' : ''}><td><button type="button" class="linkbtn" data-mine="${x.at}">${esc(x.name)}</button></td><td>${esc(fmtTime(x.t, false))}</td>
      <td class="num">${money(y.paid)}</td><td class="num">${money(y.back)}</td><td class="num">${x.over ? gain(y.made) : '<span class="muted">still on</span>'}</td></tr>`; }).join('')}</tbody></table></div>`;
  const tries = CORNER.asks.map((ask, n) => {
    const x = b.tries[n];
    const got = x.over ? x.sold / x.over : 0;
    return `<div class="trial-row" title="${esc(`${ask.name}: ${x.over ? `${partOf(x.sold, x.over)} of ${fmtInt(x.over)} sold` : 'none ended yet'}, expected ${share(ask.sold)}.`)}"><span>${ask.name}</span>
      <span class="trial-track">${x.over ? `<span class="bar" style="--w:${got.toFixed(3)}"></span>` : ''}<span class="aim" style="--x:${ask.sold}"></span></span>
      <span>${x.over ? `<b>${partOf(x.sold, x.over)}</b> <span class="muted">of ${fmtInt(x.over)}</span>` : '<span class="muted">none yet</span>'}</span></div>`;
  }).join('');
  box.innerHTML = `<section class="panel lab-body trial"><h2 class="lab-h">Your corner: ${esc(k.name)}</h2>
    <p class="hist-finding"><b>${answer}</b> ${more}</p>
    <div class="tiles">${tile('Paid', money(b.paid), `for ${fmtInt(b.n)} ${b.n === 1 ? 'green' : 'greens'}${b.lost ? `, ${money(b.lost)} of it for lost deposits` : ''}`)}
      ${tile('Came back', money(b.back), `for ${fmtInt(b.sold)} sold, after the auction house's cut`)}
      ${b.made < 0 && !k.over ? tile('Still in it', money(-b.made), -b.made > k.purse ? `its ${money(k.purse)}, and lost deposits` : `of its ${money(k.purse)}`) : tile(b.made < 0 ? 'Lost' : 'Made', gain(b.made), `we expected ${share(CORNER.made)} on what it paid`)}
      ${tile('Not sold yet', fmtInt(b.up + b.ended + b.left), `${fmtInt(b.up)} up for sale, ${fmtInt(b.ended + b.left)} in your bags or mailbox`)}</div>
    <h3>Its gold over time</h3><p class="sub">Under 0, that much is still in it. Over 0, that much it made.</p><div class="chart lab-chart" id="corner-gold"></div>
    <h3>Which price sells?</h3><div class="trial-rows">${SOLD_KEY}${tries}</div>
    <h3>What it bought</h3><div id="corner-greens"></div>
    ${verdict ? `<p class="hist-finding">${verdict}</p>` : ''}${others}
    <div class="addon-get"><button type="button" class="primary" id="corner-copy">Copy results</button><span class="sub" id="trial-said">Paste them in our chat when it's over, or when something looks wrong.</span></div></section>`;
  drawCornerGold($('#corner-gold', box), b.moves, k.over || Math.max(...Object.values(chars).map((c) => c.t || 0)));
  drawCornerGreens(k, b, {});
  $('#corner-copy', box).addEventListener('click', () => copyResults(cornerText(chars, list)));
  $$('[data-mine]', box).forEach((button) => button.addEventListener('click', () => { cornerPage.mine = Number(button.dataset.mine); drawCornerMine(); }));
  const seq = renderSeq;
  try {  // their icons, levels and pages
    const shelf = await api('lab/corner', { source: cornerPage.source, key: k.key, at: k.at });
    if (!stale(seq) && box.contains($('#corner-greens'))) drawCornerGreens(k, b, Object.fromEntries(shelf.items.map((i) => [`${i.item}:${i.bonus}`, i])));
  } catch { /* their names are there */ }
}

function drawCornerGreens(k, b, items) {
  const el = $('#corner-greens');
  if (!el) return;
  const rows = [...b.greens].sort((x, y) => (x.sold >= x.n) - (y.sold >= y.n) || (y.got - y.paid) - (x.got - x.paid)).map((g) => {
    const it = items[g.key];
    const made = g.sold ? gain(g.got - g.lost - (g.paid / g.n) * g.sold) : g.lost ? gain(-g.lost) : '<span class="muted">–</span>';
    return `<tr><td>${cornerGreen(it || { name: g.name, whole: true }, k.name.split(',')[0])}</td><td class="num">${money(g.paid)}${g.n > 1 ? `<div class="sub">for ${fmtInt(g.n)}</div>` : ''}</td>
      <td class="num">${money(k.usual[g.key])}</td><td>${g.says.map((s) => `<div>${s}</div>`).join('')}</td><td class="num">${made}</td></tr>`;
  }).join('');
  el.innerHTML = `<div class="table-scroll"><table class="grid held"><thead><tr><th>Green</th><th class="num">You paid</th><th class="num" title="What one like it usually sells for, on the day you got this corner">Usual price</th>
    <th title="As of the last time the game saved">Where it is</th><th class="num" title="After the cut and lost deposits">Made</th></tr></thead><tbody>${rows}</tbody></table></div>`;
}

// A green on a shelf: its icon, name and what it is.
function cornerGreen(i, suffix, sub = '') {
  if (!i.vid) return `<div class="itemcell"><div class="meta"><span class="name q-uncommon">${esc(i.whole ? i.name : `${i.name} ${suffix}`)}</span></div></div>`;
  const ref = { item_id: i.item, variant_id: i.vid };
  return `<div class="itemcell"${tipAttr(ref)}>${icon(i.icon, 'uncommon', 30)}<div class="meta"><a class="name q-uncommon" href="${esc(itemHref({ ...ref, source_id: cornerPage.source }))}">${esc(`${i.name} ${suffix}`)}</a>
    <div class="sub">${esc(`${i.slot[0]}${i.slot.slice(1).toLowerCase()} · level ${i.level}`)}${sub}</div></div></div>`;
}

// The shelves that look best, as bars: what we'd expect of one, what it costs, or how many cheap ones are on it.
const CORNER_BY = {
  makes: ['What it should make', (r) => `about ${money(r.makes)}`, 'Three quarters of what replays on real prices promise: when we checked, that came true. It\'s for four days, with 10g.'],
  cost: ['What the cheap ones cost', (r) => money(r.cost), 'Everything on it that\'s up under its usual price right now. More comes in over the two days.'],
  up: ['How many are cheap', (r) => `${fmtInt(r.up)} of them`, 'Listed under their usual price right now.'],
};
const cornerSplit = (name) => { const [suffix, ...rest] = name.split(', '); return [suffix, rest.join(', ')]; };

function drawCornerBest() {
  const box = $('#corner-rows');
  if (!box) return;
  const { data, by } = cornerPage;
  const its = sync.state === 'on' && String(sync.st.house) === String(cornerPage.source) ? sync.st.corner : null;
  const yours = (its && its.on && its.key) || '';
  if (!data.rows.length) {
    box.innerHTML = data.working ? '<div class="empty">Looking through every suffix, armor type and level. The first time, that takes half a minute…</div>'
      : '<div class="empty">None is worth it right now: too few cheap ones are up. It looks again every hour.</div>';
  } else {
    const best = data.rows[0];
    box.innerHTML = `<p class="hist-finding"><b>${esc(best.name)}.</b> ${fmtInt(best.up)} of them are up for less than they usually sell for, ${money(best.cost)} for all. We'd expect about ${money(best.makes)} from it, in four days.</p>
      <div class="lab-controls"><div class="seg" role="group" aria-label="Show">${Object.entries(CORNER_BY).map(([key, [label]]) => `<button type="button" data-by="${key}" aria-pressed="${key === by}">${label}</button>`).join('')}</div></div>
      <p class="sub">${CORNER_BY[by][2]} Click one to see what's on it.</p>
      <div id="corner-bars"></div>
      ${tableView(['Suffix', 'Cheap ones up', 'For all of them', 'We expect', 'Begun two days ago: bought', 'paid', 'sold', 'made'], data.rows.map((r) => [esc(r.name), fmtInt(r.up), money(r.cost), money(r.makes), fmtInt(r.bought), money(r.spent), fmtInt(Math.round(r.sold)), gain(r.was)]))}
      <p class="sub">From the ${esc(clock(data.taken))} prices.</p>`;
    const rows = [...data.rows].sort((x, y) => y[by] - x[by]).map((r) => {
      const [suffix, rest] = cornerSplit(r.name);
      return { value: Math.max(0, r[by]), text: CORNER_BY[by][1](r), pick: r.key, say: `${r.name}: ${fmtInt(r.up)} cheap ones for ${moneyText(r.cost)}, should make about ${moneyText(r.makes)}`,
        head: `<div class="meta"><button type="button" class="linkbtn name">${esc(suffix)}</button>${r.key === yours ? ' <span class="pill you">yours</span>' : ''}<div class="sub">${esc(rest)}</div></div>`,
        tip: `<div class="t">${esc(r.name)}</div><div class="row"><b>${fmtInt(r.up)}</b><span>cheap ones up now, ${esc(moneyText(r.cost))} for all</span></div>
          <div class="row"><b>${esc(moneyText(r.makes))}</b><span>is what we'd expect it to make</span></div><div class="t">Begun two days ago, on paper: ${fmtInt(r.bought)} bought for ${esc(moneyText(r.spent))}, ${fmtInt(Math.round(r.sold))} sold, ${esc(gainText(r.was))}</div>` };
    });
    const draw = () => barList($('#corner-bars'), rows, { shown: 10, picked: cornerPage.shown, onPick: (key) => { cornerPage.picked = key; showCornerShelf(key, key === yours ? its.at : null, true); } });
    draw();
    $$('[data-by]', box).forEach((button) => button.addEventListener('click', () => { cornerPage.by = button.dataset.by; drawCornerBest(); }));
  }
  const key = cornerPage.picked || yours || (data.rows[0] && data.rows[0].key);
  const at = key === yours ? its.at : null;
  if (key && (key !== cornerPage.shown || at !== cornerPage.at)) showCornerShelf(key, at);
}

// What's on a shelf: every green, and what's up of it, as dots on a line from 0 to three times what it usually sells for.
async function showCornerShelf(key, at, scroll = false) {
  const box = $('#corner-shelf');
  const seq = ++cornerPage.seq;
  const page = renderSeq;
  Object.assign(cornerPage, { shown: key, at });
  $$('#corner-bars [data-pick]').forEach((row) => row.classList.toggle('picked', row.dataset.pick === key));
  let d;
  try { d = await api('lab/corner', { source: cornerPage.source, key, at: at || undefined }); } catch { return; }
  if (stale(page) || seq !== cornerPage.seq || !box) return;
  const [suffix, rest] = cornerSplit(d.name);
  const most = 3;
  const low = (i) => i.up.filter((p) => p < i.usual);
  const items = [...d.items].sort((x, y) => low(y).length - low(x).length || y.up.length - x.up.length || x.usual - y.usual);
  const none = items.filter((i) => !i.up.length).length;
  const row = (i, n) => {
    const cheap = low(i);
    const text = cheap.length ? `<b>${fmtInt(cheap.length)}</b> cheap, from ${money(cheap[0])}` : i.up.length ? `<span class="muted">${fmtInt(i.up.length)} up, from ${money(i.up[0])}</span>` : '<span class="muted">none up</span>';
    const dots = [...i.up].reverse().map((p) => `<i class="${p < i.usual ? 'cheap' : ''}" style="--x:${Math.min(1, p / i.usual / most).toFixed(4)}"></i>`).join('');
    return `<li class="strip-row"${n >= 12 ? ' hidden' : ''}>${cornerGreen(i, suffix, ` · usually ${money(i.usual)}`)}
      <span class="strip" tabindex="0" data-n="${n}" aria-label="${esc(`${i.name}: usually ${moneyText(i.usual)}, up now for ${i.up.map((p) => moneyText(p)).join(', ') || 'nothing'}`)}">${dots}</span><span class="strip-says">${text}</span></li>`;
  };
  box.hidden = !items.length;
  box.innerHTML = `<h2 class="lab-h">What's on it: ${esc(suffix)}, ${esc(rest)}</h2>
    <p class="hist-finding"><b>${d.up ? `${fmtInt(d.up)} are up for less than they usually sell for,</b> ${money(d.cost)} for all.` : 'Nothing on it is cheap right now.</b>'} It's ${fmtInt(d.items.length)} greens in all${none ? `, and nobody sells ${fmtInt(none)} of them` : ''}.</p>
    <div class="legend"><span><span class="key dot" style="background:var(--series-2)"></span>Cheap: it buys these</span><span><span class="key dot" style="background:var(--player-rest)"></span>Dearer than usual</span></div>
    <div class="seller-chart strips"><div class="strip-row strip-head sub" aria-hidden="true"><span></span><span class="strip-scale"><span style="--x:${1 / most}">usual price</span><span style="--x:${2 / most}">double: what we ask</span><span class="end">3 times or more</span></span><span></span></div>
      <ol class="strip-list">${items.map(row).join('')}</ol><div class="tooltip" hidden></div></div>
    ${items.length > 12 ? `<button type="button" class="ghost more-bars" id="corner-all">Show all ${fmtInt(items.length)}</button>` : ''}
    ${tableView(['Green', 'Level', 'Usual price', 'We ask', 'Up now'], items.map((i) => [esc(`${i.name} ${suffix}`), fmtInt(i.level), money(i.usual), money(2 * i.usual), i.up.map((p) => money(p)).join(', ') || '–']))}`;
  rowTips($('.seller-chart', box), items.map((i) => `<div class="t">${esc(`${i.name} ${suffix}`)}</div><div class="row"><b>${esc(moneyText(i.usual))}</b><span>is what one usually sells for</span></div>
    <div class="row"><b>${esc(moneyText(2 * i.usual))}</b><span>is what we'd ask first</span></div><div class="t">${i.up.length ? `Up now: ${esc(i.up.slice(0, 8).map((p) => moneyText(p)).join(', '))}${i.up.length > 8 ? ' and more' : ''}` : 'Nobody sells one right now'}</div>`));
  const all = $('#corner-all', box);
  if (all) all.addEventListener('click', () => { $$('.strip-row[hidden]', box).forEach((li) => { li.hidden = false; }); all.remove(); });
  if (scroll) box.scrollIntoView({ behavior: 'smooth', block: 'nearest' });
}

const LAB_PAGES = {
  playbook: null,
  flips: ['Gap flips', 'A few cheap ones under a big pile of dearer ones: buy the cheap ones, and post them just under the pile.'],
  corner: ['Corner a suffix', 'Buy every cheap green of one suffix, then put them all up for double. An experiment, with 10g of its own.'],
  journal: null,
  guide: null,
};
// pages that used to be Lab tabs: their old addresses still work
const LAB_MOVED = {
  top: (p) => ['sellers', { view: p.chart === 'chance' ? 'chance' : p.by === 'gold' ? 'gold' : 'units', source: p.source, class: p.class }],
  demand: (p) => ['sellers', { view: 'suffix', source: p.source }],
  timing: (p) => ['when', { source: p.source, class: p.class }],
  price: (p) => ['pricing', { source: p.source, class: p.class }],
};
const labTab = (tab) => (Object.hasOwn(LAB_PAGES, tab || '') ? tab : 'playbook');
let labState = null;

async function renderLab(params, seq) {
  if (Object.hasOwn(LAB_MOVED, params.tab || '')) {
    location.replace(hashFor(...LAB_MOVED[params.tab](params)));
    return undefined;
  }
  const status = await getStatus();
  if (stale(seq)) return undefined;
  const st = { tab: labTab(params.tab), source: pickHouse(status, params.source) };
  labState = st;
  const page = LAB_PAGES[st.tab];
  document.title = `${page ? page[0] : st.tab[0].toUpperCase() + st.tab.slice(1)} · Itemdex`;
  if (!page) {
    app.innerHTML = '<div class="panel lab-body" id="lab-body"><div class="empty">Loading…</div></div>';
    return labDoc($('#lab-body'), st.tab, params.at);
  }
  app.innerHTML = `
    <h1>${esc(page[0])}</h1>
    <p class="lede">${esc(page[1])}</p>
    <div class="filters">
      <label class="field"><span>Auction house</span><select id="lab-source">${houseOptions(status.sources, st.source)}</select></label>
    </div>
    <div${st.tab === 'corner' ? '' : ' class="panel lab-body"'} id="lab-body"><div class="empty">Loading…</div></div>`;
  $('#lab-source').addEventListener('change', (e) => { location.hash = hashFor('lab', { ...st, source: e.target.value }); });
  const body = $('#lab-body');
  if (!st.source) {
    body.innerHTML = `<div class="empty">${emptyDeals(status)}</div>`;
    return undefined;
  }
  return st.tab === 'corner' ? labCorner(body, st, seq) : labFlips(body, st);
}

async function labDoc(box, name, at) {  // at: the heading to open at, by its first word, like "E5"
  const res = await fetch(`/static/lab/${name}.md?v=${Date.now()}`, { cache: 'no-store' });  // always the latest edit
  if (!res.ok) {
    box.innerHTML = `<div class="empty">${name === 'playbook' ? 'The playbook is being written.' : 'Nothing here yet.'}</div>`;
    return;
  }
  box.innerHTML = `<article class="prose lab-doc">${markdown(await res.text())}</article>`;
  const heading = at && [...box.querySelectorAll('h2, h3, h4')].find((h) => h.textContent.startsWith(at) && !/\w/.test(h.textContent[at.length] || ''));
  if (!heading) return;
  measureBar();  // the text just made the page scroll, which can wrap the menu above it
  heading.scrollIntoView({ block: 'start' });
}

// Which random-suffix gear sells: suffix by kind of gear, as a heatmap (dataviz: magnitude on a grid,
// one hue from dark to light on the dark surface, 2px gaps, a hover and focus readout per cell, a
// table view). Too few ended auctions to say: an empty cell, not a color.
const DEMAND_METRICS = [['share', 'How often it sells'], ['units', 'Sold a day']];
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

// The map under Greens by suffix: its two readings switch in place.
async function gearMap(box, source) {
  box.innerHTML = '<div class="empty small">Loading…</div>';
  const data = await api('lab/demand', { source });
  if (!box.isConnected) return;
  const draw = (metric) => {
    box.innerHTML = `<p>Each row is a suffix, each column a kind of gear: the lighter the box, the better it sells. Hover a box for its
        numbers. At the bottom, gear without a suffix, by quality.</p>
      <div class="lab-controls"><div class="seg">${DEMAND_METRICS.map(([k, label]) =>
        `<button type="button" data-metric="${k}" aria-pressed="${k === metric}">${label}</button>`).join('')}</div></div>
      <div class="heat-wrap" id="lab-heat"></div>`;
    $$('[data-metric]', box).forEach((b) => b.addEventListener('click', () => draw(b.dataset.metric)));
    heatmap($('#lab-heat', box), data, metric);
  };
  draw('share');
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
      + `<div class="sub">${soldText(c.units_day)} sold a day · ${listedText(c.listed)} · ${fmtInt(c.items)} ${c.items === 1 ? 'item' : 'items'}</div>`;
  };
  const firstPlain = rows.find((r) => r.group === 'quality');
  const cells = rows.map((r) => `${r === firstPlain ? `<div class="hgroup" style="grid-column: 1 / -1">Gear without a random
      suffix: the item is just the item. By quality.</div>` : ''}<div class="hl" title="${esc(`${soldText(r.units_day)} sold a day in all`)}">${esc(r.suffix)}</div>${kinds.map((k) => {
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
    <p>Goods like cloth and ore often have a few cheap ones listed under a big pile at one price. Tick what you like, and the addon buys
      the cheap ones and posts them just under the pile. Every price is each.</p>
    <details class="fold"><summary>The exact rule</summary><p class="sub">This is experiment E1 of the <a href="#/lab?tab=playbook">playbook</a>. The pile's price is where a fifth
      of all units are listed. Buy at most at that × 0.95 ÷ 1.12, which leaves room for the ${Math.round(data.cut * 100)}% cut and a 12% profit. The addon checks the
      live auction house before each purchase, and posts 1c under the cheapest seller, never above the pile and never under what you paid.</p></details>
    <div class="lab-controls flip-controls">
      <label class="field"><span>Spend at most (gold)</span><input type="number" id="flip-budget" min="0" step="any" value="${FLIP_BUDGET}"></label>
      <div class="sub" id="flip-total"></div>
      <button type="button" class="primary" id="flip-send" hidden title="Itemdex Sync puts it in the game's folder, in place of the hourly basket, and keeps its prices fresh">Send this plan to the game</button>
      <button type="button" class="primary" id="flip-download">Download plan for the addon</button>
    </div>
    <div class="sub" id="flip-error"></div>
    <div id="flip-list"></div>`;
  $('#flip-budget').addEventListener('input', drawFlips);
  $('#flip-download').addEventListener('click', downloadFlips);
  $('#flip-send').addEventListener('click', (e) => {
    const { source, ...plan } = flipOrder();
    sendSync('/list', { house: Number(source), ...plan }, e.target, $('#flip-error'));
  });
  drawFlips();
  sync.state = 'off';
  connectSync(false, () => {  // Itemdex Sync running, and this browser connected to it before
    $('#flip-send').hidden = sync.state !== 'on';
    $('#flip-download').className = sync.state === 'on' ? 'ghost' : 'primary';
  });
}

// The plan as the addon's file wants it: what to buy, and where to post each.
function flipOrder() {
  const plan = flipPlan().filter((r) => r.take > 0);
  return { source: flips.source, budget: Number(toCopper($('#flip-budget').value) || 0),
    items: plan.map((r) => ({ variant_id: r.variant_id, max: r.buy_at, units: r.take })),
    targets: plan.map((r) => ({ variant_id: r.variant_id, price: r.cap, floor: r.floor,
      note: 'E1 gap flip: 1c under the cheapest, at most the wall' })) };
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
  $('#flip-download').disabled = $('#flip-send').disabled = !planned.length;
  const list = $('#flip-list');
  if (!rows.length) {
    list.innerHTML = '<div class="empty">Nothing here has cheap ones under a pile right now. Look again in an hour.</div>';
    return;
  }
  list.innerHTML = `<div class="table-scroll"><table class="grid"><thead><tr><th></th><th>Item</th>
    <th class="num" title="The price a fifth of all units are listed at">The pile's price</th>
    <th class="num" title="The most the addon pays for one: leaves room for the auction house's cut and a 12% profit">Buy at most</th>
    <th class="num" title="How many are listed at or under that. Ticked but over budget: how many your gold buys.">How many</th>
    <th class="num" title="What they all cost at the prices listed now">Cost</th>
    <th class="num" title="1c under the cheapest one left after you buy, never above the pile. The addon checks the live price when you post.">Post at</th>
    <th class="num" title="If they all sell at that price, after the auction house's cut. The % is of what they cost.">Profit</th>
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
  const error = $('#flip-error');
  error.textContent = '';
  try {
    const res = await fetch('/api/addon/data', {
      method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(flipOrder()),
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

// One-series bar chart with a hover tooltip per bar and a table view (dataviz: thin marks, 2px gaps,
// rounded data ends on the baseline, recessive grid, one hue). Drawn at the width it has, so its text
// stays readable on a phone. bars: [{label, short: for when the labels don't fit, value|null, tip}]. signed: they can go
// under zero too, and green is up, orange is down.
function barChart(el, bars, { format, max = null, label = '', unit = '', signed: both = false } = {}) {
  el._bars = [bars, { format, max, label, unit, signed: both }];  // to draw again when the window changes
  const W = Math.min(1100, Math.max(280, Math.round(el.clientWidth || 760))); const H = 230;
  const values = bars.map((b) => b.value).filter((v) => v !== null && v !== undefined);
  if (!values.length || (Math.max(...values) <= 0 && max === null && !both)) {
    el.innerHTML = '<div class="empty">Nothing measured yet: this fills in as snapshots come in.</div>';
    el.classList.add('chart-empty');
    return;
  }
  const low = both ? Math.min(0, ...values) : 0;
  const ticks = linearTicks(low, max ?? Math.max(...values, both ? 100 : 0), 4);
  const top = Math.max(max ?? 0, ticks[ticks.length - 1], ...values);
  const m = { l: (both ? Math.max(...ticks.map((t) => format(t).length)) : format(max ?? 100000).length) * 7 + 10, r: 8, t: 10, b: 28 };
  const svg = svgEl('svg', { viewBox: `0 0 ${W} ${H}`, role: 'img', 'aria-label': label });
  const y = (v) => m.t + (H - m.t - m.b) * (1 - (v - low) / (top - low));
  for (const t of ticks) {
    svgEl('line', { x1: m.l, x2: W - m.r, y1: y(t), y2: y(t), stroke: 'var(--line)', 'stroke-width': 1 }, svg);
    svgEl('text', { x: m.l - 6, y: y(t) + 4, 'text-anchor': 'end' }, svg).textContent = format(t);
  }
  const slot = (W - m.l - m.r) / bars.length;
  const width = Math.max(2, Math.min(slot - 2, both ? 24 : Infinity));
  const room = (texts) => Math.max(...texts.map((t) => t.length)) * 6.3 + 8;  // about what the longest takes
  const brief = bars.every((b) => b.short) && room(bars.map((b) => b.label)) > slot;
  const names = bars.map((b) => (brief ? b.short : b.label));
  const every = [1, 2, 3, 4, 6, 8, 12].find((n) => n * slot >= room(names)) || 12;
  const tip = document.createElement('div');
  tip.className = 'tooltip';
  tip.hidden = true;
  bars.forEach((b, i) => {
    const x = m.l + i * slot + (slot - width) / 2;
    const base = y(0);
    if (b.value) {
      const yy = y(b.value);
      const r = Math.min(4, width / 2, Math.abs(base - yy)) * (b.value < 0 ? -1 : 1);  // rounded where it ends, up or down
      const a = Math.abs(r);
      svgEl('path', { d: `M${x},${base}V${yy + r}Q${x},${yy} ${x + a},${yy}H${x + width - a}Q${x + width},${yy} ${x + width},${yy + r}V${base}Z`,
        fill: both ? `var(--${b.value < 0 ? 'serious' : 'good'})` : 'var(--series-1)' }, svg);
    }
    if (i % every === 0) svgEl('text', { x: x + width / 2, y: H - 8, 'text-anchor': 'middle' }, svg).textContent = names[i];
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
  svgEl('line', { x1: m.l, x2: W - m.r, y1: y(0) + 0.5, y2: y(0) + 0.5, stroke: 'var(--axis)', 'stroke-width': 1 }, svg);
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
$('#nav-toggle').addEventListener('click', () => openMenu(!$('.topbar').classList.contains('open')));
document.addEventListener('keydown', (e) => { if (e.key === 'Escape') openMenu(false); });
// what sticks under the top bar needs its height, which changes when the nav bar wraps
function measureBar() { document.documentElement.style.setProperty('--bar', `${$('.topbar').offsetHeight}px`); }
new ResizeObserver(measureBar).observe($('.topbar'));
window.addEventListener('resize', debounce(() => {
  const el = $('#chart');
  if (el && el._history) drawChart(el, el._history);
  $$('.lab-chart').forEach((c) => { if (c._draw) c._draw(); else if (c._bars) barChart(c, ...c._bars); });
}, 150));
refreshStatus();
setInterval(refreshStatus, 60_000);
render();
