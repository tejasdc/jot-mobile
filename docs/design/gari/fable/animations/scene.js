// Shared stage for every Gari animation. All drawn art (scroll, feather, handwriting) is the
// image-model art in ../layers; this file only places, masks, tints and moves it.
// A page calls Gari.mount({duration, draw}) and gets a live preview plus the stepping clock the
// capture tool uses (window.renderAt).
(function () {
  const G = window.GARI_LAYERS;            // geometry written by tools/build_layers.py
  const S = 1024;                          // logical stage size
  const img = {};
  const INK = [58, 36, 18], GOLD = [201, 146, 46];

  const clamp = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x));
  const lerp = (a, b, t) => a + (b - a) * t;
  const smooth = t => { t = clamp(t); return t * t * (3 - 2 * t); };
  const easeOut = t => 1 - Math.pow(1 - clamp(t), 4);           // quart: arrivals
  const easeInOut = t => { t = clamp(t); return t < .5 ? 8 * t * t * t * t : 1 - Math.pow(-2 * t + 2, 4) / 2; }; // on-stage moves
  const span = (t, a, b) => clamp((t - a) / (b - a));
  const mix = (c1, c2, t) => `rgb(${c1.map((v, i) => Math.round(lerp(v, c2[i], t))).join(',')})`;

  function loadImage(name, src) {
    return new Promise((res, rej) => { const i = new Image(); i.onload = () => { img[name] = i; res(); }; i.onerror = rej; i.src = src; });
  }
  const base = (document.currentScript.getAttribute('data-layers') || '../layers/');
  const ready = Promise.all([
    loadImage('scroll', base + G.scroll.src), loadImage('scrollShadow', base + G.scroll.shadow),
    loadImage('rollL', base + G.scroll.rollL.src), loadImage('rollR', base + G.scroll.rollR.src),
    loadImage('sheet', base + G.scroll.sheet.src),
    loadImage('feather', base + G.feather.src), loadImage('featherShadow', base + G.feather.shadow),
    loadImage('writing', base + G.writing.src),
  ]);

  const scratch = document.createElement('canvas');

  // ---- ground --------------------------------------------------------------------------
  function ground(ctx, dark, clear) {
    ctx.setTransform(ctx.canvas.width / S, 0, 0, ctx.canvas.width / S, 0, 0);
    ctx.globalAlpha = 1; ctx.globalCompositeOperation = 'source-over'; ctx.filter = 'none';
    if (clear) { ctx.clearRect(0, 0, S, S); return; }
    ctx.fillStyle = dark ? G.bgDark : G.bg; ctx.fillRect(0, 0, S, S);
  }

  // How much of a finished line is left, by how far up the paper it has travelled (q = slot,
  // V-1 is the line under the nib). Lines thin out and leave from their left end first: the
  // words go in the order they were written.
  function aged(q) {
    const V = G.paper.slots, a = clamp((V - 1 - q) / (V - 1));
    return { alpha: q < 0 ? clamp(1 + q) * 0.10 : lerp(1, 0.10, smooth(Math.pow(a, 1.15))), from: clamp((a - 0.42) / 0.58) * 0.85 };
  }

  // The icon pose: what the app icon shows, and frame zero of every animation.
  //   only: draw a single layer on a clear ground (for Icon Composer)   dark: the dark ground
  function still(ctx, o = {}) {
    const V = G.paper.slots, only = o.only, k0 = o.k0 ?? 12, dim = o.dark ? 'brightness(0.9) saturate(0.92)' : 'none';
    ground(ctx, o.dark, !!only && only !== 'background');
    if (!only || only === 'scroll') { ctx.filter = dim; scroll(ctx, 1, 1, o.dark || !!only); ctx.filter = 'none'; }
    if (!only || only === 'writing') {
      for (let j = 1; j < V; j++) { const a = aged(V - 1 - j); line(ctx, k0 - j, V - 1 - j, { from: a.from, softFrom: 0.16, alpha: a.alpha, softTo: 0.004, to: lineEnd(k0 - j) + 0.01 }); }
      line(ctx, k0, V - 1, { to: G.paper.front + 0.004, fresh: 0.20 });
    }
    if (!only || only === 'feather') feather(ctx, G.nibAt.x, G.nibAt.y, { dark: o.dark, noShadow: !!only });
  }

  // ---- scroll --------------------------------------------------------------------------
  // open = 1 is the icon pose. Below 1 the two rolls travel toward the middle and the sheet
  // between them is clipped, which is what unrolling looks like from straight above.
  function scroll(ctx, open = 1, alpha = 1, noShadow = false) {
    const s = G.scroll, cx = (s.rollL.x + s.rollR.x + s.rollR.w) / 2;
    const lx = lerp(cx - s.rollL.w + s.rollOverlap, s.rollL.x, open);
    const rx = lerp(cx - s.rollOverlap, s.rollR.x, open);
    ctx.save(); ctx.globalAlpha = alpha;
    // shadow squeezes with the scroll
    const sw = (rx + s.rollR.w) - lx, full = (s.rollR.x + s.rollR.w) - s.rollL.x;
    if (!noShadow) { ctx.save(); ctx.translate(cx, 0); ctx.scale(sw / full, 1); ctx.translate(-cx, 0);
      ctx.drawImage(img.scrollShadow, 0, 0, S, S); ctx.restore(); }
    if (open > 0.02) {
      ctx.save(); ctx.beginPath(); ctx.rect(lx + s.rollL.w * 0.5, 0, rx + s.rollR.w * 0.5 - (lx + s.rollL.w * 0.5), S); ctx.clip();
      ctx.drawImage(img.sheet, s.sheet.x, s.sheet.y, s.sheet.w, s.sheet.h); ctx.restore();
    }
    ctx.drawImage(img.rollL, lx, s.rollL.y, s.rollL.w, s.rollL.h);
    ctx.drawImage(img.rollR, rx, s.rollR.y, s.rollR.w, s.rollR.h);
    ctx.restore();
    return { lx: lx + s.rollL.w, rx };     // visible sheet edges
  }

  // ---- handwriting ---------------------------------------------------------------------
  // One line of the handwriting texture, drawn into slot `slot` (0 = top line of the paper,
  // fractional while the text block is travelling up).
  //   from,to : fraction of the line that is present (to = the writing front)
  //   alpha   : how much of it is left (older lines fade)
  //   fresh   : width (fraction) behind the front still drawn in the appearing gold
  //   tone    : 0 ink .. 1 gold for the whole line (used by the settle wave)
  function line(ctx, k, slot, o = {}) {
    const W = G.writing, P = G.paper, ln = W.lines[((k % W.lines.length) + W.lines.length) % W.lines.length];
    const from = o.from ?? 0, to = o.to ?? 1, alpha = o.alpha ?? 1, fresh = o.fresh ?? 0, tone = o.tone ?? 0;
    if (alpha <= 0.004 || to <= from) return;
    const dw = P.w, dh = P.lineH, sx = W.x0, sw = W.x1 - W.x0, sy = ln.yc - W.strip / 2, sh = W.strip;
    const sc = 2;                           // scratch oversampling keeps the tiny strokes crisp
    scratch.width = Math.ceil(dw * sc); scratch.height = Math.ceil(dh * sc);
    const c = scratch.getContext('2d');
    const pass = (a, b, softA, softB, colour, al) => {
      if (b <= a) return;
      c.globalCompositeOperation = 'source-over'; c.globalAlpha = 1; c.clearRect(0, 0, scratch.width, scratch.height);
      c.drawImage(img.writing, sx, sy, sw, sh, 0, 0, scratch.width, scratch.height);
      c.globalCompositeOperation = 'source-in'; c.fillStyle = colour; c.fillRect(0, 0, scratch.width, scratch.height);
      const g = c.createLinearGradient(0, 0, scratch.width, 0);
      const A = clamp(a), B = clamp(b);
      g.addColorStop(0, 'rgba(0,0,0,0)'); g.addColorStop(clamp(A - softA), 'rgba(0,0,0,0)');
      g.addColorStop(A, softA ? 'rgba(0,0,0,.5)' : 'rgba(0,0,0,1)'); g.addColorStop(clamp(A + softA), 'rgba(0,0,0,1)');
      g.addColorStop(clamp(B - softB), 'rgba(0,0,0,1)'); g.addColorStop(B, softB ? 'rgba(0,0,0,.35)' : 'rgba(0,0,0,1)');
      g.addColorStop(clamp(B + softB * 0.4), 'rgba(0,0,0,0)'); g.addColorStop(1, 'rgba(0,0,0,0)');
      c.globalCompositeOperation = 'destination-in'; c.fillStyle = g; c.fillRect(0, 0, scratch.width, scratch.height);
      ctx.save(); ctx.globalAlpha = al; ctx.globalCompositeOperation = 'multiply';
      ctx.drawImage(scratch, P.x, P.y + slot * P.lineH, dw, dh); ctx.restore();
    };
    const body = mix(INK, GOLD, tone);
    if (fresh > 0) {
      const edge = Math.max(from, to - fresh);
      pass(from, edge + 0.02, o.softFrom ?? 0, 0.02, body, alpha);
      pass(edge - 0.02, to, 0.02, 0.012, mix(INK, GOLD, 1), alpha * 0.62);
    } else pass(from, to, o.softFrom ?? 0, o.softTo ?? 0.012, body, alpha);
  }

  // x on the stage for a fraction along a line, and the pen's baseline y in a slot
  const lineX = f => G.paper.x + f * G.paper.w;
  const lineY = slot => G.paper.y + (slot + 0.62) * G.paper.lineH;
  // where the ink of line k ends (fraction): the feather never writes past the ragged edge
  const lineEnd = k => { const W = G.writing, ln = W.lines[((k % W.lines.length) + W.lines.length) % W.lines.length]; return (ln.x1 - W.x0) / (W.x1 - W.x0); };
  const lineWords = k => { const W = G.writing, ln = W.lines[((k % W.lines.length) + W.lines.length) % W.lines.length]; return ln.words.map(([a, b]) => [(a - W.x0) / (W.x1 - W.x0), (b - W.x0) / (W.x1 - W.x0)]); };

  // ---- feather -------------------------------------------------------------------------
  // (x, y) is where the nib is. rot is extra rotation about the nib in radians (positive leans
  // the plume toward the right). lift raises the whole feather off the paper: the shadow slides
  // away and softens, which is the only cue that it is floating.
  function feather(ctx, x, y, o = {}) {
    const F = G.feather, rot = o.rot ?? 0, lift = o.lift ?? 0, alpha = o.alpha ?? 1, dark = o.dark;
    const s = F.scale * (1 + lift * 0.0009);
    // shadow: pinned at the nib when writing, opening like scissors toward the plume
    if (!o.noShadow) {
    ctx.save(); ctx.globalAlpha = alpha * lerp(dark ? 0.5 : 0.26, 0.12, clamp(lift / 90));
    ctx.filter = `blur(${(5 + lift * 0.22).toFixed(1)}px)`;
    ctx.translate(x + lift * 0.42, y + lift * 0.72); ctx.rotate(rot + 0.05 + lift * 0.0006); ctx.scale(s, s);
    ctx.drawImage(img.featherShadow, -F.nib.x, -F.nib.y); ctx.restore(); }
    ctx.save(); ctx.globalAlpha = alpha; ctx.translate(x, y - lift * 0.35); ctx.rotate(rot); ctx.scale(s, s);
    ctx.drawImage(img.feather, -F.nib.x, -F.nib.y); ctx.restore();
  }

  // ---- page plumbing -------------------------------------------------------------------
  function mount({ duration, draw, size = 560, hold = 0 }) {
    const stage = document.getElementById('stage');
    const cv = document.createElement('canvas'); cv.width = cv.height = S; cv.style.width = cv.style.height = size + 'px';
    cv.style.display = 'block'; stage.appendChild(cv);
    const ctx = cv.getContext('2d');
    window.DURATION = duration + hold;
    window.renderAt = t => { ctx.save(); draw(ctx, Math.min(t, duration), t); ctx.restore(); };
    window.ready = ready.then(() => {
      window.renderAt(0);
      if (new URLSearchParams(location.search).has('capture')) return;
      const reduce = matchMedia('(prefers-reduced-motion: reduce)').matches;
      if (reduce) { window.renderAt(window.GARI_STILL ?? duration * 0.6); return; }
      const t0 = performance.now();
      const tick = now => { window.renderAt(((now - t0) / 1000) % window.DURATION); requestAnimationFrame(tick); };
      requestAnimationFrame(tick);
    });
  }

  window.Gari = { G, S, img, ready, ground, scroll, aged, still, line, lineX, lineY, lineEnd, lineWords, feather, mount,
    clamp, lerp, smooth, easeOut, easeInOut, span, mix, INK, GOLD };
})();
