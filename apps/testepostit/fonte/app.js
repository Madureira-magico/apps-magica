'use strict';
/* =====================================================================
   TESTE POST-IT 1.0 — só o leitor do Google (ML Kit, pelos traços da caneta)
   - a pessoa escreve no Post-It; quando a caneta para, espera X segundos (2 a 10, começa em 5) e mostra o que o Google leu
   - mostra só UM resultado (o primeiro do Google), do jeito que está escrito: palavra, número, hora, frase
   - escreveu de novo depois do resultado: começa uma escrita nova sozinho
   A parte "LEITOR" (linhas + Google) é separada, para ir depois para o relógio e os outros apps.
   ===================================================================== */
const $ = s => document.querySelector(s);
const DPR = Math.min(3, window.devicePixelRatio || 1);
const espera = ms => new Promise(r => setTimeout(r, ms));

/* ---------- ponte com o iPhone ---------- */
const nat = {
  tem: !!(window.webkit && webkit.messageHandlers && webkit.messageHandlers.tp),
  call(cmd, args) {
    if (!this.tem) return Promise.reject(new Error('fora do app'));
    return webkit.messageHandlers.tp.postMessage(Object.assign({ cmd }, args || {}));
  }
};
function toast(t, ms) { const e = $('#toast'); e.textContent = t; e.style.display = 'block'; clearTimeout(toast.t); toast.t = setTimeout(() => e.style.display = 'none', ms || 2200); }

/* ---------- configurações guardadas ---------- */
const guarda = {
  get(k, p) { try { const v = localStorage.getItem('tp_' + k); return v == null ? p : JSON.parse(v); } catch (_) { return p; } },
  set(k, v) { try { localStorage.setItem('tp_' + k, JSON.stringify(v)); } catch (_) {} }
};
const cfg = Object.assign({ espera: 5, prop: 1.7 }, guarda.get('cfg', {}));
const salvar = () => guarda.set('cfg', cfg);

/* =====================================================================
   LEITOR (peça separada): traços do Post-It → texto, com o Google
   ===================================================================== */
const Leitor = (() => {
  let estado = 'indisponivel';
  const bbox = t => { let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity; t.forEach(p => { x0 = Math.min(x0, p.x); x1 = Math.max(x1, p.x); y0 = Math.min(y0, p.y); y1 = Math.max(y1, p.y); }); return { x0, y0, x1, y1, w: x1 - x0, h: y1 - y0, cy: (y0 + y1) / 2 }; };
  const mediana = a => { if (!a.length) return 0; const b = a.slice().sort((x, y) => x - y); return b[Math.floor(b.length / 2)]; };

  /* o Post-It mede a largura numa escala menor que a altura: estica; e corta o traço onde a caneta "pulou" longe sem levantar */
  function preparar(tracos, prop) {
    let tr = tracos.filter(t => t.length).map(t => t.map(p => ({ x: p.x * prop, y: p.y })));
    if (!tr.length) return [];
    const passos = []; tr.forEach(t => { for (let i = 1; i < t.length; i++) { const d = Math.hypot(t[i].x - t[i - 1].x, t[i].y - t[i - 1].y); if (d > 0) passos.push(d); } });
    const passo = mediana(passos) || 1, alt = mediana(tr.map(t => bbox(t).h).filter(h => h > 0)) || 1000;
    const pulo = Math.max(passo * 12, alt * 1.5), saida = [];
    tr.forEach(t => { let cur = [t[0]]; for (let i = 1; i < t.length; i++) { if (Math.hypot(t[i].x - t[i - 1].x, t[i].y - t[i - 1].y) > pulo) { saida.push(cur); cur = [t[i]]; } else cur.push(t[i]); } saida.push(cur); });
    return saida;
  }

  /* separa em linhas (o Google lê uma linha por vez). Pontinhos, acentos e ":" vão para a linha mais perto */
  function linhas(tr) {
    if (!tr.length) return [];
    const info = tr.map((t, i) => ({ t, i, b: bbox(t) }));
    const altM = mediana(info.map(o => o.b.h).filter(h => h > 0)) || 1;
    const grandes = info.filter(o => o.b.h >= altM * 0.45).sort((a, b) => a.b.cy - b.b.cy), pequenos = info.filter(o => o.b.h < altM * 0.45);
    const L = [];
    for (const o of grandes) {
      const l = L.find(l => { const sob = Math.min(l.y1, o.b.y1) - Math.max(l.y0, o.b.y0); return sob > Math.min(o.b.h, l.y1 - l.y0) * 0.3; });
      if (l) { l.m.push(o); l.y0 = Math.min(l.y0, o.b.y0); l.y1 = Math.max(l.y1, o.b.y1); } else L.push({ m: [o], y0: o.b.y0, y1: o.b.y1 });
    }
    if (!L.length) L.push({ m: [], y0: info[0].b.y0, y1: info[0].b.y1 });
    for (const o of pequenos) {
      let melhor = L[0], dist = Infinity;
      for (const l of L) { const c = (l.y0 + l.y1) / 2, d = o.b.cy < l.y0 ? (l.y0 - o.b.cy) * 0.6 : Math.abs(o.b.cy - c); if (d < dist) { dist = d; melhor = l; } }
      melhor.m.push(o);
    }
    return L.filter(l => l.m.length).sort((a, b) => a.y0 - b.y0).map(l => l.m.sort((a, b) => a.i - b.i).map(o => o.t));
  }

  async function verEstado() { try { estado = await nat.call('tintaEstado') || estado; } catch (_) {} return estado; }
  async function baixar() { try { estado = await nat.call('tintaPreparar') || estado; } catch (_) {} return estado; }

  /* devolve { texto, linhas, ms } — texto = o que o Google leu (1º palpite de cada linha, juntas com espaço) */
  async function ler(tracos, prop) {
    const t0 = performance.now();
    const ls = linhas(preparar(tracos, prop || 1));
    if (!ls.length) return { texto: '', linhas: 0, ms: 0 };
    if (estado !== 'pronto') await verEstado();
    if (estado !== 'pronto') return { texto: null, erro: estado, linhas: ls.length, ms: 0 };
    const pts = l => l.map(t => t.map(p => [Math.round(p.x * 10) / 10, Math.round(p.y * 10) / 10]));
    let g = null; try { g = await nat.call('lerTinta', { grupos: ls.map(pts) }); } catch (_) { g = null; }
    if (!Array.isArray(g)) { await verEstado(); return { texto: null, erro: estado !== 'pronto' ? estado : 'falhou', linhas: ls.length, ms: performance.now() - t0 }; }
    const texto = g.map(c => (c && c[0]) ? String(c[0]).trim() : '').filter(Boolean).join(' ');
    return { texto, linhas: ls.length, ms: performance.now() - t0 };
  }
  return { ler, linhas, preparar, verEstado, baixar, get estado() { return estado; } };
})();

