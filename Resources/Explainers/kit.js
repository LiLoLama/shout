/* ====================================================================
   shout. – Baukasten für Erklär-Animationen (Onboarding, Neuerungen)

   Gemeinsam genutzt von den Videos in Resources/Explainers. Jedes Video
   lädt diese Datei zuerst und ruft am Ende `startExplainer({...})`.
   Vertrag mit der App (ExplainerController): `window.explainer` mit
   play/pause/restart/setMuted, Meldungen `state` und `ended` über den
   Message-Handler „explainer“. Parameter: lang=de|en, muted, autoplay,
   keys=<Scratchpad>,<Eingang>,<Diktat>,<Umformen>, export.

   Optik: „Sculpted Monolith“ wie das Hauptfenster — mattes Graphit,
   erhabene Karten, gefräste Mulden, Tasten in Fassungen; Vermillion
   leuchtet nur, wo etwas an ist.
   ==================================================================== */
'use strict';

const W = 1600, H = 1000;
const P = new URLSearchParams(location.search);
const EXPORT = P.has('export');
const LANG = P.get('lang') === 'en' ? 'en' : 'de';
const AUTOPLAY = !EXPORT && P.get('autoplay') !== '0';
let muted = EXPORT ? false : P.get('muted') !== '0';

const keyParam = (P.get('keys') || '').split(',').map(s => s.trim());
const KEYS = {
  pad: keyParam[0] || '⌃⌥N',
  inbox: keyParam[1] || '⌃⌥I',
  dictate: keyParam[2] || (LANG === 'en' ? 'right ⌥' : 'rechte ⌥'),
  rewrite: keyParam[3] || '⌃⌥U'
};

const C = {
  bg: '#0B0B0E', ink: '#F3F0EC', mute: '#9A97A0', dim: '#66636C', live: '#FF4A0A', hot: '#FF7A35',
  hair: 'rgba(255,255,255,0.06)', line: 'rgba(255,255,255,0.10)',
  // Monolith-Töne (wie ConsoleUI.swift)
  win: '#2A2C30', winLow: '#202226', side: '#222427', cardTop: '#35383C', cardBot: '#26282B',
  well: '#1C1D20', keyTop: '#414448', keyBot: '#2B2D31', violet: '#9A8CF5', link: '#4C9BFF'
};
const RGB = { ink: [243, 240, 236], live: [255, 74, 10], mute: [154, 151, 160] };
const FAM = {
  sans: '-apple-system, "SF Pro Text", system-ui, sans-serif',
  disp: '-apple-system, "SF Pro Display", system-ui, sans-serif',
  mono: 'ui-monospace, "SF Mono", Menlo, monospace'
};

/* ---------- Zahlen, Kurven, Rauschen ---------- */
const clamp = (x, a = 0, b = 1) => x < a ? a : x > b ? b : x;
const lerp = (a, b, p) => a + (b - a) * p;
const seg = (x, a, b) => clamp((x - a) / (b - a));
const E = {
  oC: p => 1 - Math.pow(1 - p, 3),
  iC: p => p * p * p,
  ioC: p => p < 0.5 ? 4 * p * p * p : 1 - Math.pow(-2 * p + 2, 3) / 2,
  ioS: p => p * p * (3 - 2 * p),
  oB: p => { const c = 1.70158, c3 = c + 1; return 1 + c3 * Math.pow(p - 1, 3) + c * Math.pow(p - 1, 2); }
};
const vis = (x, a, b, fi = 0.4, fo = 0.4) => E.ioC(seg(x, a, a + fi)) * (1 - E.ioC(seg(x, b - fo, b)));
const pressAt = (x, d, u) => E.oC(seg(x, d - 0.06, d)) * (1 - E.ioC(seg(x, u, u + 0.12)));
const mix = (a, b, p) => `rgb(${Math.round(lerp(a[0], b[0], p))},${Math.round(lerp(a[1], b[1], p))},${Math.round(lerp(a[2], b[2], p))})`;
const hsh = i => { const s = Math.sin(i * 127.1 + 311.7) * 43758.5453; return s - Math.floor(s); };
const vn = x => { const i = Math.floor(x), f = x - i, s = f * f * (3 - 2 * f); return lerp(hsh(i), hsh(i + 1), s); };
function rng(seed) {
  return () => {
    seed |= 0; seed = seed + 0x6D2B79F5 | 0;
    let r = Math.imul(seed ^ seed >>> 15, 1 | seed);
    r = r + Math.imul(r ^ r >>> 7, 61 | r) ^ r;
    return ((r ^ r >>> 14) >>> 0) / 4294967296;
  };
}

/* ---------- Leinwand ---------- */
const cv = document.getElementById('cv');
const ctx = cv.getContext('2d');
let K = 1;   // Auflösungsfaktor
let t = 0;   // Filmzeit

function font(s, w = 500, f = 'sans') { ctx.font = `${w} ${s}px ${FAM[f]}`; }
function lsp(v) { if ('letterSpacing' in ctx) ctx.letterSpacing = v + 'px'; }
function mw(str, s, w = 500, f = 'sans', ls = 0) { font(s, w, f); lsp(ls); const m = ctx.measureText(str).width; lsp(0); return m; }
function tx(str, x, y, o = {}) {
  ctx.save();
  font(o.s ?? 24, o.w ?? 500, o.f ?? 'sans'); lsp(o.ls ?? 0);
  ctx.fillStyle = o.c ?? C.ink;
  ctx.globalAlpha *= (o.a ?? 1);
  ctx.textAlign = o.al ?? 'left';
  ctx.textBaseline = o.bl ?? 'alphabetic';
  if (o.glow) { ctx.shadowColor = o.glow; ctx.shadowBlur = o.gb ?? 12; }
  ctx.fillText(str, x, y);
  ctx.restore();
}
function rr(x, y, w, h, r) {
  w = Math.max(0, w); h = Math.max(0, h); r = Math.max(0, Math.min(r, w / 2, h / 2));
  ctx.beginPath();
  ctx.moveTo(x + r, y);
  ctx.arcTo(x + w, y, x + w, y + h, r);
  ctx.arcTo(x + w, y + h, x, y + h, r);
  ctx.arcTo(x, y + h, x, y, r);
  ctx.arcTo(x, y, x + w, y, r);
  ctx.closePath();
}
function fillRR(x, y, w, h, r, col) { rr(x, y, w, h, r); ctx.fillStyle = col; ctx.fill(); }
function strokeRR(x, y, w, h, r, col, lw = 1.5) { rr(x + lw / 2, y + lw / 2, w - lw, h - lw, r); ctx.strokeStyle = col; ctx.lineWidth = lw; ctx.stroke(); }
function shadowed(fn, blur = 50, oy = 20, a = 0.55) {
  ctx.save(); ctx.shadowColor = `rgba(0,0,0,${a})`; ctx.shadowBlur = blur; ctx.shadowOffsetY = oy; fn(); ctx.restore();
}
function glow(x, y, r, a, rgb = RGB.live) {
  if (a <= 0) return;
  const g = ctx.createRadialGradient(x, y, 0, x, y, r);
  g.addColorStop(0, `rgba(${rgb},${a})`); g.addColorStop(1, `rgba(${rgb},0)`);
  ctx.fillStyle = g; ctx.fillRect(x - r, y - r, 2 * r, 2 * r);
}
function vgrad(y0, y1, c0, c1) { const g = ctx.createLinearGradient(0, y0, 0, y1); g.addColorStop(0, c0); g.addColorStop(1, c1); return g; }

