'use strict';
/* =====================================================================
   MOSAIC 1.3 (cópia do Mozaic Plus 2.5 + sorteio entre todas as fotos de cor parecida; brancas variam mais) — Fototeca falsa em que as fotos formam o rosto do famoso
   ===================================================================== */
const $ = s => document.querySelector(s), $$ = s => [...document.querySelectorAll(s)];
const DPR = Math.min(3, window.devicePixelRatio || 1);
let W = innerWidth, H = innerHeight;

/* ---------- ponte com o iPhone ---------- */
const nat = {
  tem: !!(window.webkit && webkit.messageHandlers && webkit.messageHandlers.mz),
  call(cmd, args) {
    if (!this.tem) return Promise.reject(new Error('fora do app'));
    return webkit.messageHandlers.mz.postMessage(Object.assign({ cmd }, args || {}));
  },
  msg(nome, valor) { try { webkit.messageHandlers[nome].postMessage(valor); } catch (_) {} }
};
const URLS = {
  mini: id => 'mzfoto://mini?id=' + encodeURIComponent(id),
  foto: (id, s, fit) => 'mzfoto://foto?id=' + encodeURIComponent(id) + '&s=' + s + (fit ? '&m=fit' : ''),
  arq: (n, v) => 'mzfoto://arq?n=' + encodeURIComponent(n) + (v ? '&v=' + v : '')
};
const vibrar = f => nat.call('vibrar', { forca: f || 'leve' }).catch(() => {});
function toast(t, ms) { const e = $('#toast'); e.textContent = t; e.style.display = 'block'; clearTimeout(toast.t); toast.t = setTimeout(() => e.style.display = 'none', ms || 2200); }
const esc = s => String(s).replace(/[<&>"]/g, c => ({ '<': '&lt;', '&': '&amp;', '>': '&gt;', '"': '&quot;' })[c]);

/* ---------- configurações guardadas ---------- */
const guarda = {
  get(k, p) { try { const v = localStorage.getItem('mz_' + k); return v == null ? p : JSON.parse(v); } catch (_) { return p; } },
  set(k, v) { try { localStorage.setItem('mz_' + k, JSON.stringify(v)); } catch (_) {} }
};
const cfg = Object.assign({
  abrir: 'inicio', tema: 'auto', n0: 3, colsM: 60, cor: 'cor', reforco: 0.15, enq: 'perto', filtro: true, aviso: true,
  fotoReal: false, vibrar: true, origem: '', limite: 8000, inj: false, injId: '', wk: '', ia: true, iaPrompt: '', troca: 'nova', momento: 5, temPrint: false, zonas: {},
  piada: 'bebes', bebe: 0, bebes: [false, false, false, false], fixas: [], fixa: 0, tirados: [], abert: [], ver: 1, v: 2
}, guarda.get('cfg', {}));
if (!Array.isArray(cfg.abert)) cfg.abert = [];
if (!Array.isArray(cfg.slots) || cfg.slots.length !== 18) {   // 18 posições da primeira tela (6 linhas x 3), de cima para baixo
  const ant = cfg.abert.slice(-17); cfg.slots = new Array(18).fill(null);
  let k = 17; for (let j = ant.length - 1; j >= 0 && k >= 0; j--, k--) { if (k === slotBebe()) k--; if (k >= 0) cfg.slots[k] = ant[j]; }
}
if (!Array.isArray(cfg.slots2) || cfg.slots2.length !== 18) cfg.slots2 = new Array(18).fill(null);   // segunda tela (acima da primeira), opcional
if (!Array.isArray(cfg.icones)) cfg.icones = [];
if (cfg.auto == null) cfg.auto = true;
if (cfg.espiaBebe == null) cfg.espiaBebe = true;
cfg.filtro = true;
const tokAbert = a => 'arq:abert/' + a.id + '.jpg';
const abertDe = it => (typeof it === 'string' && it.startsWith('arq:abert/')) ? (cfg.slots.find(a => a && tokAbert(a) === it) || cfg.slots2.find(a => a && tokAbert(a) === it)) : null;
function vaziosFim() {   // últimos quadrados da primeira tela deixados vazios (até 2): a última fileira fica incompleta, como no iPhone
  if ((+cfg.n0 || 3) !== 3) return 0;
  const sb = slotBebe(), livre = k => !cfg.slots[k] && !(k === sb && arqPiada());
  return livre(17) ? (livre(16) ? 2 : 1) : 0;
}
function slotBebe() {   // em qual dos 18 quadrados entra a foto da piada
  const t = (innerWidth || 390) / 3, pb = (typeof sbPx === 'function' ? sbPx() : 34) + 70;
  const k = Math.max(0, Math.round(((innerHeight || 844) / 2 - pb) / t - 0.5));
  return k <= 5 ? (5 - k) * 3 + 1 : -1;
}
function srcMini(it) { return it === '#piada' ? URLS.arq(arqPiada(), cfg.ver) : String(it).startsWith('arq:') ? URLS.arq(it.slice(4), cfg.ver) : URLS.mini(it); }
if ((cfg.v || 1) < 2) {   // vindo da versão 1.0
  Object.assign(cfg, { colsM: 60, cor: 'cor', reforco: 0.15, limite: 8000, tema: 'auto', enq: 'perto', filtro: true, aviso: true,
    piada: 'bebes', fixas: cfg.fixas || [], fixa: 0, tirados: cfg.tirados || [], v: 2 });
}
const salvar = () => guarda.set('cfg', cfg);
salvar();
let tirados = new Set(cfg.tirados || []);

/* ---------- lista de famosos ---------- */
const semAcento = s => String(s || '').normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase().replace(/[^a-z0-9 ]+/g, ' ').replace(/\s+/g, ' ').trim();
const maiusculas = s => String(s).toLowerCase().split(' ').map(w => w.charAt(0).toUpperCase() + w.slice(1)).join(' ');
const slug = s => semAcento(s).replace(/ /g, '-').slice(0, 60) || 'x';
function listaPadrao() {
  return $('#dadosFamosos').textContent.split('\n').map(l => l.trim()).filter(Boolean).map(l => {
    const [n, w, a] = l.split('|');
    return { n: n.trim(), w: (w || '').trim(), a: (a || '').split(';').map(x => x.trim()).filter(Boolean), b: -1, f: '', r: null };
  });
}
let famosos = guarda.get('famosos', null);
if (!Array.isArray(famosos)) famosos = listaPadrao();   // lista apagada de propósito fica vazia (não volta a padrão)
const salvarFam = () => guarda.set('famosos', famosos);
/* lista nova do app: junta com a que já está no iPhone (sem perder fotos, bebês e famosos que você incluiu) */
(function juntarLista() {
  const VER = 3; if (guarda.get('famVer', 0) >= VER) return;
  const pos = new Map(famosos.map((f, i) => [semAcento(f.n), i]));
  for (const d of listaPadrao()) {
    const i = pos.get(semAcento(d.n));
    if (i === undefined) { famosos.push(d); pos.set(semAcento(d.n), famosos.length - 1); continue; }
    const f = famosos[i]; f.a = Array.isArray(f.a) ? f.a : [];
    if (!f.w && d.w) f.w = d.w;
    const tem = new Set(f.a.map(semAcento));
    for (const x of d.a) if (!tem.has(semAcento(x))) { f.a.push(x); tem.add(semAcento(x)); }
    if (semAcento(f.n) === 'dwayne johnson') f.a = f.a.filter(x => semAcento(x) !== 'rock');
  }
  salvarFam(); guarda.set('famVer', VER);
})();
function nomesDe(f) { return [f.n, (f.w || '').replace(/\s*\(.*\)$/, ''), ...(f.a || [])].map(semAcento).filter(x => x.length >= 2); }
function distancia(a, b) {   // letras a mais, a menos, trocadas ou invertidas ("smtih") contam 1 erro cada
  if (Math.abs(a.length - b.length) > 2) return 9;
  const m = a.length, n = b.length, d = Array.from({ length: m + 1 }, (_, i) => [i]);
  for (let j = 1; j <= n; j++) d[0][j] = j;
  for (let i = 1; i <= m; i++) for (let j = 1; j <= n; j++) {
    d[i][j] = Math.min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1));
    if (i > 1 && j > 1 && a[i - 1] === b[j - 2] && a[i - 2] === b[j - 1]) d[i][j] = Math.min(d[i][j], d[i - 2][j - 2] + 1);
  }
  return d[m][n];
}
/* tira o que a pessoa escreve junto: "imagens do Neymar", "quem é a Anitta", "Will Smith idade" */
const PRE_PEDIDO = /^(?:(?:me\s+)?(?:mostra|mostre|ver|veja)\s+|(?:quem\s+(?:e|é|foi)|como\s+(?:esta|está)|onde\s+(?:mora|nasceu))\s+|(?:as\s+|os\s+)?(?:fotos?|imagens?|imagem|pics?|fotografias?|wallpapers?|pap[eé]is\s+de\s+parede|v[ií]deos?|not[ií]cias?|biografia|vida)\s+(?:de|do|da|dos|das|of)?\s*|(?:o|a|os|as)\s+(?=\S{2}))/i;
const POS_PEDIDO = /\s+(?:fotos?|imagens?|imagem|pics?|images?|photos?|idade|altura|peso|esposa|esposo|marido|mulher|namorada|namorado|filhos?|filhas?|pai|m[ãa]e|jovem|novo|nova|crian[çc]a|antes|depois|hoje|agora|atual|atualmente|instagram|insta|tiktok|twitter|wikipedia|wiki|morreu|morte|vivo|viva|nasceu|nascimento|biografia|ator|atriz|cantor|cantora|jogador|apresentador|apresentadora|famos[oa]|real|2\d{3})$/i;
function limparPedido(txt) {
  let t = String(txt || '').replace(/[?!.,;:"“”]+/g, ' ').replace(/\s+/g, ' ').trim(), antes;
  do { antes = t; const u = t.replace(PRE_PEDIDO, '').trim(); if (u) t = u; } while (t !== antes);
  do { antes = t; if (t.split(' ').length > 1) t = t.replace(POS_PEDIDO, '').trim(); } while (t !== antes);
  return t || String(txt || '').trim();
}
const limiteErro = q => q.length >= 10 ? 2 : q.length >= 5 ? 1 : 0;
/* o texto inteiro é o nome (digitado, Notas, Inject) */
function acharFamoso(txt) {
  const q = semAcento(txt); if (!q) return null;
  let melhor = null, nota = 9;
  for (const f of famosos) for (const nm of nomesDe(f)) {
    if (nm === q) return f;
    const d = distancia(nm, q);
    if (d <= limiteErro(q) && d < nota) { nota = d; melhor = f; }
  }
  return melhor;
}
/* o nome está no meio de uma frase (microfone, câmera) */
function acharFamosoEm(txt) {
  const q = semAcento(txt); if (!q) return null;
  const pal = q.split(' '), cheio = ' ' + q + ' ';
  let melhor = null, tam = 0;
  for (const f of famosos) for (const nm of nomesDe(f)) {
    if (nm.length < 3) continue;
    let ok = cheio.includes(' ' + nm + ' ');
    if (!ok && nm.length >= 5) {
      const k = nm.split(' ').length;
      for (let i = 0; i + k <= pal.length && !ok; i++) ok = distancia(pal.slice(i, i + k).join(' '), nm) <= limiteErro(nm);
    }
    if (ok && nm.length > tam) { tam = nm.length; melhor = f; }
  }
  return melhor;
}

/* =====================================================================
   FOTOS: lista da galeria, cores médias, sequência mostrada
   ===================================================================== */
let base = [];          // ids da galeria (antiga -> recente)
let cores = new Map();  // id -> {c:[r,g,b], ok:1|0}
let seq = [], seqNormal = [];
let analisando = false;
const lum = c => 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2];

async function carregarFotos() {
  let st;
  try { st = await nat.call('permissao'); } catch (_) { st = 'fora'; }
  if (st === 'negado') toast('Libere o acesso às fotos em Ajustes do iPhone › Mosaico › Fotos', 6000);
  try { base = await nat.call('fotos', { album: cfg.origem || '' }); } catch (_) { base = base || []; }
  montarSeq();
  analisarFotos();
}
async function analisarFotos() {
  if (analisando) return;
  analisando = true;
  const lim = Math.max(500, +cfg.limite || 8000);
  const alvo = base.slice(-lim).reverse();   // das mais recentes para as mais antigas
  for (let i = 0; i < alvo.length; i += 120) {
    const lote = alvo.slice(i, i + 120);
    try {
      const res = await nat.call('analisar', { ids: lote });
      lote.forEach((id, k) => { const c = res[k]; if (c) cores.set(id, { c: [c[0], c[1], c[2]], ok: c.length > 3 ? c[3] : 1, q: c.length >= 16 ? c.slice(4, 16) : null }); });
    } catch (_) { break; }
    mostrarAnalise(Math.min(alvo.length, i + 120), alvo.length);
    if (i % 1200 === 0) pedirDesenho();
  }
  analisando = false;
  mostrarAnalise(alvo.length, alvo.length);
  if (atual && atual.pronto && !mos) prepararMosaico();   // mosaico pronto não muda sozinho (só com um nome novo)
}
function mostrarAnalise(f, t) {
  const e = $('#aAnalise'); if (!e) return;
  let boas = 0; for (const v of cores.values()) if (v.ok) boas++;
  e.textContent = f < t ? 'Preparando ' + f + ' de ' + t + '…' : cores.size + ' fotos prontas (' + boas + ' de pessoas e paisagens)';
}

/* foto da piada (bebê ou foto fixa) */
function arqPiada() {
  if (cfg.piada === 'fixa') { const f = cfg.fixas[cfg.fixa]; return f ? 'piada/' + f.id + '.jpg' : ''; }
  return cfg.bebes[cfg.bebe] ? 'bebes/' + cfg.bebe + '.jpg' : '';
}
function fixosNoFim() { const n = +cfg.n0 || 3, t = W / n; return n * (Math.ceil(H / t) + 1); }
function indiceBebe(total) {
  const n = +cfg.n0 || 3, t = W / n, pb = sbPx() + 70;
  const k = Math.max(0, Math.round((H / 2 - pb) / t - 0.5));
  const ultima = Math.floor((total - 1) / n), linha = Math.max(0, ultima - k);
  return Math.min(total - 1, linha * n + Math.floor(n / 2));
}
function montarSeq() {
  let s = base.filter(id => !tirados.has(id) && !(cores.get(id) && cores.get(id).ok === false));   // só fotos boas (sem prints, documentos…)
  if ((+cfg.n0 || 3) === 3) {
    // primeira tela: 18 posições fixas; vazias recebem as fotos mais recentes; a piada no lugar marcado
    const sb = slotBebe(), cauda = new Array(18), vf = vaziosFim();
    for (let k = 17; k >= 0; k--) {
      const a = cfg.slots[k];
      if (k === sb && arqPiada()) cauda[k] = '#piada';
      else if (a) cauda[k] = tokAbert(a);
      else if (k >= 18 - vf) cauda[k] = '';   // vazio de propósito (fim da última fileira)
      else cauda[k] = s.length ? s.pop() : '';
    }
    s = s.slice(s.length % 3).concat(cauda);
  } else if (arqPiada()) s.splice(indiceBebe(s.length + 1), 0, '#piada');
  seqNormal = s;
  seq = (mos && mos.seq) ? mos.seq : seqNormal;
  $('#contagem').textContent = s.filter(Boolean).length + ' Itens';
  pedirDesenho(); enviarGaleria();
}

/* =====================================================================
   ALVO: rosto do famoso (ou o nome escrito) e montagem do mosaico
   ===================================================================== */
let atual = null;   // {nome, tipo:'rosto'|'texto', arq, pronto} — abrir o app do zero começa sem artista
guarda.set('atual', null);
let mos = null;
let preparo = 0;
if (atual) atual.pronto = false;

function estado(t, cls) { const e = $('#aEstado'); if (e) { e.textContent = t; e.className = 'r ' + (cls || ''); } }
function mostrarAtual() {
  const e = $('#aAtual'); if (e) e.textContent = atual ? (atual.foto ? 'Foto personalizada' : atual.nome + (atual.tipo === 'texto' ? ' (nome escrito)' : '')) : '—';
  if (typeof desenharInicio === 'function' && $('#cvIni')) desenharInicio();
  $('#ponto').classList.toggle('on', !!(cfg.aviso && atual && atual.pronto && mos));
}

let buscando = false;
/* o mágico já começou a diminuir o zoom com as letras na tela? (aí não troca mais nada na frente do público) */
async function vendoLetras() {
  if (telaAtual !== 'fototeca' || !nativo || !atual || atual.tipo !== 'texto') return false;
  try { const e = await nat.call('galeriaEstado'); return !!(e && e.mos && e.zoom > 4.5); } catch (_) { return false; }
}
async function definirNome(txt, origem, alts) {
  txt = String(txt || '').replace(/\s+/g, ' ').trim();
  if (txt.length < 2 || txt.length > 60) return;
  const meu = ++preparo; buscando = true;
  const naTela = telaAtual === 'fototeca' || telaAtual === 'ver';
  const limpo = limparPedido(txt);
  const f = acharFamoso(txt) || acharFamoso(limpo);
  const nome = f ? f.n : maiusculas(limpo);
  if (naTela) bebeTravado = true;   // nome chegou com as fotos na tela (microfone, câmera, Pesquisar, Inject): o bebê não muda
  else if (jaRevelou && !(atual && semAcento(atual.nome) === semAcento(nome))) { bebeTravado = false; jaRevelou = false; }   // o mosaico anterior já foi revelado e chegou um nome novo: próxima mesa, o bebê pode mudar
  escolherBebe(f, nome);
  atual = { nome, tipo: 'texto', pronto: false, origem };
  pontos(1, false); if (typeof PIT !== 'undefined') PIT.falhou = false;
  mostrarAtual(); estado('preparando…');
  await prepararMosaico();             // 1) já fica pronto com o nome escrito
  if (meu !== preparo) return;
  let fam = f;
  if (fam && fam.f) {
    let existe = false;
    try { existe = await nat.call('existe', { nome: fam.f }); } catch (_) {}
    if (!existe) fam.f = '';
  }
  if (!fam || !fam.f) {
    estado('procurando foto…');
    const temIA = !fam && cfg.ia !== false && !!cfg.wk;
    fam = await baixarFamoso(fam || { n: nome, w: '', a: [], b: -1, f: '', r: null }, !fam, temIA);
    if (meu !== preparo) return;
    if (!fam && !f && Array.isArray(alts)) {   // Post-It: o 1º palpite do Google não achou foto: tenta os outros (só vale página com o nome IGUAL ao palpite)
      for (const alt of alts) {
        estado('procurando foto… (' + alt + ')');
        const g = acharFamoso(alt) || null;
        const achou = g && g.f ? g : await baixarFamoso(g || { n: alt, w: '', a: [], b: -1, f: '', r: null }, !g, true);
        if (meu !== preparo) return;
        if (achou) {
          fam = achou; definirNome.palpite = alt;
          if (cfg.guardarNovos !== false && famosos.includes(achou) && !(achou.a || []).some(x => semAcento(x) === semAcento(nome)) && semAcento(achou.n) !== semAcento(nome)) { achou.a = (achou.a || []).concat(nome.toLowerCase()); salvarFam(); }   // a leitura errada vira apelido
          if (!(await vendoLetras())) { escolherBebe(achou, achou.n); atual = { nome: achou.n, tipo: 'texto', pronto: false, origem }; }
          break;
        }
      }
    }
    if (!fam && temIA) {                // 3) nem lista nem Wikipédia: a IA corrige o nome
      estado('corrigindo o nome…');
      const resp = await perguntarIA(limpo);
      if (meu !== preparo) return;
      // só vale o NOME INTEIRO de uma linha da resposta ("Daniel Michael DeVito Jr." não vira o Daniel cantor)
      const naLista = acharFamoso(resp) || (perguntarIA.bruta || '').split('\n').map(l => acharFamoso(limparResposta(l))).find(Boolean) || null;
      const lp = limparPedido(resp), certo = naLista ? naLista.n : (/[A-ZÀ-Ý]/.test(lp) ? lp : maiusculas(lp));   // mantém o jeito certo de escrever (DeVito)
      const nPal = x => semAcento(x).split(' ').filter(Boolean).length;
      const cortou = !naLista && nPal(certo) < nPal(limpo);   // fora da lista, a IA não pode cortar palavras ("Shaw Suede" não vira "Shaw")
      if (certo && !cortou && semAcento(certo) !== semAcento(limpo) && certo.length <= 50) {
        let g = naLista || acharFamoso(certo);
        const fotosIA = perguntarIA.fotos || [];
        if (!g || !g.f) g = await baixarFamoso(g || { n: certo, w: '', a: [], b: -1, f: '', r: null }, !g, false);
        if (meu !== preparo) return;
        if (!g && fotosIA.length) {      // a Wikipédia não tem foto: usa a que o intermediário mandou
          const novo = { n: certo, w: '', a: [], b: -1, f: '', r: null }, nomeArq = 'famosos/' + slug(certo) + '.jpg';
          for (const u of fotosIA.slice(0, 3)) {
            try { const r = await nat.call('baixarRosto', { url: u, nome: nomeArq }); novo.f = nomeArq; novo.r = !!(r && r.rosto); if (r && Array.isArray(r.pele)) novo.p = r.pele; if (novo.r) break; } catch (_) {}
          }
          if (novo.f) { if (cfg.guardarNovos !== false) { famosos.push(novo); salvarFam(); } g = novo; }
          if (meu !== preparo) return;
        }
        if (g) {                         // aprende: da próxima vez já sai da lista
          if (!(g.a || []).some(x => semAcento(x) === semAcento(limpo))) { g.a = (g.a || []).concat(limpo.toLowerCase()); salvarFam(); }
          fam = g;
          if (!(await vendoLetras())) {
            escolherBebe(g, g.n);
            atual = { nome: g.n, tipo: 'texto', pronto: false, origem };
            if (!g.f) await prepararMosaico();
          }
        }
      }
    }
  }
  if (fam) { await completarFamoso(fam); if (meu !== preparo) return; escolherBebe(fam, nome); }
  const manter = await vendoLetras();   // já está mostrando as letras com zoom: fica com as letras (a foto fica guardada para a próxima vez)
  if (fam && fam.f && !manter) {        // 2) troca pelo rosto
    pontos(2, true);
    atual = { nome: fam.n, tipo: 'rosto', arq: fam.f, pronto: false, origem };
    await prepararMosaico();
  }
  if (meu !== preparo) return;
  buscando = false;
  guarda.set('atual', atual);
  pontos(3, atual.tipo === 'rosto');
  mostrarAtual();
  estado(atual.tipo === 'rosto' ? 'pronto ✓' : 'pronto (sem foto: nome escrito)', 'ok');
  if (cfg.vibrar) { vibrar('leve'); setTimeout(() => vibrar('leve'), 200); }   // pronto: duas batidinhas leves (ouvi o nome = uma)
}

/* bebê da piada: automático (sexo pelo cadastro da Wikipédia, tom de pele pela foto) ou o marcado na lista */
const FEM = new Set('ana maria julia luiza beatriz isabel larissa xuxa ivete anitta marilia claudia gisele taylor beyonce rihanna adele madonna shakira'.split(' '));
const MASC_A = new Set('luca nicola joshua andrea jonah elijah noah garcia costa silva'.split(' '));
function sexoPeloNome(n) {
  const p = semAcento(String(n || '').split(' ')[0] || '');
  if (FEM.has(p)) return 'f'; if (MASC_A.has(p)) return 'm';
  return /a$/.test(p) ? 'f' : 'm';
}
function peleEscura(rgb) {   // ITA (ângulo de tipologia individual): abaixo de ~-8° é pele escura
  if (!rgb) return null;
  const lin = v => { v /= 255; return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); };
  const [r, g, b] = rgb.map(lin), X = r * 0.4124 + g * 0.3576 + b * 0.1805, Y = r * 0.2126 + g * 0.7152 + b * 0.0722, Z = r * 0.0193 + g * 0.1192 + b * 0.9505;
  const fx = t => t > 0.008856 ? Math.cbrt(t) : 7.787 * t + 16 / 116;
  const L = 116 * fx(Y) - 16, B = 200 * (fx(Y) - fx(Z / 1.089));
  return Math.atan2(L - 50, B) * 180 / Math.PI < -8;
}
async function completarFamoso(f) {   // sexo e tom de pele (uma vez por famoso)
  let mudou = false;
  if (f.p == null && f.f) { try { const p = await nat.call('pele', { nome: f.f }); f.p = Array.isArray(p) ? p : 0; mudou = true; } catch (_) {} }
  if (!f.g && f.q) {
    try {
      const ac = new AbortController(); setTimeout(() => ac.abort(), 6000);
      const d = await (await fetch('https://www.wikidata.org/w/api.php?action=wbgetclaims&format=json&origin=*&property=P21&entity=' + f.q, { signal: ac.signal })).json();
      const v = d && d.claims && d.claims.P21 && d.claims.P21[0] && d.claims.P21[0].mainsnak.datavalue.value.id;
      if (v) { f.g = (v === 'Q6581072' || v === 'Q1052281' ? 'f' : 'm'); if (v === 'Q1052281') f.g = 'm'; if (v === 'Q2449503') f.g = 'f'; mudou = true; }
    } catch (_) {}
  }
  if (mudou) salvarFam();
}
let bebeTravado = false, iniciado = false, jaRevelou = false;   // jaRevelou: o zoom chegou no rosto (ou na palavra) com o artista atual   // o público já viu a Fototeca com este nome: o bebê não muda mais (até apagar o nome)
function escolherBebe(f, nome) {
  if (!cfg.auto || cfg.piada !== 'bebes' || bebeTravado) return;
  let k = f && f.b >= 0 ? f.b : -1;
  if (k < 0) {
    const g = (f && f.g) || sexoPeloNome(nome || (f && f.n));
    const esc = f && Array.isArray(f.p) ? peleEscura(f.p) : false;
    k = (esc ? 2 : 0) + (g === 'f' ? 1 : 0);
  }
  if (!cfg.bebes[k]) { const alt = [k, k ^ 2, k ^ 1, k ^ 3].find(x => cfg.bebes[x]); if (alt == null) return; k = alt; }
  if (cfg.bebe !== k) { cfg.bebe = k; salvar(); montarSeq(); }
}
async function infoWiki(lang, titulo, busca) {
  const u = 'https://' + lang + '.wikipedia.org/w/api.php?action=query&format=json&origin=*&redirects=1&prop=pageimages|pageprops&ppprop=wikibase_item&piprop=thumbnail&pithumbsize=1400&pilicense=any&'
    + (titulo ? 'titles=' + encodeURIComponent(titulo) : 'generator=search&gsrlimit=1&gsrsearch=' + encodeURIComponent(busca));
  const ac = new AbortController(); const t = setTimeout(() => ac.abort(), titulo ? 9000 : 4500);   // busca de nome desconhecido: desiste rápido
  try {
    const r = await fetch(u, { signal: ac.signal, cache: 'no-store' }); const d = await r.json();
    const pags = d && d.query && d.query.pages ? Object.values(d.query.pages) : [];
    const p = pags.find(x => x.thumbnail && x.thumbnail.source);
    if (p && p.pageprops && p.pageprops.wikibase_item) infoWiki.q = p.pageprops.wikibase_item;
    infoWiki.t = p ? p.title : '';
    return p ? p.thumbnail.source : '';
  } catch (_) { return ''; } finally { clearTimeout(t); }
}
/* a página que a Wikipédia achou é mesmo a pessoa pedida? (senão, a IA corrige o nome) */
function tituloBate(titulo, pedido) {
  const t = semAcento(String(titulo || '').replace(/\s*\(.*\)$/, '')), q = semAcento(pedido);
  if (!t || !q) return false;
  if (t === q || distancia(t, q) <= limiteErro(q)) return true;
  const pt = t.split(' '), pq = q.split(' ').filter(x => x.length > 1);
  return pq.length > 0 && pq.every(x => pt.some(y => y === x || (x.length >= 5 && distancia(x, y) <= 1)));
}
/* outras fotos da mesma página da Wikipédia (para escolher a mais de frente) */
const FORA_FOTO = /logo|signature|assinatura|flag|bandeira|map|mapa|icon|ícone|award|prêmio|premio|poster|cartaz|album|álbum|capa|cover|coat|brasão|brasao|svg|stamp|selo|grave|tumulo|túmulo|house|casa|star_|estrela/i;
async function imagensPagina(lang, titulo) {
  if (!titulo) return [];
  const u = 'https://' + lang + '.wikipedia.org/w/api.php?action=query&format=json&origin=*&redirects=1&titles=' + encodeURIComponent(titulo)
    + '&generator=images&gimlimit=40&prop=imageinfo&iiprop=url|size|mime&iiurlwidth=1400';
  const ac = new AbortController(); const t = setTimeout(() => ac.abort(), 6000);
  try {
    const d = await (await fetch(u, { signal: ac.signal, cache: 'no-store' })).json();
    const pags = d && d.query && d.query.pages ? Object.values(d.query.pages) : [];
    return pags.map(p => ({ t: p.title || '', i: (p.imageinfo || [])[0] })).filter(x => x.i && /jpe?g/i.test(x.i.mime || '') && (x.i.width || 0) >= 400 && (x.i.height || 0) >= 400 && !FORA_FOTO.test(x.t))
      .map(x => x.i.thumburl || x.i.url);
  } catch (_) { return []; } finally { clearTimeout(t); }
}
/* guarda a melhor foto (de frente, rosto grande, luz boa) entre a principal e as outras da página; "pular" = fotos que já foram usadas */
async function guardarMelhorFoto(f, principal, lang, titulo, nome, pular, manter) {
  const fora = new Set(pular || []);
  const extras = await imagensPagina(lang, titulo);
  const urls = [principal, ...extras].filter((x, i, a) => x && a.indexOf(x) === i && !fora.has(x)).slice(0, 8);
  if (!urls.length) return null;
  try {
    const r = await nat.call('escolherFoto', { urls, nome, atual: manter || '' });
    if (r && r.manteve) return { manteve: true, arq: manter, rosto: f.r !== false };
    if (r && r.url) return { arq: nome, rosto: !!r.rosto, pele: r.pele, url: r.url, nota: r.nota };
  } catch (_) {}
  return null;
}
async function baixarFamoso(f, novo, estrito, pular, manter) {
  const tentativas = [];
  if (f.w) tentativas.push(['pt', f.w, '']);
  tentativas.push(['pt', '', f.n], ['en', f.w && !/\(/.test(f.w) ? f.w : '', f.n]);
  let feito = null;
  for (const [lang, tit, busca] of tentativas) {
    infoWiki.q = ''; infoWiki.t = '';
    const url = await infoWiki(lang, tit, busca);
    if (!url) continue;
    if (estrito && busca && !tituloBate(infoWiki.t, busca)) continue;
    if (infoWiki.q) f.q = infoWiki.q;
    if (novo && estrito && busca && infoWiki.t && lang === 'pt') {   // nome novo: fica com o jeito certo da Wikipédia ("Mauricio Matter" → "Maurício Mattar"); o que foi escrito vira apelido
      const certo = infoWiki.t.replace(/\s*\(.*\)$/, '').trim();
      if (certo && semAcento(certo) !== semAcento(f.n) && certo.length <= 50) { f.a = (f.a || []).concat(f.n.toLowerCase()); f.n = certo; }
    }
    const nome = 'famosos/' + slug(f.n) + '.jpg';
    const melhor = await guardarMelhorFoto(f, url, lang, infoWiki.t, manter || nome, pular, manter);   // a mais de frente entre as fotos da página
    if (melhor && melhor.manteve) { feito = { arq: manter, rosto: melhor.rosto, manteve: true }; break; }
    if (melhor) {
      feito = { arq: manter || nome, rosto: melhor.rosto }; if (Array.isArray(melhor.pele)) f.p = melhor.pele; f.gal = false;
      f.usadas = (Array.isArray(f.usadas) ? f.usadas : []).concat(melhor.url).slice(-30);
      if (feito.rosto) break; else continue;
    }
    if (manter || (pular && pular.includes(url))) continue;   // trocando: nunca troca sem comparar
    try {
      const r = await nat.call('baixarRosto', { url, nome });
      feito = { arq: nome, rosto: !!(r && r.rosto) };
      if (r && Array.isArray(r.pele)) f.p = r.pele;
      if (feito.rosto) break;
    } catch (_) {}
  }
  if (!feito) { baixarFamoso.manteve = false; f.r = false; salvarFam(); return null; }
  baixarFamoso.manteve = !!feito.manteve;
  f.f = feito.arq; f.r = feito.rosto;
  if (novo && !famosos.includes(f) && cfg.guardarNovos !== false && !famosos.some(x => semAcento(x.n) === semAcento(f.n))) famosos.push(f);   // nome aprovado (achou foto): entra na lista
  salvarFam(); desenharListaFam();
  return f;
}

/* desenha o nome em letras e devolve a grade de cores */
function palavrasNome(nome) {   // uma palavra por linha; palavra muito comprida é dividida ao meio
  const out = [];
  for (const p of nome.toUpperCase().split(/\s+/).filter(Boolean)) {
    if (p.length > 11) { const m = Math.ceil(p.length / 2); out.push(p.slice(0, m), p.slice(m)); } else out.push(p);
  }
  while (out.length > 4) out.splice(out.length - 2, 2, out[out.length - 2] + ' ' + out[out.length - 1]);
  return out;
}
function colsTexto(nome) { const m = Math.max(...palavrasNome(nome).map(l => l.length)); return Math.max(+cfg.colsM || 40, Math.min(80, Math.round(m * 9 + 4))); }
function gradeTexto(nome, cols, rows) {   // igual ao Mozaic: palavra por linha, numa faixa no meio, letras grossas (fonte própria do app)
  const k = 16, c = document.createElement('canvas'); c.width = cols * k; c.height = rows * k;
  const g = c.getContext('2d'); g.fillStyle = '#000'; g.fillRect(0, 0, c.width, c.height);
  const linhas = palavrasNome(nome), EST = 1.35;
  g.font = '800 300px MzLetra, -apple-system, sans-serif'; g.fillStyle = '#fff'; g.textAlign = 'center'; g.textBaseline = 'alphabetic';
  const alt = Math.max(...linhas.map(l => { const m = g.measureText(l); return (m.actualBoundingBoxAscent || 218) + (m.actualBoundingBoxDescent || 0); }));
  const s = Math.min(...linhas.map(l => c.width * 0.92 / g.measureText(l).width), c.height * 0.22 / (alt * EST));
  const lh = alt * s * EST * 1.3, y0 = (c.height - lh * linhas.length) / 2;
  linhas.forEach((l, i) => { g.save(); g.translate(c.width / 2, y0 + i * lh + (lh + alt * s * EST) / 2); g.scale(s, s * EST); g.fillText(l, 0, 0); g.restore(); });
  const px = g.getImageData(0, 0, c.width, c.height).data, letra = [];
  for (let y = 0; y < rows; y++) for (let x = 0; x < cols; x++) {
    let v = 0;
    for (let dy = 0; dy < k; dy += 2) for (let dx = 0; dx < k; dx += 2) v += px[((y * k + dy) * c.width + x * k + dx) * 4];
    letra.push(v / ((k * k / 4) * 255) > 0.5);
  }
  // igual ao Mozaic: cada letra de uma cor (contando da última: azul, verde-água, laranja, amarelo, lilás, rosa, verde)
  const CORES = [[212, .45], [182, .42], [20, .5], [45, .55], [262, .35], [335, .4], [140, .4]];
  const corLetra = new Array(cols * rows).fill(null);
  const temLinha = y => { for (let x = 0; x < cols; x++) if (letra[y * cols + x]) return true; return false; };
  for (let y = 0; y < rows;) {
    if (!temLinha(y)) { y++; continue; }
    let y1 = y; while (y1 + 1 < rows && temLinha(y1 + 1)) y1++;
    const segs = []; let x0 = -1;
    for (let x = 0; x <= cols; x++) {
      let tem = false; if (x < cols) for (let yy = y; yy <= y1; yy++) if (letra[yy * cols + x]) { tem = true; break; }
      if (tem && x0 < 0) x0 = x; else if (!tem && x0 >= 0) { segs.push([x0, x - 1]); x0 = -1; }
    }
    segs.forEach(([a, b], i) => {
      const [h, sat] = CORES[(segs.length - 1 - i) % CORES.length], rgb = hsv(h / 360, sat, 0.9);
      for (let yy = y; yy <= y1; yy++) for (let x = a; x <= b; x++) if (letra[yy * cols + x]) corLetra[yy * cols + x] = rgb;
    });
    y = y1 + 1;
  }
  // fundo em degradê: escuro azulado em cima, mais claro no meio, quente embaixo (com variação de quadrado para quadrado)
  const PTS = [[0, [54, 59, 66]], [0.45, [110, 98, 96]], [0.7, [105, 82, 74]], [1, [66, 50, 42]]];
  const fundo = u => { for (let i = 0; i < PTS.length - 1; i++) { const [a, ca] = PTS[i], [b, cb] = PTS[i + 1]; if (u <= b) { const w = (u - a) / (b - a); return ca.map((v, j) => v * (1 - w) + cb[j] * w); } } return PTS[PTS.length - 1][1]; };
  const ruido = (x, y) => { const n = Math.sin(x * 12.9898 + y * 78.233) * 43758.5453; return n - Math.floor(n); };
  const out = [];
  for (let y = 0; y < rows; y++) for (let x = 0; x < cols; x++) {
    const cl = corLetra[y * cols + x];
    if (cl) out.push(...cl);
    else { const f = 0.8 + 0.4 * ruido(x, y); out.push(...fundo(y / Math.max(1, rows - 1)).map(v => Math.max(0, Math.min(255, Math.round(v * f))))); }
  }
  return out;
}
function hsv(h, s, v) { const f = n => { const k = (n + h * 6) % 6; return Math.round(255 * (v - v * s * Math.max(0, Math.min(k, 4 - k, 1)))); }; return [f(5), f(3), f(1)]; }
function hsl(h, s, l) { const f = n => { const k = (n + h * 12) % 12, a = s * Math.min(l, 1 - l); return Math.round(255 * (l - a * Math.max(-1, Math.min(k - 3, 9 - k, 1)))); }; return [f(0), f(8), f(4)]; }

/* fotos disponíveis para o mosaico */
/* foto quase toda branca e lisa (print, papel, parede branca): no mosaico parece um buraco, igual ao fundo do app */
/* foto quase toda preta e lisa (lente tapada, foto no escuro): no mosaico parece um buraco preto */
function pretaLisa(p) {
  if (p.q) { const ls = [0, 1, 2, 3].map(k => lum([p.q[k * 3], p.q[k * 3 + 1], p.q[k * 3 + 2]])); return Math.max(...ls) < 26 && Math.max(...ls) - Math.min(...ls) < 12; }
  return p.l < 14;
}
function brancaLisa(p) {
  if (p.q) { const ls = [0, 1, 2, 3].map(k => lum([p.q[k * 3], p.q[k * 3 + 1], p.q[k * 3 + 2]])); return Math.min(...ls) > 222 && Math.max(...ls) - Math.min(...ls) < 28; }
  return p.l > 236;
}
function pool() {
  const todas = [], boas = [];
  for (const [id, v] of cores) { if (tirados.has(id)) continue; const p = { id, c: v.c, q: v.q || null, l: lum(v.c) }; todas.push(p); if (v.ok) boas.push(p); }
  const P = cfg.filtro && boas.length >= 300 ? boas : todas;
  const lisas = P.filter(p => !brancaLisa(p) && !pretaLisa(p));   // escuras com alguma coisa ficam (cabelo, roupa, sombra); só as lisas (brancas ou pretas) saem
  return lisas.length >= 100 ? lisas : P;
}
/* para cada cor (8x8x8 caixinhas), as fotos de cor mais parecida */
function indiceCores(P) {
  const tab = new Array(512);
  return (r, g, b) => {
    const k = ((r >> 5) << 6) | ((g >> 5) << 3) | (b >> 5);
    if (!tab[k]) {
      const cr = (r >> 5) * 32 + 16, cg = (g >> 5) * 32 + 16, cb = (b >> 5) * 32 + 16;
      const m = [];
      for (const p of P) {
        const d = 2 * (p.c[0] - cr) ** 2 + 4 * (p.c[1] - cg) ** 2 + 3 * (p.c[2] - cb) ** 2;
        if (m.length < 48) { m.push([d, p]); m.sort((a, z) => a[0] - z[0]); }
        else if (d < m[47][0]) { m[47] = [d, p]; m.sort((a, z) => a[0] - z[0]); }
      }
      tab[k] = m.map(x => x[1]);
    }
    return tab[k];
  };
}

async function prepararMosaico() {
  if (!atual) return;
  const meu = ++prepararMosaico.vez;
  const n = atual.tipo === 'texto' ? colsTexto(atual.nome) : (+cfg.colsM || 60), t = W / n;
  const rowsVis = Math.ceil(H / t) + 1;
  const k00 = +cfg.n0 || 3, G = 0;   // a imagem do famoso enche a última tela inteira; as fotos pessoais ficam DENTRO dela, no meio, lá embaixo (igual ao original)
  // fileiras da faixa com as fotos de verdade: as 18 da primeira tela (escondidas atrás da barra);
  // se o nome chegar com a Fototeca aberta e a pessoa tiver subido, TODAS as fileiras que estão na tela continuam verdadeiras
  let fReais = k00 === 3 ? 6 : Math.ceil(H / (W / k00)) + 1;
  if (nativo && (telaAtual === 'fototeca' || telaAtual === 'ver')) {   // com a grade aberta, ou com uma foto aberta por cima dela
    try {
      const e = await nat.call('galeriaEstado');
      if (e && Math.abs(e.zoom - k00) < 0.2) fReais = Math.max(fReais, Math.min(40, Math.ceil((e.alt - e.y) / (W / k00))));
      else if (mos && mos.fL) fReais = Math.max(fReais, mos.fL);   // no meio da pinça: mantém a faixa que já estava
    } catch (_) {}
  }   // o rosto fica ACIMA da primeira tela (puxa para baixo e pinça)
  let sN = seqNormal.slice();
  const precisa = (rowsVis + G + 2) * n;
  if (sN.length < precisa) sN = new Array(precisa - sN.length).fill('').concat(sN);   // galeria pequena: lugares a mais (preenchidos abaixo)
  if (sN.length % n) sN = new Array(n - sN.length % n).fill('').concat(sN);   // última linha sempre cheia
  // lugares vazios recebem fotos da galeria repetidas e embaralhadas (nunca branco; nunca a mesma foto do lado ou em cima)
  {
    const fonte = seqNormal.filter(id => id && id !== '#piada' && !String(id).startsWith('arq:'));
    if (fonte.length) {
      let saco = [], k = 0;
      const tirar = () => { if (k >= saco.length) { saco = fonte.slice(); for (let i = saco.length - 1; i > 0; i--) { const j = Math.floor(Math.random() * (i + 1)); [saco[i], saco[j]] = [saco[j], saco[i]]; } k = 0; } return saco[k++]; };
      for (let i = 0; i < sN.length; i++) if (!sN[i]) {
        const esq = i % n ? sN[i - 1] : '', cimaId = i >= n ? sN[i - n] : '';
        let id = tirar(); for (let tt = 0; tt < 4 && fonte.length > 2 && (id === esq || id === cimaId); tt++) id = tirar();
        sN[i] = id;
      }
    }
  }
  const N = sN.length;
  if (!N) return;
  const ultima = Math.floor((N - 1) / n), ultimaF = Math.max(0, ultima - G), primeira = Math.max(0, ultimaF - rowsVis + 1), linhas = ultimaF - primeira + 1;
  const rg = Math.ceil(H / t);
  let alvo = [], A4 = null;   // A4: a foto do famoso com o dobro de detalhe (4 pedaços por quadradinho)
  if (atual.tipo === 'rosto' && atual.arq) {
    try { A4 = await nat.call('grade', { nome: atual.arq, cols: n * 2, rows: rg * 2, enq: atual.foto ? 'foto' : cfg.enq, real: 'real.jpg' }); } catch (_) { A4 = null; }
    if (A4 && A4.length >= n * rg * 12) {
      const n2 = n * 2; alvo = new Array(n * rg * 3);
      for (let y = 0; y < rg; y++) for (let x = 0; x < n; x++) for (let ch = 0; ch < 3; ch++) {
        const a = ((2 * y) * n2 + 2 * x) * 3 + ch, b = ((2 * y + 1) * n2 + 2 * x) * 3 + ch;
        alvo[(y * n + x) * 3 + ch] = (A4[a] + A4[a + 3] + A4[b] + A4[b + 3]) / 4;
      }
    } else A4 = null;
  }
  if (!alvo || alvo.length < n * rg * 3) {
    if (atual.tipo === 'rosto') atual.tipo = 'texto';
    try { await document.fonts.load('800 100px MzLetra'); } catch (_) {}
    alvo = gradeTexto(atual.nome, n, rg);
  }
  if (meu !== prepararMosaico.vez) return;
  const texto = atual.tipo === 'texto';
  const L = []; for (let i = 0; i < n * rg; i++) L.push(lum([alvo[i * 3], alvo[i * 3 + 1], alvo[i * 3 + 2]]));
  const ord = L.slice().sort((a, b) => a - b), p2 = ord[Math.floor(ord.length * 0.02)], p98 = ord[Math.floor(ord.length * 0.98)] || 255;
  const V = L.map(l => { let v = (l - p2) / Math.max(1, p98 - p2); v = Math.min(1, Math.max(0, v)); return texto ? v : v * v * (3 - 2 * v); });
  const P = pool(); const NP = P.length;
  const porLuz = P.slice().sort((a, b) => a.l - b.l);
  const porCor = (cfg.cor === 'cor' && NP) ? indiceCores(P) : null;   // nome escrito também escolhe pela cor (letras claras e coloridas, fundo escuro)
  // faixa da esquerda (3 colunas): as MESMAS fotos, no mesmo lugar, da Fototeca normal que o público já viu
  const k0 = +cfg.n0 || 3, M = seqNormal.length, uN = Math.floor((M - 1) / k0);
  const cS = Math.floor((n - k0) / 2);   // a Fototeca de perto fica no MEIO da grade grande, embaixo do rosto (igual ao Mozaic)
  const fL = fReais;   // só a faixa de baixo é a Fototeca de verdade (o resto é o rosto)
  const faixa = (r, c) => { const j = (uN - (ultima - r)) * k0 + (c - cS); return j >= 0 && j < M ? seqNormal[j] : ''; };
  const nova = sN.slice(), mz = new Array(N).fill(''), ids = [], tinta = [];
  const usos = new Map();   // Mosaic Fotos: quantas vezes cada foto já entrou (para espalhar as parecidas)
  for (let r = 0; r <= ultima; r++) for (let c = cS; c < cS + k0; c++) { const f = faixa(r, c); if (f) nova[r * n + c] = f; }   // camada 1: a Fototeca normal (sem buraco no alto)
  { const vf = vaziosFim(); if (vf) for (let c = cS + k0 - vf; c < cS + k0; c++) nova[ultima * n + c] = ''; }   // última fileira incompleta (só na faixa: em volta é o rosto)
  const real = (r, c) => c >= cS && c < cS + k0 && r > ultima - fReais;   // a faixa do meio: as fotos de verdade, nunca trocadas
  const cima = stPx() + 96, topo = Math.max(0, cima + (ultimaF + 1) * t - H);
  const janela = texto ? Math.max(2, Math.round(NP * 0.06)) : Math.max(2, Math.round(NP * 0.015));   // nome escrito: só as mais claras e as mais escuras
  for (let r = primeira; r <= ultimaF; r++) {
    const yc = cima + r * t - topo + t / 2, gy = Math.min(rg - 1, Math.max(0, Math.floor(yc / H * rg)));
    for (let c = 0; c < n; c++) {
      const idx = r * n + c, cel = gy * n + c;
      // 4 pedaços do quadradinho (em cima/embaixo × esquerda/direita), quando a foto do famoso tem o dobro de detalhe
      let sub = null, base = [alvo[cel * 3] || 0, alvo[cel * 3 + 1] || 0, alvo[cel * 3 + 2] || 0];
      if (A4 && !texto) {
        const n2 = n * 2, rg2 = rg * 2, gA = Math.min(rg2 - 1, Math.max(0, Math.floor((yc - t / 4) / H * rg2))), gB = Math.min(rg2 - 1, Math.max(0, Math.floor((yc + t / 4) / H * rg2)));
        sub = [];
        for (const [yy, xx] of [[gA, 2 * c], [gA, 2 * c + 1], [gB, 2 * c], [gB, 2 * c + 1]]) { const o = (yy * n2 + xx) * 3; sub.push(A4[o], A4[o + 1], A4[o + 2]); }
        base = [0, 1, 2].map(ch => (sub[ch] + sub[3 + ch] + sub[6 + ch] + sub[9 + ch]) / 4);
      }
      const l0 = Math.max(1, lum(base));
      let v = texto ? (V[cel] == null ? 0 : V[cel]) : Math.min(1, Math.max(0, (l0 - p2) / Math.max(1, p98 - p2)));
      if (!texto) v = v * v * (3 - 2 * v);
      // a claridade do rosto usa o claro e o escuro que existem nas fotos da galeria (do mais escuro ao mais claro)
      const kk = texto ? 1 : (NP ? porLuz[Math.min(NP - 1, Math.round(v * (NP - 1)))].l : v * 255) / l0;
      const cr = Math.min(255, Math.round(base[0] * kk)), cgc = Math.min(255, Math.round(base[1] * kk)), cb = Math.min(255, Math.round(base[2] * kk));
      let id = '';
      if (idx < N && real(r, c)) { id = nova[idx]; mz[idx] = id; }
      else if (idx < N) {
        if (!NP) id = sN[idx];
        else {
          const esq = c > 0 ? mz[idx - 1] : '', cimaId = idx - n >= 0 ? mz[idx - n] : '';
          if (porCor) {
            const cand0 = porCor(cr, cgc, cb);
            const alvoQ = sub ? sub.map(x => Math.min(255, x * kk)) : null;
            const cand = cand0.map(p => {
              let d = 2 * (p.c[0] - cr) ** 2 + 4 * (p.c[1] - cgc) ** 2 + 3 * (p.c[2] - cb) ** 2;
              if (alvoQ && p.q) for (let k = 0; k < 4; k++) d += 0.6 * (2 * (p.q[k * 3] - alvoQ[k * 3]) ** 2 + 4 * (p.q[k * 3 + 1] - alvoQ[k * 3 + 1]) ** 2 + 3 * (p.q[k * 3 + 2] - alvoQ[k * 3 + 2]) ** 2);
              return [d, p];
            }).sort((a, z) => a[0] - z[0]);
            if (texto) {   // nome escrito: igual ao Plus (sorteio entre as 6 melhores)
              for (let k = 0; k < 10; k++) { id = cand[k < 6 ? Math.floor(Math.random() * Math.min(6, cand.length)) : Math.min(cand.length - 1, k - 4)][1].id; if (id !== esq && id !== cimaId) break; }
            } else {
              // rosto: TODAS as fotos de cor parecida o bastante entram no sorteio; ganha a menos usada até agora
              // partes bem claras (brilho, dentes, fundo): quase não há fotos brancas, então a tolerância abre mais e entram as quase brancas
              const claro = lum([cr, cgc, cb]) > 195, minimo = claro ? 5 : 2;
              const d0 = cand.length ? cand[0][0] : 0, tol = claro ? Math.max(d0 * 2.6, d0 + (alvoQ ? 40000 : 12000)) : Math.max(d0 * 1.8, d0 + (alvoQ ? 15000 : 4500));
              let melhor = null, mu = Infinity;
              for (let k = 0; k < cand.length; k++) {
                const [d, p] = cand[k];
                if (k >= minimo && d > tol) break;
                if (p.id === esq || p.id === cimaId) continue;
                const u = (usos.get(p.id) || 0) + Math.random() * 0.9;
                if (u < mu) { mu = u; melhor = p.id; }
              }
              id = melhor || (cand[0] ? cand[0][1].id : '');
              usos.set(id, (usos.get(id) || 0) + 1);
            }
          } else {
            const alvoI = texto ? (v > 0.5 ? NP - 1 - janela : janela) : Math.round(v * (NP - 1));
            for (let k = 0; k < 8; k++) {
              const j = Math.min(NP - 1, Math.max(0, alvoI + Math.round((Math.random() * 2 - 1) * janela)));
              id = porLuz[j].id; if (id !== esq && id !== cimaId) break;
            }
          }
          mz[idx] = id;   // camada 2: o mosaico
        }
      }
      ids.push(id === '#piada' ? (arqPiada() ? 'arq:' + arqPiada() : '') : id);
      if (porCor) tinta.push(cr, cgc, cb); else { const g = Math.round(v * 255); tinta.push(g, g, g); }
    }
  }
  const px = Math.max(8, Math.min(64, Math.round(t * DPR)));
  const versao = Date.now();
  try {
    const ok = await nat.call('compor', { ids, cols: n, rows: linhas, px, modo: 'cor', alvo: tinta, alfa: +cfg.reforco, saida: 'mosaico.jpg' });
    if (!ok) throw new Error('não montou');
  } catch (e) { if (meu === prepararMosaico.vez) estado('erro ao montar: ' + (e.message || e), 'erro'); return; }
  if (meu !== prepararMosaico.vez) return;
  const img = new Image();
  await new Promise(ok => { img.onload = ok; img.onerror = ok; img.src = URLS.arq('mosaico.jpg', versao); });
  if (meu !== prepararMosaico.vez) return;
  mos = { seq: nova, img, primeira, linhas, cols: n, versao, realRow: (topo - cima) / t, realRows: H / t, real: atual.tipo === 'rosto' ? 'real.jpg' : '', N, ids, tinta, px, ultima, ini: primeira * n, tintaIdx: tinta, cS, k0, uN, fL, normal: seqNormal.slice() };
  seq = nova;
  atual.pronto = true;
  $('#real').style.backgroundImage = atual.tipo === 'rosto' ? 'url("' + URLS.arq('real.jpg', versao) + '")' : '';
  mostrarAtual();
  pedirDesenho(); enviarGaleria();
}
prepararMosaico.vez = 0;

function limparNome() {
  preparo++; prepararMosaico.vez++; bebeTravado = false; jaRevelou = false; buscando = false;
  atual = null; mos = null; guarda.set('atual', null); pontos(0); if (typeof PIT !== 'undefined') PIT.falhou = false; seq = seqNormal; $('#real').classList.remove('on'); $('#real').style.opacity = 0;
  if (zoom > 5) irAoNivel(5);
  mostrarAtual(); estado(''); pedirDesenho(); enviarGaleria();
}

/* =====================================================================
   FOTOTECA: grade no canvas, rolar, pinça, toque — como o app Fotos
   Níveis fixos (3, 5, 13 colunas). Durante a pinça a grade cresce/encolhe com os dedos
   e, entre um nível e outro, as duas grades se dissolvem, sempre presas na foto embaixo dos dedos.
   Com o mosaico pronto, depois de 13 colunas entra o rosto ampliado (até o rosto inteiro).
   ===================================================================== */
const cv = $('#cv'), ctx = cv.getContext('2d');
let zoom = +cfg.n0 || 3;        // colunas "contínuas"
let doFim = 0;                  // rolagem da grade parada, a partir do fim (px)
let anc = null;                 // durante a pinça: {i, fx, fy, mx, my} = foto presa embaixo dos dedos
let ox = 0, oy = 0;             // posição do mosaico ampliado
let corFundo = '#000';
let animZoom = 0;
const ZM0 = 13, ZM1 = 16.5;     // galeria 13 -> rosto ampliado
const niveis = () => mos && mos.img ? [3, 5, 13] : [3, 5, 13, 30];
function sbPx() { return +document.documentElement.dataset.sb || 34; }
function stPx() { return +document.documentElement.dataset.st || 47; }
const cimaPx = () => stPx() + 96;
const padNivel = n => n <= 5 ? sbPx() + 70 : 0;
function zMax() { return mos ? mos.cols : (+cfg.colsM || 60); }
const temMag = () => !!(mos && mos.img);
const suave = (a, b, x) => { const u = Math.min(1, Math.max(0, (x - a) / (b - a))); return u * u * (3 - 2 * u); };
const mistura = () => temMag() ? suave(ZM0, ZM1, zoom) : 0;   // 0 = galeria, 1 = rosto ampliado
const emMag = () => mistura() >= 1;
const kAtual = () => mos ? mos.cols / zoom : 1;
/* nível de repouso (o mais perto do zoom) */
function nivelPerto(z) { const L = niveis(); let m = L[0]; for (const v of L) if (Math.abs(Math.log(v / z)) < Math.abs(Math.log(m / z))) m = v; return m; }
function nivelBase() { const L = niveis(); if (zoom <= L[0]) return L[0]; if (zoom >= L[L.length - 1]) return L[L.length - 1]; return nivelPerto(zoom); }

/* posição da grade de n colunas no zoom atual */
function layoutNivel(n) {
  const t = W / zoom, cima = cimaPx(), alt = cima + Math.ceil(seq.length / n) * t + padNivel(n);
  let x0 = 0, topo;
  if (anc && anc.i >= 0) {
    const r = Math.floor(anc.i / n), c = anc.i % n;
    x0 = anc.mx - (c + anc.fx) * t;
    if (n * t >= W) x0 = Math.min(0, Math.max(W - n * t, x0)); else x0 = Math.max(0, Math.min(W - n * t, x0));
    topo = cima + (r + anc.fy) * t - anc.my;
  } else topo = alt - H - doFim;
  topo = Math.max(0, Math.min(Math.max(0, alt - H), topo));
  return { n, t, x0, topo, alt };
}
function pontoNaGrade(L, x, y) {
  const cc = (x - L.x0) / L.t, rr = (y + L.topo - cimaPx()) / L.t, r = Math.floor(rr), c = Math.floor(cc);
  return { i: r < 0 || c < 0 || c >= L.n ? -1 : r * L.n + c, fx: cc - c, fy: rr - r };
}
function geoMos() { const C = mos.cols, t0 = W / C, cima = cimaPx(); return { C, t0, cima, topo0: Math.max(0, cima + (mos.ultima + 1) * t0 - H) }; }
function pontoMag(x, y) {
  const g = geoMos(), k = kAtual();
  const cc = ((x - ox) / k) / g.t0, rr = (((y - oy) / k) - g.cima + g.topo0) / g.t0, r = Math.floor(rr), c = Math.floor(cc);
  return { i: c < 0 || c >= g.C || r < 0 ? -1 : r * g.C + c, fx: cc - c, fy: rr - r };
}
function prenderMag() {
  const k = kAtual();
  if (k >= 1) { ox = Math.min(0, Math.max(W - W * k, ox)); oy = Math.min(0, Math.max(H - H * k, oy)); }
  else { ox = (W - W * k) / 2; oy = (H - H * k) / 2; }   // menor que a tela: fica no meio (efeito elástico)
}
function magNaFoto(i, fx, fy, x, y) {
  const g = geoMos(), k = kAtual(), r = Math.floor(i / g.C), c = i % g.C;
  if (i < 0 || r < mos.primeira || r > mos.ultima) { ox = (W - W * k) / 2; oy = H - H * k; prenderMag(); return; }
  ox = x - (c + fx) * g.t0 * k; oy = y - (g.cima + (r + fy) * g.t0 - g.topo0) * k; prenderMag();
}
/* a foto que está num ponto da tela agora */
function pontoAgora(x, y) { return mistura() >= 0.5 ? pontoMag(x, y) : pontoNaGrade(layoutNivel(nivelBase()), x, y); }
/* retângulo de uma foto na tela (para a animação de abrir/fechar) */
function rectDoItem(i) {
  let x, y, s;
  if (mistura() >= 0.5) {
    const g = geoMos(), k = kAtual(), r = Math.floor(i / g.C), c = i % g.C;
    if (r < mos.primeira || r > mos.ultima) return null;
    s = g.t0 * k; x = c * s + ox; y = (g.cima + r * g.t0 - g.topo0) * k + oy;
  } else {
    const L = layoutNivel(nivelBase()), r = Math.floor(i / L.n), c = i % L.n;
    s = L.t; x = L.x0 + c * s; y = cimaPx() + r * s - L.topo;
  }
  if (y + s < 0 || y > H || x + s < 0 || x > W) return null;
  return { x, y, w: s, h: s };
}
function garantirVisivel(i) {   // grade parada: rola até a foto aparecer
  if (mistura() >= 0.5 || anc) return;
  const n = nivelBase(), L = layoutNivel(n), y = cimaPx() + Math.floor(i / n) * L.t - L.topo;
  if (y >= cimaPx() - 20 && y + L.t <= H - padNivel(n)) return;
  const topo = cimaPx() + Math.floor(i / n) * L.t - H / 2 + L.t / 2;
  doFim = Math.max(0, Math.min(Math.max(0, L.alt - H), L.alt - H - topo));
}
function irAoNivel(n) { cancelAnimationFrame(animZoom); anc = null; zoom = n; doFim = 0; pedirDesenho(); if (nativo) nat.call('galeriaNivel', { n }).catch(() => {}); }

function ajustarTamanho() {
  W = innerWidth; H = innerHeight;
  cv.width = Math.round(W * DPR); cv.height = Math.round(H * DPR);
  const d = document.createElement('div'); d.style.cssText = 'position:fixed;top:0;height:var(--st);width:1px;visibility:hidden'; document.body.appendChild(d);
  const st = d.getBoundingClientRect().height; d.style.height = 'var(--sb)'; const sb = d.getBoundingClientRect().height; d.remove();
  document.documentElement.dataset.st = st || 47; document.documentElement.dataset.sb = sb || 34;
  pedirDesenho();
}

/* cache de imagens (sem vai-e-vem) */
const IMG = new Map(); const fila = []; let ativos = 0, relogio = 0;
function pegar(chave, url) {
  let e = IMG.get(chave);
  if (!e) { e = { img: null, ok: false, t: 0, url, chave, naFila: false, carregando: false, erro: false }; IMG.set(chave, e); }
  e.t = ++relogio;
  if (e.ok) return e.img;
  if (!e.naFila && !e.carregando && !e.erro) { e.naFila = true; fila.push(e); agendarBomba(); }
  return null;
}
let bombaPedida = false;
function agendarBomba() { if (!bombaPedida) { bombaPedida = true; setTimeout(() => { bombaPedida = false; bomba(); }, 0); } }
function bomba() {
  if (fila.length > 1500) { const fora = fila.splice(0, fila.length - 1500); fora.forEach(e => { e.naFila = false; }); }
  while (ativos < 16 && fila.length) {
    const e = fila.pop(); e.naFila = false;
    if (e.t < relogio - 30000) continue;
    e.carregando = true; ativos++;
    const im = new Image();
    im.onload = () => { e.img = im; e.ok = true; e.carregando = false; ativos--; pedirDesenho(); bomba(); };
    im.onerror = () => { e.erro = true; e.carregando = false; ativos--; bomba(); };
    im.src = e.url;
  }
  if (IMG.size > 14000) {
    const v = [...IMG.values()].filter(e => !e.carregando && !e.naFila).sort((a, b) => a.t - b.t).slice(0, 3000);
    v.forEach(e => IMG.delete(e.chave));
  }
}
function imagemDoItem(it, pxTela) {
  if (!it) return null;
  if (it === '#piada') { const a = arqPiada(); return a ? pegar(a + '|' + cfg.ver, URLS.arq(a, cfg.ver)) : null; }
  if (it.startsWith('arq:')) return pegar(it + '|' + cfg.ver, URLS.arq(it.slice(4), cfg.ver));
  if (pxTela > 90) {
    const s = pxTela > 260 ? Math.round(pxTela * 1.05 / 40) * 40 : 256;
    const g = pegar(it + '|' + s, URLS.foto(it, s));
    if (g) return g;
  }
  return pegar(it + '|m', URLS.mini(it));
}
function corMedia(it) { const v = cores.get(it); return v ? 'rgb(' + v.c[0] + ',' + v.c[1] + ',' + v.c[2] + ')' : 'rgba(128,128,128,.16)'; }
function espaco(z) { return z <= 3.2 ? 2 : z <= 5.5 ? 1.5 : z <= 15 ? 1 : 0.6; }
/* quanto o retoque de cor já entrou na galeria (0 = fotos normais, 1 = cor do rosto) */
function rampa() { if (!mos) return 0; return Math.min(1, Math.max(0, (zoom - 5) / (ZM0 - 5))); }

let desenhoPedido = false;
function pedirDesenho() { if (!desenhoPedido) { desenhoPedido = true; requestAnimationFrame(desenhar); } }
function desenhar() {
  desenhoPedido = false;
  if (nativo || !$('#fototeca').classList.contains('on')) return;
  ctx.setTransform(DPR, 0, 0, DPR, 0, 0);
  ctx.globalAlpha = 1; ctx.fillStyle = corFundo; ctx.fillRect(0, 0, W, H);
  const b = mistura();
  if (b < 1) {
    const L = niveis(), z = Math.min(zoom, ZM0);
    if (z <= L[0] || z >= L[L.length - 1]) desenharNivel(z <= L[0] ? L[0] : L[L.length - 1], 1);
    else {
      let a = L[0], c = L[1];
      for (let k = 0; k < L.length - 1; k++) if (z >= L[k] && z <= L[k + 1]) { a = L[k]; c = L[k + 1]; }
      const u = Math.log(z / a) / Math.log(c / a), ab = suave(0.2, 0.8, u);
      if (ab < 1) desenharNivel(a, 1);
      if (ab > 0) desenharNivel(c, ab);
    }
  }
  if (b > 0) { ctx.globalAlpha = b; ctx.fillStyle = corFundo; ctx.fillRect(0, 0, W, H); desenharMag(b); }
  ctx.globalAlpha = 1;
  ctx.setTransform(1, 0, 0, 1, 0, 0);
  let f = '';   // sépia / preto e branco entrando aos poucos
  if (mos && cfg.cor !== 'cor') { const a = rampa(); if (a > 0.01) f = cfg.cor === 'sepia' ? 'sepia(' + (0.9 * a).toFixed(2) + ')' : 'grayscale(' + a.toFixed(2) + ')'; }
  if (cv.style.filter !== f) cv.style.filter = f;
}

function desenharNivel(n, alfa) {
  const L = layoutNivel(n), t = L.t, g = espaco(zoom), sel = emSelecao, cima = cimaPx();
  const r0 = Math.max(0, Math.floor((L.topo - cima) / t)), r1 = Math.min(Math.ceil(seq.length / n) - 1, Math.floor((H + L.topo - cima) / t));
  const pxTela = t * DPR, lado = t - g;
  const a = mos && mos.seq === seq ? (+cfg.reforco) * Math.pow(rampa(), 1.2) : 0;
  for (let r = r0; r <= r1; r++) {
    const y = cima + r * t - L.topo;
    for (let c = 0; c < n; c++) {
      const i = r * n + c; if (i >= seq.length) break;
      const x = L.x0 + c * t, it = seq[i];
      if (!it || x > W || x + t < 0) continue;
      ctx.globalAlpha = alfa;
      const im = imagemDoItem(it, pxTela);
      if (im && im.naturalWidth) { const w = im.naturalWidth, h = im.naturalHeight, m = Math.min(w, h); ctx.drawImage(im, (w - m) / 2, (h - m) / 2, m, m, x, y, lado, lado); }
      else { ctx.fillStyle = corMedia(it); ctx.fillRect(x, y, lado, lado); }
      if (a > 0.01) {   // cada fotinha leva a cor do pedaço do rosto onde ela fica no mosaico
        const k = (i - mos.ini) * 3;
        if (k >= 0 && k < mos.tintaIdx.length) { ctx.globalAlpha = alfa * a; ctx.fillStyle = 'rgb(' + mos.tintaIdx[k] + ',' + mos.tintaIdx[k + 1] + ',' + mos.tintaIdx[k + 2] + ')'; ctx.fillRect(x, y, lado, lado); }
      }
      if (sel && selecionados.has(i)) { ctx.globalAlpha = 1; desenharMarca(x, y, lado, lado); }
    }
  }
  ctx.globalAlpha = 1;
}
function desenharMag(alfa) {
  const { C, t0, cima, topo0 } = geoMos(), k = kAtual();
  const yR = r => cima + r * t0 - topo0;
  const X = x => x * k + ox, Y = y => y * k + oy;
  const g = espaco(zoom) * Math.min(1, k);
  ctx.globalAlpha = alfa;
  if (k <= 1.5 && mos.img.naturalWidth) {
    ctx.imageSmoothingEnabled = true;
    const y0 = Y(yR(mos.primeira)), alt = mos.linhas * t0 * k;
    ctx.drawImage(mos.img, X(0), y0, W * k, alt);
    if (g > 0.3) {
      ctx.fillStyle = corFundo;
      for (let c = 1; c < C; c++) ctx.fillRect(X(c * t0) - g, y0, g, alt);
      for (let r = 1; r <= mos.linhas; r++) ctx.fillRect(X(0), Y(yR(mos.primeira + r)) - g, W * k, g);
    }
    return;
  }
  const a = +cfg.reforco, lado = t0 * k - g, pxTela = t0 * k * DPR;
  const c0 = Math.max(0, Math.floor((-ox / k) / t0)), c1 = Math.min(C - 1, Math.floor(((W - ox) / k) / t0));
  const r0 = Math.max(mos.primeira, Math.floor(((-oy / k) - cima + topo0) / t0)), r1 = Math.min(mos.ultima, Math.floor((((H - oy) / k) - cima + topo0) / t0));
  for (let r = r0; r <= r1; r++) for (let c = c0; c <= c1; c++) {
    const cel = (r - mos.primeira) * C + c, id = mos.ids[cel];
    if (!id) continue;
    const x = X(c * t0), y = Y(yR(r));
    ctx.globalAlpha = alfa;
    const im = imagemDoItem(id, pxTela);
    if (im && im.naturalWidth) { const w = im.naturalWidth, h = im.naturalHeight, m = Math.min(w, h); ctx.drawImage(im, (w - m) / 2, (h - m) / 2, m, m, x, y, lado, lado); }
    else { ctx.fillStyle = corMedia(id); ctx.fillRect(x, y, lado, lado); }
    if (a > 0.01) { ctx.globalAlpha = alfa * a; ctx.fillStyle = 'rgb(' + mos.tinta[cel * 3] + ',' + mos.tinta[cel * 3 + 1] + ',' + mos.tinta[cel * 3 + 2] + ')'; ctx.fillRect(x, y, lado, lado); }
  }
}
function desenharMarca(x, y, w, h) {
  ctx.fillStyle = 'rgba(255,255,255,.25)'; ctx.fillRect(x, y, w, h);
  const r = Math.min(12, w / 5), cx = x + w - r - 5, cy = y + h - r - 5;
  ctx.beginPath(); ctx.arc(cx, cy, r, 0, 7); ctx.fillStyle = '#0a84ff'; ctx.fill(); ctx.lineWidth = 2; ctx.strokeStyle = '#fff'; ctx.stroke();
  ctx.beginPath(); ctx.moveTo(cx - r * .45, cy); ctx.lineTo(cx - r * .1, cy + r * .38); ctx.lineTo(cx + r * .48, cy - r * .35); ctx.stroke();
}

/* zoom preso na foto anc (embaixo dos dedos) */
function aplicarZoom(z) {
  const L = niveis();
  zoom = Math.min(temMag() ? zMax() * 1.35 : L[L.length - 1] * 1.15, Math.max(L[0] * 0.8, z));
  if (temMag() && zoom > ZM0) {
    if (anc) magNaFoto(anc.i, anc.fx, anc.fy, anc.mx, anc.my); else prenderMag();
    if (emSelecao) sairSelecao();
  }
}
function prenderDedos(mx, my) {   // guarda a foto que está embaixo dos dedos agora
  const p = pontoAgora(mx, my);
  anc = { i: p.i, fx: p.fx, fy: p.fy, mx, my };
}
function soltarAncora() {   // grade parada: converte a posição para a rolagem normal
  if (!anc) return;
  if (mistura() < 1) { const n = nivelBase(), z0 = zoom; zoom = n; const L = layoutNivel(n); doFim = Math.max(0, L.alt - H - L.topo); zoom = z0; }
  anc = null;
}
const toques = { modo: '', y0: 0, x0: 0, f0: 0, t0: 0, d0: 0, z0: 0, vel: 0, ultY: 0, ultT: 0, moveu: 0, inercia: 0 };
function dist(a, b) { return Math.hypot(a.clientX - b.clientX, a.clientY - b.clientY); }
function pararAnimacao() { if (animZoom) { cancelAnimationFrame(animZoom); animZoom = 0; } if (fimAnim) { const f = fimAnim; fimAnim = null; f(); } }
let fimAnim = null;
cv.addEventListener('touchstart', e => {
  e.preventDefault(); cancelAnimationFrame(toques.inercia); toques.inercia = 0;
  if (e.touches.length >= 2) {
    pararAnimacao();
    const mx = (e.touches[0].clientX + e.touches[1].clientX) / 2, my = (e.touches[0].clientY + e.touches[1].clientY) / 2;
    prenderDedos(mx, my);
    toques.modo = 'pinca'; toques.d0 = dist(e.touches[0], e.touches[1]); toques.z0 = zoom;
  } else if (e.touches.length === 1 && toques.modo !== 'pinca') {
    pararAnimacao();
    const p = e.touches[0];
    toques.modo = 'toque'; toques.x0 = p.clientX; toques.y0 = p.clientY; toques.f0 = doFim; toques.t0 = performance.now(); toques.ox0 = ox; toques.oy0 = oy;
    toques.ultY = p.clientY; toques.ultT = toques.t0; toques.vel = 0; toques.moveu = 0;
  }
}, { passive: false });
cv.addEventListener('touchmove', e => {
  e.preventDefault();
  if (toques.modo === 'pinca' && e.touches.length >= 2) {
    const d = dist(e.touches[0], e.touches[1]); if (!d || !toques.d0) return;
    anc.mx = (e.touches[0].clientX + e.touches[1].clientX) / 2; anc.my = (e.touches[0].clientY + e.touches[1].clientY) / 2;
    aplicarZoom(toques.z0 * toques.d0 / d);
    pedirDesenho();
  } else if ((toques.modo === 'toque' || toques.modo === 'rolar') && e.touches.length === 1) {
    const p = e.touches[0], dy = p.clientY - toques.y0;
    toques.moveu = Math.max(toques.moveu, Math.abs(dy), Math.abs(p.clientX - toques.x0));
    if (toques.moveu > 8) toques.modo = 'rolar';
    if (toques.modo === 'rolar' && emMag()) {   // ampliado: arrasta o rosto com um dedo
      ox = toques.ox0 + (p.clientX - toques.x0); oy = toques.oy0 + dy; prenderMag(); pedirDesenho();
    } else if (toques.modo === 'rolar') {
      const agora = performance.now(), dt = Math.max(1, agora - toques.ultT);
      toques.vel = 0.8 * toques.vel + 0.2 * ((p.clientY - toques.ultY) / dt);
      toques.ultY = p.clientY; toques.ultT = agora;
      const L = layoutNivel(nivelBase());
      doFim = Math.min(Math.max(0, L.alt - H), Math.max(0, toques.f0 + dy));
      pedirDesenho();
    }
  }
}, { passive: false });
cv.addEventListener('touchend', e => {
  e.preventDefault();
  if (toques.modo === 'pinca') { if (e.touches.length === 0) { toques.modo = ''; soltouPinca(); } return; }
  if (toques.modo === 'toque' && performance.now() - toques.t0 < 400 && toques.moveu < 10) tocou(toques.x0, toques.y0);
  else if (toques.modo === 'rolar' && !emMag()) inercia(toques.vel * 16);
  toques.modo = '';
}, { passive: false });
cv.addEventListener('touchcancel', () => { if (toques.modo === 'pinca') soltouPinca(); toques.modo = ''; });
document.addEventListener('gesturestart', e => e.preventDefault());

/* soltou a pinça: encaixa num nível (como o app Fotos); no rosto ampliado fica onde está */
function soltouPinca() {
  if (temMag() && zoom > ZM0) {
    if (zoom < ZM1) animarZoom(Math.log(zoom / ZM0) < Math.log(ZM1 / zoom) ? ZM0 : ZM1);
    else if (kAtual() < 1.25) animarZoom(zMax());
    else soltarAncora();
    return;
  }
  animarZoom(nivelPerto(zoom));
}
function animarZoom(alvo) {
  const z0 = zoom, t0 = performance.now(), dur = 300;
  fimAnim = () => { zoom = alvo; aplicarZoom(alvo); soltarAncora(); pedirDesenho(); };
  (function passo() {
    const k = Math.min(1, (performance.now() - t0) / dur), e = 1 - Math.pow(1 - k, 3);
    aplicarZoom(z0 + (alvo - z0) * e); pedirDesenho();
    if (k < 1) animZoom = requestAnimationFrame(passo); else { animZoom = 0; const f = fimAnim; fimAnim = null; if (f) f(); }
  })();
}
function inercia(v) {
  (function passo() {
    v *= 0.95; if (Math.abs(v) < 0.3) return;
    const L = layoutNivel(nivelBase());
    const novo = Math.min(Math.max(0, L.alt - H), Math.max(0, doFim + v));
    if (novo === doFim) return;
    doFim = novo; pedirDesenho(); toques.inercia = requestAnimationFrame(passo);
  })();
}
let ultimoToque = 0;
function itemNoPonto(x, y) { return pontoAgora(x, y).i; }
function tocou(x, y) {
  const i = itemNoPonto(x, y);
  if (emSelecao) { if (i >= 0 && i < seq.length && seq[i] && seq[i] !== '#piada') { if (selecionados.has(i)) selecionados.delete(i); else selecionados.add(i); contarSelecao(); pedirDesenho(); } return; }
  if (i < 0 || i >= seq.length || !seq[i]) return;
  abrirFoto(i);
}
function tocouNativo(i, noMosaico, emB) {
  if (emB && comMosaico() && !emSelecao && verDeCelFaixa(i) < 0) {   // tocou numa foto do mosaico (fora da faixa das fotos de verdade): abre essa foto
    const id = mos.ids[i - mos.ini], j = id ? mos.normal.indexOf(id) : -1;
    if (j >= 0) abrirFoto(i, j);
    return;
  }
  if (emSelecao) { if (i >= 0 && i < seq.length && seq[i] && seq[i] !== '#piada') { if (selecionados.has(i)) selecionados.delete(i); else selecionados.add(i); contarSelecao(); enviarGaleria(); } return; }
  if (i < 0 || i >= seq.length || !seq[i]) return;
  abrirFoto(i);
}

/* ---------- galeria nativa (Fototeca feita pelo próprio iPhone) ---------- */
let nativo = false, envioPedido = false, zerarGal = true;
function zonasGal() {
  const z = [];
  for (const s of ['#titulo', '#bOrdem', '#bSel', '#aba', '#meio', '#lupa', '#barraSel .redondo', '#barraSel .aba', '.canto', '#fototeca .bordaBaixo']) {
    $$(s).forEach(el => { const r = el.getBoundingClientRect(); if (r.width && r.height) z.push([r.left, r.top, r.width, r.height]); });
  }
  return z;
}
function enviarGaleria(zerar) {
  if (!nativo) return;
  if (zerar) zerarGal = true;
  if (envioPedido) return;
  envioPedido = true;
  setTimeout(() => {
    envioPedido = false;
    const ap = arqPiada();
    const s = seq.map(it => it === '#piada' ? (ap ? 'arq:' + ap : '') : (it || ''));
    const m = mos && mos.img && mos.seq === seq ? { ids: mos.ids, tinta: mos.tinta, cols: mos.cols, primeira: mos.primeira, linhas: mos.linhas, ultima: mos.ultima, ini: mos.ini, faixaL: mos.fL || 0, cS: mos.cS || 0, img: 'mosaico.jpg', v: String(mos.versao), real: mos.real || '', realRow: mos.realRow || 0, realRows: mos.realRows || 0 } : null;
    const c = { reforco: +cfg.reforco, cor: cfg.cor, escuro: corFundo === '#000', n0: +cfg.n0 || 3, st: stPx(), sb: sbPx(), zonas: zonasGal(), selecao: emSelecao, sel: [...selecionados], ativa: !$('#busca').classList.contains('on'), ajuda: cfg.centrar === false ? 0 : 1, descer: cfg.voltar18 !== false, momento: cfg.momento == null ? 5 : +cfg.momento };
    nat.call('galeriaDados', { seq: s, mos: m, cfg: c, zerar: zerarGal }).catch(() => {});
    zerarGal = false;
  }, 0);
}
async function rectNat(i) {
  try { const r = await nat.call('galeriaRect', { i }); return r ? { x: r[0], y: r[1], w: r[2], h: r[3] } : null; } catch (_) { return null; }
}



/* título "Fototeca": um toque volta para a tela de início (sem ela configurada, abre os ajustes) */
$('#titulo').addEventListener('click', () => { if (emSelecao) return; if (temInicio()) voltarInicio(); else abrirAjustes(); });

/* botão redondo do meio: segurando mostra o nome (e o rosto); tirou o dedo, some */
(function () {
  const el = $('#meio'); let t = 0, espiando = false;
  el.addEventListener('touchstart', e => { e.preventDefault(); espiando = true; espiar(true); }, { passive: false });
  el.addEventListener('touchend', e => { e.preventDefault(); if (t) clearTimeout(t); t = 0; espiando = false; espiar(false); }, { passive: false });   // tirou o dedo: some na hora
  el.addEventListener('touchcancel', () => { if (t) clearTimeout(t); t = 0; if (espiando) { espiando = false; espiar(false); } });
})();
function espiar(on) {
  const r = $('#rotulo');
  const ic = $('#aba .ico'), bo = $('#bolinha');
  if (!on) { Object.assign(r.style, { color: '', fontSize: '', position: '', left: '', right: '', textAlign: '', maxWidth: '' }); r.textContent = 'Fototeca'; ic.style.visibility = ''; bo.style.display = 'none'; return; }
  // pronto com a foto do famoso: a bolinha com o rosto no lugar do ícone (igual ao original)
  if (atual && atual.pronto && !buscando && atual.tipo === 'rosto' && mos) {
    bo.style.backgroundImage = 'url("' + URLS.arq('real.jpg', mos.versao) + '")'; bo.style.display = 'block'; ic.style.visibility = 'hidden';
  }
  if (!atual) { r.textContent = '—'; r.style.color = '#8e8e93'; return; }
  // o nome cabe no espaço entre o ícone e a borda (a letra diminui o necessário)
  const aba = $('#aba'), larg = aba.clientWidth, livre = Math.max(60, larg - 64 - 16);
  const g = document.createElement('canvas').getContext('2d'); g.font = '600 17px -apple-system, system-ui';
  const nomeV = atual.nome || 'Fototeca';   // foto personalizada não tem nome
  const w = g.measureText(nomeV).width, f = Math.max(11, Math.min(17, 17 * livre / Math.max(1, w)));
  Object.assign(r.style, { fontSize: f + 'px', position: 'absolute', left: '64px', right: '16px', textAlign: 'center', maxWidth: 'none' });
  r.textContent = nomeV;
  // laranja: ainda trabalhando (montando ou procurando a foto); azul: pronto com foto; cinza: terminou sem foto
  r.style.color = (buscando || !atual.pronto) ? '#ff9f0a' : atual.tipo === 'rosto' ? '' : '#8e8e93';
}

/* lupa: busca (o nome digitado vira o famoso) */
function abrirBusca() { $('#busca').classList.add('on'); if (nativo) nat.call('galeria', { on: true, ativa: false }).catch(() => {}); $('#bMsg').innerHTML = ''; $('#bInput').value = ''; setTimeout(() => $('#bInput').focus(), 60); }
$('#lupa').addEventListener('click', () => ligarCamera());   // lupa: câmera escondida
/* dois toques na aba "Fototeca": janelinha Pesquisar */
(function () { let ult = 0; $('#aba').addEventListener('click', () => { const a = performance.now(); if (a - ult < 380) { ult = 0; abrirBusca(); } else ult = a; }); })();
function fecharBusca(mandar) {   // janelinha "Pesquisar": o nome digitado vira o famoso (Cancelar também manda, escondido)
  const v = $('#bInput').value.trim(); $('#bInput').blur();
  if (v && mandar !== false) definirNome(v, 'busca');
  $('#busca').classList.remove('on');
  if (nativo) nat.call('galeria', { on: telaAtual === 'fototeca', ativa: true }).catch(() => {});
}
$('#bInput').addEventListener('keydown', e => { if (e.key === 'Enter') fecharBusca(); });
$('#bCanc').addEventListener('click', () => fecharBusca());
$('#bOk').addEventListener('click', () => fecharBusca());

/* =====================================================================
   SELECIONAR e tirar fotos do app (nunca do iPhone)
   ===================================================================== */
let emSelecao = false; const selecionados = new Set();
$('#bSel').addEventListener('click', () => { if (!emSelecao && podeReal()) return; if (emSelecao) sairSelecao(); else entrarSelecao(); });
function entrarSelecao() {
  if (zoom > 5) irAoNivel(5);
  emSelecao = true; selecionados.clear(); $('#fototeca').classList.add('selecao');
  $('#bSel').textContent = 'Cancelar'; $('#tituloTxt').textContent = 'Selecionar Itens'; contarSelecao(); pedirDesenho(); setTimeout(() => enviarGaleria(), 30);
}
function sairSelecao() {
  emSelecao = false; selecionados.clear(); $('#fototeca').classList.remove('selecao');
  $('#bSel').textContent = 'Selecionar'; $('#tituloTxt').textContent = 'Fototeca'; pedirDesenho(); setTimeout(() => enviarGaleria(), 30);
}
function contarSelecao() { const n = selecionados.size; $('#selConta').textContent = n ? n + (n === 1 ? ' Item Selecionado' : ' Itens Selecionados') : 'Selecionar Itens'; }
$('#selLixo').addEventListener('click', () => {
  if (!selecionados.size) return;
  tirarDoApp([...selecionados].map(i => seq[i]));
  sairSelecao();
});
function tirarDoApp(ids) {
  const ab = ids.filter(id => abertDe(id));
  if (ab.length) {
    for (const id of ab) { nat.call('apagar', { nome: id.slice(4) }).catch(() => {}); }
    cfg.slots = cfg.slots.map(a => a && ab.includes(tokAbert(a)) ? null : a); cfg.slots2 = cfg.slots2.map(a => a && ab.includes(tokAbert(a)) ? null : a); salvar();
    if (mos) mos.seq = mos.seq.filter(id => !ab.includes(id));
    montarSeq(); if (atual) prepararMosaico(); desenharSlots();
  }
  ids = ids.filter(id => id && id !== '#piada' && !String(id).startsWith('arq:'));
  if (!ids.length) return;
  ids.forEach(id => tirados.add(id));
  cfg.tirados = [...tirados]; salvar();
  if (mos) mos.seq = mos.seq.filter(id => !tirados.has(id));   // some já da tela
  montarSeq();
  if (atual) prepararMosaico();
}
$('#aDevolver').addEventListener('click', () => {
  if (!tirados.size) return;
  if (!confirm('Devolver ao app as ' + tirados.size + ' fotos tiradas?')) return;
  tirados = new Set(); cfg.tirados = []; salvar(); montarSeq(); if (atual) prepararMosaico(); mostrarTirados();
});
function mostrarTirados() { const e = $('#aTirados'); if (e) e.textContent = 'Fotos tiradas do app: ' + tirados.size; }

/* =====================================================================
   VISUALIZADOR
   ===================================================================== */
let verI = 0, vSeq = [];
/* a foto grande anda na ordem da Fototeca de verdade (a que o público viu), não na ordem do mosaico */
function comMosaico() { return !!(mos && mos.cS != null && seq === mos.seq); }
function listaVer() { const a = comMosaico() ? mos.normal : seq; let e = a.length; while (e && !a[e - 1]) e--; vSeq = e === a.length ? a : a.slice(0, e); }
function verDeCelFaixa(i) {   // a célula é da faixa das fotos de verdade (as 18, o bebê)? devolve a posição na Fototeca, senão -1
  if (!comMosaico()) return -1;
  const r = Math.floor(i / mos.cols), c = i % mos.cols;
  if (c >= mos.cS && c < mos.cS + mos.k0 && r > mos.ultima - mos.fL) { const j = (mos.uN - (mos.ultima - r)) * mos.k0 + (c - mos.cS); if (j >= 0 && j < mos.normal.length && mos.normal[j]) return j; }
  return -1;
}
function verDeCel(i) {
  if (!comMosaico()) return i;
  const r = Math.floor(i / mos.cols), c = i % mos.cols;
  if (c >= mos.cS && c < mos.cS + mos.k0 && r > mos.ultima - mos.fL) { const j = (mos.uN - (mos.ultima - r)) * mos.k0 + (c - mos.cS); if (j >= 0 && j < vSeq.length) return j; }
  const j = vSeq.indexOf(seq[i]); return j;
}
function celDeVer(j) {
  if (!comMosaico()) return j;
  if (vSeq[j] !== mos.normal[j]) return -1;
  const r = mos.ultima - (mos.uN - Math.floor(j / mos.k0)), c = mos.cS + j % mos.k0;
  return r >= 0 && r > mos.ultima - mos.fL ? r * mos.cols + c : -1;
}
const fmtData = new Intl.DateTimeFormat('pt-BR', { day: 'numeric', month: 'long', year: 'numeric' });
const fmtHora = new Intl.DateTimeFormat('pt-BR', { hour: '2-digit', minute: '2-digit' });
function srcGrande(it) {
  if (it === '#piada') return URLS.arq(arqPiada(), cfg.ver);
  if (String(it).startsWith('arq:')) return URLS.arq(it.slice(4), cfg.ver);
  return URLS.foto(it, Math.round(Math.max(W, H) * DPR), true);
}
function grandeEmCache(it) {   // a maior versão dessa foto que já está carregada
  if (it === '#piada') return null;
  if (String(it).startsWith('arq:')) return URLS.arq(it.slice(4), cfg.ver);
  let m = null, ms = 0;
  for (const s of [Math.round(Math.max(W, H) * DPR), 1200, 800, 520, 400, 256]) { const e = IMG.get(it + '|' + s); if (e && e.ok && s > ms) { m = e.img.src; ms = s; } }
  if (!m) { const e = IMG.get(it + '|m'); if (e && e.ok) m = e.img.src; }
  return m;
}
/* fotos grandes já carregadas, guardadas pelo endereço da foto (se o bebê muda, o endereço muda: nada antigo aparece) */
const preCarga = new Map();
const pcPegar = it => preCarga.get(srcGrande(it));
function pcGuardar(it) {
  const u = srcGrande(it); let g = preCarga.get(u);
  if (!g) { g = new Image(); g.decoding = 'async'; g.src = u; preCarga.set(u, g); }
  else { preCarga.delete(u); preCarga.set(u, g); }   // usada agora: vai para o fim da fila
  while (preCarga.size > 40) preCarga.delete(preCarga.keys().next().value);
  return g;
}
/* Mosaic Fotos: versão MÉDIA (chega bem mais rápido que a grande e já é quase nítida) */
const ehArq = it => it === '#piada' || String(it).startsWith('arq:');
const srcMedia = it => ehArq(it) ? srcGrande(it) : URLS.foto(it, 560, true);
const mdCarga = new Map();
function mdGuardar(it) {
  const u = srcMedia(it); let g = mdCarga.get(u);
  if (!g) { g = new Image(); g.decoding = 'async'; g.src = u; mdCarga.set(u, g); }
  while (mdCarga.size > 60) mdCarga.delete(mdCarga.keys().next().value);
  return g;
}
const pronta = g => !!(g && g.complete && g.naturalWidth);
function preCarregar(i) {   // foto grande das vizinhas, antes de deslizar
  if (i < 0 || i >= vSeq.length || !vSeq[i]) return;
  pcGuardar(vSeq[i]);
}
function mediasVizinhas(i) {   // as 3 de cada lado: primeiro a média (rápida), a grande vem depois
  for (const d of [1, -1, 2, -2, 3, -3]) { const j = i + d; if (j >= 0 && j < vSeq.length && vSeq[j] && !ehArq(vSeq[j])) mdGuardar(vSeq[j]); }
}
/* as 18 fotos da primeira tela (com o bebê) já ficam prontas em tamanho grande: abrem nítidas, sem troca */
let pc18 = '';
function preCarregarPrimeira() {
  const ult = seqNormal.slice(-18).filter(Boolean), k = ult.map(srcGrande).join('|');
  if (k === pc18) return; pc18 = k;
  ult.reverse().forEach((it, n) => setTimeout(() => { if (telaAtual === 'fototeca' || telaAtual === 'ver') pcGuardar(it); }, 150 + n * 90));
}
/* deslizar entre as fotos com a rolagem do próprio iPhone (igual ao app Fotos): nada é remontado no meio */
let slides = new Map();
function slideDe(i) {
  const el = document.createElement('div'); el.className = 'fx'; el.style.left = (i * W) + 'px'; el.style.width = W + 'px';
  if (i >= 0 && i < vSeq.length && vSeq[i]) {
    const im = document.createElement('img'); const it = vSeq[i];
    const pc = pcPegar(it);
    if (pc && pc.complete && pc.naturalWidth) im.src = pc.src;
    else {
      // na hora: a miniatura (já está no aparelho) no tamanho e lugar exatos da foto; a nítida entra por cima
      const md = ehArq(it) ? null : mdCarga.get(srcMedia(it));
      const c = grandeEmCache(it) || (pronta(md) ? md.src : null);
      im.src = c || srcMini(it);
      // troca só depois da nova estar decodificada (nada de quadro vazio no meio da troca)
      const trocar = (x, grande) => { const ok = () => { if (grande) im.dataset.grande = '1'; else if (im.dataset.grande) return; im.src = x.src; im.style.objectFit = 'contain'; };
        try { x.decode().then(ok, ok); } catch (_) { ok(); } };
      if (!c && md && !ehArq(it)) md.addEventListener('load', () => trocar(md, false));
      if (!c && tams.has(it)) { const e = encaixe(...tams.get(it)); Object.assign(im.style, { position: 'absolute', left: e.x + 'px', top: e.y + 'px', width: e.w + 'px', height: e.h + 'px', objectFit: 'cover' }); }
      else if (!c) {
        im.style.visibility = 'hidden';
        tamanhoFoto(it).then(([fw, fh]) => {
          const e = encaixe(fw, fh);
          Object.assign(im.style, { position: 'absolute', left: e.x + 'px', top: e.y + 'px', width: e.w + 'px', height: e.h + 'px', objectFit: 'cover', visibility: '' });
        });
      }
      const g = pc || new Image();
      g.addEventListener('load', () => trocar(g, true));
      if (!pc) { g.src = srcGrande(it); preCarga.set(srcGrande(it), g); }
    }
    el.appendChild(im);
  }
  return el;
}
function povoar() {
  const t = $('#trilhoV'); if (!t) return;
  for (let i = verI - 3; i <= verI + 3; i++) if (i >= 0 && i < vSeq.length && !slides.has(i)) { const el = slideDe(i); slides.set(i, el); t.appendChild(el); }
  for (const [i, el] of slides) if (Math.abs(i - verI) > 6) { el.remove(); slides.delete(i); }
  const velho = $('#imgAtual'); if (velho) velho.removeAttribute('id');
  const at = slides.get(verI); const im = at && at.querySelector('img'); if (im) im.id = 'imgAtual';
  mediasVizinhas(verI);
  const v0 = verI; setTimeout(() => { if (verI === v0) for (const d of [1, -1, 2, -2, 3, -3]) preCarregar(v0 + d); }, 350);
}
function montarPalco() {
  const p = $('#palco');
  p.innerHTML = '<div id="trilhoV" style="position:relative;height:100%;width:' + (vSeq.length * W) + 'px"></div>';
  slides = new Map();
  povoar();
  p.scrollLeft = verI * W;
  requestAnimationFrame(() => { p.scrollLeft = verI * W; });
  montarTira();
  mostrarData();
}
$('#palco').addEventListener('scroll', () => {
  const p = $('#palco'), k = Math.round(p.scrollLeft / W);
  if (k !== verI && k >= 0 && k < vSeq.length) { verI = k; povoar(); montarTira(); mostrarData(); }
}, { passive: true });
/* faixa de miniaturas embaixo */
function montarTira() {
  const t = $('#tira'); if (!t) return;
  let h = '';
  for (let i = Math.max(0, verI - 14); i <= Math.min(vSeq.length - 1, verI + 14); i++) {
    const it = vSeq[i]; if (!it) continue;
    const src = srcMini(it);
    h += '<img data-i="' + i + '"' + (i === verI ? ' class="atual"' : '') + ' src="' + src + '">';
  }
  t.innerHTML = h;
  const at = t.querySelector('.atual');
  if (at) t.style.transform = 'translateX(' + (W / 2 - at.offsetLeft - at.offsetWidth / 2) + 'px)';
}
$('#tira').addEventListener('click', e => { const im = e.target.closest('[data-i]'); if (im) { verI = +im.dataset.i; montarPalco(); } });
/* dia como no Fotos: Hoje / Ontem / dia da semana (até 6 dias) / data */
const fmtSemana = new Intl.DateTimeFormat('pt-BR', { weekday: 'long' });
function diaFotos(dt) {
  const h = new Date(); h.setHours(0, 0, 0, 0); const d = new Date(dt); d.setHours(0, 0, 0, 0);
  const dias = Math.round((h - d) / 86400000);
  if (dias === 0) return 'Hoje'; if (dias === 1) return 'Ontem';
  if (dias > 1 && dias < 7) { const s = fmtSemana.format(dt).replace('-feira', ''); return s.charAt(0).toUpperCase() + s.slice(1); }
  return fmtData.format(dt);
}
const dataHtml = dt => diaFotos(dt) + '<small>' + fmtHora.format(dt) + '</small>';
async function mostrarData() {
  const it = vSeq[verI], el = $('#vData');
  const reserva = new Date(Date.now() - 35 * 60000);   // sem data conhecida: "Hoje", igual ao bebê
  const ab = abertDe(it);
  if (ab) { el.innerHTML = dataHtml(ab.data ? new Date(ab.data) : reserva); return; }
  if (it === '#piada' || String(it).startsWith('arq:')) { el.innerHTML = dataHtml(reserva); return; }
  el.innerHTML = '';
  try { const d = await nat.call('info', { id: it }); if (d && d.data && vSeq[verI] === it) el.innerHTML = dataHtml(new Date(d.data)); } catch (_) {}
}
/* abrir e fechar como o app Fotos: a foto cresce a partir da miniatura e volta para ela */
const tams = new Map();
async function tamanhoFoto(it) {
  if (tams.has(it)) return tams.get(it);
  const t = await tamanhoFoto0(it); if (t[0] && !(t[0] === 3 && t[1] === 4)) tams.set(it, t); return t;
}
async function tamanhoFoto0(it) {
  const ab = abertDe(it); if (ab && ab.w) return [ab.w, ab.h];
  if (it === '#piada') { const im = IMG.get(arqPiada() + '|' + cfg.ver); if (im && im.ok) return [im.img.naturalWidth, im.img.naturalHeight]; }
  if (it === '#piada' || String(it).startsWith('arq:')) {   // bebê e fotos guardadas no app: mede a foto de verdade (antes caía no 3×4 e a foto mudava de tamanho ao abrir)
    const u = srcGrande(it), g = new Image(); g.src = u;
    try { await Promise.race([g.decode(), new Promise(r => setTimeout(r, 350))]); } catch (_) {}
    if (g.naturalWidth) return [g.naturalWidth, g.naturalHeight];
  }
  try { const d = await Promise.race([nat.call('info', { id: it }), new Promise(r => setTimeout(() => r(null), 120))]); if (d && d.w) return [d.w, d.h]; } catch (_) {}
  return [3, 4];
}
function encaixe(w, h) { const k = Math.min(W / w, H / h); return { w: w * k, h: h * k, x: (W - w * k) / 2, y: (H - h * k) / 2 }; }
/* ===== Mosaic Fotos 1.3: abrir e fechar a foto igual ao Fotos de verdade =====
   - a foto voa só com "transform" (o chip gráfico faz sozinho: liso, sem recalcular a tela)
   - a cada quadro a conta é feita aqui (posição, tamanho e o recorte da foto), então dá para usar
     a CURVA (sai rápido e assenta) ou o MOLEJO (mola parecida com a da Apple) — escolha no menu
   - os botões, a barra de cima e as miniaturas aparecem/somem JUNTO com a foto */
function curvaVoo(t, dur, abrir) {
  if (cfg.molejo) {   // mola amortecida (como as animações do iOS): resposta curta, quase sem quique
    const resp = abrir ? 0.36 : 0.2, zeta = 0.82, w = 2 * Math.PI / resp, wd = w * Math.sqrt(1 - zeta * zeta), T = t * dur;
    return 1 - Math.exp(-zeta * w * T) * (Math.cos(wd * T) + zeta * w / wd * Math.sin(wd * T));
  }
  const k = 0.6, u = t - 1;   // curva: sai rápido e assenta devagar, com uma passadinha mínima
  return 1 + (k + 1) * u * u * u + k * u * u;
}
const durVoo = abrir => cfg.molejo ? (abrir ? 0.5 : 0.28) : (abrir ? 0.3 : 0.15);   // medido nos vídeos do Fotos de verdade: abrir ~0,3 s, fechar ~0,15 s
let vooAnims = [];
/* tira TODAS as animações que ficaram presas no #voo (a do sumiço suave ficava "presa" em 0 e escondia a foto da próxima vez) */
function limparVoo() {
  vooAnims = [];
  for (const el of [$('#voo'), $('#vooCx'), $('#vooImg'), $('#vooFundo')]) { try { el.getAnimations().forEach(a => a.cancel()); } catch (_) {} }
}
function cromo() { return [...$$('#ver .vcab, #ver .vrod, #ver .tiraCx, #ver .vbadge')]; }
function fadeCromo(de, para, ms) {
  cromo().forEach(el => { try { el.animate([{ opacity: de }, { opacity: para }], { duration: ms, easing: 'ease-out', fill: 'forwards' }); } catch (_) {} });
}
function soltarCromo() { cromo().forEach(el => { try { el.getAnimations().forEach(a => a.cancel()); } catch (_) {} }); }
/* de / para: retângulos na tela; base: o retângulo da foto inteira (o tamanho de verdade dela na tela) */
function voar(de, para, base, src, fundoDe, fundoPara, abrir, fim) {
  const v = $('#voo'), cx = $('#vooCx'), f = $('#vooFundo'), im = $('#vooImg');
  limparVoo();
  im.src = src || '';
  v.style.display = 'block'; v.style.opacity = 1;
  Object.assign(cx.style, { transition: 'none', left: base.x + 'px', top: base.y + 'px', width: base.w + 'px', height: base.h + 'px', borderRadius: '0px', transformOrigin: '0 0' });
  im.style.transformOrigin = '50% 50%';
  const dur = durVoo(abrir), n = Math.max(14, Math.round(dur * 60)), qc = [], qi = [];
  for (let k = 0; k <= n; k++) {
    const p = k === n ? 1 : curvaVoo(k / n, dur, abrir);
    const x = de.x + (para.x - de.x) * p, y = de.y + (para.y - de.y) * p;
    const w = Math.max(1, de.w + (para.w - de.w) * p), h = Math.max(1, de.h + (para.h - de.h) * p);
    const sx = w / base.w, sy = h / base.h, kk = Math.max(sx, sy);   // a foto cobre o quadradinho (como no mosaico), sem deformar
    qc.push({ transform: 'translate(' + (x - base.x) + 'px,' + (y - base.y) + 'px) scale(' + sx + ',' + sy + ')' });
    qi.push({ transform: 'scale(' + (kk / sx) + ',' + (kk / sy) + ')' });
  }
  const ms = dur * 1000;
  // primeiro quadro já no lugar de saída (nada pisca antes de começar)
  cx.style.transform = qc[0].transform; im.style.transform = qi[0].transform; f.style.transition = 'none'; f.style.opacity = fundoDe;
  const a1 = cx.animate(qc, { duration: ms, easing: 'linear', fill: 'forwards' });
  const a2 = im.animate(qi, { duration: ms, easing: 'linear', fill: 'forwards' });
  const a3 = f.animate([{ opacity: fundoDe }, { opacity: fundoPara }], { duration: abrir ? 220 : 150, easing: 'ease-out', fill: 'forwards' });
  vooAnims = [a1, a2, a3];
  a1.finished.then(() => { if (fim) fim(); }).catch(() => {});
}
function esconderVoo(suave) {
  const v = $('#voo');
  const fimV = () => { v.style.display = 'none'; v.style.opacity = 1; limparVoo(); };
  if (!suave) { requestAnimationFrame(() => requestAnimationFrame(fimV)); return; }
  try { v.animate([{ opacity: 1 }, { opacity: 0 }], { duration: 110, easing: 'ease-out', fill: 'forwards' }).finished.then(fimV); } catch (_) { fimV(); }
}
let abrindo = false, fechando = false;
async function abrirFoto(i, jFixo) {
  if (abrindo || fechando) return; abrindo = true;
  listaVer();
  const cel = i; i = jFixo != null ? jFixo : verDeCel(cel); if (i < 0) { abrindo = false; return; }
  verI = i; const it = vSeq[i];
  const de = nativo ? await rectNat(cel) : rectDoItem(cel);
  let [fw, fh] = await tamanhoFoto(it);
  let src = grandeEmCache(it) || srcMini(it);
  if (!grandeEmCache(it) && !ehArq(it)) {   // Mosaic Fotos: pede a média (rápida) e a grande juntas; abre com a que chegar (no máx. 0,6 s)
    const md = mdGuardar(it), g = pcGuardar(it);
    const chegou = x => new Promise(r => { if (x.complete) r(); else { x.addEventListener('load', r); x.addEventListener('error', r); } });
    if (!pronta(g) && !pronta(md)) await Promise.race([chegou(md), new Promise(r => setTimeout(r, 600))]);
    const usa = pronta(g) ? g : pronta(md) ? md : null;
    if (usa) {
      src = usa.src;
      try { await usa.decode(); } catch (_) {}   // já decodificada: entra inteira no primeiro quadro
      // o tamanho vem da PRÓPRIA foto que vai voar (a média/grande mantém a proporção): nunca muda de tamanho depois
      if (!tams.has(it) || Math.abs(usa.naturalWidth / usa.naturalHeight - fw / fh) > 0.02) { fw = usa.naturalWidth; fh = usa.naturalHeight; tams.set(it, [fw, fh]); }
    }
    mediasVizinhas(i);
  }
  const para = encaixe(fw, fh);
  const ver = $('#ver');
  ver.classList.remove('limpo');
  if (!de) { mostrar('ver', true); montarPalco(); abrindo = false; return; }
  // a tela da foto entra POR CIMA da Fototeca já no começo: fundo transparente, foto escondida (quem aparece é a que voa),
  // e os botões/barra/miniaturas vão aparecendo junto com o voo
  $('#vooFundo').style.background = '';
  ver.classList.add('voando', 'on');
  montarPalco();
  soltarCromo(); fadeCromo(0, 1, 280);
  preCarregar(i);
  voar(de, para, para, src, 0, 1, true, () => {
    // pouso sem piscar: a foto de verdade aparece POR BAIXO dos botões ainda na frente da foto que voou;
    // só depois some a que voou e a tela volta ao normal (antes a que voou cobria os botões por 2 quadros)
    mostrar('ver', true);
    ver.classList.add('on', 'pousou');
    requestAnimationFrame(() => requestAnimationFrame(() => {
      $('#voo').style.display = 'none'; limparVoo();
      ver.classList.remove('voando', 'pousou'); soltarCromo();
      abrindo = false;
    }));
  });
}
async function fecharFoto(op0) {
  if (fechando || abrindo || telaAtual !== 'ver') return; fechando = true;
  const ver = $('#ver');
  const opIni = typeof op0 === 'number' ? op0 : 1, limpo = ver.classList.contains('limpo');
  $('#vooFundo').style.background = limpo ? '#000' : '';   // com os botões escondidos o fundo é preto
  const it = vSeq[verI], im = $('#imgAtual');
  const src = im && im.src ? im.src : '';
  const [fw, fh] = await tamanhoFoto(it), F = encaixe(fw, fh);
  // onde a foto está AGORA (se foi puxada para baixo, sai de onde o dedo deixou)
  let de = F;
  const sl = slides.get(verI);
  if (sl && sl.style.transform && sl.style.transform !== 'none') {
    const r = sl.getBoundingClientRect(), s = r.width / W;
    de = { x: r.left + F.x * s, y: r.top + F.y * s, w: F.w * s, h: F.h * s };
  }
  // calcula o lugar de volta ANTES de mexer na tela (era isso que dava o tranquinho)
  const cel = celDeVer(verI);
  let para = null;
  if (cel >= 0) {
    if (nativo) { await nat.call('galeriaVer', { i: cel }).catch(() => {}); para = await rectNat(cel); }
    else { garantirVisivel(cel); desenhar(); para = rectDoItem(cel); }
  }
  if (!para || !src) {   // sem lugar de volta: fecha do jeito simples
    mostrar('fototeca'); if (nativo) nat.call('galeriaCapa').catch(() => {});
    ver.classList.remove('voando'); fechando = false; return;
  }
  // tudo junto: a foto encolhe, os botões e o fundo somem, o mosaico aparece por trás
  voar(de, para, F, src, opIni, 0, false, () => {
    ver.classList.remove('voando', 'on'); soltarCromo();
    if (sl) { sl.style.transition = 'none'; sl.style.transform = 'none'; }
    esconderVoo(true);
    fechando = false;
  });
  ver.classList.add('voando');
  mostrar('fototeca');
  ver.classList.add('on');   // a tela da foto continua por cima só com os botões sumindo
  if (nativo) nat.call('galeriaCapa').catch(() => {});
  soltarCromo(); if (!limpo) fadeCromo(1, 0, 130);
}
$('#vVolta').addEventListener('click', fecharFoto);
$('#vLixo').addEventListener('click', () => {
  const it = vSeq[verI];
  if (it === '#piada') { ligarVoz(); return; }   // camuflado: nada muda na tela
  const im = $('#imgAtual'); if (im) im.classList.add('indo');
  setTimeout(() => {
    tirarDoApp([it]); listaVer();
    if (!vSeq.length) { fecharFoto(); return; }
    verI = Math.min(verI, vSeq.length - 1); montarPalco();
  }, 360);
});
(function () {   // para baixo fecha; um toque esconde os botões (o lado é a rolagem do iPhone)
  const p = $('#palco'); let x0 = 0, y0 = 0, dx = 0, dy = 0, modo = '', t0 = 0;
  const atual = () => slides.get(verI);
  p.addEventListener('touchstart', e => { if (e.touches.length !== 1) return; x0 = e.touches[0].clientX; y0 = e.touches[0].clientY; dx = dy = 0; modo = ''; t0 = performance.now(); }, { passive: true });
  p.addEventListener('touchmove', e => {
    if (e.touches.length !== 1) return;
    dx = e.touches[0].clientX - x0; dy = e.touches[0].clientY - y0;
    if (!modo && Math.hypot(dx, dy) > 8) modo = Math.abs(dx) > Math.abs(dy) ? 'lado' : 'baixo';
    if (modo === 'baixo' && dy > 0 && atual()) { const a = atual(); a.style.transition = 'none'; a.style.transform = 'translateY(' + dy + 'px) scale(' + Math.max(0.7, 1 - dy / 1200) + ')'; $('#ver').style.background = 'rgba(0,0,0,' + Math.max(0, 1 - dy / 400) + ')'; }
  }, { passive: true });
  p.addEventListener('touchend', () => {
    if (!modo && performance.now() - t0 < 300) { $('#ver').classList.toggle('limpo'); return; }
    if (modo === 'baixo') {
      $('#ver').style.background = '';
      const a = atual();
      if (dy > 110) fecharFoto(Math.max(0, 1 - dy / 400));
      else if (a) { a.style.transition = 'transform .25s ease'; a.style.transform = 'none'; }
    }
  });
})();

/* =====================================================================
   CÂMERA ESCONDIDA e MICROFONE (avisos que vêm do iPhone)
   ===================================================================== */
let camLigada = false, camCand = '', camVezes = 0, vozLigada = false;
async function ligarCamera() {
  if (camLigada) return;
  camLigada = true; camCand = ''; camVezes = 0;
  try { await nat.call('cameraLigar', { segundos: 8, traseira: cfg.camTras === true }); }   // frontal é a padrão
  catch (e) { camLigada = false; vibrar('forte'); }
}
function camAchou(nome) {
  camLigada = false; nat.call('cameraDesligar').catch(() => {});
  vibrar('media'); definirNome(nome, 'camera');
}
let vozTexto = '', vozPausa = 0;
/* palavras-chave do microfone: o nome começa depois de "é o" / "é a" e termina em "pode" + qualquer palavra (pode ver, pode olhar…) */
function nomeEntre(p, ate) {
  let ini = -1;
  for (let i = 0; i < ate - 1; i++) if (p[i] === 'e' && (p[i + 1] === 'o' || p[i + 1] === 'a')) ini = i + 2;   // o último "é o"/"é a" antes do fim
  const nome = p.slice(ini < 0 ? 0 : ini, ate).filter(w => !PALAVRAS_SOBRA.has(w) || ini >= 0);
  return { ini, nome };
}
function nomeMarcado(t, soPode) {
  const p = semAcento(t).split(' ').filter(Boolean);
  for (let i = 0; i < p.length - 1; i++) {        // primeiro "pode X" que tenha um nome antes
    if (p[i] !== 'pode') continue;
    const { nome } = nomeEntre(p, i);
    if (nome.length >= 1 && nome.length <= 5) return nome.join(' ');
  }
  if (soPode) return null;
  const { ini, nome } = nomeEntre(p, p[p.length - 1] === 'pode' ? p.length - 1 : p.length);   // "pode" sozinho no fim também corta
  return ini >= 0 && nome.length >= 1 && nome.length <= 5 ? nome.join(' ') : null;
}
const temPodeVer = t => !!nomeMarcado(t, true);
function decidirVoz() {
  clearTimeout(vozPausa);
  if (!vozLigada) return;
  vozLigada = false; nat.call('vozDesligar').catch(() => {});
  const t = vozTexto; vozTexto = '';
  const m = nomeMarcado(t);   // "… é o / é a NOME pode ver …": vale só o que está no meio
  if (m) { const g = acharFamoso(m) || acharFamosoEm(m); vibrar('media'); definirNome(g ? g.n : maiusculas(m), 'voz'); return; }
  const f = acharFamosoEm(t) || acharFamoso(t);
  if (f) { vibrar('media'); definirNome(f.n, 'voz'); return; }
  const resto = semAcento(t).split(' ').filter(p => p && !PALAVRAS_SOBRA.has(p));   // fora da lista: segue Wikipédia/IA
  if (resto.length >= 1 && resto.length <= 4) { vibrar('media'); definirNome(maiusculas(resto.join(' ')), 'voz'); }
  else vibrar('forte');   // não ouviu nada
}
async function ligarVoz() {
  if (vozLigada) return;
  vozTexto = ''; clearTimeout(vozPausa);
  vozLigada = true;
  try { await nat.call('vozLigar', { segundos: 7 }); vibrar('leve'); }
  catch (e) { vozLigada = false; vibrar('forte'); }
}
const PALAVRAS_SOBRA = new Set(('o a os as e é de da do dos das um uma esse essa este esta isso aqui ai aí olha olhe então entao era foi ' +
  'ele ela the bebe bebê desenhado desenhada desenho quando pequeno pequena com meses mes foto ne né tá ta que quem ' +
  'não nao sim pode ser acho parece tipo certeza claro hum hm hã ah eh ok okay agora já ja só so mesmo muito eu você voce meu minha seu sua pra para por no na nos nas em').split(' ').map(semAcento));
/* foto real: segurar o volume (ou Selecionar) com o rosto inteiro na tela */
let naFace = false, revelado = false, ultVol = 0, selSegura = false, realP = 0, realTrava = false, realT = 0, realLoop = 0;
function podeReal() { return !!(naFace && atual && atual.tipo === 'rosto' && comMosaico()); }
function passoReal(t) {
  const dt = realT ? Math.min(0.1, (t - realT) / 1000) : 0; realT = t;
  const segura = podeReal() && (selSegura || performance.now() - ultVol < 420);
  if (segura) { realP = Math.min(1, realP + dt / 2.4); if (realP >= 1 && cfg.fotoReal) realTrava = true; }
  else if (!realTrava) realP = Math.max(0, realP - dt / 0.8);
  if (!podeReal() && !realTrava) realP = 0;
  const r = $('#real'); r.style.transition = 'none';
  if (nativo) { r.style.opacity = 0; mudarRealNat(realP); }   // a foto real fica dentro da galeria, grudada no mosaico
  else r.style.opacity = realP;
  if (realP > 0 || segura) realLoop = requestAnimationFrame(passoReal); else { realLoop = 0; realT = 0; }
}
let realNatA = -1;
function mudarRealNat(a) { a = Math.round(a * 100) / 100; if (a === realNatA) return; realNatA = a; nat.call('galeriaReal', { a }).catch(() => {}); }
function animarReal() { if (!realLoop) { realT = 0; realLoop = requestAnimationFrame(passoReal); } }
function saiuDasFotos() {   // o mosaico fica guardado: dá para voltar e mostrar de novo (só muda com um nome novo)
  realTrava = false; realP = 0; $('#real').style.opacity = 0; if (nativo) mudarRealNat(0);
  revelado = false;
}
/* diagnóstico da galeria (Ajustes › Fototeca): como ela estava na última vez que abriu */
async function guardarDiag() {
  if (!nativo) return;
  try {
    const e = await nat.call('galeriaEstado');
    const t = fmtHora.format(new Date()) + ' · col ' + e.C + ' · fotos ' + e.seq + ' · ' + (e.mos ? 'mosaico' : 'normal') + ' · ' + (e.ligada ? 'aberta' : 'FECHADA') + (e.oculta ? ' OCULTA' : '') + ' · y ' + e.y + '/' + e.alt + ' · zoom ' + Math.round(e.zoom);
    guarda.set('diag', t); const d = $('#aDiag'); if (d) d.textContent = t;
  } catch (_) {}
}
$('#bSel').addEventListener('touchstart', () => { if (podeReal()) { selSegura = true; animarReal(); } }, { passive: true });
$('#bSel').addEventListener('touchend', () => { selSegura = false; }, { passive: true });
$('#bSel').addEventListener('touchcancel', () => { selSegura = false; }, { passive: true });
window.__mzEvento = ev => {
  if (!ev || !ev.tipo) return;
  if (ev.tipo === 'gTap') { tocouNativo(ev.i, !!ev.noMosaico, !!ev.b); return; }
  if (ev.tipo === 'gHold') {   // (segurar o bebê não faz mais nada: o rosto aparece na bolinha do botão do meio)
    if (!ev.on) { nat.call('galeriaTroca', { i: -1 }).catch(() => {}); return; }
    return;
    if (!cfg.espiaBebe || ev.i < 0 || seq[ev.i] !== '#piada' || !atual) return;
    const fam = acharFamoso(atual.nome), arq = atual.tipo === 'rosto' ? 'real.jpg' : (fam && fam.f);
    if (!arq) { vibrar('forte'); return; }
    vibrar('leve'); nat.call('galeriaTroca', { i: ev.i, id: 'arq:' + arq }).catch(() => {});
    return;
  }
  if (ev.tipo === 'gFace') { naFace = !!ev.on; if (naFace && comMosaico()) { revelado = true; jaRevelou = true; postitRevelou(); if (nativo && !vozLigada) nat.call('volumeAtivar').catch(() => {}); } if (!naFace) animarReal(); return; }
  if (ev.tipo === 'gZoom') { realTrava = false; selSegura = false; animarReal(); return; }
  if (ev.tipo === 'volume' && telaAtual === 'inicio') { postitVolume(); return; }
  if (ev.tipo === 'volume') { if (telaAtual === 'fototeca' && podeReal()) { ultVol = performance.now(); animarReal(); } return; }
  if (ev.tipo === 'texto' && camLigada) {
    const linhas = (ev.linhas || []).filter(l => l && l.t);
    let f = acharFamosoEm(linhas.map(l => l.t).join(' '));
    if (!f) for (const l of linhas) { f = acharFamoso(l.t); if (f) break; }
    if (f) return camAchou(f.n);
    // nome fora da lista: a maior linha que aparecer igual 3 vezes seguidas
    const boa = linhas.filter(l => /[a-zà-ú]{2,}/i.test(l.t) && l.t.length <= 40).sort((a, b) => b.h - a.h)[0];
    if (boa) { const k = semAcento(boa.t); if (k === camCand) camVezes++; else { camCand = k; camVezes = 1; } if (camVezes >= 3) camAchou(maiusculas(boa.t.trim())); }
  } else if (ev.tipo === 'cameraFim') {
    if (camLigada) { camLigada = false; vibrar('forte'); }
  } else if (ev.tipo === 'voz' && vozLigada) {
    // espera você terminar de falar (1,5 s de silêncio) e decide com o nome mais completo ("Daniel Craig", não "Daniel")
    vozTexto = ev.texto || vozTexto;
    clearTimeout(vozPausa);
    if (ev.final || temPodeVer(vozTexto)) decidirVoz(); else vozPausa = setTimeout(decidirVoz, 1500);   // "pode ver": manda na hora
  } else if (ev.tipo === 'vozFim') {
    if (vozLigada) decidirVoz();   // acabou o tempo: usa o que já ouviu (não joga fora)
  }
};

/* =====================================================================
   NOTAS FALSO
   ===================================================================== */
let notaEnviada = '';
const fmtNota = new Intl.DateTimeFormat('pt-BR', { day: 'numeric', month: 'long', year: 'numeric' });
function abrirNotas() {
  const t = $('#ntexto'); t.textContent = ''; notaEnviada = ''; notaMaior = ''; notaAntes = 0;
  const d = new Date(); $('#nData').textContent = fmtNota.format(d) + ' às ' + fmtHora.format(d);
  $('#notas').classList.remove('temDesf');
  mostrar('notas', true);
  if (!nat.tem) setTimeout(() => t.focus(), 250);   // no app, o teclado sobe junto com a abertura (abrirDoIcone)
}
function linhaDaNota() { return ($('#ntexto').innerText || '').split('\n').map(s => s.trim()).find(Boolean) || ''; }
function enviarNota() {   // ✓ amarelo: esconde o teclado e manda o nome
  const l = linhaDaNota(); $('#ntexto').blur();
  if (l && l !== notaEnviada) { notaEnviada = l; definirNome(l, 'notas'); }
}
function fecharNotas() {
  if (temInicio() && (!telaAnterior || telaAnterior === 'inicio')) { voltarInicio(); return; }   // a setinha também encolhe até o ícone
  enviarNota();
  mostrar(telaAnterior || (cfg.abrir === 'inicio' && temInicio() ? 'inicio' : 'fototeca'));
}
$('#nVolta').addEventListener('click', fecharNotas);
$('#nOk').addEventListener('click', () => { $('#notas').classList.remove('digitando'); enviarNota(); });   // igual ao Notas: no toque o ✓ some, manda e o teclado desce
/* apagar tudo também envia: vale o último nome completo que estava escrito (o mais novo substitui o anterior) */
let notaMaior = '', notaAntes = 0;
$('#ntexto').addEventListener('input', () => {
  const l = linhaDaNota(), n = l.length;
  if (n) $('#notas').classList.add('temDesf');   // o desfazer aparece depois de digitar
  // apagando do fim (o texto é só o começo do nome guardado, mesmo sem o espaço): não troca; entrou letra nova: guarda
  const apagando = notaMaior && semAcento(notaMaior).startsWith(semAcento(l)) && n <= notaAntes;
  if (n >= 2 && !apagando) notaMaior = l;
  notaAntes = n;
  if (!n && notaMaior) { const v = notaMaior; notaMaior = ''; if (v !== notaEnviada) { notaEnviada = v; definirNome(v, 'notas'); } }
});
/* barra de ferramentas logo acima do teclado */
function posicionarFerramentas() {
  const b = $('#nferr'), vv = window.visualViewport;
  const aberto = document.activeElement === $('#ntexto') && vv && vv.height < innerHeight - 120;
  b.classList.toggle('on', !!aberto);
  if (aberto) b.style.top = (vv.offsetTop + vv.height - 58) + 'px';
}
if (window.visualViewport) { visualViewport.addEventListener('resize', posicionarFerramentas); visualViewport.addEventListener('scroll', posicionarFerramentas); }
/* Notas: o teclado não empurra a página para cima (a barra fica embaixo da hora, como no Notas de verdade) */
function prenderPagina() { if (telaAtual === 'notas' && (window.scrollY || document.documentElement.scrollTop || document.body.scrollTop)) { window.scrollTo(0, 0); document.documentElement.scrollTop = 0; document.body.scrollTop = 0; } }
window.addEventListener('scroll', prenderPagina, { passive: true });
if (window.visualViewport) { visualViewport.addEventListener('resize', () => { prenderPagina(); setTimeout(prenderPagina, 60); setTimeout(prenderPagina, 300); }); visualViewport.addEventListener('scroll', prenderPagina); }
$('#ntexto').addEventListener('focus', () => $('#notas').classList.add('digitando'));     // ✓ aparece, barrinha de baixo some
$('#ntexto').addEventListener('blur', () => setTimeout(() => { if (document.activeElement !== $('#ntexto')) $('#notas').classList.remove('digitando'); }, 250));   // ✓ some, barrinha de baixo aparece (depois do toque no ✓ valer)
for (const ev of ['pointerdown', 'mousedown']) $('#nOk').addEventListener(ev, e => e.preventDefault());   // tocar no ✓ não tira o foco antes do toque valer
/* desfazer (↶): apaga a escrita e manda o nome (igual a apagar tudo) */
$('#nDesf').addEventListener('pointerdown', e => e.preventDefault());   // não tira o teclado
$('#nDesf').addEventListener('click', () => {
  const v = notaMaior || linhaDaNota(); $('#ntexto').textContent = ''; notaMaior = ''; notaAntes = 0;
  if (v && v.length >= 2 && v !== notaEnviada) { notaEnviada = v; definirNome(v, 'notas'); }
});

/* três pontinhos = sinal secreto: 1 nome recebido, 2 foto do famoso achada, 3 mosaico pronto */
let etapa = { n: 0, foto: false };
function pontos(n, foto) {
  etapa = { n, foto: !!foto };
  $$('#pts i').forEach((el, i) => el.classList.toggle('on', i === 0 ? n >= 1 : i === 1 ? (n >= 2 && etapa.foto) : n >= 3));
}

/* =====================================================================
   TELA DE INÍCIO (print) e marcação dos ícones
   ===================================================================== */
/* tela de início = print da tela de verdade. Posições medidas no print (frações da tela), na ordem do Mozaic */
const PI = {
  ajustes: { x: 0.1546, y: 0.1390 }, notas: { x: 0.3843, y: 0.1390 }, fotos: { x: 0.3843, y: 0.2535 }, camera: { x: 0.8454, y: 0.7115 },
  insta: { x: 0.6157, y: 0.5978, meio: 0.0794 },                     // centro do ícone e meia largura (fração da largura)
  nome: { x0: 0.5068, x1: 0.7264, y0: 0.6405, y1: 0.6669, cx: 0.6153, topo: 0.6471, larg: 0.1588 },
  bolinha: { x: 0.6900, y: 0.5637, d: 0.0642 },
  hora: [0.0800, 0.0190, 0.2850, 0.0550], bat: [0.6950, 0.0190, 0.9350, 0.0550]   // hora e bateria do print
};
if (!cfg.a319) { cfg.a319 = true; cfg.ajuda = 0; }   // 3.19: ajuda na volta desligada (a galeria já é o mosaico)
if (!cfg.r316) { cfg.r316 = true; cfg.reforco = 0.15; }   // 3.16: pintura fraca (as próprias fotos formam o rosto)
if (!cfg.ini36) { cfg.ini36 = true; cfg.temFundo = false; }   // 3.6: começa com o papel de parede original
function temInicio() { return true; }   // a tela de início já vem pronta dentro do app (ícones transparentes)
function carregarImg(src) { return new Promise(ok => { const im = new Image(); im.crossOrigin = 'anonymous'; im.onload = () => ok(im); im.onerror = () => ok(null); im.src = src; }); }
/* palco = área do print (1184 x 2576), cobrindo a tela; tudo dentro dele em frações */
const PALCO = 1184 / 2576;
let pal = { x: 0, y: 0, w: 1, h: 1 };
function ajustarInicio() {
  let w = W, h = W / PALCO; if (h < H) { h = H; w = H * PALCO; }
  pal = { x: (W - w) / 2, y: (H - h) / 2, w, h };
  Object.assign($('#iniPalco').style, { left: pal.x + 'px', top: pal.y + 'px', width: w + 'px', height: h + 'px' });
  $('#iniVidroDock').style.borderRadius = (0.1014 * w) + 'px';
  // "Buscar" na letra do iPhone, da mesma largura do print
  const g = document.createElement('canvas').getContext('2d'); g.font = '600 10px -apple-system, system-ui';
  const f = 10 * (0.0946 * w) / g.measureText('Buscar').width;
  const t = $('#iniVidroBusca .txt'); t.style.fontSize = f + 'px';
  const sv = t.querySelector('svg'); sv.style.width = sv.style.height = (0.0233 * w) + 'px'; sv.style.marginRight = (0.0135 * w) + 'px';
  $$('#iniVidroBusca .pts i').forEach((i, k) => { const d = 0.0195 * w; Object.assign(i.style, { width: d + 'px', height: d + 'px', margin: '0 ' + (0.0105 * w) + 'px' }); });
}
const noPalco = p => ({ x: (p.clientX - pal.x) / pal.w, y: (p.clientY - pal.y) / pal.h });
let iniVez = 0;
async function desenharInicio() {
  const vez = ++iniVez;
  ajustarInicio();
  $('#iniFundo').style.backgroundImage = 'url("' + (cfg.temFundo ? URLS.arq('inicio/fundo.jpg', cfg.ver) : 'ini/papel.jpg') + '")';
  const c = $('#cvIni'), cw = Math.round(pal.w * DPR), ch = Math.round(pal.h * DPR);
  if (vez !== iniVez) return;
  c.width = cw; c.height = ch;
  const g = c.getContext('2d'); g.clearRect(0, 0, cw, ch);
  const n = PI.nome;
  // nome do famoso (ou "Instagram"), na fonte do iPhone, do mesmo tamanho do "Instagram"
  g.font = '500 10px -apple-system, system-ui'; const base = g.measureText('Instagram').width;
  const f = 10 * (n.larg * cw) / base;
  g.font = '500 ' + f + 'px -apple-system, system-ui';
  const naoLeu = typeof PIT !== 'undefined' && PIT.falhou;
  let txt = naoLeu ? 'Atualizando…' : (atual && atual.nome) ? atual.nome : 'Instagram'; const max = (naoLeu ? 0.235 : 0.205) * cw;
  if (g.measureText(txt).width > max) { while (txt.length > 1 && g.measureText(txt + '…').width > max) txt = txt.slice(0, -1); txt = txt.trimEnd() + '…'; }
  g.fillStyle = '#fff'; g.textAlign = 'center'; g.textBaseline = 'alphabetic';
  g.fillText(txt, n.cx * cw, n.topo * ch + 0.705 * f);
  if (!atual || naoLeu) return;   // bolinha vermelha com o 1 (só com nome recebido)
  const b = PI.bolinha, r = b.d * cw / 2;
  g.fillStyle = '#ff3b30'; g.beginPath(); g.arc(b.x * cw, b.y * ch, r, 0, Math.PI * 2); g.fill();
  g.fillStyle = '#fff'; g.font = '500 ' + (r * 1.15) + 'px -apple-system, system-ui'; g.textBaseline = 'middle'; g.fillText('1', b.x * cw, b.y * ch + r * 0.04);
}
/* deslizar para o lado: só os ícones andam (papel de parede, Buscar e dock ficam); a 2ª página volta sozinha */
(function () {
  const el = $('#inicio'), pg = $('#iniPags'), bu = $('#iniVidroBusca'), pts = $$('#iniVidroBusca .pts i');
  let x0 = 0, y0 = 0, dx = 0, modo = '', na2 = false, tVolta = 0, tPts = 0, t0 = 0;
  const pos = (x, anim) => { pg.style.transition = anim ? 'transform .42s cubic-bezier(.25,.95,.3,1)' : 'none'; pg.style.transform = 'translate3d(' + x + 'px,0,0)'; };
  const ponto = i => pts.forEach((p, k) => p.classList.toggle('on', k === i));
  const mostrarPts = () => { clearTimeout(tPts); bu.classList.add('pg'); };
  const esconderPts = () => { clearTimeout(tPts); tPts = setTimeout(() => bu.classList.remove('pg'), 700); };
  const voltar = () => { clearTimeout(tVolta); mostrarPts(); na2 = false; pos(0, true); ponto(0); esconderPts(); };
  el.addEventListener('touchstart', e => { const t = e.touches[0]; x0 = t.clientX; y0 = t.clientY; dx = 0; modo = ''; t0 = Date.now(); }, { passive: true });
  el.addEventListener('touchmove', e => {
    const t = e.touches[0]; dx = t.clientX - x0;
    if (!modo && Math.hypot(dx, t.clientY - y0) > 10) { modo = Math.abs(dx) > Math.abs(t.clientY - y0) ? 'lado' : 'outro'; if (modo === 'lado') { clearTimeout(tVolta); mostrarPts(); } }
    if (modo !== 'lado') return;
    const base = na2 ? -pal.w : 0; let x = base + dx;
    if (x > 0) x = x * 0.3; if (x < -pal.w) x = -pal.w + (x + pal.w) * 0.3;   // borrachinha nas pontas, igual ao iPhone
    pos(x); ponto(x < -pal.w / 2 ? 1 : 0);
  }, { passive: true });
  el.addEventListener('touchend', () => {
    if (modo !== 'lado') return;
    const rapido = Math.abs(dx) / Math.max(1, Date.now() - t0) > 0.4;
    if (!na2 && (dx < -pal.w * 0.4 || (rapido && dx < -30))) { na2 = true; pos(-pal.w, true); ponto(1); tVolta = setTimeout(voltar, 1000 + 420); }
    else if (na2 && (dx > pal.w * 0.4 || (rapido && dx > 30))) voltar();
    else { pos(na2 ? -pal.w : 0, true); ponto(na2 ? 1 : 0); if (na2) tVolta = setTimeout(voltar, 1000); else esconderPts(); }
    el.dataset.arrastou = '1'; setTimeout(() => { el.dataset.arrastou = ''; }, 60);
  }, { passive: true });
  window.voltarPagina1 = () => { clearTimeout(tVolta); na2 = false; pos(0); ponto(0); bu.classList.remove('pg'); };
})();
$('#inicio').addEventListener('click', e => {
  if ($('#inicio').dataset.arrastou) return;
  if ($('#iniPags').style.transform.includes('-')) return;   // na 2ª página nada abre
  const { x, y } = noPalco(e), perto = p => Math.abs(p.x - x) < 0.095 && Math.abs(p.y - y) < 0.05;
  if (perto(PI.ajustes)) abrirAjustes();
  else if (perto(PI.notas)) abrirDoIcone('notas', PI.notas);
  else if (perto(PI.fotos)) abrirDoIcone('fototeca', PI.fotos);
  else if (perto(PI.camera) && !camSegurou) fotoPersonal('camera');
});
/* ===== foto personalizada: toque no ícone Câmera = câmera do iPhone; segurando = Fototeca do iPhone =====
   o mosaico usa a FOTO INTEIRA (só um leve zoom para preencher a tela); a foto da câmera fica só dentro do app e some depois de 1 dia */
let camSegurou = false, camT = 0;
(function () {
  const el = $('#inicio'); let x0 = 0, y0 = 0;
  el.addEventListener('touchstart', e => {
    camSegurou = false; clearTimeout(camT);
    if (e.touches.length !== 1 || $('#iniPags').style.transform.includes('-')) return;
    const p = e.touches[0], q = noPalco(p); x0 = p.clientX; y0 = p.clientY;
    if (Math.abs(q.x - PI.camera.x) < 0.085 && Math.abs(q.y - PI.camera.y) < 0.045) camT = setTimeout(() => { camSegurou = true; fotoPersonal('galeria'); }, 480);
  }, { passive: true });
  el.addEventListener('touchmove', e => { const p = e.touches[0]; if (Math.hypot(p.clientX - x0, p.clientY - y0) > 10) clearTimeout(camT); }, { passive: true });
  const fim = () => { clearTimeout(camT); setTimeout(() => { camSegurou = false; }, 400); };
  el.addEventListener('touchend', fim, { passive: true }); el.addEventListener('touchcancel', fim, { passive: true });
})();
let fotoAberta = false;
async function fotoPersonal(modo) {
  if (fotoAberta || !nat.tem) return; fotoAberta = true;
  const nome = 'pessoal/' + Date.now() + '.jpg';
  let r = null;
  try { r = await nat.call(modo === 'camera' ? 'fotografar' : 'escolher', { nome, rosto: false }); } catch (_) { r = null; } finally { fotoAberta = false; }
  if (!r || !r.ok) return;   // desistiu: nada muda
  cfg.pessoais = (cfg.pessoais || []).concat({ arq: nome, t: Date.now() }); salvar();
  definirFoto(nome);
}
async function definirFoto(arq) {
  const meu = ++preparo; buscando = true;
  if (jaRevelou) { bebeTravado = false; jaRevelou = false; }
  atual = { nome: '', tipo: 'rosto', arq, foto: true, pronto: false, origem: 'foto' };   // sem nome (no Instagram continua "Instagram") e sem trocar o bebê
  pontos(1, false); if (typeof PIT !== 'undefined') PIT.falhou = false;
  mostrarAtual(); estado('preparando a foto…');
  vibrar('media');   // pegou a foto (uma batidinha, igual a "ouvi o nome")
  await prepararMosaico();
  if (meu !== preparo) return;
  buscando = false;
  guarda.set('atual', atual);
  pontos(3, true); mostrarAtual(); estado('pronto ✓ (foto)', 'ok');
  if (cfg.vibrar) { vibrar('leve'); setTimeout(() => vibrar('leve'), 200); }
}
/* fotos personalizadas com mais de 1 dia são apagadas (confere ao abrir o app e ao voltar para ele) */
function limparPessoais() {
  const agora = Date.now(), lista = cfg.pessoais || [], fica = [];
  for (const p of lista) {
    const emUso = atual && atual.foto && atual.arq === p.arq;
    if (agora - p.t > 24 * 3600 * 1000 && !emUso) nat.call('apagar', { nome: p.arq }).catch(() => {}); else fica.push(p);
  }
  if (fica.length !== lista.length) { cfg.pessoais = fica; salvar(); }
}
/* posição do ícone na tela (centro e tamanho), para o app crescer dele e voltar para ele */
function iconeNaTela(p) { return { x: pal.x + p.x * pal.w, y: pal.y + p.y * pal.h, s: 0.1588 * pal.w }; }
const espera = ms => new Promise(r => setTimeout(r, ms));
const doisQuadros = () => new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)));
let animando = false;
async function abrirDoIcone(qual, p) {
  if (nat.tem) {   // igual ao iPhone: o app cresce do ícone (com as fotos juntas), a tela de início fica por trás
    if (animando) return; animando = true;
    try {
      await nat.call('telaCobrir').catch(() => {});
      if (qual === 'notas') abrirNotas(); else { $('#busca').classList.remove('on'); mostrar('fototeca', true); enviarGaleria(); }
      if (qual === 'fototeca' && nativo) await Promise.race([nat.call('galeriaInicio').catch(() => {}), espera(800)]);   // as 18 fotos prontas, inteiras
      await doisQuadros(); await espera(30);
      const ic = iconeNaTela(p);
      const abre = nat.call('telaAbrir', ic).catch(() => {});
      if (qual === 'notas') setTimeout(() => $('#ntexto').focus(), 60);   // o teclado sobe junto com a nota abrindo (igual ao Notas)
      await abre;
      if (qual === 'fototeca') setTimeout(() => { enviarGaleria(); guardarDiag(); }, 600);
    } catch (_) {} finally { animando = false; }
    return;
  }
  const el = qual === 'notas' ? $('#notas') : $('#fototeca');
  el.style.transformOrigin = ((pal.x + p.x * pal.w) / W * 100) + '% ' + ((pal.y + p.y * pal.h) / H * 100) + '%';
  el.style.transition = 'none'; el.style.transform = 'scale(.12)'; el.style.opacity = '0.3';
  if (qual === 'notas') abrirNotas(); else { $('#busca').classList.remove('on'); mostrar('fototeca', true); }
  setTimeout(() => { el.style.transform = 'none'; if (qual === 'fototeca') enviarGaleria(); }, 420);   // botões no lugar certo depois da animação
  requestAnimationFrame(() => requestAnimationFrame(() => { el.style.transition = 'transform .34s cubic-bezier(.2,.9,.25,1), opacity .2s'; el.style.transform = 'none'; el.style.opacity = '1'; }));
}
/* deslizar de baixo para cima (a partir da borda): volta à tela de início falsa */
async function voltarInicio() {
  if (!temInicio()) return;
  const qual = telaAtual, el = $('#' + qual), p = qual === 'notas' ? PI.notas : PI.fotos;
  if (qual === 'notas') { $('#ntexto').blur(); enviarNota(); }
  if (window.voltarPagina1) voltarPagina1();
  if (nat.tem && (qual === 'notas' || qual === 'fototeca')) {   // igual ao iPhone: o app inteiro encolhe até o ícone, com a tela de início por trás
    if (animando) return; animando = true;
    try {
      const ic = iconeNaTela(p);
      await nat.call('telaFechar', ic).catch(() => {});
      if (nativo && qual === 'fototeca') await nat.call('galeria', { on: false }).catch(() => {});
      mostrar('inicio'); saiuDasFotos();
      await doisQuadros();
      await nat.call('telaFecharVai', ic).catch(() => {});
    } catch (_) { mostrar('inicio'); } finally { animando = false; }
    return;
  }
  el.style.transformOrigin = ((pal.x + p.x * pal.w) / W * 100) + '% ' + ((pal.y + p.y * pal.h) / H * 100) + '%';
  el.style.transition = 'transform .3s cubic-bezier(.3,.6,.3,1), opacity .3s'; el.style.transform = 'scale(.12)'; el.style.opacity = '0';
  if (nativo && qual === 'fototeca') nat.call('galeria', { on: false }).catch(() => {});
  setTimeout(() => { mostrar('inicio'); el.style.transition = 'none'; el.style.transform = 'none'; el.style.opacity = '1'; saiuDasFotos(); }, 300);
}
for (const sel of ['#fototeca .bordaBaixo', '#notas']) {
  let y0 = -1;
  const el = $(sel);
  el.addEventListener('touchstart', e => { const t = e.touches[0]; y0 = t.clientY > H - 30 ? t.clientY : -1; }, { passive: true });
  el.addEventListener('touchend', e => { const t = e.changedTouches[0]; if (y0 > 0 && y0 - t.clientY > 60) voltarInicio(); y0 = -1; }, { passive: true });
}

