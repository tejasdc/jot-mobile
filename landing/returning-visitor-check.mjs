#!/usr/bin/env node
// The returning-visitor check for the Gari landing page.
//
// A publish is only safe if someone who already has the page open, or visited it earlier today,
// gets the whole new page on an ordinary reload. On 2026-12-11 the new HTML reached a browser
// that still held the previous style.css for four hours, and the page came out broken.
//
//   node landing/returning-visitor-check.mjs before <folder>   run BEFORE publishing
//   node landing/returning-visitor-check.mjs after  <folder>   run AFTER publishing; exits 1 on a fault
//
// "before" visits the live page in two browser profiles kept in <folder> (a wide Retina desktop
// window and a phone), so their caches hold what a real visitor's would. "after" reopens those
// same profiles, reloads normally (no hard refresh), screenshots both and checks the result.
//
// --pin <address path>=<file> answers that address from a local file in both steps, the way a
// browser cache holding an old copy would (for example the stylesheet of an earlier publish).
import { createRequire } from 'node:module';
import { mkdirSync, readFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { resolve } from 'node:path';

const [step, folderArg, ...rest] = process.argv.slice(2);
if (!['before', 'after'].includes(step) || !folderArg) {
  console.error('usage: returning-visitor-check.mjs before|after <folder> [--url <page>] [--pin <path>=<file>]');
  process.exit(2);
}
const option = (name) => { const at = rest.indexOf(name); return at === -1 ? null : rest[at + 1]; };
const url = option('--url') || 'https://gari.tejas.nyc/';
const pin = option('--pin');
const folder = resolve(folderArg);
mkdirSync(folder, { recursive: true });

// Playwright comes from the personal site's checkout, which the publish route already needs.
const { chromium } = createRequire(resolve(homedir(), 'workspace/chann-app/package.json'))('playwright');

const visitors = [
  { name: 'desktop', viewport: { width: 2350, height: 1400 }, deviceScaleFactor: 2 },
  { name: 'phone', viewport: { width: 390, height: 844 }, deviceScaleFactor: 3, isMobile: true, hasTouch: true },
];
const hashedName = /\.[0-9a-f]{12}\.[a-z0-9]+$/;
const faults = [];

for (const visitor of visitors) {
  const { name, ...settings } = visitor;
  const context = await chromium.launchPersistentContext(resolve(folder, `profile-${name}`), {
    channel: 'chrome', chromiumSandbox: false, ...settings,
  });
  const page = context.pages()[0] || await context.newPage();
  if (pin) {
    const [path, file] = pin.split('=');
    await page.route((address) => address.pathname === `/${path.replace(/^\//, '')}`, (route) =>
      route.fulfill({ body: readFileSync(file), contentType: 'text/css', headers: { 'cache-control': 'public, max-age=14400' } }));
  }
  const loaded = [];
  page.on('response', (response) => loaded.push(response));

  const document = await page.goto(url, { waitUntil: 'load' });
  if (step === 'after') { loaded.length = 0; await page.reload({ waitUntil: 'load' }); }
  await page.waitForTimeout(2500);
  await page.screenshot({ path: resolve(folder, `${step}-${name}-first-screen.png`) });
  await page.screenshot({ path: resolve(folder, `${step}-${name}.png`), fullPage: true });

  if (step === 'after') {
    const fault = (text) => faults.push(`${name}: ${text}`);
    const origin = new URL(url).origin;
    const pageCache = (document.headers()['cache-control'] || '');
    if (!/no-cache|max-age=0/.test(pageCache)) fault(`the page itself may be kept without asking the server (Cache-Control: ${pageCache || 'none'})`);
    for (const response of loaded) {
      const address = new URL(response.url());
      if (address.origin !== origin || address.pathname === new URL(url).pathname) continue;
      if (!hashedName.test(address.pathname)) fault(`${address.pathname} is loaded under a name without a content hash`);
      else if (!/immutable/.test(response.headers()['cache-control'] || '')) fault(`${address.pathname} is not served as immutable`);
    }
    const seen = await page.evaluate(() => {
      const box = (el) => el.getBoundingClientRect();
      const out = [];
      if (document.documentElement.scrollWidth > innerWidth + 1) out.push('the page scrolls sideways');
      for (const img of document.images) if (getComputedStyle(img).display !== 'none' && !img.naturalWidth) out.push(`a picture did not load: ${img.src}`);
      // Nothing waits for a scroll or a script to appear, and no column of words is squeezed.
      for (const el of document.querySelectorAll('main h1, main h2, main h3, main p, main li, main img, main video')) {
        if (getComputedStyle(el).display === 'none') continue;
        for (let up = el; up && up !== document.body; up = up.parentElement) {
          const style = getComputedStyle(up);
          if (style.opacity === '0' || style.visibility === 'hidden') { out.push(`hidden until something reveals it: ${el.tagName} "${(el.textContent || '').trim().slice(0, 40)}"`); break; }
        }
        if (/^(P|LI|H2|H3)$/.test(el.tagName) && (el.textContent || '').trim().length > 40 && box(el).width < 220) out.push(`a squeezed column (${Math.round(box(el).width)}px): "${el.textContent.trim().slice(0, 40)}"`);
      }
      const sheet = [...document.styleSheets].some((s) => s.href && s.cssRules.length > 20);
      if (!sheet) out.push('the stylesheet did not apply');
      const last = box([...document.querySelectorAll('main > section')].pop()), foot = document.querySelector('footer');
      const lastWords = Math.max(...[...document.querySelectorAll('#name .entry, #name .beta')].map((e) => box(e).bottom));
      if (!foot) out.push('the "made by tejas.nyc" line is missing'); else if (box(foot).top < lastWords - 1) out.push('the "made by tejas.nyc" line overlaps the page');
      const film = document.querySelector('video');
      const toggle = document.getElementById('film-toggle');
      if (film && (film.paused || film.readyState < 2 || getComputedStyle(film).visibility !== 'visible')) out.push('the hero animation is not playing');
      if (toggle && (toggle.hidden || toggle.dataset.state !== 'playing')) out.push('the Play/Pause button does not show that the animation is playing');
      return out;
    });
    seen.forEach(fault);
  }
  await context.close();
}

// Every published file, this publish's and the earlier ones kept for open tabs, must come back as
// itself from a cold edge (a fresh query string), never as the page; a missing address must be a 404.
if (step === 'after') {
  const here = resolve(new URL('.', import.meta.url).pathname, '..');
  const published = JSON.parse(readFileSync(resolve(here, '.publish.json'), 'utf8')).files.filter((f) => f.startsWith('landing/built/'));
  const cold = `cold=${Date.now()}`;
  for (const file of published) {
    const reply = await fetch(`${new URL(file, url)}?${cold}`, { method: 'HEAD' });
    const type = reply.headers.get('content-type') || '';
    if (!reply.ok || /text\/html/.test(type)) faults.push(`${file} answers ${reply.status} ${type} from a cold edge`);
  }
  const gone = await fetch(`${new URL('landing/built/not-a-file.000000000000.css', url)}?${cold}`, { method: 'HEAD' });
  if (gone.status !== 404) faults.push(`a missing file answers ${gone.status}, not 404`);
  else if (/immutable/.test(gone.headers.get('cache-control') || '')) console.log('note: the 404 for a missing file carries the immutable header');
}

// The TestFlight action must match what Apple shows a stranger on the public invite.
if (step === 'after') {
  const html = await (await fetch(url, { cache: 'no-store' })).text();
  const invite = (html.match(/https:\/\/testflight\.apple\.com\/join\/[A-Za-z0-9]+/) || [])[0];
  const shownOpen = /data-testflight="open"/.test(html), shownClosed = /data-testflight="closed"/.test(html);
  if (shownOpen === shownClosed) faults.push('the page shows both or neither TestFlight state');
  if (shownOpen && !invite) faults.push('the page offers TestFlight without the invite link');
  const inviteUrl = invite || option('--invite');
  if (inviteUrl) {
    const apple = await (await fetch(inviteUrl, { headers: { 'user-agent': 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1' } })).text();
    const closed = /accepting any new testers|beta is full|no longer available/i.test(apple);
    if (closed && shownOpen) faults.push('the page links to TestFlight, but Apple says the beta is not accepting testers');
    if (!closed && shownClosed) faults.push('Apple is accepting testers on the public link, but the page still says the beta is not open: set testFlightOpen to true');
  } else if (shownClosed) console.log('TestFlight: shown as not open; pass --invite <link> to compare with Apple.');
}

console.log(`${step}: screenshots in ${folder}`);
if (faults.length) { console.error(`returning-visitor check FAILED:\n- ${faults.join('\n- ')}`); process.exit(1); }
if (step === 'after') console.log('returning-visitor check passed: a normal reload shows the whole new page.');