/* =====================================================================
   POST-IT (Bluetooth) — o mesmo do Mosaic
   ===================================================================== */
const PI_SVC = '58570001-b5a3-f393-e0a9-e50e24dcca9e', PI_WRITE = '58570002-b5a3-f393-e0a9-e50e24dcca9e', PI_NOTIFY = '58570003-b5a3-f393-e0a9-e50e24dcca9e';
const pit = { dev: null, wr: null, ligado: false, bat: null, tipo: guarda.get('padType', 0x1B), tracos: [], cur: null, novo: null, ultT: 0, ultRaw: '', abrirTent: 0, batTimer: 0, tentando: false };
function sha1pi(bytes) {
  const rotl = (x, n) => (x << n) | (x >>> (32 - n));
  const len = bytes.length, bitLen = len * 8, total = ((len + 9 + 63) >> 6) << 6;
  const m = new Uint8Array(total); m.set(bytes); m[len] = 0x80;
  const dv = new DataView(m.buffer); dv.setUint32(total - 4, bitLen >>> 0); dv.setUint32(total - 8, Math.floor(bitLen / 2 ** 32));
  let h0 = 0x67452301, h1 = 0xEFCDAB89, h2 = 0x98BADCFE, h3 = 0x10325476, h4 = 0xC3D2E1F0; const w = new Uint32Array(80);
  for (let o = 0; o < total; o += 64) {
    for (let i = 0; i < 16; i++) w[i] = dv.getUint32(o + i * 4);
    for (let i = 16; i < 80; i++) w[i] = rotl(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);
    let a = h0, b = h1, c = h2, d = h3, e = h4;
    for (let i = 0; i < 80; i++) {
      let f, k;
      if (i < 20) { f = (b & c) | (~b & d); k = 0x5A827999; } else if (i < 40) { f = b ^ c ^ d; k = 0x6ED9EBA1; }
      else if (i < 60) { f = (b & c) | (b & d) | (c & d); k = 0x8F1BBCDC; } else { f = b ^ c ^ d; k = 0xCA62C1D6; }
      const t = (rotl(a, 5) + f + e + k + w[i]) >>> 0; e = d; d = c; c = rotl(b, 30) >>> 0; b = a; a = t;
    }
    h0 = (h0 + a) >>> 0; h1 = (h1 + b) >>> 0; h2 = (h2 + c) >>> 0; h3 = (h3 + d) >>> 0; h4 = (h4 + e) >>> 0;
  }
  const out = new Uint8Array(20), odv = new DataView(out.buffer); [h0, h1, h2, h3, h4].forEach((h, i) => odv.setUint32(i * 4, h)); return out;
}
function pacotePi(op, a, b, c, d, dev) {
  const pre = new Uint8Array([0x58, 0x57, dev, op, a & 255, b & 255, c & 255, 0x68, 0x78]), p = new Uint8Array(12);
  p.set([0x58, 0x57, dev, op, a & 255, b & 255, c & 255, d & 255]); p.set(sha1pi(pre).slice(0, 4), 8); return p;
}
let piFila = Promise.resolve();
function piEnviar(bytes) {
  const job = piFila.then(async () => { if (!pit.wr) throw new Error('sem Post-It'); if (pit.wr.writeValueWithoutResponse) await pit.wr.writeValueWithoutResponse(bytes); else await pit.wr.writeValue(bytes); });
  piFila = job.catch(() => {}); return job;
}
const piAbrirCmd = () => new Uint8Array([0x58, 0x57, pit.tipo, 0x51, 0, 0, 0, 0]);
async function piAbrir() { try { await piEnviar(piAbrirCmd()); await espera(250); await piEnviar(piAbrirCmd()); } catch (_) {} }
function piEstado(t) { $('#estPi').textContent = t + (pit.ligado && pit.bat != null ? ' · ' + pit.bat + '%' : ''); $('#conectar').style.display = pit.ligado ? 'none' : ''; }
async function piConectar() {
  if (!navigator.bluetooth) { toast('Bluetooth indisponível'); return; }
  try {
    piEstado('procurando…');
    const d = await navigator.bluetooth.requestDevice({ filters: [{ namePrefix: 'PAD' }], optionalServices: [PI_SVC] });
    if (pit.dev && pit.dev !== d) { try { pit.dev.gatt.disconnect(); } catch (_) {} }
    pit.dev = d; d.addEventListener('gattserverdisconnected', piCaiu);
    await piGatt();
  } catch (_) { piEstado(pit.ligado ? 'conectado ✓' : 'não conectou'); }
}
async function piGatt() {
  const dev = pit.dev;
  piEstado('conectando…');
  const sv = await (await dev.gatt.connect()).getPrimaryService(PI_SVC);
  const wc = await sv.getCharacteristic(PI_WRITE), nc = await sv.getCharacteristic(PI_NOTIFY);
  if (dev !== pit.dev) throw new Error('trocou');
  pit.wr = wc;
  nc.removeEventListener('characteristicvaluechanged', piNotif); nc.addEventListener('characteristicvaluechanged', piNotif);
  await nc.startNotifications();
  guarda.set('padName', dev.name || 'PAD');
  pit.ligado = true; piEstado('conectado ✓ ' + (dev.name || ''));
  await piAbrir();
  try { await piEnviar(pacotePi(0x0B, 0, 0, 0, 1, pit.tipo)); } catch (_) {}
  clearInterval(pit.batTimer);
  pit.batTimer = setInterval(() => { if (pit.wr) piEnviar(pacotePi(0x0B, 0, 0, 0, 1, pit.tipo)).catch(() => {}); }, 60000);
}
async function piCaiu(ev) {
  if (ev && ev.target && pit.dev && ev.target !== pit.dev) return;
  pit.wr = null; pit.ligado = false; pit.bat = null; pit.cur = null; clearInterval(pit.batTimer);
  piEstado('desconectado — esperando…');
  piReconectar();
}
async function piReconectar() {
  if (pit.tentando || !pit.dev || pit.ligado) return;
  pit.tentando = true;
  try { await piGatt(); } catch (_) { piEstado('desconectado'); }
  pit.tentando = false;
}
async function piAuto() {   // abriu o app ou voltou para ele: procura o Post-It conhecido sozinho
  if (pit.ligado || pit.tentando) return;
  if (pit.dev) return piReconectar();
  try {
    if (!navigator.bluetooth || typeof navigator.bluetooth.getDevices !== 'function') { piEstado('não conectado'); return; }
    const l = await navigator.bluetooth.getDevices();
    const d = (l || []).find(x => /^PAD/i.test((x.name || '').trim()));
    if (!d) { piEstado('não conectado (toque em Conectar)'); return; }
    pit.dev = d; d.addEventListener('gattserverdisconnected', piCaiu);
    piReconectar();
  } catch (_) {}
}
function piNotif(ev) {
  const v = ev.target.value, b = new Uint8Array(v.buffer.slice(v.byteOffset, v.byteOffset + v.byteLength));
  if (b.length < 5 || b[0] !== 0x58 || b[1] !== 0x57) return;
  if (b[2] !== pit.tipo && b[2] !== 0x05) {   // aprendeu o tipo do Post-It: abre de novo com o tipo certo
    pit.tipo = b[2]; guarda.set('padType', pit.tipo);
    if (Date.now() - pit.abrirTent > 3000) { pit.abrirTent = Date.now(); piAbrir(); }
  }
  if (b[3] <= 100 && b[3] !== pit.bat) { pit.bat = b[3]; piEstado('conectado ✓ ' + (pit.dev && pit.dev.name || '')); }
  const raw = b.join(','); if (raw === pit.ultRaw) return; pit.ultRaw = raw;   // pacote repetido
  if (b[4] !== 0x00 || b.length < 11) return;
  const n = b[10], pontos = [];
  if (!(n > 0 && n <= 40 && b.length >= 11 + n * 5)) return;
  for (let i = 0; i < n; i++) { const o = 11 + i * 5; pontos.push({ down: b[o] !== 0, x: (b[o + 1] << 8) | b[o + 2], y: (b[o + 3] << 8) | b[o + 4] }); }
  receberPontos(pontos, Date.now());
}