/* =====================================================================
   TELAS
   ===================================================================== */
let telaAtual = '', telaAnterior = '';
function escuroAgora() { return cfg.tema === 'escuro' || (cfg.tema === 'auto' && (!window.matchMedia || matchMedia('(prefers-color-scheme: dark)').matches)); }
function mostrar(id, guardaAnterior) {
  if (guardaAnterior && telaAtual && telaAtual !== id && telaAtual !== 'ajustes' && telaAtual !== 'marcar') telaAnterior = telaAtual;
  $$('.tela').forEach(t => t.classList.toggle('on', t.id === id));
  telaAtual = id;
  if (nativo) { document.documentElement.classList.toggle('transp', id === 'fototeca'); nat.call('galeria', { on: id === 'fototeca', ativa: !$('#busca').classList.contains('on') }).catch(() => {}); if (id === 'fototeca') enviarGaleria(); }
  const escuro = escuroAgora() || id === 'inicio' || id === 'marcar';
  nat.msg('barra', id === 'marcar');
  nat.msg('estilo', escuro ? 'claro' : 'escuro');
  if (id === 'inicio' && nat.tem && !vozLigada) nat.call('volumeAtivar').catch(() => {});   // Plus: o volume lê o Post-It na tela de início
  if (nat.tem) nat.call('notasTeclado', { barra: id === 'notas', sozinho: id === 'notas' }).catch(() => {});   // barrinha grudada no teclado e teclado abrindo sozinho (só no Notas)
  if (id === 'fototeca') { if (nativo && !vozLigada) nat.call('volumeAtivar').catch(() => {}); pedirDesenho(); setTimeout(preCarregarPrimeira, 500); if (iniciado && atual) bebeTravado = true; }   // o público viu a Fototeca COM o artista: o bebê não muda mais (sem artista não trava)
}
function abrirAjustes() { if (emSelecao) sairSelecao(); mostrar('ajustes', true); menuInicio(); encherAjustes(); }
/* menu no estilo dos Ajustes do iPhone: painel + lista de seções que abrem numa página */
function menuInicio() {
  const aj = $('#ajustes'); aj.classList.remove('dentro'); $$('#ajustes .sec').forEach(x => x.classList.remove('on'));
  $('#aTit').textContent = 'Ajustes'; $('#aVolta').style.visibility = 'hidden'; aj.scrollTop = 0;
  const pronto = !!(atual && atual.pronto && mos), sl = cfg.slots.filter(Boolean).length;
  const l = (t, v, c) => '<div class="pl"><span>' + t + '</span><em class="' + (c || '') + '">' + v + '</em></div>';
  $('#aPainel').innerHTML = '<div class="tt">' + (pronto ? 'Pronto para apresentar' : 'Mosaico') + '</div>'
    + l('Famoso', atual ? esc(atual.foto ? 'Foto personalizada' : atual.nome) : '—')
    + l('Mosaico', pronto ? 'Pronto ✓' : atual ? 'Montando…' : '—', pronto ? 'v' : atual ? 'a' : '')
    + l('Fotos da galeria', base.length ? base.length.toLocaleString('pt-BR') + ' ✓' : 'Sem acesso', base.length ? 'v' : 'a')
    + l('Primeira tela', sl + ' de 17 fotos', sl ? 'v' : 'a')
    + l('Internet', navigator.onLine ? 'Ligada ✓' : 'Sem internet', navigator.onLine ? 'v' : 'a');
  $('#aIndice').innerHTML = $$('#ajustes .sec').map((x, i) => '<div class="it" data-i="' + i + '"><b style="background:' + (x.dataset.cor || '#8e8e93') + '">' + (x.dataset.ic || '•') + '</b><span>' + x.querySelector('h3').textContent + '</span></div>').join('');
}
$('#aIndice').addEventListener('click', e => {
  const it = e.target.closest('.it'); if (!it) return;
  const x = $$('#ajustes .sec')[+it.dataset.i];
  $('#ajustes').classList.add('dentro'); x.classList.add('on');
  $('#aTit').textContent = x.querySelector('h3').textContent; $('#aVolta').style.visibility = 'visible'; $('#ajustes').scrollTop = 0;
});
$('#aVolta').addEventListener('click', menuInicio);
$('#aFecha').addEventListener('click', () => {
  salvar();
  const volta = telaAnterior && telaAnterior !== 'ajustes' && telaAnterior !== 'marcar' ? telaAnterior : (cfg.abrir === 'inicio' && temInicio() ? 'inicio' : 'fototeca');
  mostrar(volta);
});
function aplicarTema() {
  const claro = !escuroAgora();
  document.body.classList.toggle('claro', claro); corFundo = claro ? '#fff' : '#000'; enviarGaleria();
  if (telaAtual) mostrar(telaAtual);
  pedirDesenho();
}
if (window.matchMedia) { try { matchMedia('(prefers-color-scheme: dark)').addEventListener('change', aplicarTema); } catch (_) {} }

