package br.com.ricardomadureira.fossil;

import android.annotation.SuppressLint;
import android.bluetooth.BluetoothAdapter;
import android.bluetooth.BluetoothDevice;
import android.bluetooth.BluetoothGatt;
import android.bluetooth.BluetoothGattCallback;
import android.bluetooth.BluetoothGattCharacteristic;
import android.bluetooth.BluetoothGattDescriptor;
import android.bluetooth.BluetoothGattService;
import android.bluetooth.BluetoothManager;
import android.bluetooth.BluetoothProfile;
import android.bluetooth.le.BluetoothLeScanner;
import android.bluetooth.le.ScanCallback;
import android.bluetooth.le.ScanResult;
import android.bluetooth.le.ScanSettings;
import android.content.Context;
import android.content.SharedPreferences;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.os.ParcelUuid;
import android.util.Base64;
import android.webkit.JavascriptInterface;
import android.webkit.WebView;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayDeque;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

/**
 * Ponte Bluetooth: a página chama AndroidBle.post({cmd, req, ...}) e recebe a resposta em __ble.r(req, erro, resultado).
 * Imita o "Web Bluetooth" (igual à ponte do iPhone): procurar, conectar, serviços, escrever, avisos e ler.
 * Tudo acontece numa fila só (o Bluetooth do Android não aceita duas operações ao mesmo tempo no mesmo aparelho).
 */
@SuppressLint("MissingPermission")
public class Ponte {

    private static final UUID CCCD = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb");

    private final Context ctx;
    private final WebView web;
    private final Handler h = new Handler(Looper.getMainLooper());
    private final BluetoothAdapter adapter;
    private final SharedPreferences prefs;
    private final Map<String, Con> cons = new HashMap<>();
    private final Map<String, String> nomes = new HashMap<>();

    // procura em andamento
    private ScanCallback busca;
    private int buscaReq;

    Ponte(Context c, WebView w) {
        ctx = c;
        web = w;
        BluetoothManager bm = (BluetoothManager) c.getSystemService(Context.BLUETOOTH_SERVICE);
        adapter = bm != null ? bm.getAdapter() : null;
        prefs = c.getSharedPreferences("ble", Context.MODE_PRIVATE);
    }

    // ---------- respostas para a página ----------

    private void js(String s) { h.post(() -> { try { web.evaluateJavascript(s, null); } catch (Exception ignored) {} }); }
    private static String q(String s) { return JSONObject.quote(s == null ? "" : s); }
    private void ok(int req, String jsonRes) { js("try{__ble.r(" + req + ",null," + (jsonRes == null ? "true" : jsonRes) + ")}catch(e){}"); }
    private void erro(int req, String msg) { js("try{__ble.r(" + req + "," + q(msg) + ",null)}catch(e){}"); }

    // ---------- pedidos da página ----------

    @JavascriptInterface
    public void post(String json) {
        h.post(() -> {
            int req = 0;
            try {
                JSONObject m = new JSONObject(json);
                req = m.optInt("req");
                trata(m, req);
            } catch (Exception e) {
                erro(req, "erro: " + e.getMessage());
            }
        });
    }

    private void trata(JSONObject m, int req) throws Exception {
        String cmd = m.optString("cmd");
        if (adapter == null) { erro(req, "sem Bluetooth"); return; }
        if (!temPermissao()) { erro(req, "sem permissão de Bluetooth"); if (ctx instanceof Principal) ((Principal) ctx).pedirPermissoes(); return; }
        switch (cmd) {
            case "request": procurar(m, req); break;
            case "known": conhecidos(req); break;
            case "connect": conectar(m.optString("id"), req); break;
            case "disconnect": desconectar(m.optString("id")); ok(req, null); break;
            case "svc": {
                Con c = cons.get(m.optString("id"));
                if (c == null || c.gatt == null || !c.pronto) { erro(req, "sem conexão"); return; }
                if (c.gatt.getService(UUID.fromString(m.optString("svc"))) == null) { erro(req, "serviço não encontrado"); return; }
                ok(req, null);
                break;
            }
            case "chr": {
                BluetoothGattCharacteristic ch = caracteristica(m);
                if (ch == null) { erro(req, "característica não encontrada"); return; }
                ok(req, null);
                break;
            }
            case "write": case "notify": case "read": {
                Con c = cons.get(m.optString("id"));
                if (c == null || c.gatt == null || !c.pronto) { erro(req, "sem conexão"); return; }
                BluetoothGattCharacteristic ch = caracteristica(m);
                if (ch == null) { erro(req, "característica não encontrada"); return; }
                Op op = new Op();
                op.tipo = cmd; op.req = req; op.ch = ch;
                if ("write".equals(cmd)) { op.dados = Base64.decode(m.optString("b64"), Base64.DEFAULT); op.resp = m.optBoolean("resp"); }
                if ("notify".equals(cmd)) op.ligar = m.optBoolean("on", true);
                c.fila.add(op);
                proxima(c);
                break;
            }
            default: erro(req, "comando desconhecido: " + cmd);
        }
    }

