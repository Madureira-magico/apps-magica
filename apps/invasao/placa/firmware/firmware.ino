/*
  INVASÃO PALCO — programa da placa ESP32-WROOM-32U (antena externa)
  ------------------------------------------------------------------
  - Cria a rede de controle (CLARO_WIFI / INVASAO01) em 192.168.4.1, SEM portal cativo
    (não tem servidor de DNS, então o iPhone não abre a janela "Rede Wi-Fi Cativa").
  - Fala a mesma "língua" do EXPLODE SYSTEM, então o app Invasão funciona igual:
      /api/setword?word=...   /api/start   /api/stop   /api/status   /api/wifi_scan   /api/gpio20
  - Espalha várias redes com o nome da carta/palavra, na potência máxima.
  - Página do Invasão dentro da placa (tela bloqueada, senha, Wi-Fi falso, menu): http://192.168.4.1
  - Página simples de controle: http://192.168.4.1/controle
  - Atualização pelo Wi-Fi: http://192.168.4.1/atualizar
*/
#include <WiFi.h>
#include <WebServer.h>
#include <Preferences.h>
#include <Update.h>
#include "esp_wifi.h"
#include "esp_timer.h"
#include "pagina.h"

// ---------- ajustes fixos ----------
static const char* REDE_NOME  = "CLARO_WIFI";
static const char* REDE_SENHA = "INVASAO01";
static const uint8_t CANAL = 6;
static const int MAX_REDES = 40;

WebServer servidor(80);
Preferences prefs;

String palavra = "";        // carta ou palavra que está no ar
bool transmitindo = false;  // espalhando as redes agora?
int quantas = 20;           // quantas redes com a carta ficam no ar ao mesmo tempo
int intervalo = 1000;       // de quanto em quanto tempo (ms) surge uma rede nova (0 = não cria novas)
int limite = 0;             // total de redes que podem surgir (0 = sem limite)
int inicio = 1;             // quantas redes aparecem de uma vez ao começar (1 = vai crescendo de uma em uma)
int potencia = 84;          // 84 = máximo (21 dBm, em passos de 0,25 dBm)

// cada rede com a carta: nome (com pequenas diferenças invisíveis) e endereço próprio
struct Rede { uint8_t ssid[32]; uint8_t tam; uint8_t mac[6]; };
Rede redes[MAX_REDES];
int nRedes = 0;
uint16_t seqNum = 0;
// envio das redes: uma de cada vez, espaçadas (a fila do rádio é pequena; mandar tudo grudado faz a placa descartar)
int proxEnvio = 0;              // próxima rede da fila a anunciar
unsigned long proxEnvioUs = 0;  // quando mandar o próximo anúncio
uint8_t tentativas = 0;         // tentativas do anúncio atual (fila cheia: espera e tenta de novo, como o ESP32 Marauder)
uint32_t envOk = 0, envFalha = 0, envOkSeg = 0, envFalhaSeg = 0;
unsigned long envJanela = 0;
unsigned long inicioTx = 0;

// ---------- montar as redes ----------
// Para o celular mostrar várias redes com o "mesmo" nome, cada uma ganha no fim uma
// combinação diferente de espaço comum e espaço invisível (não aparecem na tela).
static int cortarUtf8(const String& s, int limite) {
  int n = s.length();
  if (n <= limite) return n;
  n = limite;
  while (n > 0 && (((uint8_t)s[n]) & 0xC0) == 0x80) n--;   // não corta no meio de uma letra
  return n;
}

// variação número k -> final invisível diferente (numeração "bijetiva" em base 5, nunca repete):
// k=0 é a palavra pura; depois espaço, espaços invisíveis (zero-width) e combinações deles.
static const char* INV[5] = {" ", "\xE2\x80\x8B", "\xE2\x80\x8C", "\xE2\x80\x8D", "\xE2\x81\xA0"};
static const uint8_t INVT[5] = {1, 3, 3, 3, 3};

uint32_t proxVariante = 0;   // próxima variação a criar
uint32_t criadas = 0;        // quantas redes já surgiram desde que começou a transmitir
int velho = 0;               // posição da rede mais antiga (quando o círculo está cheio)
unsigned long ultimaNova = 0;

