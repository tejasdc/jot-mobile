// Screenshot a local page (or one element of it) with headless Chrome.
// Usage: NODE_PATH=/usr/lib/node_modules node tools/shot.mjs <page.html[?query]> <out.png> [width] [height] [scale] [selector]
import { createRequire } from 'module'; import path from 'path';
const require = createRequire(import.meta.url);
const { chromium } = require('playwright');
const [pg, out, w = 1200, h = 800, scale = 1, sel] = process.argv.slice(2);
const [file, query = ''] = pg.split('?');
const browser = await chromium.launch({ executablePath: '/usr/bin/google-chrome', args: ['--no-sandbox', '--allow-file-access-from-files'] });
const page = await browser.newPage({ viewport: { width: +w, height: +h }, deviceScaleFactor: +scale });
page.on('pageerror', e => console.error('PAGE ERROR', e.message));
page.on('console', m => { if (m.type() === 'error') console.error('CONSOLE', m.text()); });
await page.goto('file://' + path.resolve(file) + (query ? '?' + query : ''));
await page.evaluate(() => Promise.all([window.ready, document.fonts.ready]));
await page.waitForTimeout(300);
if (sel) await page.locator(sel).screenshot({ path: out, omitBackground: true });
else await page.screenshot({ path: out, fullPage: true });
await browser.close(); console.log(out);