    boolean temPermissao() {
        if (Build.VERSION.SDK_INT >= 31)
            return ctx.checkSelfPermission(android.Manifest.permission.BLUETOOTH_CONNECT) == android.content.pm.PackageManager.PERMISSION_GRANTED
                    && ctx.checkSelfPermission(android.Manifest.permission.BLUETOOTH_SCAN) == android.content.pm.PackageManager.PERMISSION_GRANTED;
        return ctx.checkSelfPermission(android.Manifest.permission.ACCESS_FINE_LOCATION) == android.content.pm.PackageManager.PERMISSION_GRANTED;
    }

    private BluetoothGattCharacteristic caracteristica(JSONObject m) {
        Con c = cons.get(m.optString("id"));
        if (c == null || c.gatt == null) return null;
        BluetoothGattService s = c.gatt.getService(UUID.fromString(m.optString("svc")));
        if (s == null) return null;
        return s.getCharacteristic(UUID.fromString(m.optString("chr")));
    }

    // ---------- aparelhos já usados (para conectar sozinho) ----------

    private JSONArray lista() {
        try { return new JSONArray(prefs.getString("conhecidos", "[]")); } catch (Exception e) { return new JSONArray(); }
    }
    private void lembrar(String id, String nome) {
        try {
            JSONArray a = lista(), n = new JSONArray();
            n.put(new JSONObject().put("id", id).put("name", nome == null ? "" : nome));
            for (int i = 0; i < a.length() && n.length() < 6; i++) {
                JSONObject o = a.getJSONObject(i);
                if (!id.equals(o.optString("id"))) n.put(o);
            }
            prefs.edit().putString("conhecidos", n.toString()).apply();
        } catch (Exception ignored) {}
    }
    private void conhecidos(int req) {
        JSONArray a = lista();
        for (int i = 0; i < a.length(); i++) {
            JSONObject o = a.optJSONObject(i);
            if (o != null) nomes.put(o.optString("id"), o.optString("name"));
        }
        ok(req, a.toString());
    }

    // ---------- procurar (escolhe sozinho o primeiro aparelho que combina) ----------

    private void procurar(JSONObject m, int req) throws Exception {
        if (!adapter.isEnabled()) { erro(req, "Bluetooth desligado"); return; }
        final JSONArray filtros = m.optJSONArray("filters");
        final boolean todos = m.optBoolean("all");
        BluetoothLeScanner sc = adapter.getBluetoothLeScanner();
        if (sc == null) { erro(req, "Bluetooth desligado"); return; }
        pararBusca("nova procura");
        // primeiro: aparelho já ligado ao celular (por exemplo pelo app da Fossil) ou já pareado — ele pode nem aparecer na procura
        try {
            BluetoothManager bm = (BluetoothManager) ctx.getSystemService(Context.BLUETOOTH_SERVICE);
            java.util.List<BluetoothDevice> ja = new java.util.ArrayList<>();
            if (bm != null) ja.addAll(bm.getConnectedDevices(BluetoothProfile.GATT));
            ja.addAll(adapter.getBondedDevices());
            for (BluetoothDevice d : ja) {
                if (d.getType() == BluetoothDevice.DEVICE_TYPE_CLASSIC) continue;
                String nome = d.getName();
                if (nome == null || nome.isEmpty() || todos) continue;
                if (!combinaNome(filtros, nome)) continue;
                nomes.put(d.getAddress(), nome);
                lembrar(d.getAddress(), nome);
                ok(req, new JSONObject().put("id", d.getAddress()).put("name", nome).toString());
                return;
            }
        } catch (Exception ignored) {}
        busca = new ScanCallback() {
            @Override public void onScanResult(int tipo, ScanResult r) {
                if (busca != this) return;
                BluetoothDevice d = r.getDevice();
                String nome = r.getScanRecord() != null && r.getScanRecord().getDeviceName() != null ? r.getScanRecord().getDeviceName() : d.getName();
                List<ParcelUuid> sv = r.getScanRecord() != null ? r.getScanRecord().getServiceUuids() : null;
                if (!todos && !combina(filtros, nome, sv)) return;
                int rq = buscaReq;
                pararBusca(null);
                nomes.put(d.getAddress(), nome == null ? "" : nome);
                lembrar(d.getAddress(), nome);
                try { ok(rq, new JSONObject().put("id", d.getAddress()).put("name", nome == null ? "" : nome).toString()); } catch (Exception ignored) {}
            }
            @Override public void onScanFailed(int codigo) {
                if (busca != this) return;
                int rq = buscaReq; busca = null;
                erro(rq, "procura falhou (" + codigo + ")");
            }
        };
        buscaReq = req;
        ScanSettings cfg = new ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build();
        sc.startScan(null, cfg, busca);
        final ScanCallback esta = busca;
        h.postDelayed(() -> { if (busca == esta) pararBusca("nenhum aparelho encontrado"); }, 15000);
    }