function wrapWords(str, maxW) {
  const sp = ctx.measureText(' ').width;
  const out = []; let x = 0, line = 0;
  for (const w of str.split(' ')) {
    const ww = ctx.measureText(w).width;
    if (x > 0 && x + ww > maxW) { line++; x = 0; }
    out.push({ w, x, line, ww });
    x += ww + sp;
  }
  return out;
}
// Text in Zeilen legen; liefert [{text, y, w}] und die Höhe.
function layoutLines(str, maxW, s, wt, lh) {
  font(s, wt, 'sans');
  const rows = []; let y = 0;
  for (const para of str.split('\n')) {
    if (!para) { y += lh * 0.5; continue; }
    const ws = wrapWords(para, maxW);
    const n = ws[ws.length - 1].line + 1;
    for (let k = 0; k < n; k++) {
      const text = ws.filter(q => q.line === k).map(q => q.w).join(' ');
      rows.push({ text, y, w: ctx.measureText(text).width });
      y += lh;
    }
  }
  return { rows, h: y };
}
function drawLines(lay, x, y, o) {
  lay.rows.forEach((r, i) => {
    const a = o.alphaOf ? o.alphaOf(i) : 1;
    if (a <= 0.001) return;
    tx(r.text, x, y + r.y + o.s, { s: o.s, w: o.w ?? 400, c: o.c ?? C.ink, a });
  });
}

/* ---------- Symbole (24er-Raster, Mitte = 0) ---------- */
function star4(x, y, r) {
  ctx.beginPath(); ctx.moveTo(x, y - r);
  ctx.quadraticCurveTo(x, y, x + r, y); ctx.quadraticCurveTo(x, y, x, y + r);
  ctx.quadraticCurveTo(x, y, x - r, y); ctx.quadraticCurveTo(x, y, x, y - r); ctx.fill();
}
const ICONS = {
  mic() {
    rr(-3.6, -10, 7.2, 12.5, 3.6); ctx.stroke();
    ctx.beginPath(); ctx.arc(0, -2, 7, 0.1, Math.PI - 0.1); ctx.stroke();
    ctx.beginPath(); ctx.moveTo(0, 5.2); ctx.lineTo(0, 9.5); ctx.moveTo(-4, 9.5); ctx.lineTo(4, 9.5); ctx.stroke();
  },
  capsule() { rr(-10, -6, 20, 12, 6); ctx.stroke(); },
  wand() {
    ctx.lineWidth *= 1.15;
    ctx.beginPath(); ctx.moveTo(-9, 9.5); ctx.lineTo(4.5, -4); ctx.stroke();
    star4(7.5, -7.5, 4.6); star4(-2.5, -8.5, 2.6); star4(9, 2.5, 2.6);
  },
  headphones() {
    ctx.beginPath(); ctx.arc(0, 1, 9, Math.PI, 0); ctx.stroke();
    rr(-10.5, 0, 5, 9, 2); ctx.stroke(); rr(5.5, 0, 5, 9, 2); ctx.stroke();
  },
  folder() {
    ctx.beginPath(); ctx.moveTo(-10, -6); ctx.lineTo(-10, 8); ctx.lineTo(10, 8); ctx.lineTo(10, -4); ctx.lineTo(-1, -4);
    ctx.lineTo(-3, -7); ctx.lineTo(-9, -7); ctx.closePath(); ctx.stroke();
  },
  edit() { rr(-9, -8, 15, 17, 2.5); ctx.stroke(); ctx.beginPath(); ctx.moveTo(-1, 2); ctx.lineTo(9, -8); ctx.stroke(); },
  book() { rr(-8, -10, 16, 20, 2); ctx.stroke(); ctx.beginPath(); ctx.moveTo(-4, -10); ctx.lineTo(-4, 10); ctx.stroke(); },
  clock() { ctx.beginPath(); ctx.arc(0, 0, 9, 0, Math.PI * 2); ctx.stroke(); ctx.beginPath(); ctx.moveTo(0, -5); ctx.lineTo(0, 0); ctx.lineTo(4, 2.5); ctx.stroke(); },
  chart() { [-7, 0, 7].forEach((x, i) => { rr(x - 2.5, 8 - [8, 14, 11][i], 5, [8, 14, 11][i], 1.5); ctx.stroke(); }); },
  cpu() { rr(-7, -7, 14, 14, 2.5); ctx.stroke(); rr(-3, -3, 6, 6, 1); ctx.stroke();
    ctx.beginPath(); [-3.5, 0, 3.5].forEach(o => { ctx.moveTo(o, -7); ctx.lineTo(o, -10); ctx.moveTo(o, 7); ctx.lineTo(o, 10); ctx.moveTo(-7, o); ctx.lineTo(-10, o); ctx.moveTo(7, o); ctx.lineTo(10, o); }); ctx.stroke(); },
  gear() { ctx.beginPath(); ctx.arc(0, 0, 4, 0, Math.PI * 2); ctx.stroke();
    ctx.beginPath(); for (let i = 0; i < 8; i++) { const a = i / 8 * Math.PI * 2; ctx.moveTo(Math.cos(a) * 6.5, Math.sin(a) * 6.5); ctx.lineTo(Math.cos(a) * 9.5, Math.sin(a) * 9.5); } ctx.stroke();
    ctx.beginPath(); ctx.arc(0, 0, 7, 0, Math.PI * 2); ctx.stroke(); },
  sparkles() { star4(0, 0, 8); star4(7, -7, 3.2); star4(-7, 7, 2.4); },
  doc() {
    ctx.beginPath(); ctx.moveTo(-7, -10); ctx.lineTo(3, -10); ctx.lineTo(8, -5); ctx.lineTo(8, 10); ctx.lineTo(-7, 10); ctx.closePath(); ctx.stroke();
    ctx.beginPath(); ctx.moveTo(3, -10); ctx.lineTo(3, -5); ctx.lineTo(8, -5); ctx.stroke();
    ctx.beginPath(); ctx.moveTo(-3.5, 0); ctx.lineTo(4, 0); ctx.moveTo(-3.5, 4); ctx.lineTo(2, 4); ctx.stroke();
  },
  wave() { ctx.beginPath(); [-8, -4, 0, 4, 8].forEach((x, i) => { const h = [4, 9, 13, 8, 5][i]; ctx.moveTo(x, -h / 2); ctx.lineTo(x, h / 2); }); ctx.stroke(); },
  lock() { rr(-7, -2, 14, 11, 2.5); ctx.stroke(); ctx.beginPath(); ctx.arc(0, -2, 4.5, Math.PI, 0); ctx.stroke(); },
  xmark() { ctx.beginPath(); ctx.moveTo(-4, -4); ctx.lineTo(4, 4); ctx.moveTo(4, -4); ctx.lineTo(-4, 4); ctx.stroke(); },
  check() { ctx.beginPath(); ctx.moveTo(-5, 0.3); ctx.lineTo(-1.5, 4); ctx.lineTo(5.5, -4); ctx.stroke(); },
  plane() {
    ctx.beginPath(); ctx.moveTo(-10, -1); ctx.lineTo(10, -8); ctx.lineTo(3, 9); ctx.lineTo(0, 2); ctx.closePath(); ctx.stroke();
    ctx.beginPath(); ctx.moveTo(0, 2); ctx.lineTo(10, -8); ctx.stroke();
  },
  shield() { ctx.beginPath(); ctx.moveTo(0, -10); ctx.lineTo(8, -6); ctx.lineTo(8, 1); ctx.quadraticCurveTo(8, 7, 0, 10); ctx.quadraticCurveTo(-8, 7, -8, 1); ctx.lineTo(-8, -6); ctx.closePath(); ctx.stroke(); },
  person() { ctx.beginPath(); ctx.arc(0, -4, 4.2, 0, Math.PI * 2); ctx.stroke(); ctx.beginPath(); ctx.arc(0, 10, 8, Math.PI * 1.15, Math.PI * 1.85); ctx.stroke(); }
};
function icon(name, cx, cy, s, col, o = {}) {
  ctx.save();
  ctx.globalAlpha *= (o.a ?? 1);
  ctx.translate(cx, cy); ctx.scale(s / 24, s / 24);
  ctx.strokeStyle = col; ctx.fillStyle = col;
  ctx.lineWidth = o.lw ?? 1.8; ctx.lineCap = 'round'; ctx.lineJoin = 'round';
  if (o.glow) { ctx.shadowColor = o.glow; ctx.shadowBlur = 10; }
  ICONS[name]();
  ctx.restore();
}
function spinner(cx, cy, r, a = 1) {
  const step = Math.floor(t * 12);
  ctx.save(); ctx.globalAlpha *= a; ctx.lineCap = 'round'; ctx.lineWidth = r * 0.24;
  for (let i = 0; i < 8; i++) {
    const ang = i / 8 * Math.PI * 2;
    ctx.strokeStyle = `rgba(243,240,236,${0.2 + 0.8 * (((i - step) % 8 + 8) % 8) / 7})`;
    ctx.beginPath(); ctx.moveTo(cx + Math.cos(ang) * r * 0.5, cy + Math.sin(ang) * r * 0.5);
    ctx.lineTo(cx + Math.cos(ang) * r, cy + Math.sin(ang) * r); ctx.stroke();
  }
  ctx.restore();
}
function trafficLights(x, y, r = 7, gap = 22) {
  ['#FF5F57', '#FEBC2E', '#28C840'].forEach((c, i) => { ctx.fillStyle = c; ctx.beginPath(); ctx.arc(x + i * gap, y, r, 0, Math.PI * 2); ctx.fill(); });
}
function caret(x, y, h, a = 1, blink = true) {
  if (blink && Math.floor(t / 0.53) % 2 === 1) return;
  ctx.save(); ctx.globalAlpha *= a; ctx.fillStyle = C.live; ctx.fillRect(x, y - h, 2.5, h); ctx.restore();
}

