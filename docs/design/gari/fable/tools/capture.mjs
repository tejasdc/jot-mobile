// Renders an animation page to frames by stepping its clock, then ffmpeg makes MP4 + GIF.
// Usage: NODE_PATH=/usr/lib/node_modules node capture.mjs <page.html> <out-basename> [fps] [scale]
// The page must expose window.DURATION (seconds), window.renderAt(t) and window.ready (a Promise).
import { createRequire } from 'module';
import { execFileSync } from 'child_process';
import fs from 'fs'; import path from 'path'; import os from 'os';
const require = createRequire(import.meta.url);
const { chromium } = require('playwright');
const [page_, out, fpsArg, scaleArg] = process.argv.slice(2);
const fps = +(fpsArg || 30), scale = +(scaleArg || 1);
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'gari-frames-'));
const browser = await chromium.launch({ executablePath: '/usr/bin/google-chrome', args: ['--no-sandbox', '--allow-file-access-from-files'] });
const page = await browser.newPage({ viewport: { width: 1200, height: 1200 }, deviceScaleFactor: scale });
page.on('pageerror', e => { console.error('PAGE ERROR', e.message); });
await page.goto('file://' + path.resolve(page_) + '?capture=1');
await page.evaluate(() => window.ready);
const dur = await page.evaluate(() => window.DURATION);
const n = Math.round(dur * fps);
const stage = page.locator('#stage');
for (let i = 0; i < n; i++) {
  await page.evaluate(t => window.renderAt(t), i / fps);
  await stage.screenshot({ path: path.join(dir, String(i).padStart(4, '0') + '.png') });
}
await browser.close();
const inp = ['-y', '-loglevel', 'error', '-framerate', String(fps), '-i', path.join(dir, '%04d.png')];
execFileSync('ffmpeg', [...inp, '-vf', 'pad=ceil(iw/2)*2:ceil(ih/2)*2', '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-crf', '18', '-movflags', '+faststart', out + '.mp4']);
execFileSync('ffmpeg', [...inp, '-vf', `fps=15,scale='min(420,iw)':-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=96[p];[b][p]paletteuse=dither=sierra2_4a`, out + '.gif']);
// contact strip of 6 evenly spaced frames for checking without playing the clip
execFileSync('ffmpeg', ['-y', '-loglevel', 'error', '-i', out + '.mp4', '-vf', `select='not(mod(n\\,${Math.max(1, Math.floor(n / 6))}))',scale=320:-1,tile=6x1`, '-frames:v', '1', out + '-strip.png']);
fs.rmSync(dir, { recursive: true });
console.log(out, n, 'frames');