    private void pararBusca(String motivo) {
        if (busca == null) return;
        ScanCallback b = busca; int rq = buscaReq; busca = null;
        try { BluetoothLeScanner sc = adapter.getBluetoothLeScanner(); if (sc != null) sc.stopScan(b); } catch (Exception ignored) {}
        if (motivo != null) erro(rq, motivo);
    }

    /** só pelo nome (para aparelhos já pareados, que não mostram os serviços) */
    private static boolean combinaNome(JSONArray filtros, String nome) {
        if (filtros == null) return false;
        String n = nome.trim().toLowerCase();
        for (int i = 0; i < filtros.length(); i++) {
            JSONObject f = filtros.optJSONObject(i);
            if (f == null) continue;
            String pre = f.optString("namePrefix").toLowerCase(), igual = f.optString("name");
            if (!pre.isEmpty() && n.startsWith(pre)) return true;
            if (!igual.isEmpty() && nome.trim().equals(igual)) return true;
        }
        return false;
    }

    private static boolean combina(JSONArray filtros, String nome, List<ParcelUuid> sv) {
        if (filtros == null || filtros.length() == 0) return true;
        String n = nome == null ? "" : nome.trim();
        for (int i = 0; i < filtros.length(); i++) {
            JSONObject f = filtros.optJSONObject(i);
            if (f == null) continue;
            String pre = f.optString("namePrefix"), igual = f.optString("name");
            JSONArray svs = f.optJSONArray("services");
            boolean ok = true, algum = false;
            if (!pre.isEmpty()) { algum = true; ok = n.toLowerCase().startsWith(pre.toLowerCase()); }
            if (ok && !igual.isEmpty()) { algum = true; ok = n.equals(igual); }
            if (ok && svs != null && svs.length() > 0) {
                algum = true;
                boolean tem = false;
                if (sv != null) for (ParcelUuid u : sv) for (int k = 0; k < svs.length(); k++)
                    if (u.getUuid().toString().equalsIgnoreCase(svs.optString(k))) tem = true;
                ok = tem;
            }
            if (algum && ok) return true;
        }
        return false;
    }

    // ---------- conexão ----------

    private static class Op {
        String tipo; int req; BluetoothGattCharacteristic ch; byte[] dados; boolean resp; boolean ligar;
    }

    private class Con {
        final String id;
        BluetoothGatt gatt;
        boolean pronto, descobrindo;
        int reqConectar = -1;
        final ArrayDeque<Op> fila = new ArrayDeque<>();
        Op atual;
        Runnable tempoOp;
        Con(String id) { this.id = id; }
    }