/* ====================================================================
   Monolith-Bausteine
   ==================================================================== */
// Erhabene Karte: kaum heller als der Grund, weiche Lichtkante oben.
function mCard(x, y, w, h, r = 16) {
  shadowed(() => fillRR(x, y, w, h, r, C.cardBot), 26, 12, 0.55);
  fillRR(x, y, w, h, r, vgrad(y, y + h, C.cardTop, C.cardBot));
  ctx.save(); rr(x, y, w, h, r); ctx.clip();
  const g = ctx.createLinearGradient(0, y, 0, y + Math.min(h, 60));
  g.addColorStop(0, 'rgba(255,255,255,0.10)'); g.addColorStop(1, 'rgba(255,255,255,0)');
  ctx.strokeStyle = g; ctx.lineWidth = 3; rr(x + 1, y + 1, w - 2, h - 2, r); ctx.stroke();
  ctx.restore();
}
// Gefräste Mulde: dunkler, Innenschatten oben, Lichtkante unten.
function mWell(x, y, w, h, r = 12, depth = 1) {
  fillRR(x, y, w, h, r, C.well);
  ctx.save(); rr(x, y, w, h, r); ctx.clip();
  ctx.shadowColor = `rgba(0,0,0,${0.85 * depth})`; ctx.shadowBlur = 14; ctx.shadowOffsetY = 6;
  ctx.strokeStyle = 'rgba(0,0,0,1)'; ctx.lineWidth = 10; rr(x - 5, y - 5, w + 10, h + 10, r + 5); ctx.stroke();
  ctx.restore();
  ctx.save(); rr(x, y, w, h, r); ctx.clip();
  const g = ctx.createLinearGradient(0, y + h - 14, 0, y + h);
  g.addColorStop(0, 'rgba(255,255,255,0)'); g.addColorStop(1, 'rgba(255,255,255,0.07)');
  ctx.strokeStyle = g; ctx.lineWidth = 2; rr(x + 1, y + 1, w - 2, h - 2, r); ctx.stroke();
  ctx.restore();
}
// Orange leuchtender Rand (Lichtleiter), dicht an der Form am hellsten.
function litRim(x, y, w, h, r, k = 1) {
  if (k <= 0) return;
  ctx.save();
  ctx.save(); rr(x, y, w, h, r); ctx.clip();
  ctx.shadowColor = `rgba(255,74,10,${0.7 * k})`; ctx.shadowBlur = 12;
  ctx.strokeStyle = `rgba(255,74,10,${0.55 * k})`; ctx.lineWidth = 6; rr(x - 2, y - 2, w + 4, h + 4, r + 2); ctx.stroke();
  ctx.restore();
  ctx.shadowColor = `rgba(255,74,10,${0.6 * k})`; ctx.shadowBlur = 10;
  strokeRR(x, y, w, h, r, `rgba(255,96,40,${0.9 * k})`, 1.6);
  ctx.restore();
}
// Taste in eingelassener Fassung. lit: gewählt (eingedrückt, Rand leuchtet).
function mKey(x, y, w, h, r, label, o = {}) {
  const lit = o.lit ?? 0, press = Math.max(o.press ?? 0, lit * 0.6);
  fillRR(x - 4, y - 4, w + 8, h + 8, r + 4, '#141517');
  ctx.save(); rr(x - 4, y - 4, w + 8, h + 8, r + 4); ctx.clip();
  ctx.shadowColor = 'rgba(0,0,0,0.9)'; ctx.shadowBlur = 6; ctx.shadowOffsetY = 2;
  ctx.strokeStyle = '#000'; ctx.lineWidth = 6; rr(x - 7, y - 7, w + 14, h + 14, r + 7); ctx.stroke();
  ctx.restore();
  const off = press * 1.5;
  if (press < 0.5) shadowed(() => fillRR(x, y + off, w, h, r, C.keyBot), 4, 2, 0.6);
  fillRR(x, y + off, w, h, r, press > 0.5 ? vgrad(y, y + h, '#222427', '#1B1C1F') : vgrad(y, y + h, C.keyTop, C.keyBot));
  if (press <= 0.5) {
    ctx.save(); rr(x, y + off, w, h, r); ctx.clip();
    ctx.strokeStyle = vgrad(y, y + h * 0.5, 'rgba(255,255,255,0.16)', 'rgba(255,255,255,0)'); ctx.lineWidth = 2;
    rr(x + 1, y + off + 1, w - 2, h - 2, r); ctx.stroke(); ctx.restore();
  }
  litRim(x, y + off, w, h, r, lit);
  if (label) tx(label, x + w / 2, y + off + h / 2 + 1, {
    s: o.s ?? 18, w: o.w ?? (lit > 0.5 ? 600 : 500), f: o.f ?? 'sans', al: 'center', bl: 'middle',
    c: o.c ?? (lit > 0.5 ? C.ink : (o.dim ? C.mute : C.ink))
  });
}
// Kippschalter wie in der App.
function mSwitch(x, y, on, s = 1) {
  const w = 46 * s, h = 26 * s;
  fillRR(x, y, w, h, h / 2, on > 0.5 ? C.live : C.well);
  if (on > 0.5) { ctx.save(); ctx.shadowColor = 'rgba(255,74,10,0.35)'; ctx.shadowBlur = 10; fillRR(x, y, w, h, h / 2, C.live); ctx.restore(); }
  const kx = lerp(x + 3 * s, x + w - 23 * s, E.ioC(on));
  shadowed(() => { ctx.fillStyle = vgrad(y, y + h, '#E2E2E5', '#C2C2C7'); ctx.beginPath(); ctx.arc(kx + 10 * s, y + h / 2, 10 * s, 0, Math.PI * 2); ctx.fill(); }, 4, 2, 0.45);
}
function led(x, y, on = 1, r = 4) {
  if (on > 0.05) { glow(x, y, r * 4, 0.45 * on); }
  ctx.fillStyle = on > 0.05 ? mix([60, 40, 34], RGB.live, on) : '#2A2B2E';
  ctx.beginPath(); ctx.arc(x, y, r, 0, Math.PI * 2); ctx.fill();
}