/* =====================================================================
   ESCRITA → LEITURA SOZINHA
   ===================================================================== */
const esc = { lido: false, timer: 0, fimEm: 0, lendo: false, vez: 0 };
function fimTraco() { if (pit.cur && pit.cur.length) pit.tracos.push(pit.cur); pit.cur = null; }
const tracos = () => pit.cur ? pit.tracos.concat([pit.cur]) : pit.tracos;
function receberPontos(pontos, agora) {
  if (pit.cur && agora - pit.ultT > 350) fimTraco();
  let mexeu = false;
  for (const p of pontos) {
    if (esc.lido) {   // já mostrou o resultado: a escrita nova começa quando a caneta anda de verdade (sinal solto não apaga)
      if (!p.down) { pit.novo = null; continue; }
      (pit.novo = pit.novo || []).push({ x: p.x, y: p.y });
      const p0 = pit.novo[0], longe = pit.novo.some(q => Math.hypot(q.x - p0.x, q.y - p0.y) > 400);
      if (pit.novo.length >= 4 && longe) { esc.lido = false; pit.tracos = []; pit.cur = pit.novo; pit.novo = null; pit.ultT = agora; mostrarRes(null); mexeu = true; }
      continue;
    }
    if (p.down) { if (!pit.cur) pit.cur = []; pit.cur.push({ x: p.x, y: p.y }); pit.ultT = agora; mexeu = true; }
    else if (pit.cur) fimTraco();
  }
  if (mexeu) agendar();
  desenhar();
}
function agendar() {   // a cada toque da caneta, o relógio da leitura recomeça
  clearTimeout(esc.timer); esc.vez++;
  if (!tracos().length) { esc.fimEm = 0; return; }
  esc.fimEm = Date.now() + cfg.espera * 1000;
  esc.timer = setTimeout(lerAgora, cfg.espera * 1000);
  if (!esc.lido) { const r = $('#resTxt'); r.className = 'vazio'; r.textContent = 'escrevendo…'; $('#resInfo').textContent = ''; }
}
async function lerAgora() {
  clearTimeout(esc.timer); esc.fimEm = 0; fimTraco();
  const lista = tracos(); if (!lista.length) return;
  const vez = ++esc.vez; esc.lendo = true;
  const r = $('#resTxt'); r.className = 'vazio'; r.textContent = 'lendo…';
  const res = await Leitor.ler(lista, cfg.prop);
  esc.lendo = false;
  if (vez !== esc.vez) return;   // voltou a escrever enquanto lia: espera de novo
  esc.lido = true;
  if (res.texto) { mostrarRes(res.texto, (res.ms / 1000).toFixed(1) + ' s' + (res.linhas > 1 ? ' · ' + res.linhas + ' linhas' : '')); nat.call('vibrar').catch(() => {}); }
  else if (res.texto === '') mostrarRes('', 'não reconheceu');
  else mostrarRes('', { 'sem modelo': 'o Google precisa de internet uma vez para baixar', baixando: 'o Google ainda está baixando…', indisponivel: 'o leitor do Google não está neste app', falhou: 'a leitura falhou — tente de novo' }[res.erro] || res.erro);
}
function mostrarRes(txt, info) {
  const r = $('#resTxt');
  if (txt == null) { r.className = 'vazio'; r.textContent = 'escrevendo…'; $('#resInfo').textContent = ''; return; }
  r.className = txt ? '' : 'vazio'; r.textContent = txt || '—';
  r.style.fontSize = txt && txt.length > 14 ? Math.max(24, Math.round(46 * 14 / txt.length)) + 'px' : '';
  $('#resInfo').textContent = info || '';
}
function limpar() {
  clearTimeout(esc.timer); esc.vez++; esc.fimEm = 0; esc.lido = false;
  pit.tracos = []; pit.cur = null; pit.novo = null;
  const r = $('#resTxt'); r.className = 'vazio'; r.style.fontSize = ''; r.textContent = 'Escreva no Post-It'; $('#resInfo').textContent = '';
  desenhar();
}