    private void conectar(String id, int req) {
        if (!adapter.isEnabled()) { erro(req, "Bluetooth desligado"); return; }
        Con velho = cons.get(id);
        if (velho != null && velho.pronto && velho.gatt != null) { ok(req, null); return; }
        if (velho != null) fechar(velho, "nova conexão");
        pararBusca("conectando");
        BluetoothDevice d;
        try { d = adapter.getRemoteDevice(id); } catch (Exception e) { erro(req, "endereço inválido"); return; }
        final Con c = new Con(id);
        c.reqConectar = req;
        cons.put(id, c);
        c.gatt = d.connectGatt(ctx, false, new Retorno(c), BluetoothDevice.TRANSPORT_LE);
        if (c.gatt == null) { cons.remove(id); erro(req, "não conectou"); return; }
        // não ficar esperando para sempre
        h.postDelayed(() -> { if (cons.get(id) == c && !c.pronto) fechar(c, "tempo esgotado"); }, 14000);
    }

    private void desconectar(String id) {
        Con c = cons.get(id);
        if (c != null) fechar(c, "desconectado");
    }

    /** fecha a conexão; se ela já estava pronta, avisa a página que caiu */
    private void fechar(Con c, String motivo) {
        if (cons.get(c.id) == c) cons.remove(c.id);
        boolean estava = c.pronto;
        c.pronto = false;
        if (c.tempoOp != null) h.removeCallbacks(c.tempoOp);
        if (c.atual != null) { erro(c.atual.req, motivo); c.atual = null; }
        while (!c.fila.isEmpty()) erro(c.fila.poll().req, motivo);
        if (c.reqConectar >= 0) { erro(c.reqConectar, motivo); c.reqConectar = -1; }
        try { if (c.gatt != null) { c.gatt.disconnect(); c.gatt.close(); } } catch (Exception ignored) {}
        c.gatt = null;
        if (estava) js("try{__ble.desconectou(" + q(c.id) + ")}catch(e){}");
    }

    private void proxima(Con c) {
        if (c.atual != null || c.fila.isEmpty() || c.gatt == null) return;
        Op op = c.fila.poll();
        c.atual = op;
        boolean foi = false;
        try {
            if ("write".equals(op.tipo)) {
                int props = op.ch.getProperties();
                int tipo = op.resp ? BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT : BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE;
                if (tipo == BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE && (props & BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE) == 0) tipo = BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT;
                if (tipo == BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT && (props & BluetoothGattCharacteristic.PROPERTY_WRITE) == 0) tipo = BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE;
                if (Build.VERSION.SDK_INT >= 33) foi = c.gatt.writeCharacteristic(op.ch, op.dados, tipo) == 0;
                else { op.ch.setWriteType(tipo); op.ch.setValue(op.dados); foi = c.gatt.writeCharacteristic(op.ch); }
            } else if ("read".equals(op.tipo)) {
                foi = c.gatt.readCharacteristic(op.ch);
            } else if ("notify".equals(op.tipo)) {
                c.gatt.setCharacteristicNotification(op.ch, op.ligar);
                BluetoothGattDescriptor de = op.ch.getDescriptor(CCCD);
                if (de == null) { terminar(c, null, null); return; }
                byte[] v = !op.ligar ? BluetoothGattDescriptor.DISABLE_NOTIFICATION_VALUE
                        : (op.ch.getProperties() & BluetoothGattCharacteristic.PROPERTY_NOTIFY) != 0 ? BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                        : BluetoothGattDescriptor.ENABLE_INDICATION_VALUE;
                if (Build.VERSION.SDK_INT >= 33) foi = c.gatt.writeDescriptor(de, v) == 0;
                else { de.setValue(v); foi = c.gatt.writeDescriptor(de); }
            }
        } catch (Exception e) { foi = false; }
        if (!foi) { terminar(c, "o relógio recusou", null); return; }
        final Op esta = op;
        c.tempoOp = () -> { if (c.atual == esta) terminar(c, "o relógio não respondeu", null); };
        h.postDelayed(c.tempoOp, 4000);
    }

    private void terminar(Con c, String err, String res) {
        Op op = c.atual;
        if (op == null) return;
        c.atual = null;
        if (c.tempoOp != null) { h.removeCallbacks(c.tempoOp); c.tempoOp = null; }
        if (err != null) erro(op.req, err); else ok(op.req, res);
        proxima(c);
    }

    private static String b64(byte[] v) { return Base64.encodeToString(v == null ? new byte[0] : v, Base64.NO_WRAP); }

    private class Retorno extends BluetoothGattCallback {
        final Con c;
        Retorno(Con c) { this.c = c; }