/* ---------- Große Tastenkappe für Tastendrücke ---------- */
const KEY_NAMES = { '⌃': 'control', '⌥': 'option', '⇧': 'shift', '⌘': 'command', '⏎': 'return' };
function splitKeys(s) {
  if (/\s/.test(s)) return [s];                 // „rechte ⌥“ ist eine Taste
  const out = []; let rest = '';
  for (const ch of Array.from(s)) { if ('⌃⌥⇧⌘'.includes(ch) && !rest) out.push(ch); else rest += ch; }
  if (rest) out.push(rest);
  return out;
}
function capWidth(glyph, size) {
  if (Array.from(glyph).length <= 1) return size;
  return Math.max(size, mw(glyph, size * 0.34, 500, 'mono') + size * 0.55);
}
function bigCap(x, cy, w, s, glyph, press) {
  const r = s * 0.2, y = cy - s / 2, off = press * s * 0.06;
  fillRR(x - 6, y - 6, w + 12, s + 12, r + 6, '#101113');
  ctx.save(); rr(x - 6, y - 6, w + 12, s + 12, r + 6); ctx.clip();
  ctx.shadowColor = 'rgba(0,0,0,0.9)'; ctx.shadowBlur = 10; ctx.shadowOffsetY = 3;
  ctx.strokeStyle = '#000'; ctx.lineWidth = 8; rr(x - 10, y - 10, w + 20, s + 20, r + 10); ctx.stroke();
  ctx.restore();
  ctx.save(); ctx.shadowColor = 'rgba(0,0,0,0.6)'; ctx.shadowBlur = 10 * (1 - press); ctx.shadowOffsetY = 5 * (1 - press);
  fillRR(x, y + off, w, s, r, press > 0.5 ? vgrad(y, y + s, '#2A2C30', '#202225') : vgrad(y, y + s, '#45484D', '#2D2F33'));
  ctx.restore();
  ctx.save(); rr(x, y + off, w, s, r); ctx.clip();
  ctx.strokeStyle = vgrad(y, y + s * 0.5, `rgba(255,255,255,${0.18 * (1 - press)})`, 'rgba(255,255,255,0)'); ctx.lineWidth = 2.5;
  rr(x + 1, y + off + 1, w - 2, s - 2, r); ctx.stroke(); ctx.restore();
  litRim(x, y + off, w, s, r, press);
  const single = Array.from(glyph).length <= 1;
  const name = KEY_NAMES[glyph];
  const col = mix(RGB.ink, [255, 140, 90], press);
  tx(glyph, x + w / 2, y + off + s * (name ? 0.42 : 0.5), { s: single ? s * 0.42 : s * 0.32, w: 500, f: single ? 'sans' : 'mono', c: col, al: 'center', bl: 'middle' });
  if (name) tx(name, x + w / 2, y + off + s * 0.8, { s: Math.max(12, s * 0.15), w: 500, c: C.mute, al: 'center', bl: 'middle' });
}
function keyRow(str, x, cy, size, press, gap = 16) {
  const caps = splitKeys(str);
  const ws = caps.map(g => capWidth(g, size));
  const total = ws.reduce((a, b) => a + b, 0) + gap * (caps.length - 1);
  let cx = x;
  caps.forEach((g, i) => { bigCap(cx, cy, ws[i], size, g, press); cx += ws[i] + gap; });
  return total;
}
function rowWidth(str, size, gap = 16) {
  const caps = splitKeys(str);
  return caps.reduce((a, g) => a + capWidth(g, size), 0) + gap * (caps.length - 1);
}

/* ---------- Die Pille (wie RecordingIndicator, vergrößert) ---------- */
let _liveCv = null;
function liveCanvas(w, h) {
  if (!_liveCv) _liveCv = document.createElement('canvas');
  if (_liveCv.width !== w || _liveCv.height !== h) { _liveCv.width = Math.max(1, w); _liveCv.height = Math.max(1, h); }
  return _liveCv;
}
const PILL_W = [0.55, 0.78, 0.93, 1.0, 0.93, 0.78, 0.55];
// o: { a, level (0…1), words: [{w, born}], mode: 'live'|'level'|'processing', S }
function pillShape(cx, cy, w, h) { rr(cx - w / 2, cy - h / 2, w, h, h / 2); }
function pill(cx, cy, o) {
  const a = o.a ?? 1; if (a <= 0.001) return;
  const S = o.S ?? 2, live = o.mode === 'live';
  const w = (live ? 232 : (o.mode === 'processing' ? 96 : 111)) * S, h = (live ? 36 : 34) * S;
  const lv = clamp(o.level ?? 0.4);
  ctx.save(); ctx.globalAlpha *= a;
  ctx.translate(cx, cy); const sc = lerp(0.86, 1, a); ctx.scale(sc, sc); ctx.translate(-cx, -cy);
  // Licht des Rands auf der Fläche darunter (folgt der Form der Kapsel)
  if (o.mode !== 'processing') {
    ctx.save(); ctx.shadowColor = `rgba(255,74,10,${0.35 + 0.35 * lv})`; ctx.shadowBlur = 28 * S;
    ctx.strokeStyle = `rgba(255,74,10,${0.12 + 0.12 * lv})`; ctx.lineWidth = 10 * S;
    pillShape(cx, cy, w, h); ctx.stroke(); ctx.restore();
  }
  shadowed(() => { pillShape(cx, cy, w, h); ctx.fillStyle = vgrad(cy - h / 2, cy + h / 2, '#34363A', '#141416'); ctx.fill(); }, 18, 8, 0.55);
  // Rand: Lichtleiter mit Pegel
  if (o.mode === 'processing') { ctx.save(); pillShape(cx, cy, w, h); ctx.strokeStyle = 'rgba(255,255,255,0.12)'; ctx.lineWidth = 1.5; ctx.stroke(); ctx.restore(); }
  else {
    ctx.save(); ctx.shadowColor = `rgba(255,74,10,${0.75})`; ctx.shadowBlur = (6 + 10 * lv) * S * 0.6;
    pillShape(cx, cy, w - 2, h - 2); ctx.strokeStyle = `rgba(255,${100 + 30 * lv},50,${0.6 + 0.4 * lv})`; ctx.lineWidth = (1.2 + 0.8 * lv) * S; ctx.stroke(); ctx.restore();
  }
  // Knöpfe ✕ und ✓
  if (o.mode !== 'processing') {
    const br = 11 * S, bx0 = cx - w / 2 + h / 2, bx1 = cx + w / 2 - h / 2;
    ctx.fillStyle = '#3A3C40'; ctx.beginPath(); ctx.arc(bx0, cy, br, 0, Math.PI * 2); ctx.fill();
    icon('xmark', bx0, cy, 13 * S, '#E5E3E8', { lw: 2.2 });
    ctx.save(); ctx.shadowColor = 'rgba(255,74,10,0.6)'; ctx.shadowBlur = 8;
    ctx.fillStyle = vgrad(cy - br, cy + br, C.hot, C.live); ctx.beginPath(); ctx.arc(bx1, cy, br, 0, Math.PI * 2); ctx.fill(); ctx.restore();
    icon('check', bx1, cy, 13 * S, '#fff', { lw: 2.4 });
  }
  if (o.mode === 'processing') {
    spinner(cx, cy, 8 * S, 1);
  } else if (live) {
    // Wie LiveWordsView: Wörter nur zwischen ✕ und ✓. Passt die Reihe, steht sie
    // mittig; sonst rechtsbündig (das neueste Wort bleibt ganz) und läuft links weich aus.
    const words = o.words || [];
    const br = 11 * S, inL = cx - w / 2 + h / 2 + br + 6 * S, inR = cx + w / 2 - h / 2 - br - 6 * S, inW = inR - inL;
    const fs = 15 * S, sp = 4.5 * S;
    const widths = words.map((q, i) => mw(q.w, fs, i === words.length - 1 ? 600 : 500));
    const total = widths.reduce((s2, v) => s2 + v, 0) + sp * Math.max(0, words.length - 1);
    let x = total <= inW ? cx - total / 2 : inR - total;
    const off = liveCanvas(Math.ceil(inW * K), Math.ceil(h * K));
    const oc = off.getContext('2d');
    oc.setTransform(1, 0, 0, 1, 0, 0); oc.clearRect(0, 0, off.width, off.height);
    oc.setTransform(K, 0, 0, K, -inL * K, -(cy - h / 2) * K);
    oc.textBaseline = 'alphabetic';
    words.forEach((q, i) => {
      const fresh = E.oC(seg(t, q.born, q.born + 0.18));
      const age = words.length - 1 - i;
      oc.globalAlpha = fresh;
      oc.font = `${age === 0 ? 600 : 500} ${fs}px ${FAM.sans}`;
      oc.fillStyle = age === 0 ? C.ink : age === 1 ? '#B9B6BE' : '#8A8790';
      oc.fillText(q.w, x, cy + 5.5 * S + (1 - fresh) * 3 * S);
      x += widths[i] + sp;
    });
    if (total > inW) {
      oc.setTransform(1, 0, 0, 1, 0, 0); oc.globalAlpha = 1;
      oc.globalCompositeOperation = 'destination-in';
      const g = oc.createLinearGradient(0, 0, off.width, 0);
      g.addColorStop(0, 'rgba(0,0,0,0)'); g.addColorStop(0.14, 'rgba(0,0,0,1)'); g.addColorStop(1, 'rgba(0,0,0,1)');
      oc.fillStyle = g; oc.fillRect(0, 0, off.width, off.height);
      oc.globalCompositeOperation = 'source-over';
    }
    // In die aktuelle Transformation zeichnen (Skalierung der Pille bleibt erhalten).
    ctx.drawImage(off, inL, cy - h / 2, inW, h);
  } else {
    const bw = 2.8 * S, gap = 2.5 * S, total = 7 * bw + 6 * gap;
    for (let i = 0; i < 7; i++) {
      const l = clamp((0.3 + 0.7 * vn(t * 6 + i * 0.9)) * PILL_W[i] * (0.4 + 0.6 * lv));
      const len = (3 + 18 * l) * S;
      fillRR(cx - total / 2 + i * (bw + gap), cy - len / 2, bw, len, bw / 2, '#ECEAEE');
    }
  }
  ctx.restore();
}
// Wörter, die nacheinander gesprochen werden: [{w, born}] bis zur Zeit t.
function spokenWords(list, t0, t1) {
  const out = [];
  list.forEach((w, i) => { const born = t0 + (i + 0.3 * (hsh(i * 3.7) - 0.5)) * (t1 - t0) / list.length; if (t >= born) out.push({ w, born }); });
  return out;
}

