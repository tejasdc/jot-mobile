#!/usr/bin/env node
// After a deploy, clear Cloudflare's copy of every published file's address on the subdomain.
// Before a deploy, a request for a file that does not exist yet can be answered with the page itself,
// and Cloudflare would keep that wrong answer under the file's name for a year. This removes it.
//   node landing/purge-published.mjs        (token: the one Cloudflare token in ~/.config/cloudflare/deploy.env)
import { readFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const site = JSON.parse(readFileSync(resolve(root, 'landing/brand.json'), 'utf8')).url;
const files = JSON.parse(readFileSync(resolve(root, '.publish.json'), 'utf8')).files.filter((f) => f.startsWith('landing/built/'));
const zone = 'e128a6235b134287c35de5f0f484335f'; // tejas.nyc
const token = process.env.CLOUDFLARE_API_TOKEN
  || (readFileSync(resolve(homedir(), '.config/cloudflare/deploy.env'), 'utf8').match(/^(?:export\s+)?CLOUDFLARE_API_TOKEN=["']?([^"'\n]+)/m) || [])[1];
if (!token) { console.error('purge: no CLOUDFLARE_API_TOKEN'); process.exit(1); }
const urls = [site, ...files.map((f) => site + f)];
for (let i = 0; i < urls.length; i += 30) {
  const reply = await fetch(`https://api.cloudflare.com/client/v4/zones/${zone}/purge_cache`, {
    method: 'POST', headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
    body: JSON.stringify({ files: urls.slice(i, i + 30) }),
  });
  const body = await reply.json();
  if (!body.success) { console.error('purge failed:', JSON.stringify(body.errors)); process.exit(1); }
}
console.log(`purged ${urls.length} addresses on ${site}`);
