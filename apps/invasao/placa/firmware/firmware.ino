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
int quantas = 20;           // quantas redes com a carta (cópias)
int potencia = 84;          // 84 = máximo (21 dBm, em passos de 0,25 dBm)

// cada rede com a carta: nome (com pequenas diferenças invisíveis) e endereço próprio
struct Rede { uint8_t ssid[32]; uint8_t tam; uint8_t mac[6]; };
Rede redes[MAX_REDES];
int nRedes = 0;
uint16_t seqNum = 0;
unsigned long ultimoEnvio = 0;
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

void montarRedes() {
  nRedes = 0;
  int base = cortarUtf8(palavra, 32);
  if (base == 0) return;
  const uint8_t ESP_ = ' ';
  const uint8_t ZW[3] = {0xE2, 0x80, 0x8B};   // espaço invisível (zero-width space)
  int sobra = 32 - base;
  // gera sufixos em ordem: "", " ", ZW, "  ", " ZW", "ZW ", "ZWZW", ...
  for (int comp = 0; comp <= 10 && nRedes < quantas && nRedes < MAX_REDES; comp++) {
    uint32_t total = 1UL << comp;
    for (uint32_t m = 0; m < total && nRedes < quantas && nRedes < MAX_REDES; m++) {
      int bytes = 0;
      for (int i = 0; i < comp; i++) bytes += ((m >> i) & 1) ? 3 : 1;
      if (bytes > sobra) continue;
      Rede& r = redes[nRedes];
      memcpy(r.ssid, palavra.c_str(), base);
      int p = base;
      for (int i = comp - 1; i >= 0; i--) {
        if ((m >> i) & 1) { memcpy(r.ssid + p, ZW, 3); p += 3; } else { r.ssid[p++] = ESP_; }
      }
      r.tam = p;
      // endereço inventado (do tipo "local"), novo a cada carta
      uint32_t a = esp_random(), b = esp_random();
      r.mac[0] = 0x02 | ((a & 0x3F) << 2);
      r.mac[1] = a >> 8; r.mac[2] = a >> 16; r.mac[3] = a >> 24; r.mac[4] = b; r.mac[5] = b >> 8;
      nRedes++;
    }
    if (comp > 0 && (uint32_t)sobra < (uint32_t)comp) break;
  }
}

// ---------- quadro de anúncio (beacon) de uma rede com senha WPA2 ----------
void enviarRede(const Rede& r) {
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
  esp_wifi_80211_tx(WIFI_IF_AP, q, i, true);
}

// ---------- guardar ajustes ----------
void salvar() {
  prefs.putString("palavra", palavra);
  prefs.putInt("quantas", quantas);
  prefs.putInt("potencia", potencia);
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
  j += ",\"power\":" + String(potencia);
  j += ",\"clients\":" + String(WiFi.softAPgetStationNum());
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
<div class="c"><label>Quantas redes com a carta (1 a 40)</label><input id="q" type="number" min="1" max="40">
<label>Potência (8 a 84; 84 = máximo)</label><input id="p" type="number" min="8" max="84">
<button onclick="ir('/api/config?count='+q.value+'&power='+p.value)">Salvar</button></div>
<div class="c"><a href="/">Abrir a página falsa (Wi-Fi do iPhone)</a><br><br><a href="/atualizar">Atualizar o programa da placa</a></div>
<script>
const $=i=>document.getElementById(i);
async function ir(u){try{await fetch(u,{cache:'no-store'})}catch(e){}ver()}
async function enviar(){if(!w.value.trim())return;await fetch('/api/setword?word='+encodeURIComponent(w.value.trim()));ir('/api/start')}
async function ver(){try{const d=await(await fetch('/api/status',{cache:'no-store'})).json();
$('st').innerHTML='No ar: <b></b><br>'+(d.transmitting?'🟢 Transmitindo '+d.networks_on_air+' redes':'⚪️ Parado')+'<br>Celulares conectados: '+d.clients+'<br>Versão '+d.version;
$('st').querySelector('b').textContent=d.word||'—';if(document.activeElement!==q)q.value=d.count;if(document.activeElement!==p)p.value=d.power}catch(e){$('st').textContent='Sem resposta'}}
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
    if (agora - ultimoEnvio >= 100) {          // cada rede é anunciada 10 vezes por segundo
      ultimoEnvio = agora;
      for (int k = 0; k < nRedes; k++) { enviarRede(redes[k]); delayMicroseconds(300); }
    }
  }
  delay(1);
}
