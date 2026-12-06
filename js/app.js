// My Trip House Boat: guest website. Pages are drawn by the browser; data comes from Supabase.
(function () {
  'use strict';
  const C = window.APP_CONFIG || {}, S = window.SITE;
  const sb = window.supabase.createClient(C.SUPABASE_URL, C.SUPABASE_ANON_KEY, { auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false } });
  const FN = C.GUEST_FUNCTION || 'guest-api';
  const BRAND = C.BRAND_NAME || 'My Trip House Boat';

  // ---------- small helpers ----------
  const $ = (s, r = document) => r.querySelector(s);
  const esc = (s) => String(s == null ? '' : s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const money = (n) => '₹' + Number(n).toLocaleString('en-IN');
  const short = (n) => (n >= 1000 ? (n / 1000).toFixed(n % 1000 ? 1 : 0).replace(/\.0$/, '') + 'k' : String(n));
  const istNow = () => new Date(Date.now() + 5.5 * 3600e3);
  const today = () => istNow().toISOString().slice(0, 10);
  const firstBookable = () => (istNow().getUTCHours() >= 10 ? addDays(today(), 1) : today());
  const addDays = (d, n) => { const x = new Date(d + 'T00:00:00Z'); x.setUTCDate(x.getUTCDate() + n); return x.toISOString().slice(0, 10); };
  const fmtDate = (d) => new Date(d + 'T00:00:00Z').toLocaleDateString('en-IN', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'UTC' });
  const dowName = (d) => new Date(d + 'T00:00:00Z').toLocaleDateString('en-IN', { weekday: 'short', timeZone: 'UTC' });
  const TRIP = { full: 'Overnight', day: 'Day cruise' };
  const phoneOk = (p) => /^[0-9+ -]{8,15}$/.test(p || '');
  const emailOk = (e) => /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(e || '');
  const opt = (v, l, cur) => `<option value="${esc(v)}" ${String(v) === String(cur) ? 'selected' : ''}>${esc(l)}</option>`;
  const stateOpts = (cur) => `<option value="">Prefer not to say</option><optgroup label="States">${window.STATES.map((x) => opt(x, x, cur)).join('')}</optgroup><optgroup label="Union territories">${window.UTS.map((x) => opt(x, x, cur)).join('')}</optgroup><optgroup label="Other">${opt('Outside India', 'Outside India', cur)}</optgroup>`;
  async function q(p) { const { data, error } = await p; if (error) throw new Error(error.message); return data; }
  function toast(msg) { const t = $('#toast'); t.textContent = msg; t.hidden = false; clearTimeout(toast.t); toast.t = setTimeout(() => { t.hidden = true; }, 4500); }
  const saved = { get: () => { try { return JSON.parse(localStorage.getItem('mtbh_saved') || '[]'); } catch (e) { return []; } }, set: (a) => { try { localStorage.setItem('mtbh_saved', JSON.stringify(a)); } catch (e) { /* private mode */ } } };

  // ---------- shared data ----------
  let boats = null, fromP = {}, settings = { advance_pct: 50, hold_minutes: 30 };
  async function loadBase() {
    if (boats) return;
    const [b, f, s] = await Promise.all([
      q(sb.from('boats').select('id,name,rooms,ac_available,photo_url,description').eq('active', true).order('name')),
      q(sb.rpc('boat_from_prices')), q(sb.rpc('public_settings')),
    ]);
    boats = b; fromP = Object.fromEntries(f.map((x) => [x.boat_id, x])); if (s && s[0]) settings = s[0];
  }
  const boatById = (id) => (boats || []).find((b) => String(b.id) === String(id));
  const monthCache = {};
  async function boatDays(id, from, to) {
    const k = id + '|' + from + '|' + to;
    if (!monthCache[k]) monthCache[k] = q(sb.rpc('boat_month', { p_boat: id, p_from: from, p_to: to })).catch((e) => { delete monthCache[k]; throw e; });
    return monthCache[k];
  }
  const priceKey = (trip, scope, ac) => `${trip}_${scope}_${ac ? 'ac' : 'non'}`;
  const roomOpen = (d) => !!d && d.free_rooms > 0 && !d.fill_other;   // rooms are filled boat by boat: a partly booked boat first
  const dayState = (d, rooms) => (d.whole_free ? 'free' : d.free_rooms > 0 ? 'part' : 'booked');

  // ---------- page frame ----------
  const app = $('#app');
  function render(title, html) {
    document.title = (title ? title + ' | ' : '') + BRAND;
    app.innerHTML = html;
    window.scrollTo(0, 0);
    app.focus({ preventScroll: true });
    document.querySelectorAll('.nav a').forEach((a) => { const on = a.getAttribute('href') === '#' + (location.hash.slice(1).split('?')[0] || '/'); if (on) a.setAttribute('aria-current', 'page'); else a.removeAttribute('aria-current'); });
    $('#wa').hidden = /^#\/boat\/\d+/.test(location.hash);   // keep it off the booking calendar
    $('#nav').classList.remove('open'); $('#menuBtn').setAttribute('aria-expanded', 'false');
  }
  const failBox = (msg) => `<section class="tight"><div class="wrap narrow"><div class="err" role="alert">${esc(msg || 'This page could not load. Check your connection and try again.')}</div><p><button class="btn" onclick="location.reload()">Try again</button> <a class="btn ghost" href="tel:${esc(S.contact.phone.replace(/\s/g, ''))}">Call ${esc(S.contact.phone)}</a></p></div></section>`;

  function footer() {
    const c = S.contact;
    $('#foot').innerHTML = `<div class="kasavu on-dark" aria-hidden="true"></div><div class="wrap in"><div class="fgrid">
      <div><h4>${esc(BRAND)}</h4><p style="max-width:32ch">Houseboats and backwater trips in Alappuzha, Kerala.</p>${S.googleRating ? `<p>${esc(S.googleRating)} on Google</p>` : ''}</div>
      <div><h4>Explore</h4><ul><li><a href="#/boats">Boats</a></li><li><a href="#/experiences">Experiences</a></li><li><a href="#/packages">Tour packages</a></li><li><a href="#/gallery">Gallery</a></li><li><a href="#/guide">Travel guide</a></li><li><a href="#/saved">Saved boats</a></li></ul></div>
      <div><h4>Help</h4><ul><li><a href="#/my-booking">Find my booking</a></li><li><a href="#/faq">Questions</a></li><li><a href="#/cancellation">Cancellation and refunds</a></li><li><a href="#/shuttle">Airport and railway pick-up</a></li><li><a href="#/terms">Terms</a></li><li><a href="#/privacy">Privacy</a></li></ul></div>
      <div><h4>Contact</h4><ul><li><a href="tel:${esc(c.phone.replace(/\s/g, ''))}">${esc(c.phone)}</a></li><li>${c.other.map((p) => `<a href="tel:${esc(p.replace(/\s/g, ''))}">${esc(p)}</a>`).join('<br>')}</li><li><a href="mailto:${esc(c.email)}">${esc(c.email)}</a></li><li>${esc(c.address)}</li><li>${esc(c.hours)}</li></ul></div>
    </div><div class="copy-line">© ${new Date().getFullYear()} ${esc(BRAND)}. All prices are in Indian rupees.<br>Photos: Balu B, Shahana, Hardeep Asrani and Bigul Malayi, shared under CC0 on the WordPress Photo Directory.</div></div>`;
    $('#wa').href = `https://wa.me/${c.phoneLink}?text=${encodeURIComponent('Hello, I would like to ask about a houseboat.')}`;
  }

  // ---------- reusable pieces ----------
  const heartSvg = (on) => `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 21s-7.5-4.6-9.5-9.2C1.2 8.5 3 5.5 6.2 5.5c1.9 0 3.2 1 3.8 2 .6-1 1.9-2 3.8-2 3.2 0 5 3 3.7 6.3C19.5 16.4 12 21 12 21z" fill="${on ? '#c23a63' : 'none'}" stroke="${on ? '#c23a63' : 'currentColor'}" stroke-width="1.8" stroke-linejoin="round"/></svg>`;
  function pic(b) { return b.photo_url ? `<img src="${esc(b.photo_url)}" alt="${esc(b.name)} houseboat" loading="lazy">` : window.boatArt(b.id); }
  const metaLine = (b) => `${b.rooms} room${b.rooms > 1 ? 's' : ''}${b.ac_available ? ' · AC available' : ''}`;
  function ribbon(days) {
    const list = days.slice(0, 14);
    const free = list.filter((d) => d.whole_free).length;
    return `<div class="ribbon" role="img" aria-label="Whole boat free on ${free} of the next ${list.length} days">${list.map((d) => `<i class="${dayState(d)}" title="${dowName(d.on_date)} ${fmtDate(d.on_date)}: ${d.whole_free ? 'free' : d.free_rooms > 0 ? d.free_rooms + ' room(s) free' : 'booked'}"></i>`).join('')}</div>
      <div class="ribbon-note">Next 14 days. Green is free, amber has some rooms taken, grey is booked.</div>`;
  }
  function enquiryForm(o) {
    const id = o.id || 'enq';
    return `<form class="enq" id="${id}" onsubmit="G.enquire(event,'${o.kind}')" novalidate>
      <div id="${id}-msg" role="status"></div>
      ${o.kind === 'package' ? `<div class="field"><label for="${id}-sub">Which trip?</label><select id="${id}-sub" name="subject">${window.PACKAGES.map((p) => opt(p.name, p.name, o.subject)).join('')}</select></div>` : o.subject ? `<input type="hidden" name="subject" value="${esc(o.subject)}">` : ''}
      <div class="grid2"><div class="field"><label for="${id}-n">Your name</label><input id="${id}-n" name="name" autocomplete="name" required></div>
      <div class="field"><label for="${id}-p">Phone number</label><input id="${id}-p" name="phone" type="tel" autocomplete="tel" inputmode="tel" required></div></div>
      <div class="grid2"><div class="field"><label for="${id}-e">Email (optional)</label><input id="${id}-e" name="email" type="email" autocomplete="email"></div>
      <div class="field"><label for="${id}-d">Travel date (optional)</label><input id="${id}-d" name="date" type="date" min="${today()}"></div></div>
      <div class="grid2"><div class="field"><label for="${id}-g">Number of guests (optional)</label><input id="${id}-g" name="guests" type="number" min="1" max="200"></div><div></div></div>
      <div class="field"><label for="${id}-m">Anything we should know?</label><textarea id="${id}-m" name="message" maxlength="1500"></textarea></div>
      <button class="btn" type="submit">${o.button || 'Send enquiry'}</button></form>`;
  }

  // ---------- home ----------
  async function home() {
    render('', `<section class="hero" id="hero"><div class="wrap"><div class="copy"><p class="hello"><span class="ml" lang="ml">സ്വാഗതം</span><small>Welcome to Alappuzha</small></p><h1>Wake up on the backwaters</h1><p class="lead">Overnight houseboats and day cruises. Book the whole boat or just one room. Meals are included.</p><div class="cta"><a class="btn" href="#/boats">Find a boat</a><a class="btn ghost" href="#/experiences">See experiences</a></div></div>
        <div class="arch" data-scene="1">${window.photo('houseboat')}<div class="cap">Photo: ${window.PHOTOS.houseboat.by}, CC0</div></div></div><div class="water-line"></div></section>
      <div class="finder"><div class="wrap"><form onsubmit="G.find(event)"><div><label for="fd">Date</label><input id="fd" type="date" min="${firstBookable()}" required></div>
        <div><label for="ft">Stay</label><select id="ft"><option value="full">Overnight (11 AM to 9 AM)</option><option value="day">Day cruise (11 AM to 6 PM)</option></select></div>
        <div><label for="fs">Book</label><select id="fs"><option value="boat">Whole boat</option><option value="room">One room</option></select></div>
        <button class="btn" type="submit">See free boats</button></form></div></div>
      <section><div class="wrap"><h2>Ways to travel</h2><p class="lead">Houseboats you can book online today, and other trips we arrange on request.</p>
        <div class="ways">${window.EXPERIENCES.map((e) => `<div class="way"><div><span class="tag ${e.book ? '' : 'ask'}">${e.book ? 'Book online' : 'Ask us'}</span><h3>${esc(e.title)}</h3></div><p>${esc(e.line)}</p>${e.book ? `<a class="btn ghost sm" href="#/boats?trip=${e.book}&scope=${e.scope}">See boats</a>` : `<a class="btn ghost sm" href="#/experiences?ask=${e.enquiry}">Ask about it</a>`}</div>`).join('')}</div></div></section>
      <section class="paper"><div class="wrap"><div class="sec-head"><h2>Come for the water, stay for Kerala</h2></div><div class="moments">
        <figure class="moment">${window.photo('snakeboat')}<figcaption>Vallam kali<small>Snake boat races at Onam</small></figcaption></figure>
        <figure class="moment">${window.photo('kathakali')}<figcaption>Kathakali<small>Dance theatre, from Kochi to Alappuzha</small></figcaption></figure>
        <figure class="moment">${window.photo('food')}<figcaption>Meals on a banana leaf<small>Cooked on board, veg or non-veg</small></figcaption></figure>
        <figure class="moment">${window.photo('tea')}<figcaption>Munnar<small>Tea hills, a few hours from the boat</small></figcaption></figure></div></div></section>
      <section><div class="wrap"><h2>Our boats</h2><div id="homeBoats" class="boatlist"><p class="loading">Loading boats...</p></div><p style="margin-top:22px"><a class="btn" href="#/boats">See all boats and dates</a></p></div></section>
      <section><div class="wrap"><div class="cols"><div><h2>What is included</h2><p>Meals are in the price: lunch, evening tea, dinner and breakfast on overnight stays. You choose veg or non-veg when you book.</p><p>Some boats have air conditioning. On those boats you pick AC or non-AC and see the price for each.</p></div>
        <div><h2>Clear prices</h2><p>The price changes with the date, so the booking calendar shows the price for every day before you choose. What you see is what you pay. No hidden charges are added at the end.</p></div>
        <div><h2>Pay your way</h2><p>Pay an advance of ${esc(settings.advance_pct)}% now and the rest when you board, or pay in full online with UPI, card or net banking.</p></div></div></div></section>
      <section class="band"><div class="wrap"><h2>How booking works</h2><div class="cols"><div><h3>1. Choose</h3><p>Pick a boat and a date. The calendar shows what is free and what each day costs.</p></div><div><h3>2. Pay</h3><p>Enter your details and pay online. The boat is held for you while you pay.</p></div><div><h3>3. Board</h3><p>Your booking reference appears at once. We contact you with the boarding point and details.</p></div></div></div></section>
      <section><div class="wrap narrow"><h2>Questions</h2>${faqList(window.FAQ.slice(0, 5))}<p><a href="#/faq">See all questions</a></p></div></section>
      <section class="band"><div class="wrap"><h2>Prefer to talk?</h2><p>Call or message us any day, ${esc(S.contact.hours)}.</p><p><a class="btn" href="tel:${esc(S.contact.phone.replace(/\s/g, ''))}">Call ${esc(S.contact.phone)}</a> <a class="btn ghost" style="color:#fff;box-shadow:inset 0 0 0 1.5px #fff" href="${esc($('#wa').href)}" target="_blank" rel="noopener">Message on WhatsApp</a></p></div></section>`);
    try {
      await loadBase();
      const list = boats.slice(0, 3);
      const rows = await Promise.all(list.map(async (b) => boatRow(b, { days: await boatDays(b.id, today(), addDays(today(), 13)).catch(() => []) })));
      $('#homeBoats').innerHTML = rows.join('') || '<div class="empty"><b>Boats are being added</b>Please call us to book while we finish setting up.</div>';
    } catch (e) { $('#homeBoats').innerHTML = `<div class="err">${esc('The boat list could not load. Please refresh the page.')}</div>`; }
  }
  function faqList(list) { return list.map((f) => `<details class="faq"><summary>${esc(f.q)}</summary><p>${esc(f.a)}</p></details>`).join(''); }

  // ---------- boats ----------
  function boatRow(b, ctx) {
    const f = fromP[b.id] || {};
    const on = saved.get().includes(b.id);
    let status = '';
    if (ctx.date) {
      const d = (ctx.days || [])[0];
      const free = d && (ctx.scope === 'boat' ? d.whole_free : roomOpen(d));
      const p = d && d.prices ? d.prices[priceKey(ctx.trip, ctx.scope, false)] : null;
      const pa = d && d.prices && b.ac_available ? d.prices[priceKey(ctx.trip, ctx.scope, true)] : null;
      status = !d ? '' : !p ? `<p class="ribbon-note"><b>Not sold as ${ctx.trip === 'day' ? 'a day cruise' : 'an overnight stay'}${ctx.scope === 'room' ? ' by the room' : ''}.</b></p>`
        : free ? `<p class="meta" style="color:var(--paddy)"><b>Free on ${fmtDate(ctx.date)}</b>${ctx.scope === 'room' ? ` · ${d.free_rooms} room${d.free_rooms > 1 ? 's' : ''} left` : ''}</p>`
        : ctx.scope === 'room' && d.fill_other && d.free_rooms > 0 ? `<p class="meta" style="color:var(--stop)"><b>Single rooms on ${fmtDate(ctx.date)} go to another boat first</b></p>`
        : `<p class="meta" style="color:var(--stop)"><b>Not available on ${fmtDate(ctx.date)}</b></p>`;
      ctx.price = p ? { p, pa, free } : null;
    }
    const q = ctx.date ? `?date=${ctx.date}&trip=${ctx.trip}&scope=${ctx.scope}` : '';
    const priceHtml = ctx.date && ctx.price ? `<div class="price"><small>${TRIP[ctx.trip]}, ${ctx.scope === 'room' ? 'per room' : 'whole boat'}</small>${money(ctx.price.p)}${ctx.price.pa ? `<small style="margin-top:4px">${money(ctx.price.pa)} with AC</small>` : ''}</div>`
      : !ctx.date ? `<div class="price"><small>${f.from_boat ? 'Whole boat from' : 'Rooms from'}</small>${f.from_boat || f.from_room ? money(f.from_boat || f.from_room) : 'Ask us'}${f.from_boat && f.from_room ? `<small style="margin-top:4px">Room from ${money(f.from_room)}</small>` : ''}</div>` : '<div></div>';
    return `<article class="boat" data-boat="${b.id}"><a class="pic" href="#/boat/${b.id}${q}" tabindex="-1" aria-hidden="true">${pic(b)}</a>
      <div class="info"><h3><a href="#/boat/${b.id}${q}" style="color:inherit;text-decoration:none">${esc(b.name)}</a></h3><p class="meta">${metaLine(b)}</p>
        ${b.description ? `<p style="margin:0 0 6px;color:var(--muted)">${esc(b.description.length > 140 ? b.description.slice(0, 137) + '...' : b.description)}</p>` : ''}
        ${ctx.date ? status : ribbon(ctx.days || [])}</div>
      <div class="side">${priceHtml}<div><a class="btn sm" href="#/boat/${b.id}${q}">View and book</a><br><button class="heart" aria-pressed="${on}" onclick="G.heart(${b.id},this)">${heartSvg(on)}<span>${on ? 'Saved' : 'Save'}</span></button></div></div></article>`;
  }
  async function boatsPage(m, qs) {
    render('Boats', '<section class="tight"><div class="wrap"><h1>Boats</h1><p class="loading">Loading boats...</p></div></section>');
    try {
      await loadBase();
      const date = qs.get('date') && qs.get('date') >= today() ? qs.get('date') : '';
      const trip = qs.get('trip') === 'day' ? 'day' : 'full', scope = qs.get('scope') === 'room' ? 'room' : 'boat', acOnly = qs.get('ac') === '1';
      let list = boats.filter((b) => (!acOnly || b.ac_available) && (scope !== 'room' || b.rooms > 1));
      const dayRows = await Promise.all(list.map((b) => (date ? boatDays(b.id, date, date) : boatDays(b.id, today(), addDays(today(), 13))).catch(() => [])));
      let items = list.map((b, i) => ({ b, days: dayRows[i] }));
      if (date) items.sort((x, y) => { const a = x.days[0] && (scope === 'boat' ? x.days[0].whole_free : roomOpen(x.days[0])) ? 0 : 1, c = y.days[0] && (scope === 'boat' ? y.days[0].whole_free : roomOpen(y.days[0])) ? 0 : 1; return a - c; });
      const free = date ? items.filter((x) => x.days[0] && (scope === 'boat' ? x.days[0].whole_free : roomOpen(x.days[0]))).length : null;
      render('Boats', `<section class="tight"><div class="wrap"><h1>Boats</h1>
        <form class="chips" onsubmit="G.filter(event)" style="align-items:flex-end">
          <div><label for="bd">Date</label><input id="bd" type="date" min="${firstBookable()}" value="${date}"></div>
          <div><label for="bt">Stay</label><select id="bt">${opt('full', 'Overnight', trip)}${opt('day', 'Day cruise', trip)}</select></div>
          <div><label for="bs">Book</label><select id="bs">${opt('boat', 'Whole boat', scope)}${opt('room', 'One room', scope)}</select></div>
          <label class="chk" style="margin-bottom:12px"><input id="bac" type="checkbox" ${acOnly ? 'checked' : ''}> AC boats only</label>
          <button class="btn" style="margin-bottom:0">Show boats</button></form>
        ${date ? `<p class="lead" role="status">${free} of ${items.length} boat${items.length === 1 ? '' : 's'} free on ${dowName(date)} ${fmtDate(date)}.</p>` : ''}
        <div class="boatlist">${items.map((x) => boatRow(x.b, { days: x.days, date, trip, scope })).join('') || '<div class="empty"><b>No boats match</b>Clear a filter or call us for help.</div>'}</div></div></section>`);
    } catch (e) { render('Boats', failBox()); }
  }
  async function savedPage() {
    render('Saved boats', '<section class="tight"><div class="wrap"><h1>Saved boats</h1><p class="loading">Loading...</p></div></section>');
    try {
      await loadBase();
      const ids = saved.get(), list = boats.filter((b) => ids.includes(b.id));
      const rows = await Promise.all(list.map(async (b) => boatRow(b, { days: await boatDays(b.id, today(), addDays(today(), 13)).catch(() => []) })));
      render('Saved boats', `<section class="tight"><div class="wrap"><h1>Saved boats</h1>${rows.length ? `<div class="boatlist">${rows.join('')}</div>` : '<div class="empty"><b>No saved boats yet</b>Use Save on any boat to keep it here. Saved boats stay on this device.<p style="margin-top:14px"><a class="btn" href="#/boats">See boats</a></p></div>'}</div></section>`);
    } catch (e) { render('Saved boats', failBox()); }
  }

  // ---------- one boat and its booking panel ----------
  let B = null;   // the booking being made
  async function boatPage(m, qs) {
    render('Boat', '<section class="tight"><div class="wrap"><p class="loading">Loading boat...</p></div></section>');
    try {
      await loadBase();
      const b = boatById(m[1]);
      if (!b) { render('Boat not found', `<section class="tight"><div class="wrap narrow"><h1>We could not find that boat</h1><p><a class="btn" href="#/boats">See all boats</a></p></div></section>`); return; }
      const trip = qs.get('trip') === 'day' ? 'day' : 'full';
      let scope = qs.get('scope') === 'room' ? 'room' : 'boat'; if (b.rooms === 1) scope = 'boat';
      const date = qs.get('date') && qs.get('date') >= firstBookable() ? qs.get('date') : '';
      B = { boat: b, trip, scope, ac: false, date, guests: 2, month: (date || firstBookable()).slice(0, 7), step: 1, f: { name: '', phone: '', email: '', state: '', food: 'veg', decor: 'none', notes: '', pay: 'advance', terms: false }, order: null, busy: false, msg: '' };
      const f = fromP[b.id] || {}, on = saved.get().includes(b.id);
      render(b.name, `<div class="wrap"><nav class="crumbs" aria-label="Breadcrumb"><a href="#/boats">Boats</a> / ${esc(b.name)}</nav>
        <div class="bp"><div><div class="photo">${pic(b)}</div><h1 style="font-size:clamp(2rem,4vw,3rem)">${esc(b.name)}</h1>
          <p class="meta">${metaLine(b)}</p>
          ${b.description ? `<p>${esc(b.description)}</p>` : `<p>${esc(b.name)} is a houseboat on the Alappuzha backwaters. Choose a date on the right to see what is free and what it costs.</p>`}
          <div class="facts"><div><b>Overnight</b>${esc(S.times.full)}</div><div><b>Day cruise</b>${esc(S.times.day)}</div><div><b>Food</b>Meals included, veg or non-veg</div><div><b>${b.rooms > 1 ? 'Whole boat or one room' : 'Whole boat'}</b>${b.rooms > 1 ? 'If any room is booked, the whole boat is not free that day' : 'One room, booked as a whole boat'}</div>${b.ac_available ? '<div><b>Air conditioning</b>Choose AC or non-AC</div>' : ''}${f.from_boat ? `<div><b>Whole boat from</b>${money(f.from_boat)}</div>` : ''}</div>
          <button class="heart" aria-pressed="${on}" onclick="G.heart(${b.id},this)">${heartSvg(on)}<span>${on ? 'Saved' : 'Save this boat'}</span></button></div>
          <aside class="panel" id="panel" aria-label="Book ${esc(b.name)}"></aside></div></div>`);
      await drawPanel();
    } catch (e) { render('Boat', failBox()); }
  }
  const optLabel = () => `${TRIP[B.trip]}, ${B.scope === 'room' ? 'one room' : 'whole boat'}${B.ac ? ', AC' : B.boat.ac_available ? ', non-AC' : ''}`;
  const seg = (name, opts, cur) => `<div class="seg" role="radiogroup" aria-label="${name}">${opts.map(([v, l]) => `<label><input type="radio" name="${name}" value="${v}" ${v === cur ? 'checked' : ''} onchange="G.set('${name}','${v}')"><span>${l}</span></label>`).join('')}</div>`;
  const stepBar = () => `<div class="steps" aria-hidden="true"><span class="${B.step === 1 ? 'on' : 'done'}">Choose</span><span class="${B.step === 2 ? 'on' : B.step > 2 ? 'done' : ''}">Your details</span><span class="${B.step === 3 ? 'on' : ''}">Done</span></div>`;
  const monthRange = (ym) => { const first = ym + '-01', y = +ym.slice(0, 4), mo = +ym.slice(5), last = new Date(Date.UTC(y, mo, 0)).getUTCDate(); return [first, ym + '-' + String(last).padStart(2, '0')]; };
  function dayInfo(d, days) {
    const x = days.find((z) => z.on_date === d);
    if (!x) return { ok: false, price: null, state: 'booked' };
    const price = x.prices ? x.prices[priceKey(B.trip, B.scope, B.ac)] : null;
    const free = B.scope === 'boat' ? x.whole_free : roomOpen(x);
    let state = dayState(x);
    if (B.scope === 'room' && state === 'free') state = 'free';
    return { ok: d >= firstBookable() && free && price != null, price, state, free, left: x.free_rooms };
  }
  function priceFor() { const x = B.dayData && B.dayData.find((z) => z.on_date === B.date); return x && x.prices ? x.prices[priceKey(B.trip, B.scope, B.ac)] : null; }
  async function drawPanel(focusSel) {
    const p = $('#panel'); if (!p) return;
    const b = B.boat;
    if (B.step === 1) {
      const [from, to] = monthRange(B.month);
      let days = [];
      try { days = await boatDays(b.id, from, to); } catch (e) { p.innerHTML = `<h2>Book ${esc(b.name)}</h2><div class="err" role="alert">Availability could not load. Check your connection and try again.</div><button class="btn" onclick="G.redraw()">Try again</button>`; return; }
      B.dayData = days;
      if (B.date && B.date.slice(0, 7) === B.month && !dayInfo(B.date, days).ok) B.date = '';   // a link or an earlier choice that is no longer free
      const sellable = days.some((d) => d.prices && d.prices[priceKey(B.trip, B.scope, B.ac)] != null);
      const y = +B.month.slice(0, 4), mo = +B.month.slice(5), lead = new Date(Date.UTC(y, mo - 1, 1)).getUTCDay(), n = new Date(Date.UTC(y, mo, 0)).getUTCDate();
      const monthName = new Date(Date.UTC(y, mo - 1, 1)).toLocaleDateString('en-IN', { month: 'long', year: 'numeric', timeZone: 'UTC' });
      const curMonth = firstBookable().slice(0, 7), maxMonth = addDays(today(), 400).slice(0, 7);
      let cells = ['S', 'M', 'T', 'W', 'T', 'F', 'S'].map((x) => `<div class="dow" aria-hidden="true">${x}</div>`).join('') + '<div class="day blank"></div>'.repeat(lead);
      for (let i = 1; i <= n; i++) {
        const d = B.month + '-' + String(i).padStart(2, '0'), info = dayInfo(d, days);
        const label = `${dowName(d)} ${fmtDate(d)}: ${info.ok ? (info.state === 'part' ? 'some rooms taken, ' : 'free, ') + money(info.price) : d < firstBookable() ? 'not available' : info.price == null ? 'not on sale' : 'booked'}`;
        cells += `<button type="button" class="day ${info.state === 'part' ? 'part' : ''} ${!info.ok && d >= firstBookable() && info.price != null ? 'booked' : ''} ${B.date === d ? 'sel' : ''}" ${info.ok ? `onclick="G.pick('${d}')"` : 'disabled'} aria-label="${esc(label)}" ${B.date === d ? 'aria-pressed="true"' : ''}>${i}<small>${info.ok ? short(info.price) : info.price == null && d >= firstBookable() ? '–' : ''}</small></button>`;
      }
      const price = B.date ? priceFor() : null, adv = price ? Math.round(price * settings.advance_pct / 100) : 0;
      p.innerHTML = `${stepBar()}<h2>Book ${esc(b.name)}</h2>
        <div class="field"><label>Stay</label>${seg('trip', [['full', 'Overnight'], ['day', 'Day cruise']], B.trip)}<div class="hint">${esc(S.times[B.trip])}</div></div>
        ${b.rooms > 1 ? `<div class="field"><label>Book</label>${seg('scope', [['boat', 'Whole boat'], ['room', 'One room']], B.scope)}</div>` : ''}
        ${b.ac_available ? `<div class="field"><label>Cooling</label>${seg('ac', [['non', 'Non-AC'], ['ac', 'AC']], B.ac ? 'ac' : 'non')}</div>` : ''}
        <div class="field"><label for="gs">Guests</label><input id="gs" type="number" min="1" max="60" value="${B.guests}" oninput="G.guests(this.value)" style="max-width:120px"></div>
        <div class="cal"><div class="cal-h"><button type="button" onclick="G.month(-1)" aria-label="Previous month" ${B.month <= curMonth ? 'disabled' : ''}>&lsaquo;</button><span aria-live="polite">${monthName}</span><button type="button" onclick="G.month(1)" aria-label="Next month" ${B.month >= maxMonth ? 'disabled' : ''}>&rsaquo;</button></div>
          <div class="cal-g">${cells}</div>
          <div class="legend"><span><i style="background:#e7f1ea"></i>Free</span><span><i style="background:#f4ead2"></i>Some rooms taken</span><span><i style="background:#eddcd8"></i>Booked</span></div>
          <div class="hint">The number under each date is the price in rupees (k means thousand).</div></div>
        ${!sellable ? `<p class="err" role="status">${esc(b.name)} is not sold as ${B.trip === 'day' ? 'a day cruise' : 'an overnight stay'}${B.scope === 'room' ? ' by the room' : ''}${B.ac ? ' with AC' : ''}. Try a different option.</p>` : ''}
        ${B.date && price ? `<div class="sum"><div><span>${dowName(B.date)} ${fmtDate(B.date)}</span><span>${esc(optLabel())}</span></div><div class="tot"><span>Price</span><span>${money(price)}</span></div><div><span>Pay now (${esc(settings.advance_pct)}% advance)</span><span>${money(adv)}</span></div></div>` : '<p class="hint" style="margin:14px 0">Choose a date to see the price.</p>'}
        <button class="btn block" onclick="G.next()" ${B.date && price ? '' : 'disabled'}>Continue</button>`;
    } else if (B.step === 2) {
      const price = priceFor() || 0, adv = Math.round(price * settings.advance_pct / 100), F = B.f;
      p.innerHTML = `${stepBar()}<h2>Your details</h2>
        <div class="sum" style="margin-top:0;border-top:0;padding-top:0"><div><span>${esc(b.name)}</span><span>${dowName(B.date)} ${fmtDate(B.date)}</span></div><div><span>${esc(optLabel())}</span><span>${B.guests} guest${B.guests > 1 ? 's' : ''}</span></div><div class="tot"><span>Price</span><span>${money(price)}</span></div></div>
        <p><button class="link" onclick="G.back()">Change date or options</button></p>
        ${B.msg ? `<div class="err" role="alert">${esc(B.msg)}</div>` : ''}
        <div class="field"><label for="f1">Full name</label><input id="f1" value="${esc(F.name)}" oninput="G.f('name',this.value)" autocomplete="name"></div>
        <div class="field"><label for="f2">Phone number</label><input id="f2" type="tel" inputmode="tel" value="${esc(F.phone)}" oninput="G.f('phone',this.value)" autocomplete="tel"><div class="hint">We use this to send your boarding details.</div></div>
        <div class="field"><label for="f3">Email (optional)</label><input id="f3" type="email" value="${esc(F.email)}" oninput="G.f('email',this.value)" autocomplete="email"></div>
        <div class="field"><label for="f4">Your state</label><select id="f4" onchange="G.f('state',this.value)">${stateOpts(F.state)}</select></div>
        <div class="grid2"><div class="field"><label for="f5">Food</label><select id="f5" onchange="G.f('food',this.value)">${opt('veg', 'Veg', F.food)}${opt('nonveg', 'Non-veg', F.food)}</select></div>
        <div class="field"><label for="f6">Decoration</label><select id="f6" onchange="G.f('decor',this.value)">${opt('none', 'None', F.decor)}${opt('birthday', 'Birthday', F.decor)}${opt('honeymoon', 'Honeymoon', F.decor)}${opt('other', 'Other (say in notes)', F.decor)}</select></div></div>
        <div class="field"><label for="f7">Notes (optional)</label><textarea id="f7" maxlength="400" oninput="G.f('notes',this.value)">${esc(F.notes)}</textarea></div>
        <label class="pay-opt"><input type="radio" name="pay" value="advance" ${F.pay === 'advance' ? 'checked' : ''} onchange="G.f('pay','advance');G.redraw()"><span>Pay ${money(adv)} now<small>${esc(settings.advance_pct)}% advance. Pay ${money(price - adv)} when you board.</small></span></label>
        <label class="pay-opt"><input type="radio" name="pay" value="full" ${F.pay === 'full' ? 'checked' : ''} onchange="G.f('pay','full');G.redraw()"><span>Pay ${money(price)} now<small>Pay everything online. Nothing to pay on board.</small></span></label>
        <label class="chk" style="margin:14px 0;align-items:flex-start"><input type="checkbox" id="f8" ${F.terms ? 'checked' : ''} onchange="G.f('terms',this.checked)"><span style="font:500 .92rem var(--head)">I have read the <a href="#/cancellation" target="_blank" rel="noopener">cancellation policy</a> and the <a href="#/terms" target="_blank" rel="noopener">terms</a>.</span></label>
        <button class="btn block" id="payBtn" onclick="G.pay()" ${B.busy ? 'disabled' : ''}>${B.busy ? 'Please wait...' : 'Pay ' + money(F.pay === 'full' ? price : adv) + ' securely'}</button>
        <p class="hint" style="margin-top:10px">Payment is handled by Razorpay. UPI, cards and net banking are accepted. Your boat is held for a short time while you pay.</p>`;
    } else if (B.step === 3) {
      const o = B.done;
      p.innerHTML = `${stepBar()}<h2>Booking confirmed</h2><div class="okbox" role="status">Thank you, ${esc(o.name)}. Your payment was received.</div>
        <p class="mut" style="margin:0">Your booking reference</p><div class="ref">${esc(o.ref)}</div>
        <div class="sum"><div><span>${esc(b.name)}</span><span>${dowName(o.date)} ${fmtDate(o.date)}</span></div><div><span>${esc(o.label)}</span><span>${o.guests} guest${o.guests > 1 ? 's' : ''}</span></div><div><span>Paid now</span><span>${money(o.paid)}</span></div><div class="tot"><span>Balance on boarding</span><span>${money(o.total - o.paid)}</span></div></div>
        <p>Save this reference. We will call or message you on ${esc(o.phone)} with the boarding point and details. You can look up your booking any time with the reference and your phone number.</p>
        <p><a class="btn" href="#/my-booking?ref=${esc(o.ref)}">See my booking</a> <a class="btn ghost" href="#/boats">Back to boats</a></p>`;
    } else if (B.step === 4) {
      const exp = new Date(B.order.hold_expires_at), mins = Math.max(0, Math.round((exp - Date.now()) / 60000));
      p.innerHTML = `${stepBar()}<h2>Payment not finished</h2><p class="err" role="status">${esc(B.msg || 'The payment window was closed.')}</p>${mins > 0 ? `<p>We are holding ${esc(b.name)} for you for about ${mins} more minute${mins === 1 ? '' : 's'}.</p><p><button class="btn block" onclick="G.retryPay()">Pay now</button></p>` : '<p>The hold has ended, so the boat was released. You can try again if it is still free.</p>'}<p><button class="btn ghost block" onclick="G.restart()">Choose another date</button></p>`;
    }
    if (focusSel) { const el = $(focusSel); if (el) el.focus(); }
  }
  async function callFn(body) {
    const { data, error } = await sb.functions.invoke(FN, { body });
    if (error) {
      let msg = '';
      try { if (error.context && error.context.json) msg = (await error.context.json()).error || ''; } catch (e) { /* not json */ }
      if (!msg) msg = `Online booking is not available right now. Please call us on ${S.contact.phone}.`;
      throw new Error(msg);
    }
    if (data && data.error) throw new Error(data.error);
    return data;
  }
  function loadRzp() {
    return new Promise((res, rej) => {
      if (window.Razorpay) return res();
      const s = document.createElement('script'); s.src = 'https://checkout.razorpay.com/v1/checkout.js'; s.onload = res;
      s.onerror = () => rej(new Error('The payment window could not load. Check your connection and try again.'));
      document.head.appendChild(s);
    });
  }
  async function openCheckout() {
    await loadRzp();
    const o = B.order, F = B.f;
    const rz = new window.Razorpay({
      key: o.key_id, amount: o.amount_paise, currency: 'INR', order_id: o.order_id, name: BRAND, description: `${B.boat.name}, ${fmtDate(B.date)}`,
      prefill: { name: F.name, contact: F.phone, email: F.email }, theme: { color: '#c23a63' },
      handler: (r) => G.paid(r), modal: { ondismiss: () => G.dismissed() },
    });
    rz.on('payment.failed', (r) => { B.msg = (r && r.error && r.error.description) || 'The payment failed.'; B.step = 4; drawPanel(); });
    rz.open();
  }

  // ---------- information pages ----------
  function experiencesPage(m, qs) {
    const ask = qs.get('ask');
    render('Experiences', `<section class="page"><div class="wrap"><h1>Experiences</h1><p class="lead">Houseboats you can book online, and other ways to see the backwaters.</p>
      <div class="ways">${window.EXPERIENCES.map((e) => `<div class="way" id="x-${e.id}"><div><span class="tag ${e.book ? '' : 'ask'}">${e.book ? 'Book online' : 'Ask us'}</span><h3>${esc(e.title)}</h3></div><div><p style="color:var(--ink)">${esc(e.body)}</p>
        ${e.enquiry ? `<details class="faq" ${ask === e.enquiry ? 'open' : ''}><summary>Ask about ${esc(e.title.toLowerCase())}</summary><div style="padding:6px 0 18px">${enquiryForm({ kind: e.enquiry, subject: e.title, id: 'enq-' + e.id, button: 'Send enquiry' })}</div></details>` : ''}</div>
        ${e.book ? `<a class="btn ghost sm" href="#/boats?trip=${e.book}&scope=${e.scope}">See boats</a>` : '<span></span>'}</div>`).join('')}</div>
      <h2 style="margin-top:56px">Popular cruise routes</h2><p>Tell us which of these you would like and we will plan the day around it.</p><ul class="prose">${window.ROUTES.map((r) => `<li>${esc(r)}</li>`).join('')}</ul></div></section>`);
    if (ask) { const el = $('#x-' + (window.EXPERIENCES.find((e) => e.enquiry === ask) || {}).id); if (el) el.scrollIntoView(); }
  }
  function pkImg(n) { return /munnar|vagamon|wayanad/i.test(n) ? window.photo('tea') : /fort kochi/i.test(n) ? window.photo('kathakali') : /thekkady|athirappilly/i.test(n) ? '' : /honeymoon|family/i.test(n) ? window.photo('houseboat') : ''; }
  function packagesPage() {
    render('Tour packages', `<section class="page"><div class="wrap"><h1>Tour packages</h1><p class="lead">Add a few days in the hills, forests or beaches to your houseboat stay. Tell us what you want and we will send a price.</p>
      <div class="pk">${window.PACKAGES.map((p) => `<article><div class="ph">${pkImg(p.name)}<b>${esc(p.name)}</b></div><div class="in"><div class="d">${esc(p.days)}</div><p>${esc(p.line)}</p><button class="btn ghost sm" onclick="G.askPackage('${esc(p.name)}')">Ask for a price</button></div></article>`).join('')}</div>
      <div class="narrow" style="margin-top:56px" id="pk-form"><h2>Ask for a package price</h2>${enquiryForm({ kind: 'package', subject: window.PACKAGES[0].name, id: 'enq-pk', button: 'Send enquiry' })}</div></div></section>`);
  }
  function guideIndex() {
    render('Travel guide', `<section class="page"><div class="wrap narrow"><h1>Travel guide</h1><p class="lead">Short notes to help you plan your stay.</p><div class="posts">${window.POSTS.map((p) => `<a class="post" href="#/guide/${p.id}"><h3>${esc(p.title)}</h3><p class="mut" style="margin:0">${esc(p.intro)}</p><p class="hint" style="margin:6px 0 0">${p.read} read</p></a>`).join('')}</div></div></section>`);
  }
  function guidePost(m) {
    const p = window.POSTS.find((x) => x.id === m[1]);
    if (!p) return notFound();
    render(p.title, `<section class="page"><div class="wrap narrow"><p class="crumbs" style="padding-top:0"><a href="#/guide">Travel guide</a></p><h1>${esc(p.title)}</h1><p class="lead">${esc(p.intro)}</p><div class="prose">${p.body.map((t) => `<p>${esc(t)}</p>`).join('')}</div><p><a class="btn" href="#/boats">See boats and dates</a></p></div></section>`);
  }
  async function galleryPage() {
    render('Gallery', '<section class="page"><div class="wrap"><h1>Gallery</h1><p class="loading">Loading...</p></div></section>');
    try {
      await loadBase();
      const withPhoto = boats.filter((b) => b.photo_url);
      render('Gallery', `<section class="page"><div class="wrap"><h1>Gallery</h1>${withPhoto.length ? `<div class="gal">${withPhoto.map((b) => `<figure><a href="#/boat/${b.id}"><img src="${esc(b.photo_url)}" alt="${esc(b.name)}" loading="lazy"></a><figcaption>${esc(b.name)}</figcaption></figure>`).join('')}</div>` : '<div class="empty"><b>Photos are coming soon</b>See our boats and their dates while we add pictures.<p style="margin-top:14px"><a class="btn" href="#/boats">See boats</a></p></div>'}</div></section>`);
    } catch (e) { render('Gallery', failBox()); }
  }
  function aboutPage() {
    render('About us', `<section class="page"><div class="wrap narrow"><h1>About us</h1><p class="lead">We run houseboat trips on the backwaters of Alappuzha, Kerala.</p><div class="prose"><p>Our boats are traditional Kerala houseboats with a woven roof, a living area and rooms for sleeping. You can hire a whole boat for your family or group, or book a single room if you are travelling as a couple.</p><p>Each boat has its own calendar. Every date shows whether it is free and what it costs, so you can plan before you pay. Meals are cooked on board and are part of the price.</p><p>Our office is in Pallathuruthy, Alappuzha, and is open ${esc(S.contact.hours)}. Call us if you want help choosing a boat or a date.</p></div><p><a class="btn" href="#/boats">See boats</a> <a class="btn ghost" href="#/contact">Contact us</a></p></div></section>`);
  }
  function contactPage() {
    const c = S.contact;
    render('Contact', `<section class="page"><div class="wrap"><h1>Contact us</h1><div class="cols"><div><h2>Call or message</h2><p><a href="tel:${esc(c.phone.replace(/\s/g, ''))}"><b>${esc(c.phone)}</b></a><br>${c.other.map((p) => `<a href="tel:${esc(p.replace(/\s/g, ''))}">${esc(p)}</a>`).join('<br>')}</p><p><a href="${esc($('#wa').href)}" target="_blank" rel="noopener">Message on WhatsApp</a></p><p><a href="mailto:${esc(c.email)}">${esc(c.email)}</a></p><h2 style="margin-top:1.4em">Visit</h2><p>${esc(c.address)}<br>${esc(c.hours)}</p><p><a href="https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(c.address)}" target="_blank" rel="noopener">Open in Google Maps</a></p></div>
      <div><h2>Send us a message</h2>${enquiryForm({ kind: 'general', id: 'enq-c', button: 'Send message' })}</div></div></div></section>`);
  }
  function faqPage() {
    const groups = [...new Set(window.FAQ.map((f) => f.g))];
    render('Questions', `<section class="page"><div class="wrap narrow"><h1>Questions</h1>${groups.map((g) => `<h2 style="margin-top:1.4em">${esc(g)}</h2>${faqList(window.FAQ.filter((f) => f.g === g))}`).join('')}<p style="margin-top:28px">Still not sure? <a href="#/contact">Ask us</a>.</p></div></section>`);
  }
  function policyPage(key) {
    const p = window.POLICY[key];
    render(p.title, `<section class="page"><div class="wrap narrow"><h1>${esc(p.title)}</h1>${p.review ? '<p class="draft">Draft text. Please read it and change anything that is not right for your business before you take bookings.</p>' : ''}<div class="prose">${p.sections.map((s) => `<h2>${esc(s.h)}</h2><ul>${s.items.map((i) => `<li>${esc(i)}</li>`).join('')}</ul>`).join('')}</div></div></section>`);
  }
  function myBooking(m, qs) {
    const ref = qs.get('ref') || '';
    render('Find my booking', `<section class="page"><div class="wrap narrow"><h1>Find my booking</h1><p class="lead">Enter the reference we gave you and the phone number you booked with.</p>
      <form onsubmit="G.lookup(event)" novalidate><div id="lk-msg" role="status"></div><div class="grid2"><div class="field"><label for="lk-r">Booking reference</label><input id="lk-r" value="${esc(ref)}" placeholder="HB1001" autocapitalize="characters" required></div>
      <div class="field"><label for="lk-p">Phone number</label><input id="lk-p" type="tel" inputmode="tel" required></div></div><button class="btn">Find booking</button></form><div id="lk-out" style="margin-top:28px"></div></div></section>`);
    if (ref) $('#lk-p').focus();
  }
  function notFound() { render('Page not found', `<section class="page"><div class="wrap narrow"><h1>We could not find that page</h1><p><a class="btn" href="#/">Go to the home page</a></p></div></section>`); }

  // ---------- actions called from the page ----------
  const G = window.G = {
    find(e) { e.preventDefault(); location.hash = `#/boats?date=${$('#fd').value}&trip=${$('#ft').value}&scope=${$('#fs').value}`; },
    filter(e) { e.preventDefault(); const p = new URLSearchParams(); if ($('#bd').value) p.set('date', $('#bd').value); p.set('trip', $('#bt').value); p.set('scope', $('#bs').value); if ($('#bac').checked) p.set('ac', '1'); location.hash = '#/boats?' + p.toString(); },
    heart(id, btn) {
      const a = saved.get(), on = a.includes(id), next = on ? a.filter((x) => x !== id) : a.concat(id); saved.set(next);
      btn.setAttribute('aria-pressed', String(!on)); btn.innerHTML = heartSvg(!on) + `<span>${!on ? 'Saved' : (btn.closest('.boat') ? 'Save' : 'Save this boat')}</span>`;
      if (location.hash.startsWith('#/saved') && on) route();
    },
    set(name, v) {
      if (name === 'trip') B.trip = v; else if (name === 'scope') B.scope = v; else if (name === 'ac') B.ac = v === 'ac';
      if (B.date) { const d = (B.dayData || []).find((z) => z.on_date === B.date), ok = d && d.prices && d.prices[priceKey(B.trip, B.scope, B.ac)] != null && (B.scope === 'boat' ? d.whole_free : roomOpen(d)); if (!ok) B.date = ''; }
      drawPanel(`input[name="${name}"]:checked`);
    },
    guests(v) { B.guests = Math.max(1, Math.min(60, parseInt(v, 10) || 1)); },
    month(n) { const y = +B.month.slice(0, 4), mo = +B.month.slice(5) - 1 + n; const dt = new Date(Date.UTC(y, mo, 1)); B.month = dt.toISOString().slice(0, 7); drawPanel(); },
    pick(d) { B.date = d; drawPanel(); },
    next() { if (!B.date || !priceFor()) return; B.step = 2; B.msg = ''; drawPanel('#f1'); },
    back() { B.step = 1; B.msg = ''; drawPanel(); },
    restart() { B.step = 1; B.msg = ''; B.order = null; B.date = ''; drawPanel(); },
    redraw() { drawPanel(); },
    f(k, v) { B.f[k] = v; },
    async pay() {
      const F = B.f; B.msg = '';
      if (!F.name.trim()) B.msg = 'Enter your name.';
      else if (!phoneOk(F.phone)) B.msg = 'Enter a valid phone number, for example 98950 10000.';
      else if (F.email.trim() && !emailOk(F.email.trim())) B.msg = 'Check your email address.';
      else if (!F.terms) B.msg = 'Please tick the box to accept the cancellation policy and terms.';
      if (B.msg) { await drawPanel(); const e = $('#panel .err'); if (e) e.scrollIntoView({ block: 'center' }); return; }
      B.busy = true; await drawPanel();
      try {
        const o = await callFn({ action: 'start', boat_id: B.boat.id, scope: B.boat.rooms === 1 ? 'boat' : B.scope, trip_type: B.trip, ac: B.ac, date: B.date, name: F.name.trim(), phone: F.phone.trim(), email: F.email.trim() || null, guests: B.guests, food: F.food, decor: F.decor, notes: F.notes.trim() || null, state: F.state || null, pay: F.pay });
        B.order = o; B.busy = false;
        await openCheckout();
        await drawPanel();
      } catch (e) { B.busy = false; B.msg = e.message; await drawPanel(); const er = $('#panel .err'); if (er) er.scrollIntoView({ block: 'center' }); }
    },
    async retryPay() { try { await openCheckout(); } catch (e) { B.msg = e.message; drawPanel(); } },
    dismissed() { if (B && B.step === 2 && B.order && !B.busy) { B.msg = 'The payment window was closed before the payment finished.'; B.step = 4; drawPanel(); } },
    async paid(r) {
      B.busy = true; B.step = 2; await drawPanel();
      try {
        const res = await callFn({ action: 'confirm', razorpay_order_id: r.razorpay_order_id, razorpay_payment_id: r.razorpay_payment_id, razorpay_signature: r.razorpay_signature });
        if (res.result === 'paid') {
          B.done = { ref: B.order.ref, name: B.f.name.trim(), phone: B.f.phone.trim(), date: B.date, guests: B.guests, label: optLabel(), paid: B.order.amount_due, total: B.order.total };
          Object.keys(monthCache).forEach((k) => delete monthCache[k]);
          B.step = 3;
        } else {
          B.step = 4; B.msg = `We received your payment, but ${B.boat.name} was taken on that date before it could be confirmed. We will refund you in full. Please call ${S.contact.phone} and quote ${B.order.ref}.`; B.order = Object.assign({}, B.order, { hold_expires_at: new Date(0).toISOString() });
        }
      } catch (e) { B.step = 4; B.msg = e.message; B.order = Object.assign({}, B.order, { hold_expires_at: new Date(0).toISOString() }); }
      B.busy = false; await drawPanel(); window.scrollTo({ top: 0, behavior: 'smooth' });
    },
    askPackage(name) { const s = $('#enq-pk-sub'); if (s) s.value = name; $('#pk-form').scrollIntoView({ behavior: 'smooth' }); setTimeout(() => $('#enq-pk-n').focus({ preventScroll: true }), 400); },
    async enquire(e, kind) {
      e.preventDefault();
      const f = e.target, v = (n) => (f.elements[n] ? f.elements[n].value.trim() : ''), box = $('#' + f.id + '-msg'), btn = f.querySelector('button[type=submit]');
      const fail = (t) => { box.innerHTML = `<div class="err" role="alert">${esc(t)}</div>`; box.scrollIntoView({ block: 'center' }); };
      if (!v('name')) return fail('Enter your name.');
      if (!phoneOk(v('phone'))) return fail('Enter a valid phone number, for example 98950 10000.');
      if (v('email') && !emailOk(v('email'))) return fail('Check your email address.');
      btn.disabled = true;
      try {
        await q(sb.rpc('submit_enquiry', { p_kind: kind, p_subject: v('subject') || null, p_name: v('name'), p_phone: v('phone'), p_email: v('email') || null, p_date: v('date') || null, p_guests: v('guests') ? parseInt(v('guests'), 10) : null, p_message: v('message') || null }));
        f.innerHTML = `<div class="okbox" role="status">Thank you, ${esc(v('name'))}. We have your message and will call you on ${esc(v('phone'))}.</div>`;
      } catch (err) { btn.disabled = false; fail(err.message); }
    },
    async lookup(e) {
      e.preventDefault(); const out = $('#lk-out'), msg = $('#lk-msg'); msg.innerHTML = ''; out.innerHTML = '';
      const ref = $('#lk-r').value.trim(), ph = $('#lk-p').value.trim();
      if (!ref || !phoneOk(ph)) { msg.innerHTML = '<div class="err" role="alert">Enter your booking reference and the phone number you booked with.</div>'; return; }
      try {
        const rows = await q(sb.rpc('lookup_booking', { p_ref: ref, p_phone: ph }));
        if (!rows.length) { msg.innerHTML = '<div class="err" role="alert">We could not find a booking with that reference and phone number. Check both and try again, or call us.</div>'; return; }
        const x = rows[0], bal = x.total - x.paid;
        const label = { confirmed: x.checked_out ? 'Completed' : x.checked_in ? 'On board' : 'Confirmed', held: 'Waiting for payment', expired: 'Not confirmed. The hold ended', cancelled: 'Cancelled' }[x.status] || x.status;
        out.innerHTML = `<div class="ticket"><div class="ref">${esc(x.ref)}</div><p><b>${esc(label)}</b></p><dl><dt>Boat</dt><dd>${esc(x.boat_name)}</dd><dt>Date</dt><dd>${dowName(x.check_in)} ${fmtDate(x.check_in)}</dd><dt>Stay</dt><dd>${TRIP[x.trip_type]}, ${x.scope === 'room' ? 'one room' : 'whole boat'}${x.ac ? ', AC' : ''}</dd><dt>Guest</dt><dd>${esc(x.guest_name)}</dd><dt>Total</dt><dd>${money(x.total)}</dd><dt>Paid</dt><dd>${money(x.paid)}</dd>${x.status === 'confirmed' ? `<dt>Balance</dt><dd>${money(bal)}${bal > 0 ? ' to pay when you board' : ''}</dd>` : ''}</dl>
          <p class="hint">${esc(S.times[x.trip_type])}.</p><p>Questions about this booking? Call <a href="tel:${esc(S.contact.phone.replace(/\s/g, ''))}">${esc(S.contact.phone)}</a> and quote ${esc(x.ref)}.</p></div>`;
      } catch (err) { msg.innerHTML = `<div class="err" role="alert">${esc(err.message)}</div>`; }
    },
  };

  // ---------- router ----------
  const ROUTES = [
    [/^\/?$/, home], [/^\/boats$/, boatsPage], [/^\/boat\/(\d+)$/, boatPage], [/^\/saved$/, savedPage],
    [/^\/experiences$/, experiencesPage], [/^\/packages$/, packagesPage], [/^\/guide$/, guideIndex], [/^\/guide\/([\w-]+)$/, guidePost],
    [/^\/gallery$/, galleryPage], [/^\/about$/, aboutPage], [/^\/contact$/, contactPage], [/^\/faq$/, faqPage],
    [/^\/cancellation$/, () => policyPage('cancellation')], [/^\/terms$/, () => policyPage('terms')], [/^\/privacy$/, () => policyPage('privacy')], [/^\/shuttle$/, () => policyPage('shuttle')],
    [/^\/my-booking$/, myBooking],
  ];
  async function route() {
    const h = location.hash.slice(1) || '/', [path, qs] = h.split('?'), params = new URLSearchParams(qs || '');
    for (const [re, fn] of ROUTES) { const m = path.match(re); if (m) { try { await fn(m, params); } catch (e) { console.error(e); render('', failBox()); } return; } }
    notFound();
  }
  $('#menuBtn').addEventListener('click', () => { const n = $('#nav'); const open = n.classList.toggle('open'); $('#menuBtn').setAttribute('aria-expanded', String(open)); });
  window.addEventListener('hashchange', route);
  footer();
  route();
})();