void novoMac(Rede& r) {
  // endereço inventado (do tipo "local"), diferente para cada rede
  uint32_t a = esp_random(), b = esp_random();
  r.mac[0] = 0x02 | ((a & 0x3F) << 2);
  r.mac[1] = a >> 8; r.mac[2] = a >> 16; r.mac[3] = a >> 24; r.mac[4] = b; r.mac[5] = b >> 8;
}

bool montarVariante(uint32_t k, Rede& r) {
  int base = cortarUtf8(palavra, 32);
  if (base == 0) return false;
  memcpy(r.ssid, palavra.c_str(), base);
  int p = base;
  uint32_t n = k;
  while (n > 0) {
    n--;
    int d = n % 5;
    n /= 5;
    if (p + INVT[d] > 32) return false;
    memcpy(r.ssid + p, INV[d], INVT[d]);
    p += INVT[d];
  }
  r.tam = p;
  novoMac(r);
  return true;
}

// acrescenta uma rede nova; com o círculo cheio, a nova entra no lugar da mais antiga
void adicionarRede() {
  Rede r;
  if (!montarVariante(proxVariante, r)) {   // acabaram as variações que cabem no nome: recomeça
    proxVariante = 0;
    if (!montarVariante(proxVariante, r)) return;
  }
  proxVariante++;
  int ativas = constrain(quantas, 1, MAX_REDES);
  if (nRedes < ativas) {
    redes[nRedes++] = r;
  } else {
    redes[velho] = r;
    velho = (velho + 1) % nRedes;
  }
  criadas++;
  ultimaNova = millis();
}

// começa do zero com a palavra atual: liga "inicio" redes de uma vez (as outras vão surgindo depois)
void montarRedes() {
  nRedes = 0; velho = 0; proxVariante = 0; criadas = 0;
  if (cortarUtf8(palavra, 32) == 0) return;
  int ativas = constrain(quantas, 1, MAX_REDES);
  int primeiras = constrain(inicio, 1, ativas);
  for (int k = 0; k < primeiras; k++) adicionarRede();
}

// ---------- quadro de anúncio (beacon) de uma rede com senha WPA2 ----------
esp_err_t enviarRede(const Rede& r) {
  uint8_t q[128];
  int i = 0;
  q[i++] = 0x80; q[i++] = 0x00;                       // tipo: beacon
  q[i++] = 0x00; q[i++] = 0x00;                       // duração
  for (int k = 0; k < 6; k++) q[i++] = 0xFF;          // para todos
  memcpy(q + i, r.mac, 6); i += 6;                    // origem
  memcpy(q + i, r.mac, 6); i += 6;                    // rede (BSSID)
  q[i++] = 0x00; q[i++] = 0x00;                       // sequência (o Wi-Fi preenche)
  uint64_t t = esp_timer_get_time();
  memcpy(q + i, &t, 8); i += 8;                       // relógio
  q[i++] = 0x64; q[i++] = 0x00;                       // intervalo 100 TU
  q[i++] = 0x31; q[i++] = 0x04;                       // ESS + privacidade + preâmbulo curto
  q[i++] = 0x00; q[i++] = r.tam; memcpy(q + i, r.ssid, r.tam); i += r.tam;      // nome
  const uint8_t taxas[] = {0x01, 0x08, 0x82, 0x84, 0x8B, 0x96, 0x24, 0x30, 0x48, 0x6C};
  memcpy(q + i, taxas, sizeof(taxas)); i += sizeof(taxas);
  q[i++] = 0x03; q[i++] = 0x01; q[i++] = CANAL;       // canal
  const uint8_t rsn[] = {0x30, 0x14, 0x01, 0x00, 0x00, 0x0F, 0xAC, 0x04, 0x01, 0x00, 0x00, 0x0F, 0xAC, 0x04,
                         0x01, 0x00, 0x00, 0x0F, 0xAC, 0x02, 0x0C, 0x00};   // WPA2 (aparece o cadeado)
  memcpy(q + i, rsn, sizeof(rsn)); i += sizeof(rsn);
  return esp_wifi_80211_tx(WIFI_IF_AP, q, i, true);
}