/* ---------- desenho da escrita no quadro preto ---------- */
function desenhar() {
  const cv = $('#cv'), r = cv.getBoundingClientRect(); if (!r.width) return;
  const cw = Math.round(r.width * DPR), ch = Math.round(r.height * DPR);
  if (cv.width !== cw || cv.height !== ch) { cv.width = cw; cv.height = ch; }
  const g = cv.getContext('2d'); g.fillStyle = '#000'; g.fillRect(0, 0, cw, ch);
  const lista = tracos().map(t => t.map(p => ({ x: p.x * cfg.prop, y: p.y }))), pts = lista.flat(); if (!pts.length) return;
  let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity; pts.forEach(p => { x0 = Math.min(x0, p.x); x1 = Math.max(x1, p.x); y0 = Math.min(y0, p.y); y1 = Math.max(y1, p.y); });
  const mg = 18 * DPR, bw = Math.max(x1 - x0, 1), bh = Math.max(y1 - y0, 1);
  const k = Math.min((cw - 2 * mg) / bw, (ch - 2 * mg) / bh, (ch * 0.35) / Math.max(1, mediaAlt(lista)));
  const ox = (cw - bw * k) / 2, oy = (ch - bh * k) / 2;
  g.strokeStyle = '#fff'; g.fillStyle = '#fff'; g.lineCap = 'round'; g.lineJoin = 'round'; g.lineWidth = 3 * DPR;
  lista.forEach(t => {
    if (t.length === 1) { g.beginPath(); g.arc(ox + (t[0].x - x0) * k, oy + (t[0].y - y0) * k, g.lineWidth / 2, 0, 7); g.fill(); return; }
    g.beginPath(); t.forEach((p, i) => { const X = ox + (p.x - x0) * k, Y = oy + (p.y - y0) * k; i ? g.lineTo(X, Y) : g.moveTo(X, Y); }); g.stroke();
  });
}
function mediaAlt(lista) { const h = lista.map(t => { let a = Infinity, b = -Infinity; t.forEach(p => { a = Math.min(a, p.y); b = Math.max(b, p.y); }); return b - a; }).filter(v => v > 0).sort((a, b) => a - b); return h.length ? h[Math.floor(h.length / 2)] : 1; }

