// Renders the icon pose and its Icon Composer layers from icon/still.html.
// Usage: NODE_PATH=/usr/lib/node_modules node tools/export_icon.mjs   (run from docs/design/gari/fable)
import { createRequire } from 'module'; import path from 'path';
const require = createRequire(import.meta.url);
const { chromium } = require('playwright');
const browser = await chromium.launch({ executablePath: '/usr/bin/google-chrome', args: ['--no-sandbox', '--allow-file-access-from-files'] });
const page = await browser.newPage({ viewport: { width: 1024, height: 1024 }, deviceScaleFactor: 1 });
page.on('pageerror', e => console.error('PAGE ERROR', e.message));
const shots = [['', 'icon/icon-1024.png'], ['dark=1', 'icon/icon-dark-1024.png'],
  ['only=background', 'icon/layers/1-background.png'], ['only=scroll', 'icon/layers/2-scroll.png'],
  ['only=writing', 'icon/layers/3-writing.png'], ['only=feather', 'icon/layers/4-feather.png'],
  ['only=background&dark=1', 'icon/layers/1-background-dark.png']];
for (const [q, out] of shots) {
  await page.goto('file://' + path.resolve('icon/still.html') + '?capture=1&' + q);
  await page.evaluate(() => window.ready);
  await page.locator('#stage canvas').screenshot({ path: out, omitBackground: true });
  console.log(out);
}
await browser.close();
