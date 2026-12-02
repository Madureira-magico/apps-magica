package br.com.ricardomadureira.fossil;

import android.annotation.SuppressLint;
import android.app.Activity;
import android.content.BroadcastReceiver;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.net.Uri;
import android.os.BatteryManager;
import android.os.Build;
import android.os.Bundle;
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
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;

/**
 * Relógio (Android, celular do Rafa): o mesmo app do relógio do Ricardo, para o relógio Fossil híbrido.
 * - o Bluetooth é feito aqui pelo Android (Ponte), a página acha que é o "Web Bluetooth" de sempre
 * - disfarce: tela bloqueada do Samsung (disfarce.html, a mesma do Invasão)
 * - "Funcionar com a tela apagada": serviço Ligado segura o app acordado
 */
public class Principal extends Activity {

    private static final String SITE = "https://appassets.androidplatform.net/assets/";

    private WebView web;
    private Ponte ponte;
    private ValueCallback<Uri[]> escolhaFoto;
    private int bateria = -1;
    private boolean servico = false;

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

        final WebViewAssetLoader carregador = new WebViewAssetLoader.Builder()
                .addPathHandler("/assets/", new WebViewAssetLoader.AssetsPathHandler(this))
                .build();

        web = new WebView(this);
        web.setBackgroundColor(Color.parseColor("#26282d"));
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setAllowFileAccess(false);
        s.setMediaPlaybackRequiresUserGesture(false);
        s.setTextZoom(100);
        web.setVerticalScrollBarEnabled(false);
        web.setHorizontalScrollBarEnabled(false);
        web.setOverScrollMode(View.OVER_SCROLL_NEVER);
        ponte = new Ponte(this, web);
        web.addJavascriptInterface(ponte, "AndroidBle");
        web.addJavascriptInterface(this, "AndroidApp");
        web.setWebViewClient(new WebViewClient() {
            @Override
            public WebResourceResponse shouldInterceptRequest(WebView v, WebResourceRequest r) {
                Uri u = r.getUrl();
                String url = u.toString();
                if (url.startsWith(SITE + "index.html")) return pagina("index.html", true);
                if (url.startsWith(SITE + "disfarce.html")) return pagina("disfarce.html", false);
                return carregador.shouldInterceptRequest(u);
            }

            @Override
            public void onPageFinished(WebView v, String url) { mandarBateria(); }
        });
        web.setWebChromeClient(new WebChromeClient() {
            // "Trocar pela Galeria" (papel de parede da tela bloqueada)
            @Override
            public boolean onShowFileChooser(WebView v, ValueCallback<Uri[]> cb, FileChooserParams p) {
                if (escolhaFoto != null) escolhaFoto.onReceiveValue(null);
                escolhaFoto = cb;
                try {
                    Intent i = new Intent(Intent.ACTION_GET_CONTENT);
                    i.addCategory(Intent.CATEGORY_OPENABLE);
                    i.setType("image/*");
                    startActivityForResult(Intent.createChooser(i, "Foto"), 7);
                } catch (Exception e) {
                    escolhaFoto = null;
                    return false;
                }
                return true;
            }
        });
        setContentView(web);

