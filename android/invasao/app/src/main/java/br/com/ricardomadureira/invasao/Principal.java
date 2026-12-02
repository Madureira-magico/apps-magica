package br.com.ricardomadureira.invasao;

import android.annotation.SuppressLint;
import android.app.Activity;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.graphics.Color;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.NetworkRequest;
import android.net.Uri;
import android.net.wifi.WifiConfiguration;
import android.net.wifi.WifiManager;
import android.net.wifi.WifiNetworkSpecifier;
import android.os.BatteryManager;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.VibrationEffect;
import android.os.Vibrator;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.WindowManager;
import android.webkit.JavascriptInterface;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;

import androidx.webkit.WebViewAssetLoader;

import org.json.JSONArray;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Map;

/**
 * Invasão (Android): a mesma tela falsa de Samsung da placa, dentro de um app.
 * - tela cheia de verdade (sem o aviso do Chrome)
 * - conversa com a placa (192.168.4.1) sempre pelo Wi-Fi, mesmo que a rede não tenha internet
 * - ação "Conectar na rede da placa": troca para a CLARO_WIFI mesmo estando em outra rede salva
 */
public class Principal extends Activity {

    private static final String SITE = "https://appassets.androidplatform.net/assets/";
    private static final String PLACA = "http://192.168.4.1";

    private WebView web;
    private ConnectivityManager cm;
    private volatile Network redePlaca;                     // rede da placa pedida pelo app
    private ConnectivityManager.NetworkCallback pedido;
    private final Handler principal = new Handler(Looper.getMainLooper());
    private ValueCallback<Uri[]> escolhaFoto;
    private int bateria = -1;

    @SuppressLint({"SetJavaScriptEnabled", "AddJavascriptInterface"})
    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        if (Build.VERSION.SDK_INT >= 28) {
            WindowManager.LayoutParams lp = getWindow().getAttributes();
            lp.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
            getWindow().setAttributes(lp);
        }
        if (Build.VERSION.SDK_INT >= 30) getWindow().setDecorFitsSystemWindows(false);
        cm = (ConnectivityManager) getSystemService(CONNECTIVITY_SERVICE);

        final WebViewAssetLoader carregador = new WebViewAssetLoader.Builder()
                .addPathHandler("/assets/", new WebViewAssetLoader.AssetsPathHandler(this))
                .build();

        web = new WebView(this);
        web.setBackgroundColor(Color.BLACK);
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setAllowFileAccess(false);
        s.setMediaPlaybackRequiresUserGesture(false);
        web.setVerticalScrollBarEnabled(false);
        web.setHorizontalScrollBarEnabled(false);
        web.setOverScrollMode(View.OVER_SCROLL_NEVER);
        web.addJavascriptInterface(this, "AndroidInv");
        web.setWebViewClient(new WebViewClient() {
            @Override
            public WebResourceResponse shouldInterceptRequest(WebView v, WebResourceRequest r) {
                Uri u = r.getUrl();
                String caminho = u.getPath() == null ? "" : u.getPath();
                if ("appassets.androidplatform.net".equals(u.getHost()) && caminho.startsWith("/api/")) return placa(u);
                if (u.toString().startsWith(SITE + "android.html")) return paginaComPonte();
                return carregador.shouldInterceptRequest(u);
            }

            @Override
            public void onPageFinished(WebView v, String url) {
                if (bateria >= 0) v.evaluateJavascript("try{pintarBat(" + bateria + ")}catch(e){}", null);
            }
        });
        web.setWebChromeClient(new WebChromeClient() {
            // "Trocar pela Galeria" (papel de parede)
            @Override
            public boolean onShowFileChooser(WebView v, ValueCallback<Uri[]> cb, FileChooserParams p) {
                if (escolhaFoto != null) escolhaFoto.onReceiveValue(null);
                escolhaFoto = cb;
                try {
                    Intent i = new Intent(Intent.ACTION_GET_CONTENT);
                    i.addCategory(Intent.CATEGORY_OPENABLE);
                    i.setType("image/*");
                    startActivityForResult(Intent.createChooser(i, "Papel de parede"), 7);
                } catch (Exception e) {
                    escolhaFoto = null;
                    return false;
                }
                return true;
            }
        });
        setContentView(web);

        // altura do teclado do celular: a página sobe o campo que está sendo escrito
        web.setOnApplyWindowInsetsListener((view, ins) -> {
            if (Build.VERSION.SDK_INT >= 30) {
                int px = ins.getInsets(WindowInsets.Type.ime()).bottom;
                float d = getResources().getDisplayMetrics().density;
                view.post(() -> web.evaluateJavascript("try{__teclado(" + Math.round(px / d) + ")}catch(e){}", null));
            }
            return ins;
        });