// ---------- guardar ajustes ----------
void salvar() {
  prefs.putString("palavra", palavra);
  prefs.putInt("quantas", quantas);
  prefs.putInt("potencia", potencia);
  prefs.putInt("intervalo", intervalo);
  prefs.putInt("limite", limite);
  prefs.putInt("inicio", inicio);
}

void aplicarPotencia() {
  if (potencia < 8) potencia = 8;
  if (potencia > 84) potencia = 84;
  esp_wifi_set_max_tx_power(potencia);
}

// ---------- respostas ----------
String jsonTexto(const String& s) {
  String o = "\"";
  for (size_t k = 0; k < s.length(); k++) {
    char c = s[k];
    if (c == '"' || c == '\\') { o += '\\'; o += c; }
    else if ((uint8_t)c < 0x20) { char b[8]; snprintf(b, sizeof(b), "\\u%04x", (uint8_t)c); o += b; }
    else o += c;
  }
  return o + "\"";
}

void cabecalhos() {
  servidor.sendHeader("Access-Control-Allow-Origin", "*");
  servidor.sendHeader("Cache-Control", "no-store");
}

void responderJson(const String& j, int cod = 200) {
  cabecalhos();
  servidor.send(cod, "application/json; charset=utf-8", j);
}

String statusJson() {
  String j = "{\"ok\":true,\"device\":\"invasao-palco\",\"version\":\"" VERSAO_PLACA "\"";
  j += ",\"word\":" + jsonTexto(palavra);
  j += ",\"transmitting\":" + String(transmitindo ? "true" : "false");
  j += ",\"count\":" + String(quantas);
  j += ",\"networks_on_air\":" + String(transmitindo ? nRedes : 0);
  j += ",\"interval\":" + String(intervalo) + ",\"limit\":" + String(limite) + ",\"created\":" + String(criadas) + ",\"start\":" + String(inicio);
  j += ",\"power\":" + String(potencia);
  j += ",\"clients\":" + String(WiFi.softAPgetStationNum());
  j += ",\"tx_per_sec\":" + String(envOkSeg) + ",\"tx_fail_per_sec\":" + String(envFalhaSeg);
  j += ",\"battery_present\":false,\"uptime\":" + String(millis() / 1000) + "}";
  return j;
}

void enviarArquivo(const uint8_t* dados, size_t tam, const char* tipo, bool guardar) {
  servidor.sendHeader("Content-Encoding", "gzip");
  servidor.sendHeader("Cache-Control", guardar ? "max-age=86400" : "no-cache");
  servidor.send_P(200, tipo, (const char*)dados, tam);
}

void comecar() {
  if (palavra.length() == 0) return;
  montarRedes();
  transmitindo = true;
  inicioTx = millis();
}