        registerReceiver(bat, new IntentFilter(Intent.ACTION_BATTERY_CHANGED));
        telaCheia();
        pedirPermissoes();
        web.loadUrl(SITE + "index.html");
    }

    // ---------- página com a ponte do Bluetooth e a versão do app ----------

    private String asset(String nome) throws Exception {
        try (InputStream in = getAssets().open(nome)) {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            byte[] buf = new byte[16384];
            int n;
            while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
            return out.toString("UTF-8");
        }
    }

    private WebResourceResponse pagina(String nome, boolean comPonte) {
        try {
            String versao = "";
            try { versao = getPackageManager().getPackageInfo(getPackageName(), 0).versionName; } catch (Exception ignored) {}
            String antes = "<script>window.__NATIVE_APP__=true;window.__ANDROID__=true;window.VERSAO_APP='" + versao + "';"
                    + "try{Object.defineProperty(navigator,'vibrate',{configurable:true,value:function(p){try{AndroidApp.vibrar(JSON.stringify(p))}catch(e){}return true}})}catch(e){}"
                    + "</script>";
            if (comPonte) antes += "<script>" + asset("ponte-android.js") + "</script>";
            String html = asset(nome).replaceFirst("<head>", "<head>" + antes.replace("\\", "\\\\").replace("$", "\\$"));
            return new WebResourceResponse("text/html", "utf-8", new ByteArrayInputStream(html.getBytes(StandardCharsets.UTF_8)));
        } catch (Exception e) {
            return null;
        }
    }

    // ---------- permissões (Bluetooth e aviso na barra) ----------

    void pedirPermissoes() {
        List<String> falta = new ArrayList<>();
        if (Build.VERSION.SDK_INT >= 31) {
            if (checkSelfPermission(android.Manifest.permission.BLUETOOTH_SCAN) != PackageManager.PERMISSION_GRANTED) falta.add(android.Manifest.permission.BLUETOOTH_SCAN);
            if (checkSelfPermission(android.Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED) falta.add(android.Manifest.permission.BLUETOOTH_CONNECT);
        } else if (checkSelfPermission(android.Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
            falta.add(android.Manifest.permission.ACCESS_FINE_LOCATION);
        }
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED)
            falta.add(android.Manifest.permission.POST_NOTIFICATIONS);
        if (!falta.isEmpty()) requestPermissions(falta.toArray(new String[0]), 3);
    }

    @Override
    public void onRequestPermissionsResult(int req, String[] perms, int[] res) {
        super.onRequestPermissionsResult(req, perms, res);
        if (ponte != null && ponte.temPermissao() && web != null) {
            web.evaluateJavascript("try{if(!writeChar)autoConnect();if(padOn&&!padWrite)autoConnectPad();bgAplicar()}catch(e){}", null);
        }
    }

    // ---------- chamadas da página ----------

    /** "Funcionar com a tela apagada" */
    @JavascriptInterface
    public void segundoPlano(boolean ligar) {
        runOnUiThread(() -> {
            Intent i = new Intent(this, Ligado.class);
            try {
                if (ligar) {
                    if (ponte != null && !ponte.temPermissao()) return;   // o Android 14 exige a permissão antes
                    if (Build.VERSION.SDK_INT >= 26) startForegroundService(i); else startService(i);
                    servico = true;
                } else if (servico) { stopService(i); servico = false; }
            } catch (Exception ignored) {}
        });
    }

    /** o disfarce abriu/fechou (por enquanto não muda nada aqui) */
    @JavascriptInterface
    public void disfarce(boolean aberto) { }

    @JavascriptInterface
    public boolean copiar(String texto) {
        try {
            ClipboardManager cm = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
            cm.setPrimaryClip(ClipData.newPlainText("link", texto));
            return true;
        } catch (Exception e) { return false; }
    }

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
            v.vibrate(VibrationEffect.createWaveform(padrao, -1));
        } catch (Exception ignored) {}
    }

    // ---------- bateria de verdade na tela bloqueada falsa ----------

    private void mandarBateria() {
        if (bateria < 0 || web == null) return;
        web.evaluateJavascript("try{document.getElementById('dz').contentWindow.pintarBat(" + bateria + ")}catch(e){}", null);
    }

    private final BroadcastReceiver bat = new BroadcastReceiver() {
        @Override public void onReceive(Context c, Intent i) {
            int nivel = i.getIntExtra(BatteryManager.EXTRA_LEVEL, -1), esc = i.getIntExtra(BatteryManager.EXTRA_SCALE, 100);
            if (nivel < 0 || esc <= 0) return;
            bateria = Math.round(nivel * 100f / esc);
            mandarBateria();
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
        if (foco) { telaCheia(); mandarBateria(); }
    }

    // botão/gesto voltar: a página decide; nunca fecha o app sem querer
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
        try { stopService(new Intent(this, Ligado.class)); } catch (Exception ignored) {}
        if (ponte != null) ponte.encerrar();
        if (web != null) web.destroy();
        super.onDestroy();
    }
}