/* ---------- Bühne: Bildschirm, Menüleiste, Fenster ---------- */
const SCREEN = { x: 40, y: 28, w: 1520, h: 842, r: 22 };
function screenBase(a, sc = 1) {
  const { x, y, w, h, r } = SCREEN;
  ctx.save();
  ctx.globalAlpha *= a;
  ctx.translate(800, 449); ctx.scale(sc, sc); ctx.translate(-800, -449);
  shadowed(() => fillRR(x, y, w, h, r, '#111115'), 80, 30, 0.7);
  ctx.save(); rr(x, y, w, h, r); ctx.clip();
  ctx.fillStyle = vgrad(y, y + h, '#1A1A1F', '#0F0F12'); ctx.fillRect(x, y, w, h);
  glow(1380, 820, 700, 0.06);
  glow(260, 160, 600, 0.05, [140, 140, 190]);
}
function screenEnd() {
  const { x, y, w, h, r } = SCREEN;
  ctx.restore();
  strokeRR(x, y, w, h, r, 'rgba(255,255,255,0.09)', 1.5);
  ctx.restore();
}
// rec: 0…1 leuchtet das shout.-Symbol in der Menüleiste.
function menuBar(app, menus, rec = 0, appA = 1) {
  const { x, y, w } = SCREEN, mh = 34;
  ctx.fillStyle = 'rgba(255,255,255,0.045)'; ctx.fillRect(x, y, w, mh);
  ctx.fillStyle = C.hair; ctx.fillRect(x, y + mh, w, 1);
  let mx = x + 30;
  tx(app, mx, y + 23, { s: 17, w: 700, a: appA }); mx += mw(app, 17, 700) + 26;
  for (const m of menus) { tx(m, mx, y + 23, { s: 17, w: 400, c: '#C9C6CE', a: appA }); mx += mw(m, 17, 400) + 24; }
  tx('9:41', x + w - 30, y + 23, { s: 17, w: 500, al: 'right' });
  const bx = x + w - 104;
  for (let i = 0; i < 4; i++) {
    const hgt = [7, 13, 10, 5][i] * (1 + rec * 0.35 * Math.sin(t * 14 + i * 1.7));
    ctx.fillStyle = rec > 0.05 ? mix(RGB.ink, RGB.live, rec) : C.ink;
    rr(bx + i * 5.5, y + 17 - hgt / 2, 3, hgt, 1.5); ctx.fill();
  }
}
function windowChrome(x, y, w, h, title, o = {}) {
  const r = 14, th = o.th ?? 52;
  shadowed(() => fillRR(x, y, w, h, r, o.bg ?? '#1E1E23'), 70, 26, 0.6);
  ctx.save(); rr(x, y, w, h, r); ctx.clip();
  ctx.fillStyle = o.barBg ?? 'rgba(255,255,255,0.035)'; ctx.fillRect(x, y, w, th);
  ctx.fillStyle = C.hair; ctx.fillRect(x, y + th - 1, w, 1);
  ctx.restore();
  strokeRR(x, y, w, h, r, 'rgba(255,255,255,0.10)', 1.5);
  trafficLights(x + 26, y + th / 2);
  if (title) tx(title, x + w / 2, y + th / 2 + 7, { s: 19, w: 600, c: C.mute, al: 'center' });
}
// Das shout.-Hauptfenster im Monolith-Look: Seitenleiste + Inhaltsfläche.
const NAV = [
  ['mic', 'navRec'], ['capsule', 'navPill'], ['wand', 'navRewrite'], ['headphones', 'navMeeting'], null,
  ['folder', 'navFiles'], ['edit', 'navNotes'], ['book', 'navDict'], null,
  ['clock', 'navHistory'], ['chart', 'navStats'], ['cpu', 'navModels'], null,
  ['gear', 'navGeneral'], ['sparkles', 'navNews']
];
function shoutWindow(x, y, w, h, active, L) {
  const r = 14, sw = 250;
  shadowed(() => fillRR(x, y, w, h, r, C.win), 70, 26, 0.6);
  ctx.save(); rr(x, y, w, h, r); ctx.clip();
  ctx.fillStyle = vgrad(y, y + h, C.win, C.winLow); ctx.fillRect(x, y, w, h);
  ctx.fillStyle = C.side; ctx.fillRect(x, y, sw, h);
  ctx.fillStyle = 'rgba(0,0,0,0.6)'; ctx.fillRect(x + sw, y, 1, h);
  trafficLights(x + 24, y + 26);
  // Wortmarke
  tx('shout', x + 24, y + 82, { s: 30, w: 800, f: 'disp' });
  tx('.', x + 24 + mw('shout', 30, 800, 'disp'), y + 82, { s: 30, w: 800, f: 'disp', c: C.live });
  let ny = y + 120;
  NAV.forEach(item => {
    if (!item) { ny += 12; return; }
    const [ic, key] = item, on = key === active;
    if (on) {
      fillRR(x + 12, ny - 2, sw - 24, 36, 9, vgrad(ny, ny + 36, '#3A3D41', '#2C2E32'));
      ctx.save(); rr(x + 12, ny - 2, sw - 24, 36, 9); ctx.clip();
      ctx.shadowColor = 'rgba(255,74,10,0.7)'; ctx.shadowBlur = 10; ctx.strokeStyle = 'rgba(255,74,10,0.55)'; ctx.lineWidth = 4;
      rr(x + 10, ny - 4, sw - 20, 40, 11); ctx.stroke(); ctx.restore();
      strokeRR(x + 12, ny - 2, sw - 24, 36, 9, 'rgba(255,90,30,0.7)', 1.2);
    }
    icon(ic, x + 40, ny + 16, 18, C.live, { lw: 1.7 });
    tx(L[key], x + 62, ny + 22, { s: 16, w: on ? 600 : 400, c: on ? C.ink : '#D2CFD6' });
    ny += 38;
  });
  ctx.restore();
  strokeRR(x, y, w, h, r, 'rgba(255,255,255,0.10)', 1.5);
  return { cx: x + sw + 1, cy: y, cw: w - sw - 1, ch: h };
}