// ---------- páginas simples ----------
const char PAG_CONTROLE[] PROGMEM = R"HTML(<!DOCTYPE html><html lang="pt-BR"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Controle</title>
<style>body{margin:0;background:#000;color:#fff;font-family:-apple-system,system-ui,sans-serif;padding:20px}
h1{font-size:22px;margin:0 0 4px}p{color:#999;margin:0 0 18px;font-size:14px}
.c{background:#1c1c1e;border-radius:14px;padding:14px;margin-bottom:14px}
input{width:100%;box-sizing:border-box;font-size:18px;padding:10px;border-radius:10px;border:0;background:#2c2c2e;color:#fff}
button{width:100%;font-size:17px;padding:12px;border:0;border-radius:12px;margin-top:10px;background:#0a84ff;color:#fff}
button.v{background:#ff453a}label{display:block;color:#aaa;font-size:14px;margin:10px 0 4px}
#st{font-size:15px;line-height:1.5}a{color:#0a84ff}</style></head><body>
<h1>Invasão Palco</h1><p>Controle de reserva da placa</p>
<div class="c" id="st">Carregando…</div>
<div class="c"><label>Carta ou palavra</label><input id="w" autocomplete="off" autocorrect="off">
<button onclick="enviar()">Enviar e transmitir</button><button class="v" onclick="ir('/api/stop')">Parar</button></div>
<div class="c"><label>Começar com quantas redes de uma vez (1 = vai crescendo de uma em uma)</label><input id="ini" type="number" min="1" max="40">
<label>Quantas redes no ar ao mesmo tempo (1 a 40)</label><input id="q" type="number" min="1" max="40">
<label>Uma rede nova a cada… (segundos; 0 = não cria novas)</label><input id="iv" type="number" min="0" step="0.1">
<label>Limite total de redes que surgem (0 = sem limite)</label><input id="li" type="number" min="0">
<label>Potência (8 a 84; 84 = máximo)</label><input id="p" type="number" min="8" max="84">
<button onclick="salvarTudo()">Salvar</button><p id="sv" style="margin:8px 0 0;font-size:13px">Cada número é salvo sozinho assim que você digita.</p></div>
<div class="c"><a href="/">Abrir a página falsa (Wi-Fi do iPhone)</a><br><br><a href="/atualizar">Atualizar o programa da placa</a></div>
<script>
const $=i=>document.getElementById(i);
async function ir(u){try{await fetch(u,{cache:'no-store'})}catch(e){}ver()}
async function enviar(){if(!w.value.trim())return;await fetch('/api/setword?word='+encodeURIComponent(w.value.trim()));ir('/api/start')}
const CAMPO={ini:['start',x=>x||1],q:['count',x=>x||1],iv:['interval',x=>Math.round(parseFloat(String(x).replace(',','.')||0)*1000)],li:['limit',x=>x||0],p:['power',x=>x||84]};
const mexido={},tmr={};
async function guardar(id){const c=CAMPO[id],v=$(id).value;if(v==='')return;
try{await fetch('/api/config?'+c[0]+'='+encodeURIComponent(c[1](v)),{cache:'no-store'});$('sv').textContent='Salvo ✓';delete mexido[id]}catch(e){$('sv').textContent='Não consegui salvar, tente de novo'}}
async function salvarTudo(){for(const id in CAMPO){mexido[id]=1;await guardar(id)}ver()}
for(const id in CAMPO){const e=$(id);
e.addEventListener('input',()=>{mexido[id]=1;$('sv').textContent='Salvando…';clearTimeout(tmr[id]);tmr[id]=setTimeout(()=>guardar(id),800)});
e.addEventListener('change',()=>{clearTimeout(tmr[id]);mexido[id]=1;guardar(id)});}
function por(id,v){if(document.activeElement!==$(id)&&!mexido[id])$(id).value=v}
async function ver(){try{const d=await(await fetch('/api/status',{cache:'no-store'})).json();
$('st').innerHTML='No ar: <b></b><br>'+(d.transmitting?'🟢 Transmitindo · '+d.networks_on_air+' no ar · já surgiram '+d.created:'⚪️ Parado')+'<br>Anúncios: '+(d.tx_per_sec||0)+' por segundo · falhas: '+(d.tx_fail_per_sec||0)+'<br>Celulares conectados: '+d.clients+'<br>Versão '+d.version;
$('st').querySelector('b').textContent=d.word||'—';por('q',d.count);por('p',d.power);por('iv',d.interval/1000);por('li',d.limit);por('ini',d.start)}catch(e){$('st').textContent='Sem resposta'}}
ver();setInterval(ver,3000);
</script></body></html>)HTML";

const char PAG_ATUALIZAR[] PROGMEM = R"HTML(<!DOCTYPE html><html lang="pt-BR"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Atualizar</title>
<style>body{margin:0;background:#000;color:#fff;font-family:-apple-system,system-ui,sans-serif;padding:20px}
.c{background:#1c1c1e;border-radius:14px;padding:14px}button{width:100%;font-size:17px;padding:12px;border:0;border-radius:12px;margin-top:14px;background:#0a84ff;color:#fff}
p{color:#aaa;font-size:14px}</style></head><body>
<h2>Atualizar a placa</h2><p>Escolha o arquivo <b>invasao-palco-atualizacao.bin</b> baixado da página apps-magica. Não desligue a placa durante a atualização.</p>
<div class="c"><input type="file" id="f" accept=".bin"><button onclick="mandar()">Atualizar</button><p id="m"></p></div>
<script>
function mandar(){const a=document.getElementById('f').files[0];if(!a)return;const m=document.getElementById('m');
const x=new XMLHttpRequest();x.open('POST','/atualizar');x.upload.onprogress=e=>{m.textContent='Enviando… '+Math.round(e.loaded*100/e.total)+'%'};
x.onload=()=>{m.textContent=x.responseText};x.onerror=()=>{m.textContent='Falhou. Tente de novo.'};
const d=new FormData();d.append('f',a);x.send(d);m.textContent='Enviando…'}
</script></body></html>)HTML";

// ---------- rotas ----------
void rotas() {
  servidor.on("/", HTTP_GET, []() { enviarArquivo(PAG_INDEX, PAG_INDEX_TAM, PAG_INDEX_TIPO, false); });
  servidor.on("/index.html", HTTP_GET, []() { enviarArquivo(PAG_INDEX, PAG_INDEX_TAM, PAG_INDEX_TIPO, false); });
  servidor.on("/ini/papel.jpg", HTTP_GET, []() { enviarArquivo(PAG_PAPEL, PAG_PAPEL_TAM, PAG_PAPEL_TIPO, true); });
  servidor.on("/icone.png", HTTP_GET, []() { enviarArquivo(PAG_ICONE, PAG_ICONE_TAM, PAG_ICONE_TIPO, true); });
  servidor.on("/apple-touch-icon.png", HTTP_GET, []() { enviarArquivo(PAG_ICONE, PAG_ICONE_TAM, PAG_ICONE_TIPO, true); });
  // tela falsa de Android (Samsung); o celular Android é mandado para cá sozinho
  servidor.on("/android", HTTP_GET, []() { enviarArquivo(PAG_ANDROID, PAG_ANDROID_TAM, PAG_ANDROID_TIPO, false); });
  servidor.on("/android/papel.jpg", HTTP_GET, []() { enviarArquivo(PAG_APAPEL, PAG_APAPEL_TAM, PAG_APAPEL_TIPO, true); });
  servidor.on("/controle", HTTP_GET, []() { cabecalhos(); servidor.send_P(200, "text/html; charset=utf-8", PAG_CONTROLE); });

  servidor.on("/api/status", HTTP_GET, []() { responderJson(statusJson()); });

  servidor.on("/api/setword", HTTP_GET, []() {
    String w = servidor.arg("word");
    w.trim();
    if (w.length() == 0) { responderJson("{\"ok\":false,\"error\":\"vazio\"}", 400); return; }
    palavra = w.substring(0, cortarUtf8(w, 32));
    salvar();
    if (transmitindo) montarRedes();   // já no ar: troca na hora
    responderJson("{\"ok\":true,\"word\":" + jsonTexto(palavra) + "}");
  });

  servidor.on("/api/start", HTTP_GET, []() {
    comecar();
    responderJson(statusJson());
  });

  servidor.on("/api/stop", HTTP_GET, []() {
    transmitindo = false;
    responderJson(statusJson());
  });

  servidor.on("/api/config", HTTP_GET, []() {
    if (servidor.hasArg("count")) { quantas = constrain(servidor.arg("count").toInt(), 1, MAX_REDES); if (transmitindo) montarRedes(); }
    if (servidor.hasArg("interval")) intervalo = constrain(servidor.arg("interval").toInt(), 0, 600000);
    if (servidor.hasArg("start")) inicio = constrain(servidor.arg("start").toInt(), 1, MAX_REDES);
    if (servidor.hasArg("limit")) limite = constrain(servidor.arg("limit").toInt(), 0, 100000);
    if (servidor.hasArg("power")) { potencia = servidor.arg("power").toInt(); aplicarPotencia(); }
    salvar();
    responderJson(statusJson());
  });

  // a luz do EXPLODE: esta placa não tem luz própria, só responde que está tudo certo
  servidor.on("/api/gpio20", HTTP_GET, []() { responderJson("{\"ok\":true}"); });

  // redes de verdade do lugar (para a tela de Wi-Fi falsa)
  servidor.on("/api/wifi_scan", HTTP_GET, []() {
    bool estava = transmitindo;
    transmitindo = false;              // pausa as redes da carta durante a procura
    int n = WiFi.scanNetworks(false, false, false, 120);
    String j = "{\"ok\":true,\"networks\":[";
    for (int k = 0; k < n && k < 40; k++) {
      if (k) j += ",";
      j += "{\"ssid\":" + jsonTexto(WiFi.SSID(k)) + ",\"rssi\":" + String(WiFi.RSSI(k)) +
           ",\"enc_type\":" + String((int)WiFi.encryptionType(k)) + ",\"channel\":" + String(WiFi.channel(k)) + "}";
    }
    j += "]}";
    WiFi.scanDelete();
    transmitindo = estava;
    responderJson(j);
  });

  servidor.on("/atualizar", HTTP_GET, []() { cabecalhos(); servidor.send_P(200, "text/html; charset=utf-8", PAG_ATUALIZAR); });
  servidor.on("/atualizar", HTTP_POST,
    []() {
      bool ok = !Update.hasError();
      cabecalhos();
      servidor.send(200, "text/plain; charset=utf-8", ok ? "Pronto! A placa vai reiniciar." : "Falhou. A placa continua com o programa antigo.");
      if (ok) { delay(800); ESP.restart(); }
    },
    []() {
      HTTPUpload& u = servidor.upload();
      if (u.status == UPLOAD_FILE_START) { transmitindo = false; Update.begin(UPDATE_SIZE_UNKNOWN); }
      else if (u.status == UPLOAD_FILE_WRITE) { Update.write(u.buf, u.currentSize); }
      else if (u.status == UPLOAD_FILE_END) { Update.end(true); }
    });

  servidor.onNotFound([]() {
    cabecalhos();
    servidor.send(404, "text/plain", "nao encontrado");
  });
}

void setup() {
  Serial.begin(115200);
  prefs.begin("invasao", false);
  palavra = prefs.getString("palavra", "");
  quantas = prefs.getInt("quantas", 20);
  intervalo = prefs.getInt("intervalo", 1000);
  limite = prefs.getInt("limite", 0);
  inicio = prefs.getInt("inicio", 1);
  potencia = prefs.getInt("potencia", 84);
  transmitindo = false;   // ao ligar, nunca começa transmitindo (a carta antiga não aparece antes da hora)

  WiFi.persistent(false);
  WiFi.mode(WIFI_AP_STA);
  WiFi.softAPConfig(IPAddress(192, 168, 4, 1), IPAddress(192, 168, 4, 1), IPAddress(255, 255, 255, 0));
  WiFi.softAP(REDE_NOME, REDE_SENHA, CANAL, 0, 4);
  WiFi.setSleep(false);
  aplicarPotencia();

  rotas();
  servidor.begin();
  Serial.println("Invasao Palco " VERSAO_PLACA " pronto em 192.168.4.1");
}

void loop() {
  servidor.handleClient();
  if (transmitindo && nRedes > 0) {
    unsigned long agora = millis();
    // enquanto estiver transmitindo, vai surgindo rede nova (o celular guarda as que já viu, e a lista cresce)
    if (intervalo > 0 && (limite == 0 || criadas < (uint32_t)limite) && agora - ultimaNova >= (unsigned long)intervalo) adicionarRede();
    // cada rede é anunciada até 20 vezes por segundo, no total no máximo 400 anúncios por segundo
    // (a placa aguenta uns 900; o resto fica livre para a CLARO_WIFI e para quem está conectado)
    unsigned long us = micros();
    if ((long)(us - proxEnvioUs) >= 0) {
      if (proxEnvio >= nRedes) proxEnvio = 0;
      esp_err_t r = enviarRede(redes[proxEnvio]);
      unsigned long passo = max(2500UL, 1000000UL / (unsigned long)(nRedes * 20));
      if (r == ESP_OK) {
        envOk++; tentativas = 0; proxEnvio++;
        proxEnvioUs = us + passo;
      } else if (++tentativas < 3) {
        proxEnvioUs = us + 4000;              // fila cheia: espera 4 ms e manda o mesmo de novo
      } else {
        envFalha++; tentativas = 0; proxEnvio++;
        proxEnvioUs = us + passo;
      }
    }
  }
  if (millis() - envJanela >= 1000) {         // contador para a página de controle
    envJanela = millis();
    envOkSeg = envOk; envFalhaSeg = envFalha; envOk = 0; envFalha = 0;
  }
  delay(1);
}
