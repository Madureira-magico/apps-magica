package br.com.ricardomadureira.wikipeido;

import android.annotation.SuppressLint;
import android.app.Activity;
import android.content.Intent;
import android.graphics.Color;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.VibrationEffect;
import android.os.Vibrator;
import android.view.View;
import android.view.Window;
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

/**
 * Wikipeido (Android, celular do Rafa): tela de ícones falsa de Samsung.
 * - as barras de cima (hora, bateria) e de baixo (botões) são as de verdade do Android, por cima do papel de parede
 * - recebe pela internet (Ably) o que o espectador digita no site e mostra embaixo do Instagram, com a bolinha "1"
 * - vibração leve quando o site liga e quando a busca chega
 */
public class Principal extends Activity {

    private static final String SITE = "https://appassets.androidplatform.net/assets/";

    private WebView web;
    private ValueCallback<Uri[]> escolhaFoto;

    @SuppressLint({"SetJavaScriptEnabled", "AddJavascriptInterface"})
    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        Window w = getWindow();
        w.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        // desenha por baixo das barras do sistema, que ficam transparentes (como na tela de início de verdade)
        w.addFlags(WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS);
        w.setStatusBarColor(Color.TRANSPARENT);
        w.setNavigationBarColor(Color.TRANSPARENT);
        if (Build.VERSION.SDK_INT >= 29) { w.setNavigationBarContrastEnforced(false); w.setStatusBarContrastEnforced(false); }
        if (Build.VERSION.SDK_INT >= 28) {
            WindowManager.LayoutParams lp = w.getAttributes();
            lp.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
            w.setAttributes(lp);
        }
        if (Build.VERSION.SDK_INT >= 30) w.setDecorFitsSystemWindows(false);
        else w.getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION);

        final WebViewAssetLoader carregador = new WebViewAssetLoader.Builder()
                .addPathHandler("/assets/", new WebViewAssetLoader.AssetsPathHandler(this))
                .build();

        web = new WebView(this);
        web.setBackgroundColor(Color.BLACK);
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setAllowFileAccess(false);
        s.setTextZoom(100);
        web.setVerticalScrollBarEnabled(false);
        web.setHorizontalScrollBarEnabled(false);
        web.setOverScrollMode(View.OVER_SCROLL_NEVER);
        web.addJavascriptInterface(this, "AndroidWiki");
        web.setWebViewClient(new WebViewClient() {
            @Override
            public WebResourceResponse shouldInterceptRequest(WebView v, WebResourceRequest r) {
                Uri u = r.getUrl();
                if (u.toString().startsWith(SITE + "index.html")) return paginaComVersao();
                return carregador.shouldInterceptRequest(u);
            }
        });
        web.setWebChromeClient(new WebChromeClient() {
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
        web.loadUrl(SITE + "index.html");
    }

    private WebResourceResponse paginaComVersao() {
        try (InputStream in = getAssets().open("index.html")) {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            byte[] buf = new byte[16384];
            int n;
            while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
            String versao = "";
            try { versao = getPackageManager().getPackageInfo(getPackageName(), 0).versionName; } catch (Exception ignored) {}
            String html = out.toString("UTF-8").replaceFirst("<head>", "<head><script>window.VERSAO_APP='" + versao + "';</script>");
            return new WebResourceResponse("text/html", "utf-8", new ByteArrayInputStream(html.getBytes(StandardCharsets.UTF_8)));
        } catch (Exception e) {
            return null;
        }
    }

    // ---------- vibração leve ----------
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
                padrao = new long[]{0, ((Number) o).longValue()};
            } else return;
            if (Build.VERSION.SDK_INT >= 26) v.vibrate(VibrationEffect.createWaveform(padrao, -1));
            else v.vibrate(padrao, -1);
        } catch (Exception ignored) {}
    }

    // ---------- copiar para a área de transferência (para colar no WhatsApp) ----------
    @JavascriptInterface
    public String copiar(String texto) {
        try {
            android.content.ClipboardManager cm = (android.content.ClipboardManager) getSystemService(CLIPBOARD_SERVICE);
            cm.setPrimaryClip(android.content.ClipData.newPlainText("link", texto));
            return "ok";
        } catch (Exception e) { return "erro"; }
    }

    // ---------- aviso para o relógio (fica para a próxima versão) ----------
    @JavascriptInterface
    public void avisar(String palavra) { }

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
        if (web != null) web.destroy();
        super.onDestroy();
    }
}