function mouseCursor(x, y, click = 0, a = 1) {
  if (a <= 0) return;
  const s = 1.45 * (1 - 0.12 * click);
  ctx.save(); ctx.globalAlpha *= a;
  ctx.translate(x, y); ctx.scale(s, s);
  ctx.beginPath();
  ctx.moveTo(0, 0); ctx.lineTo(0, 22); ctx.lineTo(5.5, 17); ctx.lineTo(9.5, 25.5); ctx.lineTo(13, 24); ctx.lineTo(9, 15.5); ctx.lineTo(16, 15.5); ctx.closePath();
  ctx.shadowColor = 'rgba(0,0,0,0.5)'; ctx.shadowBlur = 6; ctx.shadowOffsetY = 2;
  ctx.fillStyle = '#111'; ctx.fill();
  ctx.shadowColor = 'transparent';
  ctx.strokeStyle = '#fff'; ctx.lineWidth = 1.6; ctx.lineJoin = 'round'; ctx.stroke();
  ctx.restore();
}

/* ---------- Titel, Untertitel ---------- */
function brand(x, y, s, a, al = 'center') {
  const bw = mw('shout', s, 800, 'disp'), dw = mw('.', s, 800, 'disp');
  const x0 = al === 'center' ? x - (bw + dw) / 2 : x;
  tx('shout', x0, y, { s, w: 800, f: 'disp', a });
  tx('.', x0 + bw, y, { s, w: 800, f: 'disp', c: C.live, a });
}
function captions(list, L) {
  for (const [a0, a1, key] of list) {
    const a = vis(t, a0, a1, 0.45, 0.4);
    if (a <= 0) continue;
    const dy = (1 - E.oC(seg(t, a0, a0 + 0.5))) * 10;
    tx(L[key], 800, 948 + dy, { s: 36, w: 600, al: 'center', a });
  }
}
// Tastenkappen einer Szene unten links, mit Beschriftung (HALTEN, ANTIPPEN).
function keysScene(str, tin, tout, presses, labels, pos = { x: 112, cy: 762, size: 92 }) {
  const a = E.oC(seg(t, tin, tin + 0.35)) * (1 - E.ioC(seg(t, tout, tout + 0.4)));
  if (a <= 0) return;
  let press = 0;
  for (const [d, u] of presses) press = Math.max(press, pressAt(t, d, u));
  const natural = rowWidth(str, pos.size);
  const size = pos.size * Math.min(1, 420 / natural);
  ctx.save(); ctx.globalAlpha *= a;
  const dy = (1 - E.oC(seg(t, tin, tin + 0.45))) * 18;
  const wRow = keyRow(str, pos.x, pos.cy + dy, size, press);
  // Beschriftung über den Kappen: so läuft nichts in die Pille.
  for (const [text, l0, l1] of (labels || [])) {
    const la = vis(t, l0, l1, 0.2, 0.25);
    if (la > 0) tx(text, pos.x + 2, pos.cy + dy - size / 2 - 22, { s: 18, w: 600, f: 'mono', ls: 4, c: C.live, a: la });
  }
  ctx.restore();
}

/* ====================================================================
   Ton — WebAudio, dieselbe Partitur für Wiedergabe und Export
   ==================================================================== */