/* =====================================================================
   AJUSTES
   ===================================================================== */
const ROT_BEBE = ['Menino branco', 'Menina branca', 'Menino negro', 'Menina negra'];
const CURTO_BEBE = ['Men. br.', 'Mna. br.', 'Men. ng.', 'Mna. ng.'];
async function encherAjustes() {
  { const d = $('#aDiag'); if (d) d.textContent = guarda.get('diag', '—'); }
  encherPostit();
  mostrarAtual(); mostrarTirados();
  $('#aCamTras').value = cfg.camTras === true ? 'tras' : 'frente';
  $('#aVoo').value = cfg.molejo ? 'molejo' : 'curva';
  $('#aInj').checked = !!cfg.inj; $('#aInjId').value = cfg.injId || ''; $('#aWk').value = cfg.wk || ''; $('#aIa').checked = cfg.ia !== false; $('#aIaPrompt').value = cfg.iaPrompt || IA_PADRAO;
  $('#aCols').value = String(cfg.colsM); $('#aCor').value = cfg.cor; $('#aRef').value = cfg.reforco; $('#aRefV').textContent = Math.round(cfg.reforco * 100) + '%';
$('#aCentrar').checked = cfg.centrar !== false; $('#aVoltar18').checked = cfg.voltar18 !== false; if (cfg.momento == null) cfg.momento = 5; $('#aMomento').value = cfg.momento; $('#aMomentoV').textContent = cfg.momento;
  $('#aEnq').value = cfg.enq; $('#aAviso').checked = !!cfg.aviso; desenharSlots();
  $('#aReal').checked = !!cfg.fotoReal; $('#aVib').checked = !!cfg.vibrar; $('#aLimite').value = String(cfg.limite);
  $('#aAbrir').value = cfg.abrir; $('#aTema').value = cfg.tema; $('#aN0').value = String(cfg.n0); 
  if (!analisando) mostrarAnalise(1, 1);
  desenharPiada(); desenharListaFam();
  try {
    const al = await nat.call('albuns'); const s = $('#aOrigem');
    s.innerHTML = '<option value="">Todas as fotos</option>' + al.map(a => '<option value="' + esc(a.id) + '">' + esc(a.nome) + ' (' + a.n + ')</option>').join('');
    s.value = cfg.origem || '';
  } catch (_) {}
}
function desenharPiada() {
  if (cfg.auto == null) cfg.auto = true;
  const usado = !cfg.auto ? (cfg.piada === 'bebes' ? 'b' + cfg.bebe : 'f' + cfg.fixa) : '';
  const lin = (chave, img, nome, extra) => '<div class="lin" data-c="' + chave + '"><img class="mini" ' + (img ? 'src="' + img + '"' : '') + '><span style="flex:1">' + nome + '</span>' + extra
    + (usado === chave ? '<span class="ok">✓ fixa</span>' : '<button class="bt cinza" data-a="fixar">Fixar</button>') + '</div>';
  $('#aPiadaAuto').innerHTML = '<div class="lin" data-c="auto"><span style="flex:1">Automático<br><small style="color:var(--fg2)">Escolhe o bebê pelo famoso</small></span>' + (cfg.auto ? '<span class="ok">✓</span>' : '<button class="bt cinza" data-a="auto">Usar</button>') + '</div>';
  $('#aBebes').innerHTML = ROT_BEBE.map((r, k) => lin('b' + k, cfg.bebes[k] ? URLS.arq('bebes/' + k + '.jpg', cfg.ver) : '', (k + 1) + '. ' + r, '<button class="bt cinza" data-a="trocar" style="padding:8px 9px">Foto</button>')).join('');
  $('#aFixas').innerHTML = cfg.fixas.map((f, i) => lin('f' + i, URLS.arq('piada/' + f.id + '.jpg', cfg.ver), esc(f.nome), '<button class="bt cinza" data-a="tirar" style="padding:8px 9px">✕</button>')).join('')
    + '<div class="lin"><button class="bt" id="aAddFixa">+ Adicionar outra foto</button></div>';
}
$('#aPiadaAuto').addEventListener('click', e => { if (e.target.dataset.a !== 'auto') return; cfg.auto = true; cfg.piada = 'bebes'; salvar(); escolherBebe(atual && acharFamoso(atual.nome), atual && atual.nome); desenharPiada(); montarSeq(); if (atual) prepararMosaico(); });
$('#aBebes').addEventListener('click', async e => {
  const d = e.target.closest('[data-c]'), a = e.target.dataset.a; if (!d || !a) return; const k = +d.dataset.c.slice(1);
  if (a === 'fixar') { if (!cfg.bebes[k]) { toast('Escolha a foto deste bebê primeiro'); return; } cfg.auto = false; cfg.piada = 'bebes'; cfg.bebe = k; salvar(); desenharPiada(); montarSeq(); if (atual) prepararMosaico(); return; }
  try {
    const r = await nat.call('escolher', { nome: 'bebes/' + k + '.jpg', rosto: false });
    if (r && r.ok) { cfg.bebes[k] = true; cfg.ver++; salvar(); desenharPiada(); montarSeq(); if (atual) prepararMosaico(); }
  } catch (_) {}
});
$('#aFixas').addEventListener('click', async e => {
  if (e.target.id === 'aAddFixa') {
    const id = 'f' + Date.now();
    try {
      const r = await nat.call('escolher', { nome: 'piada/' + id + '.jpg', rosto: false });
      if (r && r.ok) {
        const nome = prompt('Nome desta foto (ex.: Prancheta)', 'Prancheta') || 'Foto ' + (cfg.fixas.length + 1);
        cfg.fixas.push({ id, nome }); cfg.ver++; salvar(); desenharPiada();
      }
    } catch (_) {}
    return;
  }
  const l = e.target.closest('[data-c]'), a = e.target.dataset.a; if (!l || !a) return; const i = +l.dataset.c.slice(1);
  if (a === 'fixar') { cfg.auto = false; cfg.piada = 'fixa'; cfg.fixa = i; }
  else if (a === 'tirar' && confirm('Tirar a foto "' + cfg.fixas[i].nome + '"?')) { nat.call('apagar', { nome: 'piada/' + cfg.fixas[i].id + '.jpg' }).catch(() => {}); cfg.fixas.splice(i, 1); if (cfg.fixa >= cfg.fixas.length) cfg.fixa = 0; }
  salvar(); desenharPiada(); montarSeq(); if (atual) prepararMosaico();
});
/* as 2 telas da Fototeca (18 posições cada): Tela 1 com a piada, Tela 2 opcional */
let slotEsc = -1, slotTela = 1;
const arrTela = t => t === 2 ? cfg.slots2 : cfg.slots;
function desenharSlots() {
  for (const tela of [1]) {
    const e = $(tela === 1 ? '#aSlots' : '#aSlots2'); if (!e) continue;
    const sb = tela === 1 ? slotBebe() : -1, arr = arrTela(tela);
    e.innerHTML = arr.map((a, k) => k === sb ? '<div class="sl bebe" data-k="' + k + '">Piada</div>'
      : '<div class="sl' + (k === slotEsc && tela === slotTela ? ' esc' : '') + '" data-k="' + k + '"><i>' + (Math.floor(k / 3) + 1) + '</i>' + (a ? '<img src="' + URLS.arq('abert/' + a.id + '.jpg', cfg.ver) + '">' : '+') + '</div>').join('');
  }
}
function slotsMudaram() { cfg.ver++; salvar(); desenharSlots(); montarSeq(); if (atual) prepararMosaico(); }
async function escolherParaSlots(lista, tela) {
  try {
    const r = await nat.call('escolherVarias', { pasta: 'abert', max: lista.length });
    if (Array.isArray(r) && r.length) { const arr = arrTela(tela || 1); r.forEach((a, n) => { if (n < lista.length) arr[lista[n]] = a; }); slotsMudaram(); }
  } catch (_) {}
}
for (const tela of [1]) {
  const id = tela === 1 ? '#aSlots' : '#aSlots2', arr = () => arrTela(tela);
  $(id).addEventListener('click', e => {
    const c = e.target.closest('[data-k]'); if (!c) return; const k = +c.dataset.k;
    if (tela === 1 && k === slotBebe()) return;
    if (slotEsc >= 0) {
      const de = arrTela(slotTela);
      if (slotEsc === k && slotTela === tela) { if (arr()[k] && confirm('Tirar esta foto?')) { nat.call('apagar', { nome: 'abert/' + arr()[k].id + '.jpg' }).catch(() => {}); arr()[k] = null; } slotEsc = -1; slotsMudaram(); return; }
      const t = arr()[k]; arr()[k] = de[slotEsc]; de[slotEsc] = t; slotEsc = -1; slotsMudaram(); return;
    }
    if (arr()[k]) { slotEsc = k; slotTela = tela; desenharSlots(); return; }
    escolherParaSlots([k], tela);
  });
  $(id + 'Varias').addEventListener('click', () => { const sb = tela === 1 ? slotBebe() : -1, v = []; arr().forEach((a, k) => { if (!a && k !== sb) v.push(k); }); if (v.length) escolherParaSlots(v, tela); else toast('Todos os quadrados já têm foto'); });
  $(id + 'Limpar').addEventListener('click', () => { if (!confirm('Tirar as fotos da Tela ' + tela + '?')) return; for (const a of arr()) if (a) nat.call('apagar', { nome: 'abert/' + a.id + '.jpg' }).catch(() => {}); if (tela === 1) cfg.slots = new Array(18).fill(null); else cfg.slots2 = new Array(18).fill(null); slotEsc = -1; slotsMudaram(); });
}
desenharSlots();
function desenharListaFam() {
  atualizarContaFam();
  if (telaAtual !== 'ajustes') return;
  const el = $('#listaFam'), q = semAcento($('#aBuscaFam').value), filtro = $('#aFamFiltro').value;
  const lista = famosos.map((f, i) => [f, i]).filter(([f]) => (!q || semAcento(f.n).includes(q)) && (filtro !== 'sembebe' || f.b < 0) && (filtro !== 'semfoto' || !f.f))
    .sort((a, b) => a[0].n.localeCompare(b[0].n, 'pt'));
  el.innerHTML = lista.map(([f, i]) => '<div class="lin" data-i="' + i + '"><img class="mini" data-a="foto" ' + (f.f ? 'src="' + URLS.arq(f.f, cfg.ver) + '"' : '') + '><div class="nm"><b>' + esc(f.n) + '</b><small class="' + (f.f ? (f.r === false ? 'erro' : 'ok') : '') + '">' + (f.f ? (f.r === false ? 'sem rosto achado — troque a foto' : 'foto pronta') : (f.r === false ? 'não achou foto' : 'sem foto')) + '</small></div>'
    + '<button class="bt cinza" data-a="usar">Usar</button><button class="bt cinza" data-a="tirar" style="padding:8px 9px">✕</button>'
    + '<div class="bbs">' + CURTO_BEBE.map((r, k) => '<button data-a="bebe" data-k="' + k + '" class="' + (f.b === k ? 'sim' : '') + '">' + (k + 1) + ' ' + r + '</button>').join('') + '</div></div>').join('')
    || '<div class="lin estado">Nada encontrado — toque em + para adicionar</div>';
}
function atualizarContaFam() { const e = $('#aFamEst'); if (e && !baixandoTodos) e.textContent = famosos.length + ' famosos · ' + famosos.filter(f => f.f).length + ' com foto · ' + famosos.filter(f => f.b >= 0).length + ' com bebê'; }
$('#aBuscaFam').addEventListener('input', desenharListaFam);
$('#aFamFiltro').addEventListener('change', desenharListaFam);
$('#aAdd').addEventListener('click', async () => {
  const v = $('#aBuscaFam').value.trim(); if (v.length < 2) return;
  const ja = acharFamoso(v); if (ja && semAcento(ja.n) === semAcento(v)) { toast('Já está na lista'); return; }
  const f = { n: maiusculas(v), w: '', a: [], b: -1, f: '', r: null };
  famosos.push(f); salvarFam(); desenharListaFam(); toast('Procurando foto…');
  const r = await baixarFamoso(f, false); toast(r ? 'Foto guardada' : 'Não achei foto — toque na miniatura para escolher uma');
  desenharListaFam();
});
$('#listaFam').addEventListener('click', async e => {
  const l = e.target.closest('[data-i]'); const a = e.target.dataset.a; if (!l || !a) return;
  const f = famosos[+l.dataset.i];
  if (a === 'bebe') { const k = +e.target.dataset.k; f.b = f.b === k ? -1 : k; salvarFam(); desenharListaFam(); }
  else if (a === 'usar') { definirNome(f.n, 'ajustes'); toast('Preparando ' + f.n); }
  else if (a === 'tirar') { if (confirm('Tirar ' + f.n + ' da lista?')) { if (f.f) nat.call('apagar', { nome: f.f }).catch(() => {}); famosos.splice(+l.dataset.i, 1); salvarFam(); desenharListaFam(); } }
  else if (a === 'foto') abrirFotoFam(f);
});
/* cópia da lista: famosos (fotos e bebê), primeira tela da Fototeca e fotos dos bebês */
const CHAVES_COPIA = ['slots', 'slots2', 'bebes', 'bebe', 'auto', 'piada', 'fixas', 'fixa'];
$('#aExportar').addEventListener('click', async () => {
  const e = $('#aCopiaEst'); e.textContent = 'preparando…';
  const d = { famosos }; CHAVES_COPIA.forEach(k => { d[k] = cfg[k]; });
  const hoje = new Date(), dd = n => String(n).padStart(2, '0');
  try {
    const r = await nat.call('exportar', { dados: JSON.stringify(d), pastas: ['famosos', 'abert', 'bebes', 'piada'], nome: 'Lista-Mozaic-Plus-' + hoje.getFullYear() + '-' + dd(hoje.getMonth() + 1) + '-' + dd(hoje.getDate()) + '.json' });
    e.textContent = r && r.ok ? 'guardado ✓ (' + famosos.length + ' famosos, ' + r.fotos + ' fotos)' : '';
  } catch (err) { e.textContent = 'não deu: ' + (err && err.message || err); }
});
$('#aImportar').addEventListener('click', async () => {
  if (!confirm('Importar uma lista? Os famosos do arquivo entram na lista, e as fotos da Fototeca e dos bebês são trocadas pelas do arquivo.')) return;
  const e = $('#aCopiaEst'); e.textContent = 'abrindo…';
  try {
    const r = await nat.call('importar');
    if (!r || !r.dados) { e.textContent = ''; return; }
    const d = JSON.parse(r.dados);
    let novos = 0;
    for (const g of (Array.isArray(d.famosos) ? d.famosos : [])) {
      if (!g || !g.n) continue;
      const i = famosos.findIndex(f => semAcento(f.n) === semAcento(g.n));
      if (i >= 0) famosos[i] = g; else { famosos.push(g); novos++; }
    }
    CHAVES_COPIA.forEach(k => { if (d[k] !== undefined) cfg[k] = d[k]; });
    if (!Array.isArray(cfg.slots) || cfg.slots.length !== 18) cfg.slots = new Array(18).fill(null);
    if (!Array.isArray(cfg.slots2) || cfg.slots2.length !== 18) cfg.slots2 = new Array(18).fill(null);
    cfg.ver++; salvar(); salvarFam(); if (typeof palavrasPi !== 'undefined') palavrasPi = null;
    desenharSlots(); desenharPiada(); desenharListaFam(); montarSeq(); if (atual) prepararMosaico();
    e.textContent = 'importado ✓ (' + (d.famosos || []).length + ' famosos, ' + novos + ' novos, ' + r.fotos + ' fotos)';
  } catch (err) { e.textContent = 'não deu: ' + (err && err.message || err); }
});
$('#aApagarFam').addEventListener('click', () => {
  if (!famosos.length) { toast('A lista já está vazia'); return; }
  if (!confirm('Apagar a lista inteira de famosos (' + famosos.length + ' nomes, com as fotos e os bebês marcados)?')) return;
  if (!confirm('Tem certeza? Dica: use Exportar antes, para poder trazer de volta.')) return;
  for (const f of famosos) if (f.f) nat.call('apagar', { nome: f.f }).catch(() => {});
  famosos = []; salvarFam(); if (typeof palavrasPi !== 'undefined') palavrasPi = null;
  desenharListaFam(); $('#aCopiaEst').textContent = 'lista apagada';
});
/* tocar na miniatura: a foto grande para conferir, com Excluir foto, Buscar na internet e Escolher da galeria */
let famVer = null;
function mostrarFotoFam(msg) {
  const f = famVer; if (!f) return;
  $('#fvNome').textContent = f.n;
  $('#fvImg').style.backgroundImage = f.f ? 'url("' + URLS.arq(f.f, cfg.ver) + '")' : 'none';
  $('#fvImg').classList.toggle('vazia', !f.f);
  $('#fvMsg').textContent = msg || (f.f && f.r === false ? 'sem rosto achado nesta foto' : '');
}
function abrirFotoFam(f) { famVer = f; $('#famVer').classList.add('on'); mostrarFotoFam(); }
function fecharFotoFam() { $('#famVer').classList.remove('on'); famVer = null; desenharListaFam(); }
function fotoFamMudou(f) { cfg.ver++; salvar(); salvarFam(); mostrarFotoFam(); if (atual && atual.nome === f.n) definirNome(f.n, 'ajustes'); }
$('#famVer').addEventListener('click', e => { if (e.target.id === 'famVer' || e.target.closest('#fvFecha')) fecharFotoFam(); });
$('#fvApagar').addEventListener('click', () => {
  const f = famVer; if (!f || !f.f) return;
  if (!confirm('Excluir a foto de ' + f.n + '? (o nome continua na lista)')) return;
  nat.call('apagar', { nome: f.f }).catch(() => {}); f.f = ''; f.r = null; fotoFamMudou(f);
});
let buscandoFam = false;
$('#fvBuscar').addEventListener('click', async () => {
  const f = famVer; if (!f || buscandoFam) return;
  buscandoFam = true; mostrarFotoFam('procurando outra foto…');
  const tinha = f.f, tinhaR = f.r, pular = Array.isArray(f.usadas) ? f.usadas.slice() : [];
  const r = await baixarFamoso(f, false, false, pular);
  buscandoFam = false;
  if (famVer !== f) return;
  if (r && r.f) fotoFamMudou(f);
  else { if (Array.isArray(f.usadas) && f.usadas.length) f.usadas = []; if (tinha) { f.f = tinha; f.r = tinhaR; } salvarFam(); mostrarFotoFam('não achei outra foto (tocando de novo, recomeça da primeira)'); }
});
$('#fvGaleria').addEventListener('click', async () => {
  const f = famVer; if (!f) return;
  const nome = 'famosos/' + slug(f.n) + '.jpg';
  try { const r = await nat.call('escolher', { nome, rosto: true }); if (r && r.ok) { f.f = nome; f.r = !!r.rosto; f.gal = true; fotoFamMudou(f); } } catch (_) {}   // da galeria: o Trocar todas não mexe
});
/* Trocar todas: refaz a busca de quem já tem foto; não mexe nas escolhidas da galeria e só troca se achar uma melhor */
let trocandoTodas = false;
$('#aTrocarTodas').addEventListener('click', async () => {
  if (trocandoTodas) { trocandoTodas = false; return; }
  if (baixandoTodos) return;
  const lista = famosos.filter(f => f.f && !f.gal);
  if (!lista.length) { toast('Nenhuma foto da internet para trocar'); return; }
  if (!confirm('Procurar fotos melhores (mais de frente) para ' + lista.length + ' famosos? Só troca quando achar uma melhor, e não mexe nas escolhidas da galeria. Dica: faça um Exportar antes.')) return;
  trocandoTodas = true; $('#aTrocarTodas').textContent = 'Parar';
  let feitos = 0, trocadas = 0;
  for (const f of lista) {
    if (!trocandoTodas) break;
    $('#aFamEst').textContent = 'Trocando ' + (++feitos) + ' de ' + lista.length + '… (' + trocadas + ' trocadas)';
    const antes = f.f, antesR = f.r, antesP = f.p;
    const r = await baixarFamoso(f, false, false, [], f.f);
    if (!r) { f.f = antes; f.r = antesR; f.p = antesP; }
    else if (!baixarFamoso.manteve) trocadas++;
  }
  trocandoTodas = false; $('#aTrocarTodas').textContent = 'Trocar todas';
  cfg.ver++; salvar(); salvarFam(); desenharListaFam();
  toast('Pronto: ' + trocadas + ' fotos trocadas');
});
let baixandoTodos = false;
$('#aBaixar').addEventListener('click', async () => {
  if (baixandoTodos) { baixandoTodos = false; return; }
  baixandoTodos = true; $('#aBaixar').textContent = 'Parar';
  const faltam = famosos.filter(f => !f.f);
  let feitos = 0;
  for (const f of faltam) {
    if (!baixandoTodos) break;
    $('#aFamEst').textContent = 'Baixando ' + (++feitos) + ' de ' + faltam.length + '…';
    await baixarFamoso(f, false);
  }
  baixandoTodos = false; $('#aBaixar').textContent = 'Baixar fotos'; desenharListaFam();
  toast('Fotos dos famosos atualizadas');
});
$('#aLimpar').addEventListener('click', limparNome);
$('#aCamTras').addEventListener('change', e => { cfg.camTras = e.target.value === 'tras'; salvar(); });
$('#aVoo').addEventListener('change', e => { cfg.molejo = e.target.value === 'molejo'; salvar(); });
$('#aInj').addEventListener('change', e => { cfg.inj = e.target.checked; salvar(); iniciarInject(); });
$('#aInjId').addEventListener('input', e => { cfg.injId = e.target.value.trim(); salvar(); iniciarInject(); });
$('#aWk').addEventListener('input', e => { cfg.wk = e.target.value.trim(); salvar(); });
$('#aIa').addEventListener('change', e => { cfg.ia = e.target.checked; salvar(); });
$('#aIaPrompt').addEventListener('input', e => { cfg.iaPrompt = e.target.value; salvar(); });
$('#aIaPadrao').addEventListener('click', () => { cfg.iaPrompt = IA_PADRAO; $('#aIaPrompt').value = IA_PADRAO; salvar(); });
$('#aIaTestar').addEventListener('click', async () => { const q = $('#aIaTeste').value.trim(); if (!q) return; await perguntarIA(limparPedido(q)); });
$('#aOrigem').addEventListener('change', e => { cfg.origem = e.target.value; salvar(); carregarFotos(); });
$('#aLimite').addEventListener('change', e => { cfg.limite = +e.target.value; salvar(); analisarFotos(); });
$('#aReanalisar').addEventListener('click', () => carregarFotos());
const refazer = () => { salvar(); if (atual) prepararMosaico(); };
$('#aCols').addEventListener('change', e => { cfg.colsM = +e.target.value; refazer(); });
$('#aCor').addEventListener('change', e => { cfg.cor = e.target.value; refazer(); });
$('#aEnq').addEventListener('change', e => { cfg.enq = e.target.value; refazer(); });
$('#aRef').addEventListener('input', e => { cfg.reforco = +e.target.value; $('#aRefV').textContent = Math.round(cfg.reforco * 100) + '%'; });
$('#aRef').addEventListener('change', () => { refazer(); enviarGaleria(); });
$('#aAviso').addEventListener('change', e => { cfg.aviso = e.target.checked; salvar(); mostrarAtual(); });
$('#aReal').addEventListener('change', e => { cfg.fotoReal = e.target.checked; salvar(); });
$('#aCentrar').addEventListener('change', e => { cfg.centrar = e.target.checked; salvar(); enviarGaleria(); });
$('#aVoltar18').addEventListener('change', e => { cfg.voltar18 = e.target.checked; salvar(); enviarGaleria(); });
$('#aMomento').addEventListener('input', e => { cfg.momento = +e.target.value; $('#aMomentoV').textContent = cfg.momento; salvar(); enviarGaleria(); });
$('#aVib').addEventListener('change', e => { cfg.vibrar = e.target.checked; salvar(); });
$('#aAbrir').addEventListener('change', e => { cfg.abrir = e.target.value; salvar(); });
$('#aTema').addEventListener('change', e => { cfg.tema = e.target.value; salvar(); aplicarTema(); });
$('#aN0').addEventListener('change', e => { cfg.n0 = +e.target.value; zoom = cfg.n0; doFim = 0; enviarGaleria(true); salvar(); montarSeq(); if (atual) prepararMosaico(); });
$('#aFundo').addEventListener('click', async () => {
  try { const r = await nat.call('escolher', { nome: 'inicio/fundo.jpg', rosto: false }); if (r && r.ok) { cfg.temFundo = true; cfg.ver++; salvar(); desenharInicio(); } } catch (_) {}
});
$('#aFundoOrig').addEventListener('click', () => { cfg.temFundo = false; cfg.ver++; salvar(); desenharInicio(); toast('Papel de parede original'); });