        @Override public void onConnectionStateChange(BluetoothGatt g, int status, int novo) {
            h.post(() -> {
                if (cons.get(c.id) != c) { try { g.close(); } catch (Exception ignored) {} return; }
                if (novo == BluetoothProfile.STATE_CONNECTED && status == BluetoothGatt.GATT_SUCCESS) {
                    // pede pacotes maiores (a mensagem da hora tem 28 bytes) e depois descobre os serviços
                    try { g.requestConnectionPriority(BluetoothGatt.CONNECTION_PRIORITY_HIGH); } catch (Exception ignored) {}
                    boolean pediu = false;
                    try { pediu = g.requestMtu(185); } catch (Exception ignored) {}
                    if (!pediu) { c.descobrindo = true; g.discoverServices(); }
                    else h.postDelayed(() -> { if (cons.get(c.id) == c && !c.pronto && !c.descobrindo) { c.descobrindo = true; g.discoverServices(); } }, 2500);
                } else {
                    fechar(c, "o relógio desconectou (" + status + ")");
                }
            });
        }

        @Override public void onMtuChanged(BluetoothGatt g, int mtu, int status) {
            h.post(() -> { if (cons.get(c.id) == c && !c.pronto && !c.descobrindo) { c.descobrindo = true; g.discoverServices(); } });
        }

        @Override public void onServicesDiscovered(BluetoothGatt g, int status) {
            h.post(() -> {
                if (cons.get(c.id) != c) return;
                if (status != BluetoothGatt.GATT_SUCCESS) { fechar(c, "serviços não encontrados"); return; }
                c.pronto = true;
                String nome = nomes.get(c.id);
                try { if (nome == null || nome.isEmpty()) nome = g.getDevice().getName(); } catch (Exception ignored) {}
                lembrar(c.id, nome);
                if (c.reqConectar >= 0) { ok(c.reqConectar, null); c.reqConectar = -1; }
            });
        }

        @Override public void onCharacteristicWrite(BluetoothGatt g, BluetoothGattCharacteristic ch, int status) {
            h.post(() -> { if (c.atual != null && "write".equals(c.atual.tipo)) terminar(c, status == BluetoothGatt.GATT_SUCCESS ? null : "falhou (" + status + ")", null); });
        }

        @Override public void onDescriptorWrite(BluetoothGatt g, BluetoothGattDescriptor d, int status) {
            h.post(() -> { if (c.atual != null && "notify".equals(c.atual.tipo)) terminar(c, status == BluetoothGatt.GATT_SUCCESS ? null : "avisos falharam (" + status + ")", null); });
        }

        // leitura (Android 13 ou mais novo)
        @Override public void onCharacteristicRead(BluetoothGatt g, BluetoothGattCharacteristic ch, byte[] v, int status) { leu(v, status); }
        // leitura (Android antigo)
        @SuppressWarnings("deprecation")
        @Override public void onCharacteristicRead(BluetoothGatt g, BluetoothGattCharacteristic ch, int status) { leu(ch.getValue(), status); }
        private void leu(byte[] v, int status) {
            final byte[] copia = v == null ? new byte[0] : v.clone();
            h.post(() -> { if (c.atual != null && "read".equals(c.atual.tipo)) terminar(c, status == BluetoothGatt.GATT_SUCCESS ? null : "leitura falhou", q(b64(copia))); });
        }

        // avisos do relógio (Android 13 ou mais novo)
        @Override public void onCharacteristicChanged(BluetoothGatt g, BluetoothGattCharacteristic ch, byte[] v) { mudou(ch, v); }
        // avisos do relógio (Android antigo)
        @SuppressWarnings("deprecation")
        @Override public void onCharacteristicChanged(BluetoothGatt g, BluetoothGattCharacteristic ch) { mudou(ch, ch.getValue()); }
        private void mudou(BluetoothGattCharacteristic ch, byte[] v) {
            String u = ch.getUuid().toString().toLowerCase();
            js("try{__ble.valor(" + q(c.id) + "," + q(u) + "," + q(b64(v)) + ")}catch(e){}");
        }
    }

    /** o app vai fechar: solta tudo */
    void encerrar() {
        pararBusca(null);
        for (Con c : new java.util.ArrayList<>(cons.values())) fechar(c, "app fechado");
    }
}