const mtof = m => 440 * Math.pow(2, (m - 69) / 12);
// Klänge aus sounds.js (earshot-Bibliothek) und Musik, einmal dekodiert.
// AudioBuffer gehören zu keinem Kontext: dieselben dienen Wiedergabe und Export.
const SFX = {}, MUSIC = {};
async function loadSounds() {
  const S0 = window.SHOUT_SOUNDS || {}, M0 = window.SHOUT_MUSIC || {};
  let dc;
  try { dc = new OfflineAudioContext(1, 1, 48000); } catch (e) { return; }
  const dec = b64 => {
    const bin = atob(b64), u = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) u[i] = bin.charCodeAt(i);
    return new Promise((res, rej) => dc.decodeAudioData(u.buffer, res, rej));
  };
  try {
    for (const role of Object.keys(S0)) {
      SFX[role] = await Promise.all(S0[role].map(async tk => ({ buf: await dec(tk.b64), onset: tk.onset, peak: tk.peak, pitch: tk.pitch, db: tk.db })));
    }
    for (const name of Object.keys(M0)) MUSIC[name] = await dec(M0[name]);
  } catch (e) { /* ohne Klänge weiter */ }
}
// Nächster Ton der Pentatonik, die die Glocken der Bibliothek tragen.
const BELLS = ['G4', 'A4', 'C5', 'D5', 'E5', 'G5', 'A5', 'C6', 'D6', 'E6'];
function makeSynth(ac, dest, from, offline) {
  const now = ac.currentTime;
  const base = offline ? 0 : now + 0.06;
  const at = tl => base + (tl - from);
  const live = tl => at(tl) >= now - 0.001;
  const srcs = [];
  const nb = ac.createBuffer(2, ac.sampleRate * 2, ac.sampleRate);
  { const r = rng(9); for (let c = 0; c < 2; c++) { const d = nb.getChannelData(c); for (let i = 0; i < d.length; i++) d[i] = r() * 2 - 1; } }
  const ir = ac.createBuffer(2, Math.floor(ac.sampleRate * 2.2), ac.sampleRate);
  { const r = rng(21); for (let c = 0; c < 2; c++) { const d = ir.getChannelData(c); for (let i = 0; i < d.length; i++) d[i] = (r() * 2 - 1) * Math.pow(1 - i / d.length, 3.4); } }
  const comp = ac.createDynamicsCompressor();
  comp.threshold.value = -12; comp.ratio.value = 3; comp.attack.value = 0.003; comp.release.value = 0.2;
  // Lauter als die Rohmischung (−22 LUFS), ein harter Begrenzer fängt Spitzen.
  const out = ac.createGain(); out.gain.value = 1.8;
  const lim = ac.createDynamicsCompressor();
  lim.threshold.value = -2; lim.knee.value = 0; lim.ratio.value = 20; lim.attack.value = 0.001; lim.release.value = 0.08;
  comp.connect(out); out.connect(lim); lim.connect(dest);
  const bus = ac.createGain(); bus.gain.value = 3.4; bus.connect(comp);   // Synthese (Reserve)
  const fx = ac.createGain(); fx.gain.value = 0.9; fx.connect(comp);      // Klänge
  const mus = ac.createGain(); mus.gain.value = 1; mus.connect(comp);     // Musik
  const rev = ac.createConvolver(); rev.buffer = ir;
  const revOut = ac.createGain(); revOut.gain.value = 0.3; rev.connect(revOut); revOut.connect(comp);
  const send = (node, amt) => { const g = ac.createGain(); g.gain.value = amt; node.connect(g); g.connect(rev); };
  const noise = (t0, dur) => { const s = ac.createBufferSource(); s.buffer = nb; s.loop = true; s.start(t0, (t0 * 7.3) % 1.5); s.stop(t0 + dur + 0.05); srcs.push(s); return s; };
  const osc = (type, f, t0, t1) => { const o = ac.createOscillator(); o.type = type; o.frequency.value = f; o.start(t0); o.stop(t1); srcs.push(o); return o; };

  const S = { out, srcs };
  S.click = (tl, v = 0.07, f = 1100) => {
    if (!live(tl)) return; const t0 = at(tl); const j = hsh(tl * 131.7);
    const s = noise(t0, 0.04);
    const bp = ac.createBiquadFilter(); bp.type = 'bandpass'; bp.frequency.value = f * (0.9 + j * 0.2); bp.Q.value = 1.5;
    const lp = ac.createBiquadFilter(); lp.type = 'lowpass'; lp.frequency.value = 2600;
    const g = ac.createGain();
    g.gain.setValueAtTime(0, t0); g.gain.linearRampToValueAtTime(v, t0 + 0.0015); g.gain.exponentialRampToValueAtTime(0.0005, t0 + 0.024);
    s.connect(bp); bp.connect(lp); lp.connect(g); g.connect(bus);
    const o = osc('sine', 240 * (0.95 + j * 0.1), t0, t0 + 0.03);
    const g2 = ac.createGain(); g2.gain.setValueAtTime(v * 0.5, t0); g2.gain.exponentialRampToValueAtTime(0.0005, t0 + 0.02);
    o.connect(g2); g2.connect(bus); send(g, 0.08);
  };
  S.tone = (tl, f, dur, v, type = 'sine', rv = 0.4) => {
    if (!live(tl)) return; const t0 = at(tl);
    const o = osc(type, f, t0, t0 + dur + 0.05);
    const g = ac.createGain();
    g.gain.setValueAtTime(0, t0); g.gain.linearRampToValueAtTime(v, t0 + 0.006); g.gain.exponentialRampToValueAtTime(0.0008, t0 + dur);
    o.connect(g); g.connect(bus); send(g, rv);
  };
  S.startTone = tl => { S.tone(tl, mtof(79), 0.18, 0.07); S.tone(tl + 0.09, mtof(86), 0.28, 0.07); };
  S.doneTone = tl => { S.tone(tl, mtof(86), 0.16, 0.035); S.tone(tl + 0.08, mtof(79), 0.3, 0.035); };
  S.ping = tl => { S.tone(tl, mtof(91), 1.3, 0.08); S.tone(tl, mtof(98), 0.7, 0.025); S.tone(tl + 0.004, mtof(103), 0.35, 0.012, 'triangle'); };
  S.blip = (tl, m, v = 0.035) => S.tone(tl, mtof(m), 0.35, v, 'sine', 0.5);
  S.arp = (tl, notes, step = 0.09, v = 0.024) => notes.forEach((m, i) => S.blip(tl + i * step, m, v));
  S.whoosh = (tl, dur = 0.5, v = 0.035, up = true) => {
    if (!live(tl)) return; const t0 = at(tl);
    const s = noise(t0, dur);
    const bp = ac.createBiquadFilter(); bp.type = 'bandpass'; bp.Q.value = 0.9;
    bp.frequency.setValueAtTime(up ? 500 : 1600, t0); bp.frequency.exponentialRampToValueAtTime(up ? 1600 : 500, t0 + dur);
    const g = ac.createGain();
    g.gain.setValueAtTime(0, t0); g.gain.linearRampToValueAtTime(v, t0 + dur * 0.4); g.gain.linearRampToValueAtTime(0, t0 + dur);
    s.connect(bp); bp.connect(g); g.connect(bus); send(g, 0.3);
  };
  // Tiefes, warmes Einschalten (Aufnahmeknopf, Licht geht an).
  S.powerOn = (tl, v = 0.06) => {
    if (!live(tl)) return; const t0 = at(tl);
    const o = osc('sine', 55, t0, t0 + 1.2); o.frequency.exponentialRampToValueAtTime(110, t0 + 0.5);
    const g = ac.createGain(); g.gain.setValueAtTime(0, t0); g.gain.linearRampToValueAtTime(v, t0 + 0.08); g.gain.exponentialRampToValueAtTime(0.0008, t0 + 1.1);
    o.connect(g); g.connect(bus); send(g, 0.5);
    S.tone(tl + 0.06, mtof(74), 0.9, v * 0.5, 'triangle', 0.6);
  };
  S.pad = (t1, t2, notes, v, rel = 1.6) => {
    if (!live(t2 + rel)) return;
    const a = Math.max(at(t1), now), b = at(t2), late = at(t1) < now;
    const lp = ac.createBiquadFilter(); lp.type = 'lowpass'; lp.frequency.value = 900; lp.Q.value = 0.4;
    const g = ac.createGain();
    g.gain.setValueAtTime(0, a); g.gain.linearRampToValueAtTime(v, a + (late ? 0.4 : 1.6));
    g.gain.setValueAtTime(v, Math.max(a + 1.61, b)); g.gain.linearRampToValueAtTime(0, Math.max(a + 1.7, b) + rel);
    lp.connect(g); g.connect(bus); send(g, 0.6);
    const end = Math.max(a + 1.7, b) + rel + 0.1;
    notes.forEach(m => [-5, 5].forEach(dc => {
      const o = osc('triangle', mtof(m), a, end); o.detune.value = dc;
      const og = ac.createGain(); og.gain.value = 1 / (notes.length * 2); o.connect(og); og.connect(lp);
    }));
  };
  // Ein Klang der Bibliothek; Anschlag (oder Spitze bei Wischern) liegt auf tl.
  S.sfx = (role, tl, o = {}) => {
    const list = SFX[role]; if (!list || !list.length) return;
    let tk = o.pitch ? list.find(x => x.pitch === o.pitch) : null;
    if (!tk) tk = list[(o.take ?? Math.floor(hsh(tl * 97.31 + role.length) * list.length)) % list.length];
    const align = o.align || (role.startsWith('whoosh') ? 'peak' : 'onset');
    const t0 = at(tl) - (align === 'peak' ? tk.peak : tk.onset);
    if (t0 + tk.buf.duration < now) return;
    const src = ac.createBufferSource(); src.buffer = tk.buf;
    const g = ac.createGain(); g.gain.value = Math.pow(10, (tk.db + (o.db || 0)) / 20);
    src.connect(g); g.connect(fx); if (o.rev) send(g, o.rev);
    if (t0 >= now) src.start(t0); else src.start(now, now - t0);
    srcs.push(src);
  };
  const nearest = m => { const want = typeof m === 'number' ? m : 72; let best = BELLS[0], bd = 99;
    BELLS.forEach(n => { const mm = ({ C: 0, D: 2, E: 4, G: 7, A: 9 })[n[0]] + 12 * (Number(n.slice(1)) + 1); if (Math.abs(mm - want) < bd) { bd = Math.abs(mm - want); best = n; } }); return best; };
  S.note = (tl, m, db = 0, role = 'bell') => S.sfx(role, tl, { pitch: nearest(m), db, rev: 0.12 });
  S.key = (tl, up = false) => S.sfx(up ? 'key' : 'key', tl, { db: up ? -7 : 0, take: up ? 3 : undefined });
  S.mouse = tl => S.sfx('click', tl);
  S.pop = (tl, db = 0) => S.sfx('pop', tl, { db });
  S.tick = (tl, db = 0) => S.sfx('tick', tl, { db });
  S.land = (tl, db = 0) => S.sfx('land', tl, { db });
  S.swoosh = (tl, db = 0) => S.sfx('whoosh.short', tl, { db });
  S.sweep = (tl, db = 0) => S.sfx('whoosh.long', tl, { db });
  S.hit = (tl, db = 0) => S.sfx('hit', tl, { db, rev: 0.15 });
  // Pille an / aus / Text da: leise Kalimba wie ein Hinweiston.
  S.listenOn = tl => { S.note(tl, 72, -9, 'text'); S.note(tl + 0.08, 79, -9, 'text'); };
  S.listenOff = tl => { S.note(tl, 79, -12, 'text'); S.note(tl + 0.08, 72, -12, 'text'); };
  S.inserted = tl => S.note(tl, 84, -7);
  S.chime = (tl, notes, step = 0.09, db = -9) => notes.forEach((m, i) => S.note(tl + i * step, m, db));
  // Musik ab Filmzeit t0, sanft ein- und ausgeblendet; duck: [[t, dB], …] kurze Absenkungen.
  S.music = (name, t0, t1, o = {}) => {
    const buf = MUSIC[name]; if (!buf) return;
    const vol = Math.pow(10, (o.db ?? -6) / 20), fadeIn = o.fadeIn ?? 1.2, fadeOut = o.fadeOut ?? 2.5;
    const a = at(t0), b = at(Math.min(t1, t0 + buf.duration));
    if (b < now) return;
    const src = ac.createBufferSource(); src.buffer = buf;
    const g = ac.createGain();
    const start = Math.max(a, now), off = start - a;
    g.gain.setValueAtTime(0, start);
    g.gain.linearRampToValueAtTime(off < fadeIn ? vol : vol, start + (off < fadeIn ? fadeIn - off : 0.25));
    (o.duck || []).forEach(([tt, d, len = 0.6]) => { const x = at(tt); if (x - 0.15 > start + 0.3 && x + len < b) {
      g.gain.setValueAtTime(vol, x - 0.15); g.gain.linearRampToValueAtTime(vol * Math.pow(10, d / 20), x); g.gain.linearRampToValueAtTime(vol, x + len); } });
    g.gain.setValueAtTime(vol, Math.max(start + 0.3, b - fadeOut)); g.gain.linearRampToValueAtTime(0, b);
    src.connect(g); g.connect(mus);
    src.start(start, off); src.stop(b + 0.05); srcs.push(src);
  };
  // Klangteppich über eine Strecke: vier Akkorde im Wechsel.
  S.bed = (t0, t1, v = 0.05, len = 8) => {
    const CH = [[41, 53, 57, 60, 64], [38, 50, 57, 60, 65], [46, 50, 58, 62, 65], [43, 55, 58, 62, 67]];
    for (let i = 0, tt = t0; tt < t1; i++, tt += len) S.pad(tt, Math.min(tt + len, t1), CH[i % 4], v, 2.2);
  };
  return S;
}