/* =====================================================================
   INJECT (direto no 11z.co) e IA (intermediário do app Listas)
   ===================================================================== */
const baseWk = () => { let w = String(cfg.wk || '').trim(); if (w && !/^https?:\/\//.test(w)) w = 'https://' + w; return w.replace(/\/+$/, ''); };
const IA_PADRAO = 'O texto "{x}" é o nome de uma pessoa famosa, talvez escrito errado, por apelido ou incompleto. Responda apenas com o nome completo correto como ela é mais conhecida, sem aspas, sem explicação. Se não souber, repita o texto.';
async function pegarJSON(u, ms) {   // pelo iPhone (sem bloqueio de outro site); no navegador, fetch normal
  if (nat.tem) { const r = await nat.call('pegar', { url: u, tempo: ms / 1000 }); return JSON.parse(r.texto); }
  const ac = new AbortController(); const t = setTimeout(() => ac.abort(), ms);
  try { const r = await fetch(u, { cache: 'no-store', signal: ac.signal }); return await r.json(); } finally { clearTimeout(t); }
}
/* aceita os dois intermediários: o do Listas (/ai?q=&p=) e o do app famosos (?nome=) */
function limparResposta(x) {   // só o nome principal: "Tom Hanks, Thomas Jeffrey Hanks" / "Tom Hanks (…)" → "Tom Hanks"
  let t = String(x || '').replace(/\*+/g, '').split('\n').map(l => l.trim()).find(Boolean) || '';
  t = t.replace(/^(?:o nome (?:correto )?é|resposta:?|nome:?)\s*/i, '');
  t = t.split(/\s*(?:[,;(\[]|\s[-–—]\s|\sou\s|\/)\s*/)[0];
  return t.replace(/^["'“”‘’]+|["'“”‘’.!]+$/g, '').trim();
}
async function perguntarIA(q) {
  const w = baseWk(), p = String(cfg.iaPrompt || IA_PADRAO).trim(); perguntarIA.fotos = []; perguntarIA.bruta = '';
  const ult = t => { const e = $('#aIaUlt'); if (e) e.textContent = t; };
  if (!w || !q) { ult(q + ' → falta o intermediário'); return ''; }
  const t0 = Date.now(), seg = () => Math.round((Date.now() - t0) / 1000) + ' s';
  ult(q + ' → perguntando…');
  const doListas = async () => { const d = await pegarJSON(w + '/ai?q=' + encodeURIComponent(q) + '&p=' + encodeURIComponent(p), 40000); if (!d || d.error) throw new Error((d && d.error) || 'sem resposta'); return String(d.answer || ''); };
  const doFamosos = async () => {
    const d = await pegarJSON(w + (w.includes('?') ? '&' : '?') + 'nome=' + encodeURIComponent(q), 40000);
    if (!d || d.erro) throw new Error((d && d.erro) || 'sem resposta');
    perguntarIA.fotos = (Array.isArray(d.fotos) ? d.fotos : []).map(f => typeof f === 'string' ? f : (f && (f.url || f.src))).filter(Boolean);
    // dois nomes: o conhecido (d.nome, "Tom Hanks") e o de registro (d.nome_canonico, "Thomas Jeffrey Hanks")
    const nomes = [d.nome, d.nome_canonico].map(x => String(x || '').trim()).filter(Boolean);
    const daLista = nomes.find(x => acharFamoso(x));
    const conhecido = nomes.find(x => semAcento(x) !== semAcento(q));
    return [daLista || conhecido || nomes[0] || ''].concat(nomes).join('\n');   // 1ª linha = o escolhido; o resto ajuda a achar na lista
  };
  const ordem = /famosos/i.test(w) ? [doFamosos, doListas] : [doListas, doFamosos];
  let bruta = '', erro = '';
  for (const f of ordem) {
    try { bruta = await f(); } catch (e) { bruta = ''; erro = e && (e.name === 'AbortError' || /tempo|timed? ?out|demor|expir/i.test(e.message || '')) ? 'demorou demais' : ((e && e.message) || 'erro'); }
    if (bruta.trim()) break;
  }
  perguntarIA.bruta = bruta;
  const a = limparResposta(bruta);
  ult(q + ' → ' + (a ? a + ' (' + seg() + ')' : (erro || 'sem resposta') + ' (' + seg() + ')'));
  return a;
}
async function lerInject() {   // direto no Inject (11z.co), sem intermediário
  const u = 'https://11z.co/_w/' + encodeURIComponent(cfg.injId) + '/selection?_=' + Date.now();
  if (nat.tem) { const r = await nat.call('pegar', { url: u, tempo: 4 }); return JSON.parse(r.texto); }
  const ac = new AbortController(); const t = setTimeout(() => ac.abort(), 4000);
  try { const r = await fetch(u, { cache: 'no-store', signal: ac.signal }); return await r.json(); } finally { clearTimeout(t); }
}
let injTimer = 0, injGen = 0, injUlt = null;
let injZerar = true;
function iniciarInject() {
  clearTimeout(injTimer); const g = ++injGen;
  if (!cfg.inj || !cfg.injId) return;
  const chave = 'injUlt_' + cfg.injId; injUlt = injZerar ? null : guarda.get(chave, null); injZerar = false;   // do zero: o último nome do Inject não vale
  const passo = async () => {
    if (g !== injGen) return;
    if (!document.hidden) {
      try {
        const d = await lerInject();
        if (g !== injGen) return;
        if (d && !d.error) {
          if (injUlt === null) { injUlt = d.count; guarda.set(chave, d.count); }
          else if (d.count !== injUlt) {
            injUlt = d.count; guarda.set(chave, d.count);
            const v = String(d.value || '').trim();
            const e = $('#aInjUlt'); if (e) e.textContent = v + ' (' + fmtHora.format(new Date()) + ')';
            if (v) definirNome(v, 'inject');
          }
        }
      } catch (_) {}
    }
    if (g === injGen) injTimer = setTimeout(passo, 500);
  };
  passo();
}
let saiuEm = 0;
document.addEventListener('visibilitychange', () => {
  if (document.hidden) { saiuDasFotos(); saiuEm = Date.now(); return; }
  if (saiuEm && Date.now() - saiuEm > 3 * 60 * 1000) {   // ficou fora mais de 3 minutos: começa do zero
    if (atual) limparNome();
    bebeTravado = false; jaRevelou = false; injZerar = true;
    if (telaAtual === 'fototeca' && nativo) nat.call('galeriaInicio').catch(() => {});
  }
  saiuEm = 0; acordarVidros();
  iniciarInject(); if (nat.tem) carregarFotos();
  postitVoltou(); limparPessoais();
});

/* =====================================================================
   POST-IT IARVEL (só no Mozaic Plus)
   - o espectador escreve; nada aparece na tela
   - volume + na tela de início: lê a escrita (mesmo leitor da câmera) e, se achar o famoso, o mosaico se forma
   - segurar o ícone do Instagram: a escrita aparece numa janela preta que cresce do topo (ilha dinâmica)
   - ícone do Telefone: bateria do Post-It (5 = 50%); sem Post-It conectado, sem número
   ===================================================================== */
var PIT = { falhou: false };
const PI_SVC = '58570001-b5a3-f393-e0a9-e50e24dcca9e', PI_WRITE = '58570002-b5a3-f393-e0a9-e50e24dcca9e', PI_NOTIFY = '58570003-b5a3-f393-e0a9-e50e24dcca9e';
if (cfg.pi == null) cfg.pi = true;
const pit = {
  dev: null, wr: null, nc: null, ligado: false, bat: null, tipo: guarda.get('padType', 0x1B),
  tracos: [], cur: null, lido: false, novo: null, ultT: 0, ultRaw: '', lendo: false, abrirTent: 0, ops: {}, batTimer: 0, tentando: false, token: 0
};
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
function piEstado(t) {
  const e = $('#aPiEst'); if (e) e.textContent = t;
  const b = $('#aPiBat'); if (b) b.textContent = pit.ligado && pit.bat != null ? pit.bat + '%' : '—';
  desenharDock();
}
async function piConectar() {   // botão Conectar do menu: escolhe o Post-It (nome começa com PAD)
  if (!navigator.bluetooth) { toast('Bluetooth indisponível'); return; }
  try {
    pit.token++; piEstado('procurando…');
    const d = await navigator.bluetooth.requestDevice({ filters: [{ namePrefix: 'PAD' }], optionalServices: [PI_SVC] });
    if (pit.dev && pit.dev !== d) { try { pit.dev.gatt.disconnect(); } catch (_) {} }
    pit.dev = d; d.addEventListener('gattserverdisconnected', piCaiu);
    await piGatt();
  } catch (_) { piEstado(pit.ligado ? 'conectado ✓' : 'não conectou'); }
}
async function piGatt() {
  const dev = pit.dev;
  piEstado('conectando…');
  const sv = await (await dev.gatt.connect()).getPrimaryService(PI_SVC);   // espera o Post-It ligar (sem limite de tempo)
  const wc = await sv.getCharacteristic(PI_WRITE), nc = await sv.getCharacteristic(PI_NOTIFY);
  if (dev !== pit.dev) throw new Error('trocou');
  pit.wr = wc; pit.nc = nc;
  nc.removeEventListener('characteristicvaluechanged', piNotif); nc.addEventListener('characteristicvaluechanged', piNotif);
  await nc.startNotifications();
  guarda.set('padName', dev.name || 'PAD');
  pit.ligado = true; piEstado('conectado ✓ ' + (dev.name || ''));
  await piAbrir();
  try { await piEnviar(pacotePi(0x0B, 0, 0, 0, 1, pit.tipo)); } catch (_) {}
  clearInterval(pit.batTimer);
  pit.batTimer = setInterval(() => { if (pit.wr) piEnviar(pacotePi(0x0B, 0, 0, 0, 1, pit.tipo)).catch(() => {}); }, 60000);
}
async function piCaiu(ev) {   // desligou ou saiu de perto: some o número do Telefone e fica esperando ele voltar
  if (ev && ev.target && pit.dev && ev.target !== pit.dev) return;
  pit.wr = null; pit.ligado = false; pit.bat = null; pit.cur = null; clearInterval(pit.batTimer);
  piEstado('desconectado — esperando…');
  piReconectar();
}
async function piReconectar() {
  if (pit.tentando || !cfg.pi || !pit.dev || pit.ligado) return;
  pit.tentando = true;
  try { await piGatt(); } catch (_) { piEstado('desconectado'); }
  pit.tentando = false;
}
async function piAuto() {   // abriu o app ou voltou para ele: procura o Post-It conhecido sozinho
  if (!cfg.pi || pit.ligado || pit.tentando) return;
  if (pit.dev) return piReconectar();
  try {
    if (!navigator.bluetooth || typeof navigator.bluetooth.getDevices !== 'function') return;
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
  const op = b[4];
  if (op !== 0x00) { pit.ops[op] = (pit.ops[op] || 0) + 1; piSinais(); if (op === cfg.piOpLimpa) piLimpar(); return; }
  if (!cfg.pi || b.length < 11) return;
  const n = b[10], agora = Date.now();
  if (!(n > 0 && n <= 40 && b.length >= 11 + n * 5)) return;
  if (pit.cur && agora - pit.ultT > 350) piFimTraco();
  for (let i = 0; i < n; i++) {
    const o = 11 + i * 5, down = b[o] !== 0, x = (b[o + 1] << 8) | b[o + 2], y = (b[o + 3] << 8) | b[o + 4];
    if (pit.lido) {   // já apertou o volume: a escrita antiga fica guardada até começar uma escrita NOVA de verdade (caneta andando)
      if (!down) { pit.novo = null; continue; }   // sinal solto: não apaga nada
      (pit.novo = pit.novo || []).push({ x, y });
      const p0 = pit.novo[0], longe = pit.novo.some(q => Math.hypot(q.x - p0.x, q.y - p0.y) > 400);
      if (pit.novo.length >= 4 && longe) { pit.lido = false; pit.tracos = []; pit.cur = pit.novo; pit.novo = null; pit.ultT = agora; if (PIT.falhou) { PIT.falhou = false; desenharInicio(); } }
      continue;
    }
    if (down) { if (!pit.cur) pit.cur = []; pit.cur.push({ x, y }); pit.ultT = agora; }
    else if (pit.cur) piFimTraco();
  }
  if (telaAtual === 'ajustes') piTeste();
  if (ilhaAberta) desenharIlha();
}
function piFimTraco() { if (pit.cur && pit.cur.length) pit.tracos.push(pit.cur); pit.cur = null; }
const piTracos = () => pit.cur ? pit.tracos.concat([pit.cur]) : pit.tracos;
function piLimpar() { pit.tracos = []; pit.cur = null; pit.lido = false; PIT.falhou = false; desenharInicio(); if (telaAtual === 'ajustes') piTeste(); }
function piSinais() { const e = $('#aPiOps'); if (e) e.textContent = Object.keys(pit.ops).map(k => 'op ' + k + ' (' + pit.ops[k] + 'x)').join(' · ') || '—'; }

/* =====================================================================
   ESCRITA DO POST-IT: limpeza (proporção, letras grudadas, círculo e riscos), linhas e leitura
   ===================================================================== */
if (cfg.piLeitor == null) cfg.piLeitor = 'ambos';   // Post-It: 'apple' (imagem), 'google' (traços, ML Kit) ou 'ambos'
if (cfg.piFora == null) cfg.piFora = true;          // aceitar nome que não está na lista (vai para a busca, como no microfone)
let tintaEstado = 'indisponivel';
function tintaPreparar() { nat.call('tintaPreparar').then(e => { tintaEstado = e || 'indisponivel'; mostrarTinta(); }).catch(() => {}); }
function mostrarTinta() { const el = $('#aPiGEst'); if (el) el.textContent = { pronto: 'Google pronto', baixando: 'baixando o Google…', 'sem modelo': 'Google: precisa de internet 1 vez', indisponivel: 'só Apple nesta versão' }[tintaEstado] || tintaEstado; }
if (cfg.piProp == null) cfg.piProp = 1.7;   // o Post-It mede a largura numa escala menor que a altura: estica para ficar igual ao papel
const bboxT = t => { let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity; t.forEach(p => { x0 = Math.min(x0, p.x); x1 = Math.max(x1, p.x); y0 = Math.min(y0, p.y); y1 = Math.max(y1, p.y); }); return { x0, y0, x1, y1, w: x1 - x0, h: y1 - y0, cx: (x0 + x1) / 2, cy: (y0 + y1) / 2 }; };
const comprT = t => { let L = 0; for (let i = 1; i < t.length; i++) L += Math.hypot(t[i].x - t[i - 1].x, t[i].y - t[i - 1].y); return L; };
const medianaArr = a => { if (!a.length) return 0; const b = a.slice().sort((x, y) => x - y); return b[Math.floor(b.length / 2)]; };
/* devolve { todos: traços limpos, linhas: [[traços da linha de cima], [de baixo]…], ref: altura da letra } */
/* quantas vezes o risco muda de direção de verdade num eixo (sobe↔desce ou vai↔volta); tremidinhas menores que "lim" não contam */
function viradasT(t, lim, eixo) {
  let dir = 0, ext = 0, lo = Infinity, hi = -Infinity, n = 0;
  for (const p of t) {
    const v = p[eixo];
    if (dir === 0) { lo = Math.min(lo, v); hi = Math.max(hi, v); if (v - lo > lim) { dir = 1; ext = v; } else if (hi - v > lim) { dir = -1; ext = v; } }
    else if (dir === 1) { if (v > ext) ext = v; else if (ext - v > lim) { n++; dir = -1; ext = v; } }
    else { if (v < ext) ext = v; else if (v - ext > lim) { n++; dir = 1; ext = v; } }
  }
  return n;
}
/* quanto o risco "gira" para cada lado (em graus): arco, círculo e seta giram só para um lado; S, N, M e letras emendadas giram para os dois */
function giroT(t, d) {
  const r = [t[0]]; let acc = 0;
  for (let i = 1; i < t.length; i++) { acc += Math.hypot(t[i].x - t[i - 1].x, t[i].y - t[i - 1].y); if (acc >= d) { r.push(t[i]); acc = 0; } }
  let pos = 0, neg = 0;
  for (let i = 2; i < r.length; i++) {
    const a1 = Math.atan2(r[i - 1].y - r[i - 2].y, r[i - 1].x - r[i - 2].x), a2 = Math.atan2(r[i].y - r[i - 1].y, r[i].x - r[i - 1].x);
    let da = (a2 - a1) * 180 / Math.PI; while (da > 180) da -= 360; while (da < -180) da += 360;
    if (da > 4) pos += da; else if (da < -4) neg -= da;
  }
  return Math.min(pos, neg);   // o giro do lado "contrário": perto de zero = liso
}
function escritaLimpa(lista) {
  const k = +cfg.piProp || 1;
  let tr = (lista || piTracos()).filter(t => t.length).map(t => t.map(p => ({ x: p.x * k, y: p.y })));
  if (!tr.length) return { todos: [], linhas: [], ref: 1, deco: [] };
  // 1) letras grudadas: a caneta "pulou" para longe sem o Post-It avisar que levantou → corta o traço ali
  const passos = []; tr.forEach(t => { for (let i = 1; i < t.length; i++) { const d = Math.hypot(t[i].x - t[i - 1].x, t[i].y - t[i - 1].y); if (d > 0) passos.push(d); } });
  const passo = medianaArr(passos) || 1;
  const alt0 = medianaArr(tr.map(t => bboxT(t).h).filter(h => h > 0)) || 1000;
  const pulo = Math.max(passo * 12, alt0 * 1.5);   // só um salto bem maior que uma letra (traço reto e rápido tem poucos pontos: não pode virar pontinhos)
  const cortados = [];
  tr.forEach(t => { let cur = [t[0]]; for (let i = 1; i < t.length; i++) { const d = Math.hypot(t[i].x - t[i - 1].x, t[i].y - t[i - 1].y); if (d > pulo) { cortados.push(cur); cur = [t[i]]; } else cur.push(t[i]); } cortados.push(cur); });
  tr = cortados;
  // 2) altura da letra: mediana dos traços "de verdade" (sem pontinhos)
  const bx = tr.map(bboxT), maiorH = Math.max(...bx.map(b => Math.max(b.h, b.w)));
  const ref = medianaArr(bx.map(b => b.h).filter(h => h > maiorH * 0.08)) || alt0;
  // 3) desenho que não é letra: círculo/moldura em volta da escrita ou risco comprido
  const deco = new Set();
  tr.forEach((t, i) => {
    const b = bx[i], L = comprT(t), corda = Math.hypot(t[t.length - 1].x - t[0].x, t[t.length - 1].y - t[0].y), tam = Math.max(b.w, b.h);
    if (tam < ref * 2.4) return;
    const dentro = tr.filter((u, j) => j !== i && bx[j].cx > b.x0 && bx[j].cx < b.x1 && bx[j].cy > b.y0 && bx[j].cy < b.y1).length;
    const reto = L > 0 && corda / L > 0.85;
    const volta = L > 0 && corda < 0.35 * tam && L > 2.2 * tam;   // fecha (ou quase) em volta: círculo, oval, retângulo
    if ((reto && corda > ref * 2.6) || (volta && dentro >= Math.max(2, (tr.length - 1) * 0.5)) || b.h > ref * 3.2 && dentro >= 2) { deco.add(i); return; }
    // risco comprido e "liso" (seta, curva, onda, arco de círculo aberto): muito maior que uma letra e quase não sobe e desce.
    // Letras emendadas (NNA, MM, ll) sobem e descem várias vezes; S, C, O têm o tamanho de uma letra e nem entram aqui.
    // liso = poucas viradas (seta ~1, arco ~3; NNA emendado 8+) E gira só para um lado (o S gira para os dois)
    if (tam >= ref * 2.5) {
      const chato = Math.min(b.w, b.h) < ref * 0.5;   // onda/sublinhado baixinho
      if (chato || (viradasT(t, ref * 0.4, 'x') + viradasT(t, ref * 0.4, 'y') <= 3 && giroT(t, ref * 0.3) < 60)) deco.add(i);
    }
  });
  // ponta de seta feita separada: risquinho do tamanho de uma letra colado na PONTA de um risco comprido descartado
  [...deco].forEach(i => {
    const t = tr[i]; if (Math.max(bx[i].w, bx[i].h) < ref * 2.5) return;
    const pontas = [t[0], t[t.length - 1]];
    tr.forEach((u, j) => {
      if (deco.has(j) || Math.max(bx[j].w, bx[j].h) > ref * 1.2) return;
      if (pontas.some(q => u.every(p => Math.hypot(p.x - q.x, p.y - q.y) < ref * 0.9))) deco.add(j);
    });
  });
  // pedaços que sobraram do círculo: riscos que ficam EM CIMA da borda de um círculo/arco descartado (letras ficam dentro, não na borda)
  const aneis = [...deco].map(i => bx[i]).filter(b => b.w > ref * 2 && b.h > ref * 1.5);
  if (aneis.length) {
    const A = { x0: Math.min(...aneis.map(b => b.x0)), x1: Math.max(...aneis.map(b => b.x1)), y0: Math.min(...aneis.map(b => b.y0)), y1: Math.max(...aneis.map(b => b.y1)) };
    const cx = (A.x0 + A.x1) / 2, cy = (A.y0 + A.y1) / 2, rx = Math.max(1, (A.x1 - A.x0) / 2), ry = Math.max(1, (A.y1 - A.y0) / 2);
    const tol = Math.min(0.14, ref * 0.35 / Math.min(rx, ry));
    tr.forEach((t, i) => {
      if (deco.has(i)) return;
      const naBorda = t.filter(p => Math.abs(Math.hypot((p.x - cx) / rx, (p.y - cy) / ry) - 1) < tol).length;
      if (t.length >= 3 && naBorda >= t.length * 0.8) deco.add(i);
    });
  }
  let todos = tr.filter((_, i) => !deco.has(i));
  if (!todos.length) todos = tr;
  // 4) linhas: nome em cima, sobrenome embaixo
  const bs = todos.map(bboxT), linhas = [];
  const peq = i => bs[i].h < ref * 0.45;   // pontinho, acento, traço deitado (corte do T, do H): entra na linha mais perto
  const ordem = todos.map((_, i) => i).sort((a, b) => (peq(a) - peq(b)) || (bs[a].cy - bs[b].cy));
  for (const i of ordem) {
    const b = bs[i], pequeno = peq(i);
    let melhor = null, dm = Infinity;
    for (const l of linhas) {
      const sobre = Math.min(b.y1, l.y1) - Math.max(b.y0, l.y0), d = b.cy < l.y0 ? l.y0 - b.cy : b.cy > l.y1 ? b.cy - l.y1 : 0;
      if ((pequeno ? d < ref * 0.6 : sobre > 0.35 * Math.min(b.h || 1, l.y1 - l.y0 || 1)) && d < dm) { dm = d; melhor = l; }
    }
    if (melhor) { melhor.t.push(todos[i]); if (!pequeno) { melhor.y0 = Math.min(melhor.y0, b.y0); melhor.y1 = Math.max(melhor.y1, b.y1); } }
    else linhas.push({ y0: b.y0, y1: b.y1, t: [todos[i]] });
  }
  linhas.sort((a, b) => a.y0 - b.y0);
  const boas = linhas.filter(l => l.y1 - l.y0 > ref * 0.4 || l.t.length > 1);
  return { todos, linhas: (boas.length ? boas : linhas).map(l => l.t), ref, deco: tr.filter((_, i) => deco.has(i)), brutos: tr };
}
/* desenha a escrita (branca no preto ou preta no branco), girada, recortada justinha, traço fino como no papel */
function desenharTracos(g, lista, cw, ch, ang, cor, fundo, mg, refAlt) {
  if (fundo) { g.fillStyle = fundo; g.fillRect(0, 0, cw, ch); } else g.clearRect(0, 0, cw, ch);
  const pts = lista.flat(); if (!pts.length) return;
  const c = Math.cos(ang * Math.PI / 180), s = Math.sin(ang * Math.PI / 180);
  const rot = lista.map(t => t.map(p => ({ x: p.x * c - p.y * s, y: p.x * s + p.y * c })));
  const b = bboxT(rot.flat());
  const k = Math.min((cw - 2 * mg) / Math.max(b.w, 1), (ch - 2 * mg) / Math.max(b.h, 1));
  const ox = (cw - b.w * k) / 2, oy = (ch - b.h * k) / 2;
  const ref = (refAlt || medianaArr(lista.map(t => bboxT(t).h).filter(h => h > 0)) || b.h) * k;
  g.strokeStyle = cor; g.fillStyle = cor; g.lineCap = 'round'; g.lineJoin = 'round'; g.lineWidth = Math.max(2, ref / 13);
  rot.forEach(t => {
    if (t.length === 1) { g.beginPath(); g.arc(ox + (t[0].x - b.x0) * k, oy + (t[0].y - b.y0) * k, g.lineWidth / 2, 0, 7); g.fill(); return; }
    g.beginPath(); t.forEach((p, i) => { const X = ox + (p.x - b.x0) * k, Y = oy + (p.y - b.y0) * k; i ? g.lineTo(X, Y) : g.moveTo(X, Y); }); g.stroke();
  });
}
function imagemTracos(lista, ang, refAlt) {   // imagem para o leitor: preto no branco, letra com uns 110 px de altura
  const c = Math.cos(ang * Math.PI / 180), s = Math.sin(ang * Math.PI / 180);
  const b = bboxT(lista.flat().map(p => ({ x: p.x * c - p.y * s, y: p.x * s + p.y * c })));
  const ref = refAlt || b.h || 1, k = 110 / ref;
  let w = b.w * k, h = b.h * k; const m = Math.min(1, 1600 / Math.max(w, h)); w *= m; h *= m;
  const cv = document.createElement('canvas'); cv.width = Math.round(w + 120); cv.height = Math.round(h + 120);
  desenharTracos(cv.getContext('2d'), lista, cv.width, cv.height, ang, '#000', '#fff', 60, refAlt);
  return cv.toDataURL('image/jpeg', 0.92);
}
let palavrasPi = null;
function palavrasLeitor() {
  if (!palavrasPi) { const s = new Set(); famosos.forEach(f => { s.add(f.n); f.n.split(' ').forEach(p => p.length >= 3 && s.add(p)); }); palavrasPi = [...s]; }
  return palavrasPi;
}
/* letras parecidas que o leitor troca (cirílico, números, sinais) */
const PARECIDAS = { 'а': 'a', 'в': 'b', 'е': 'e', 'к': 'k', 'м': 'm', 'н': 'h', 'о': 'o', 'р': 'p', 'с': 'c', 'т': 't', 'х': 'x', 'у': 'y', 'э': 'o', 'з': 'z', 'и': 'n', 'л': 'l', 'п': 'n', 'ш': 'w', 'ь': 'b', 'я': 'r', 'д': 'a', 'ц': 'u', 'ч': 'y', 'ю': 'o', 'і': 'i', '0': 'o', '1': 'i', '2': 'z', '3': 'e', '4': 'a', '5': 's', '6': 'g', '7': 't', '8': 'b', '9': 'g', '+': 't', '|': 'i', '!': 'i', '$': 's', '€': 'e', '@': 'a', 'ł': 'l' };
const soLetras = t => semAcento(String(t || '').toLowerCase().split('').map(ch => PARECIDAS[ch] || ch).join('')).replace(/ /g, '');
function lev(a, b) {
  const m = a.length, n = b.length; if (!m) return n; if (!n) return m;
  let p = Array.from({ length: n + 1 }, (_, j) => j);
  for (let i = 1; i <= m; i++) { const q = [i]; for (let j = 1; j <= n; j++) q[j] = Math.min(p[j] + 1, q[j - 1] + 1, p[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1)); p = q; }
  return p[n];
}
/* palpites de UMA imagem do leitor → textos, os mais seguros primeiro */
function textosDaLeitura(linhas) {
  linhas = (linhas || []).slice(0, 5).map((l, k, a) => l.slice(0, a.length > 3 ? 2 : 3));
  let combos = [{ t: [], r: 0 }];
  for (const l of linhas) { const n = []; for (const c of combos) l.forEach((x, k) => n.push({ t: c.t.concat(x), r: c.r + k })); combos = n.slice(0, 250); }
  return combos.filter(c => c.t.length).map(c => ({ texto: c.t.join(' ').replace(/\s+/g, ' ').trim(), r: c.r }));
}
/* nota de cada famoso (0 = perfeito): linha de cima com o nome, de baixo com o sobrenome (ou o contrário, com um custo pequeno) */
function custoLinha(cands, alvo) {
  if (!alvo) return 1; let m = 1;
  for (const c of cands) { if (!c.s) continue; const v = lev(c.s, alvo) / alvo.length + 0.025 * c.r; if (v < m) m = v; }
  return Math.min(1, m);
}
function notaFamoso(f, L, junto) {
  let melhor = 9;
  const vars = new Set([f.n, (f.w || '').replace(/\s*\(.*\)$/, ''), ...(f.a || [])].filter(Boolean));
  for (const v of vars) {
    const pal = semAcento(v).split(' ').filter(p => p.length > 1 && !/^(da|de|do|das|dos|e|jr)$/.test(p)).map(soLetras); if (!pal.length) continue;
    const cheio = pal.join('');
    if (cheio.length < 4) { if (custoLinha(junto, cheio) === 0 || L.some(l => custoLinha(l, cheio) === 0)) melhor = Math.min(melhor, 0.05); continue; }   // apelido curto (Ney): só se vier exato
    melhor = Math.min(melhor, custoLinha(junto, cheio));                       // tudo junto contra o nome inteiro
    if (L.length >= 2 && pal.length >= 2) {
      const prim = L[0], ult = L[L.length - 1], meio = pal.slice(1, -1).join('');
      const peso = (a, b) => a.length + b.length;
      const reto = (pal[0].length * custoLinha(prim, pal[0]) + pal[pal.length - 1].length * custoLinha(ult, pal[pal.length - 1])) / peso(pal[0], pal[pal.length - 1]);
      const invertido = (pal[0].length * custoLinha(ult, pal[0]) + pal[pal.length - 1].length * custoLinha(prim, pal[pal.length - 1])) / peso(pal[0], pal[pal.length - 1]) + 0.08;
      // nome do meio (Elis Regina Carvalho Costa): a linha de baixo pode ser o nome do meio + sobrenome
      const ultMeio = meio ? (pal[0].length * custoLinha(prim, pal[0]) + (meio.length + pal[pal.length - 1].length) * custoLinha(ult, meio + pal[pal.length - 1])) / cheio.length : 9;
      melhor = Math.min(melhor, reto, invertido, ultMeio);
    }
    if (L.length === 1 && pal.length >= 2) melhor = Math.min(melhor, custoLinha(L[0], cheio));
  }
  return melhor;
}
function escolherFamoso(L, junto) {
  const notas = famosos.map(f => [notaFamoso(f, L, junto), f]).filter(x => x[0] < 9).sort((a, b) => a[0] - b[0]);
  if (!notas.length) return { f: null, notas };
  const [n1, f1] = notas[0], seg = notas.find(x => x[1] !== f1 && semAcento(x[1].n) !== semAcento(f1.n));
  const n2 = seg ? seg[0] : 1;
  return { f: n1 <= 0.34 && n2 - n1 >= 0.1 ? f1 : null, n1, n2, notas };
}
/* lê a escrita: cada linha sozinha (e o nome inteiro), reto e um pouco inclinado; se não der, de cabeça para baixo e mais inclinado */
async function lerPostit(mostrar) {
  const E = escritaLimpa(); if (!E.todos.length) return { nome: null, cands: [] };
  const nl = E.linhas.length, etapas = [[0], [-6, 6], [180, -12, 12]], todos = [];
  const L = E.linhas.map(() => []), junto = [];
  const juntar = (lista, textos, base) => textos.forEach(c => { const s = soLetras(c.texto); if (s.length >= 2) lista.push({ s, r: c.r + base, t: c.texto }); });
  let ultimo = { f: null };
  // 1º o leitor do Google, pelos TRAÇOS (rápido; se já achar o famoso com certeza, nem chama o da Apple)
  let gTop = null, gPalpites = [];
  if (cfg.piLeitor !== 'apple') {
    try { if (tintaEstado !== 'pronto') tintaEstado = await nat.call('tintaEstado') || tintaEstado; } catch (_) {}
    if (tintaEstado === 'pronto') {
      const pts = l => l.map(t => t.map(p => [Math.round(p.x * 10) / 10, Math.round(p.y * 10) / 10]));
      const grupos = E.linhas.map(pts); if (nl > 1) grupos.push(pts(E.todos));
      let g = null; try { g = await nat.call('lerTinta', { grupos }); } catch (_) { g = null; }
      if (Array.isArray(g)) {
        const tx = c => (c || []).map((t, k) => ({ texto: String(t), r: k }));
        g.forEach((c, k) => { tx(c).forEach(x => { if (!todos.includes(x.texto)) todos.push(x.texto); }); });
        E.linhas.forEach((_, i) => juntar(L[i], tx(g[i]), 0));
        if (nl > 1) juntar(junto, tx(g[nl]), 0); else if (nl === 1) juntar(junto, tx(g[0]), 0);
        const inteiro = nl > 1 ? g[nl] : g[0];
        // palpites do nome inteiro: em 2+ linhas, junta linha por linha (o leitor do Google é feito para UMA linha; lendo tudo junto ele se confunde)
        const porLinha = nl > 1 && g.slice(0, nl).every(c => c && c[0]);
        let combos = [{ t: [], r: 0 }];
        if (porLinha) for (let i = 0; i < nl; i++) { const n = []; for (const c of combos) g[i].slice(0, 4).forEach((x, k) => n.push({ t: c.t.concat(String(x)), r: c.r + k })); combos = n.sort((a, b) => a.r - b.r).slice(0, 12); }
        gPalpites = (porLinha ? combos.map(c => c.t.join(' ')) : []).concat((inteiro || []).map(String));
        gTop = gPalpites[0] || null;
        if (mostrar) mostrar(todos);
        ultimo = escolherFamoso(L, junto);
        if (ultimo.f) return { nome: ultimo.f.n, cands: todos, nota: ultimo.n1, folga: ultimo.n2 - ultimo.n1, lido: (gTop || '?') + ' (Google)' };
      }
    }
  }
  const soGoogle = cfg.piLeitor === 'google' && gTop != null;
  for (let e = 0; e < (soGoogle ? 0 : etapas.length); e++) {
    const angs = etapas[e], imgs = [], quem = [];
    for (const a of angs) {
      E.linhas.forEach((l, i) => { imgs.push(imagemTracos(l, a, E.ref)); quem.push({ a, i }); });
      if (nl > 1 || !nl) { imgs.push(imagemTracos(E.todos, a, E.ref)); quem.push({ a, i: -1 }); }
    }
    // rede de segurança: se algum risco foi descartado, lê também COM ele (se a limpeza tiver comido uma letra, essa leitura salva o nome)
    if (e === 0 && E.deco.length && E.brutos) { imgs.push(imagemTracos(E.brutos, 0, E.ref)); quem.push({ a: 0, i: -1, bruto: true }); }
    let r = [];
    try { r = await nat.call('lerImagens', { imgs, palavras: palavrasLeitor() }); } catch (_) { r = []; }
    quem.forEach((q, k) => (r[k] || []).forEach((linhasImg, passo) => {
      const base = passo * 0.5 + (q.a === 0 ? 0 : q.a === 180 ? 0.6 : 0.3 + Math.abs(q.a) / 60) + (q.bruto ? 0.2 : 0);
      const textos = textosDaLeitura(linhasImg);
      textos.forEach(c => { if (!todos.includes(c.texto)) todos.push(c.texto); });
      if (q.i < 0) juntar(junto, textos, base);
      else juntar(L[q.a === 180 ? nl - 1 - q.i : q.i], textos, base);   // de cabeça para baixo: a linha de cima vira a de baixo
    }));
    if (mostrar) mostrar(todos);
    if (nl === 1) L[0].forEach(c => { if (!junto.includes(c)) junto.push(c); });
    ultimo = escolherFamoso(L, junto);
    if (ultimo.f) return { nome: ultimo.f.n, cands: todos, nota: ultimo.n1, folga: ultimo.n2 - ultimo.n1, lido: L.map(l => (l.slice().sort((a, b) => a.r - b.r)[0] || {}).t || '?').join(' / ') };
  }
  // fora da lista: o que o Google leu vira o nome (vai para a busca, como no microfone) — só se nenhum famoso chegou perto
  // só trava se algum famoso da lista estiver BEM perto (perto de ser aceito): aí mostra "Atualizando…" para conferir
  if (cfg.piFora && gTop && (ultimo.n1 == null || ultimo.n1 > PI_TRAVA)) {
    const alts = palpitesFora(gPalpites);
    if (alts.length) return { nome: alts[0], alts: alts.slice(1), fora: true, cands: todos, nota: ultimo.n1, lido: alts[0] + ' (Google, fora da lista)' + (alts.length > 1 ? ' — se não achar foto, tenta: ' + alts.slice(1).join(' · ') : '') };
  }
  return { nome: null, cands: todos, nota: ultimo.n1, folga: ultimo.n2 != null ? ultimo.n2 - ultimo.n1 : null, quase: ultimo.notas && ultimo.notas[0] ? ultimo.notas[0][1].n : '' };
}
const PI_TRAVA = 0.36;   // nota do famoso mais perto que ainda impede o nome de fora (aceita famoso com até 0.34)
/* os 3 primeiros palpites do Google que parecem nome (letras, 1 a 4 palavras), sem repetir */
function palpitesFora(lista) {
  const out = [], vistos = new Set();
  for (const x of lista || []) {
    const limpo = String(x).replace(/[^A-Za-zÀ-ÿ' -]/g, ' ').replace(/\s+/g, ' ').trim(), pal = limpo.split(' ').filter(Boolean), k = semAcento(limpo);
    if (limpo.replace(/ /g, '').length < 3 || pal.length < 1 || pal.length > 4 || vistos.has(k)) continue;
    vistos.add(k); out.push(maiusculas(limpo)); if (out.length >= 3) break;
  }
  return out;
}
async function postitVolume() {   // volume + na tela de início
  if (pit.lendo || !piTracos().some(t => t.length)) return;   // nada escrito: não faz nada
  pit.lendo = true; piFimTraco(); pit.lido = true; pit.novo = null;
  try {
    const r = await lerPostit();
    if (r.nome) { PIT.falhou = false; if (atual && semAcento(atual.nome) === semAcento(r.nome) && atual.pronto) desenharInicio(); else definirNome(r.nome, 'postit', r.alts); }
    else { PIT.falhou = true; desenharInicio(); }
  } finally { pit.lendo = false; }
}
function postitRevelou() { if (telaAtual !== 'fototeca' || animando) return; if (piTracos().length) { pit.tracos = []; pit.cur = null; } PIT.falhou = false; }   // rosto inteiro: a próxima escrita começa do zero
function postitIniciar() { desenharDock(); setTimeout(piAuto, 800); setTimeout(tintaPreparar, 1500); }
function postitVoltou() { if (!pit.ligado) piAuto(); else piAbrir(); }

/* janela no topo, igual à ilha dinâmica crescendo, com a escrita */
let ilhaAberta = false, ilhaT = 0;
/* janela no topo: a letra fica sempre do mesmo tamanho e a janela cresce só o necessário; a escrita começa abaixo da hora e da bateria */
const ILHA = { letra: 48, topo: 50, pe: 16, folga: 8 };
function medidaIlha() {
  const w = Math.min(W - 18, 400), cw = w - 40, E = escritaLimpa(), pts = E.todos.flat();
  if (!pts.length) return { w, cw, ch: 60, E };
  const b = bboxT(pts);
  let k = ILHA.letra / Math.max(1, E.ref);                     // tamanho da letra fixo
  if (b.w * k > cw) k = cw / Math.max(1, b.w);                // nome muito comprido: diminui só o necessário
  const maxH = H * 0.42; if (b.h * k > maxH) k = maxH / Math.max(1, b.h);
  return { w, cw, ch: Math.max(40, b.h * k + 2 * ILHA.folga), E };
}
function desenharIlha() {
  const cv = $('#ilhaCv'), w = parseFloat(cv.style.width), h = parseFloat(cv.style.height); if (!w || !h) return;
  cv.width = Math.round(w * DPR); cv.height = Math.round(h * DPR);
  const E = escritaLimpa();   // só o nome (sem círculo e sem riscos), na proporção do papel
  desenharTracos(cv.getContext('2d'), E.todos, cv.width, cv.height, 0, '#fff', null, ILHA.folga * DPR, E.ref);
}
function abrirIlha() {
  if (ilhaAberta) return; ilhaAberta = true; clearTimeout(ilhaT);
  const m = medidaIlha(), il = $('#ilha'), h = Math.round(ILHA.topo + m.ch + ILHA.pe);
  il.style.transition = 'none'; il.className = 'on';
  Object.assign(il.style, { width: '124px', height: '36px', borderRadius: '18px' });
  Object.assign($('#ilhaCv').style, { width: m.cw + 'px', height: m.ch + 'px', marginBottom: ILHA.pe + 'px' }); desenharIlha();
  il.getBoundingClientRect();
  il.style.transition = 'width .42s cubic-bezier(.2,1.25,.35,1), height .42s cubic-bezier(.2,1.25,.35,1), border-radius .42s';
  Object.assign(il.style, { width: m.w + 'px', height: h + 'px', borderRadius: '42px' });
  il.classList.add('grande');
}
function fecharIlha() {
  if (!ilhaAberta) return; ilhaAberta = false;
  const il = $('#ilha'); il.classList.remove('grande');
  il.style.transition = 'width .3s cubic-bezier(.4,0,.2,1), height .3s cubic-bezier(.4,0,.2,1), border-radius .3s';
  Object.assign(il.style, { width: '124px', height: '36px', borderRadius: '18px' });
  ilhaT = setTimeout(() => { il.className = ''; }, 300);
}
(function () {   // segurar o ícone do Instagram (só na 1ª página)
  const el = $('#inicio'); let t = 0, x0 = 0, y0 = 0;
  el.addEventListener('touchstart', e => {
    if (e.touches.length !== 1 || $('#iniPags').style.transform.includes('-')) return;
    const p = e.touches[0], q = noPalco(p); x0 = p.clientX; y0 = p.clientY;
    if (Math.abs(q.x - PI.insta.x) < 0.085 && Math.abs(q.y - PI.insta.y) < 0.045) { clearTimeout(t); t = setTimeout(abrirIlha, 160); }
  }, { passive: true });
  el.addEventListener('touchmove', e => { const p = e.touches[0]; if (!ilhaAberta && Math.hypot(p.clientX - x0, p.clientY - y0) > 10) clearTimeout(t); }, { passive: true });
  const fim = () => { clearTimeout(t); fecharIlha(); };
  el.addEventListener('touchend', fim, { passive: true }); el.addEventListener('touchcancel', fim, { passive: true });
})();

/* bateria do Post-It no ícone do Telefone (5 = 50%, 10 = 100%) */
function desenharDock() {
  const c = $('#cvDock'); if (!c || !pal.w) return;
  const cw = Math.round(pal.w * DPR), ch = Math.round(pal.w * 376 / 1184 * DPR);
  if (c.width !== cw || c.height !== ch) { c.width = cw; c.height = ch; }
  const g = c.getContext('2d'); g.clearRect(0, 0, cw, ch);
  if (!pit.ligado || pit.bat == null) return;
  const n = String(Math.max(1, Math.min(10, Math.floor(pit.bat / 10))));
  const cx = 282 / 1184 * cw, cy = 83 / 376 * ch, r = 37 / 376 * ch;
  g.font = '500 ' + (r * 1.15) + 'px -apple-system, system-ui';
  const tw = g.measureText(n).width, meia = Math.max(0, tw / 2 + r * 0.42 - r);
  g.fillStyle = '#ff3b30'; g.beginPath();
  g.moveTo(cx - meia, cy - r); g.lineTo(cx + meia, cy - r); g.arc(cx + meia, cy, r, -Math.PI / 2, Math.PI / 2); g.lineTo(cx - meia, cy + r); g.arc(cx - meia, cy, r, Math.PI / 2, Math.PI * 1.5); g.fill();
  g.fillStyle = '#fff'; g.textAlign = 'center'; g.textBaseline = 'middle'; g.fillText(n, cx, cy + r * 0.04);
}

/* menu: Post-It */
function piTeste() {
  const cv = $('#aPiCv'); if (!cv) return; const r = cv.getBoundingClientRect(); if (!r.width) return;
  cv.width = Math.round(r.width * DPR); cv.height = Math.round(r.height * DPR);
  const E = escritaLimpa();
  desenharTracos(cv.getContext('2d'), E.todos, cv.width, cv.height, 0, '#fff', '#000', 12 * DPR, E.ref);
  const n = $('#aPiN'); if (n) n.textContent = E.linhas.length + (E.linhas.length === 1 ? ' linha' : ' linhas') + (E.deco.length ? ' · ' + E.deco.length + ' desenho ignorado' : '');
}
function encherPostit() {
  $('#aPiLeitor').value = cfg.piLeitor; $('#aPiFora').checked = !!cfg.piFora; $('#aGuardarNovos').checked = cfg.guardarNovos !== false; mostrarTinta();
  $('#aPiProp').value = String(cfg.piProp); $('#aPi').checked = cfg.pi !== false; $('#aPiOp').value = cfg.piOpLimpa == null ? '' : String(cfg.piOpLimpa);
  piEstado(pit.ligado ? 'conectado ✓ ' + (pit.dev && pit.dev.name || '') : (guarda.get('padName', '') ? 'desconectado' : 'não conectado'));
  piSinais(); setTimeout(piTeste, 50);
}
$('#aPi').addEventListener('change', e => { cfg.pi = e.target.checked; salvar(); if (cfg.pi) piAuto(); });
$('#aPiCon').addEventListener('click', piConectar);
$('#aPiLeitor').addEventListener('change', e => { cfg.piLeitor = e.target.value; salvar(); tintaPreparar(); });
$('#aPiFora').addEventListener('change', e => { cfg.piFora = e.target.checked; salvar(); });
$('#aGuardarNovos').addEventListener('change', e => { cfg.guardarNovos = e.target.checked; salvar(); });
$('#aPiProp').addEventListener('change', e => { const v = parseFloat(String(e.target.value).replace(',', '.')); if (v >= 0.5 && v <= 3) { cfg.piProp = v; salvar(); piTeste(); } else e.target.value = String(cfg.piProp); });
$('#aPiLimpa').addEventListener('click', () => { piLimpar(); $('#aPiRes').textContent = '—'; $('#aPiCands').textContent = ''; });
$('#aPiOp').addEventListener('change', e => { const v = e.target.value.trim(); cfg.piOpLimpa = v === '' ? null : +v; salvar(); });
$('#aPiLer').addEventListener('click', async () => {
  if (!piTracos().length) { $('#aPiRes').textContent = 'nada escrito'; return; }
  $('#aPiRes').textContent = 'lendo…'; const t0 = performance.now();
  const r = await lerPostit(c => { $('#aPiCands').textContent = c.join(' · '); });
  const nota = r.nota != null ? ' · nota ' + r.nota.toFixed(2) + (r.folga != null ? ', folga ' + r.folga.toFixed(2) : '') : '';
  $('#aPiRes').textContent = (r.nome ? r.nome + ' ✓ (leu "' + r.lido + '")' : 'não leu (mostraria "Atualizando…")' + (r.quase ? ' — mais perto: ' + r.quase : '')) + nota + ' · ' + ((performance.now() - t0) / 1000).toFixed(1) + ' s';
  $('#aPiCands').textContent = r.cands.join(' · ') || '(nenhum texto)';
});

/* =====================================================================
   INÍCIO
   ===================================================================== */
/* força o iPhone a redesenhar o vidro da base e do Buscar (na abertura às vezes fica escuro até tocar na tela) */
function acordarVidros() {
  const vs = Array.from(document.querySelectorAll('#inicio .vidro'));
  const f = () => {
    vs.forEach(v => { v.style.webkitBackdropFilter = 'none'; v.style.backdropFilter = 'none'; v.style.transform = 'translateZ(0)'; void v.offsetWidth; });
    requestAnimationFrame(() => vs.forEach(v => { v.style.webkitBackdropFilter = ''; v.style.backdropFilter = ''; v.style.transform = ''; }));
  };
  requestAnimationFrame(f); [150, 400, 800, 1500].forEach(t => setTimeout(f, t));
}
window.addEventListener('resize', () => { ajustarTamanho(); enviarGaleria(); desenharInicio(); desenharDock(); });
async function testarNativo() {
  if (!nat.tem) return;
  try { await nat.call('galeriaEstado'); nativo = true; document.documentElement.classList.add('galNat'); enviarGaleria(true); if (telaAtual) mostrar(telaAtual); } catch (_) { nativo = false; }
}
function iniciar() {
  testarNativo();
  ajustarTamanho(); aplicarTema(); desenharInicio();
  zoom = +cfg.n0 || 3;
  mostrar(cfg.abrir === 'inicio' && temInicio() ? 'inicio' : 'fototeca');
  mostrarAtual(); acordarVidros();
  carregarFotos().then(async () => { if (atual) { await prepararMosaico(); if (atual) pontos(3, atual.tipo === 'rosto'); } });
  iniciarInject(); postitIniciar(); setTimeout(limparPessoais, 2000);
  setTimeout(() => { iniciado = true; }, 1500);   // abrir o app é você, não o público
}
iniciar();