        registerReceiver(bat, new IntentFilter(Intent.ACTION_BATTERY_CHANGED));
        telaCheia();
        web.loadUrl(SITE + "android.html");
    }

    // ---------- página com a ponte (versão do app e vibração) ----------

    private WebResourceResponse paginaComPonte() {
        try (InputStream in = getAssets().open("android.html")) {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            byte[] buf = new byte[16384];
            int n;
            while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
            String versao = "";
            try { versao = getPackageManager().getPackageInfo(getPackageName(), 0).versionName; } catch (Exception ignored) {}
            String ponte = "<script>window.VERSAO_APP='" + versao + "';"
                    + "try{Object.defineProperty(navigator,'vibrate',{configurable:true,value:function(p){try{AndroidInv.vibrar(JSON.stringify(p))}catch(e){}return true}})}catch(e){}"
                    + "</script>";
            String html = out.toString("UTF-8").replaceFirst("<head>", "<head>" + ponte);
            return new WebResourceResponse("text/html", "utf-8",
                    new ByteArrayInputStream(html.getBytes(StandardCharsets.UTF_8)));
        } catch (Exception e) {
            return null;
        }
    }

    // ---------- conversa com a placa: sempre pelo Wi-Fi ----------

    private Network redeWifi() {
        if (redePlaca != null) return redePlaca;
        try {
            for (Network n : cm.getAllNetworks()) {
                NetworkCapabilities c = cm.getNetworkCapabilities(n);
                if (c != null && c.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) return n;
            }
        } catch (Exception ignored) {}
        return null;
    }

    private WebResourceResponse placa(Uri u) {
        Map<String, String> cab = new HashMap<>();
        cab.put("Cache-Control", "no-store");
        cab.put("Access-Control-Allow-Origin", "*");
        HttpURLConnection c = null;
        try {
            String q = u.getEncodedQuery();
            URL alvo = new URL(PLACA + u.getEncodedPath() + (q != null ? "?" + q : ""));
            Network n = redeWifi();
            c = (HttpURLConnection) (n != null ? n.openConnection(alvo) : alvo.openConnection());
            c.setConnectTimeout(4000);
            c.setReadTimeout(u.getPath() != null && u.getPath().contains("wifi_scan") ? 26000 : 6000);
            c.setUseCaches(false);
            int cod = c.getResponseCode();
            InputStream in = cod >= 400 ? c.getErrorStream() : c.getInputStream();
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            if (in != null) {
                byte[] buf = new byte[8192];
                int k;
                while ((k = in.read(buf)) > 0) out.write(buf, 0, k);
                in.close();
            }
            String tipo = c.getContentType() == null ? "application/json" : c.getContentType().split(";")[0];
            return new WebResourceResponse(tipo, "utf-8", cod, cod < 400 ? "OK" : "Erro", cab,
                    new ByteArrayInputStream(out.toByteArray()));
        } catch (Exception e) {
            return new WebResourceResponse("text/plain", "utf-8", 502, "Sem placa", cab,
                    new ByteArrayInputStream(new byte[0]));
        } finally {
            if (c != null) c.disconnect();
        }
    }

    // ---------- "Conectar na rede da placa" ----------

    @JavascriptInterface
    public void conectar(String ssid, String senha) {
        principal.post(() -> pedirRede(ssid, senha));
    }

    private void responder(boolean ok) {
        principal.post(() -> web.evaluateJavascript("try{__rede(" + ok + ")}catch(e){}", null));
    }

    @SuppressWarnings("deprecation")
    private void pedirRede(String ssid, String senha) {
        if (ssid == null || ssid.isEmpty()) { responder(false); return; }
        if (Build.VERSION.SDK_INT >= 29) {
            soltarPedido();
            WifiNetworkSpecifier.Builder eb = new WifiNetworkSpecifier.Builder().setSsid(ssid);
            if (senha != null && senha.length() >= 8) eb.setWpa2Passphrase(senha);
            NetworkRequest req = new NetworkRequest.Builder()
                    .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
                    .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                    .setNetworkSpecifier(eb.build())
                    .build();
            pedido = new ConnectivityManager.NetworkCallback() {
                private boolean avisou = false;
                @Override public void onAvailable(Network n) {
                    redePlaca = n;
                    if (!avisou) { avisou = true; responder(true); }
                }
                @Override public void onUnavailable() {
                    redePlaca = null;
                    if (!avisou) { avisou = true; responder(false); }
                }
                @Override public void onLost(Network n) {
                    if (n.equals(redePlaca)) redePlaca = null;
                }
            };
            try {
                cm.requestNetwork(req, pedido, 60000);
            } catch (Exception e) {
                pedido = null;
                responder(false);
            }
        } else {
            // Android antigo (9 ou menos): troca a rede do celular do jeito antigo
            try {
                WifiManager wm = (WifiManager) getApplicationContext().getSystemService(Context.WIFI_SERVICE);
                if (!wm.isWifiEnabled()) wm.setWifiEnabled(true);
                WifiConfiguration conf = new WifiConfiguration();
                conf.SSID = "\"" + ssid + "\"";
                if (senha != null && senha.length() >= 8) conf.preSharedKey = "\"" + senha + "\"";
                else conf.allowedKeyManagement.set(WifiConfiguration.KeyMgmt.NONE);
                int id = wm.addNetwork(conf);
                if (id < 0) {
                    for (WifiConfiguration w : wm.getConfiguredNetworks()) if (conf.SSID.equals(w.SSID)) id = w.networkId;
                }
                final int alvo = id;
                boolean ok = id >= 0 && wm.enableNetwork(id, true);
                wm.reconnect();
                if (!ok) { responder(false); return; }
                principal.postDelayed(() -> responder(wm.getConnectionInfo() != null && wm.getConnectionInfo().getNetworkId() == alvo), 7000);
            } catch (Exception e) {
                responder(false);
            }
        }
    }

    private void soltarPedido() {
        if (pedido != null) {
            try { cm.unregisterNetworkCallback(pedido); } catch (Exception ignored) {}
            pedido = null;
        }
        redePlaca = null;
    }

    // ---------- vibração (o WebView não vibra sozinho) ----------

    @JavascriptInterface
    public void vibrar(String json) {
        try {
            Vibrator v = (Vibrator) getSystemService(VIBRATOR_SERVICE);
            if (v == null) return;
            long[] padrao;
            Object o = new org.json.JSONTokener(json).nextValue();
            if (o instanceof JSONArray) {
                JSONArray a = (JSONArray) o;
                padrao = new long[a.length() + 1];
                padrao[0] = 0;
                for (int i = 0; i < a.length(); i++) padrao[i + 1] = a.optLong(i);
            } else if (o instanceof Number) {
                long ms = ((Number) o).longValue();
                if (ms <= 0) { v.cancel(); return; }
                padrao = new long[]{0, ms};
            } else return;
            if (Build.VERSION.SDK_INT >= 26) v.vibrate(VibrationEffect.createWaveform(padrao, -1));
            else v.vibrate(padrao, -1);
        } catch (Exception ignored) {}
    }

    // ---------- bateria de verdade no relógio falso ----------

    private final BroadcastReceiver bat = new BroadcastReceiver() {
        @Override public void onReceive(Context c, Intent i) {
            int nivel = i.getIntExtra(BatteryManager.EXTRA_LEVEL, -1), esc = i.getIntExtra(BatteryManager.EXTRA_SCALE, 100);
            if (nivel < 0 || esc <= 0) return;
            bateria = Math.round(nivel * 100f / esc);
            if (web != null) web.evaluateJavascript("try{pintarBat(" + bateria + ")}catch(e){}", null);
        }
    };

    // ---------- tela cheia de verdade ----------

    @SuppressWarnings("deprecation")
    private void telaCheia() {
        if (Build.VERSION.SDK_INT >= 30) {
            WindowInsetsController c = getWindow().getInsetsController();
            if (c != null) {
                c.hide(WindowInsets.Type.systemBars());
                c.setSystemBarsBehavior(WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
            }
        } else {
            getWindow().getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_FULLSCREEN | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
                    | View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY | View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                    | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION);
        }
    }

    @Override
    public void onWindowFocusChanged(boolean foco) {
        super.onWindowFocusChanged(foco);
        if (foco) telaCheia();
    }

    // botão/gesto voltar: a página decide (fecha janela, volta para o relógio); nunca fecha o app sem querer
    @SuppressWarnings("deprecation")
    @Override
    public void onBackPressed() {
        web.evaluateJavascript("try{__voltar()}catch(e){}", null);
    }

    @Override
    protected void onActivityResult(int req, int res, Intent dados) {
        super.onActivityResult(req, res, dados);
        if (req == 7 && escolhaFoto != null) {
            Uri u = (res == RESULT_OK && dados != null) ? dados.getData() : null;
            escolhaFoto.onReceiveValue(u != null ? new Uri[]{u} : null);
            escolhaFoto = null;
        }
    }

    @Override
    protected void onDestroy() {
        try { unregisterReceiver(bat); } catch (Exception ignored) {}
        soltarPedido();
        if (web != null) web.destroy();
        super.onDestroy();
    }
}