/* barrinha azul embaixo do quadro: quanto falta para ler */
(function barra() {
  const el = $('#barra');
  if (esc.fimEm) { const f = 1 - Math.max(0, esc.fimEm - Date.now()) / (cfg.espera * 1000); el.style.width = (f * 100).toFixed(1) + '%'; }
  else el.style.width = '0';
  requestAnimationFrame(barra);
})();

/* ---------- Google ---------- */
function mostrarG(e) { $('#estG').textContent = { pronto: 'Google pronto', baixando: 'baixando o Google…', 'sem modelo': 'Google: precisa de internet 1 vez', indisponivel: 'Google indisponível' }[e] || e; }
async function prepararG() {
  mostrarG(await Leitor.baixar());
  for (let i = 0; i < 60 && Leitor.estado === 'baixando'; i++) { await espera(2000); mostrarG(await Leitor.verEstado()); }
}

/* ---------- botões ---------- */
function mostrarEspera() { $('#seg').textContent = cfg.espera + ' s'; }
$('#menos').addEventListener('click', () => { cfg.espera = Math.max(2, cfg.espera - 1); salvar(); mostrarEspera(); if (esc.fimEm) agendar(); });
$('#mais').addEventListener('click', () => { cfg.espera = Math.min(10, cfg.espera + 1); salvar(); mostrarEspera(); if (esc.fimEm) agendar(); });
$('#limpar').addEventListener('click', limpar);
$('#conectar').addEventListener('click', piConectar);
addEventListener('resize', desenhar);
document.addEventListener('visibilitychange', () => { if (!document.hidden) { piAuto(); if (Leitor.estado !== 'pronto') prepararG(); } });

mostrarEspera(); desenhar();
setTimeout(piAuto, 600);
setTimeout(prepararG, 1000);