/* ====================================================================
   Wiedergabe und Vertrag mit der App
   ==================================================================== */
function startExplainer(cfg) {
  const DUR = cfg.dur;
  let playing = false, cur = 0, tStart = 0, wallStart = 0, acStart = 0, raf = 0, ac = null, nodes = null;

  function frame(time) {
    t = clamp(time, 0, DUR);
    ctx.setTransform(K, 0, 0, K, 0, 0);
    ctx.globalAlpha = 1; ctx.globalCompositeOperation = 'source-over';
    ctx.fillStyle = C.bg; ctx.fillRect(0, 0, W, H);
    const bg = ctx.createRadialGradient(800, 420, 0, 800, 420, 1000);
    bg.addColorStop(0, '#141418'); bg.addColorStop(1, C.bg);
    ctx.fillStyle = bg; ctx.fillRect(0, 0, W, H);
    cfg.render();
  }
  function build(ctxA, dest, from, offline) { const S = makeSynth(ctxA, dest, from, offline); cfg.score(S); return S; }

  async function renderAudioWav() {
    const sr = 48000;
    const oc = new OfflineAudioContext(2, Math.ceil(DUR * sr), sr);
    build(oc, oc.destination, 0, true);
    const buf = await oc.startRendering();
    const n = buf.length, Lc = buf.getChannelData(0), Rc = buf.getChannelData(1);
    const ab = new ArrayBuffer(44 + n * 4), dv = new DataView(ab);
    const ws = (o, s) => { for (let i = 0; i < s.length; i++) dv.setUint8(o + i, s.charCodeAt(i)); };
    ws(0, 'RIFF'); dv.setUint32(4, 36 + n * 4, true); ws(8, 'WAVE'); ws(12, 'fmt ');
    dv.setUint32(16, 16, true); dv.setUint16(20, 1, true); dv.setUint16(22, 2, true); dv.setUint32(24, sr, true);
    dv.setUint32(28, sr * 4, true); dv.setUint16(32, 4, true); dv.setUint16(34, 16, true); ws(36, 'data'); dv.setUint32(40, n * 4, true);
    let o = 44;
    for (let i = 0; i < n; i++) { dv.setInt16(o, clamp(Lc[i], -1, 1) * 32767, true); dv.setInt16(o + 2, clamp(Rc[i], -1, 1) * 32767, true); o += 4; }
    const bytes = new Uint8Array(ab); let bin = '';
    for (let i = 0; i < bytes.length; i += 0x8000) bin += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
    return btoa(bin);
  }

  function post(msg) {
    try { const h = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.explainer; if (h) h.postMessage(msg); } catch (e) { /* ohne App */ }
  }
  function postState() { post({ type: 'state', playing, muted, t: Math.round(cur * 100) / 100 }); }
  function clock() {
    if (nodes && ac && ac.state === 'running') return tStart + Math.max(0, ac.currentTime - acStart);
    return tStart + (performance.now() - wallStart) / 1000;
  }
  function rebase() { const x = clock(); tStart = x; wallStart = performance.now(); return x; }
  function stopAudio() {
    if (!nodes) return;
    const v = nodes; nodes = null;
    try {
      v.out.gain.cancelScheduledValues(ac.currentTime);
      v.out.gain.setValueAtTime(v.out.gain.value, ac.currentTime);
      v.out.gain.linearRampToValueAtTime(0, ac.currentTime + 0.03);
    } catch (e) { /* schon weg */ }
    setTimeout(() => { v.srcs.forEach(s => { try { s.stop(); } catch (e) { /* nie gestartet */ } }); try { v.out.disconnect(); } catch (e) { /* egal */ } }, 90);
  }
  function startAudio() {
    if (muted || !playing) return;
    try {
      if (!ac) {
        ac = new (window.AudioContext || window.webkitAudioContext)();
        ac.onstatechange = () => { if (ac.state === 'running' && playing && !muted && !nodes) startAudio(); };
      }
      if (ac.state !== 'running') { ac.resume().catch(() => { /* bleibt stumm */ }); return; }
      const from = rebase();
      if (from >= DUR) return;
      nodes = build(ac, ac.destination, from, false);
      tStart = from; acStart = ac.currentTime + 0.06;
    } catch (e) { nodes = null; }
  }
  function tick() {
    if (!playing) return;
    cur = clock();
    if (cur >= DUR) { cur = DUR; playing = false; stopAudio(); frame(cur); post({ type: 'ended' }); postState(); return; }
    frame(cur);
    raf = requestAnimationFrame(tick);
  }
  function play() {
    if (playing) return;
    if (cur >= DUR - 0.05) cur = 0;
    playing = true; tStart = cur; wallStart = performance.now();
    startAudio();
    cancelAnimationFrame(raf); raf = requestAnimationFrame(tick);
    postState();
  }
  function pause() { if (playing) cur = clock(); playing = false; cancelAnimationFrame(raf); stopAudio(); frame(cur); postState(); }
  function restart() { playing = false; cancelAnimationFrame(raf); stopAudio(); cur = 0; play(); }
  function setMuted(b) { muted = !!b; if (playing) { stopAudio(); rebase(); if (!muted) startAudio(); } postState(); }

  function resize() {
    if (EXPORT) { K = Number(P.get('scale')) || 1; cv.width = Math.round(W * K); cv.height = Math.round(H * K); cv.style.width = cv.width + 'px'; cv.style.height = cv.height + 'px'; return; }
    const vw = window.innerWidth, vh = window.innerHeight;
    const cw = Math.max(1, Math.min(vw, vh * W / H)), ch = cw * H / W;
    const dpr = window.devicePixelRatio || 1;
    cv.style.width = cw + 'px'; cv.style.height = ch + 'px';
    const bw = Math.round(cw * dpr), bh = Math.round(ch * dpr);
    if (cv.width !== bw || cv.height !== bh) { cv.width = bw; cv.height = bh; }
    K = bw / W;
    if (!playing) frame(cur);
  }

  cv.setAttribute('aria-label', cfg.aria);
  if (cfg.prepare) cfg.prepare();
  window.explainer = {
    ready: false, duration: DUR,
    play, pause, restart, setMuted,
    frame(x, q = 0.92) { frame(x); return cv.toDataURL('image/jpeg', q).split(',')[1]; },
    renderAudio: renderAudioWav
  };
  window.addEventListener('resize', resize);
  resize();
  frame(0);
  // Bild sofort, Ton sobald dekodiert (dauert einen Wimpernschlag).
  loadSounds().then(() => {
    window.explainer.ready = true;
    if (AUTOPLAY) play(); else postState();
  });
}
