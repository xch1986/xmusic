package com.xch1986.lunatv_shell;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.Color;
import android.os.Build;
import android.os.Bundle;
import android.view.KeyEvent;
import android.view.View;
import android.view.Window;
import android.view.WindowManager;
import android.webkit.JavascriptInterface;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;

/**
 * 全屏 WebView 壳：加载 NAS 上的 LunaTV 服务。
 * 地址不写死，取 SharedPreferences；未配置时先跳设置页。
 */
public class MainActivity extends Activity {

    public static final String PREFS = "lunatv_shell";
    public static final String KEY_URL = "base_url";

    private WebView web;
    private String baseUrl;
    private boolean errorShown;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        requestWindowFeature(Window.FEATURE_NO_TITLE);
        getWindow().setFlags(WindowManager.LayoutParams.FLAG_FULLSCREEN,
                WindowManager.LayoutParams.FLAG_FULLSCREEN);

        SharedPreferences sp = getSharedPreferences(PREFS, Context.MODE_PRIVATE);
        baseUrl = sp.getString(KEY_URL, "");
        if (baseUrl == null || baseUrl.trim().isEmpty()) {
            startActivity(new Intent(this, SettingsActivity.class));
            finish();
            return;
        }

        web = new WebView(getApplicationContext());
        web.setBackgroundColor(Color.BLACK);

        WebSettings st = web.getSettings();
        st.setJavaScriptEnabled(true);
        st.setDomStorageEnabled(true);
        st.setDatabaseEnabled(true);
        st.setMediaPlaybackRequiresUserGesture(false);
        st.setSupportZoom(false);
        st.setBuiltInZoomControls(false);
        st.setLoadWithOverviewMode(true);
        st.setUseWideViewPort(true);
        st.setCacheMode(WebSettings.LOAD_DEFAULT);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            st.setMixedContentMode(WebSettings.MIXED_CONTENT_ALWAYS_ALLOW);
        }
        st.setUserAgentString(st.getUserAgentString() + " LunaTVShell/1.0");

        web.addJavascriptInterface(new JsBridge(), "Android");
        web.setWebChromeClient(new WebChromeClient() {
            @Override
            public void onPageFinished(WebView v, String url) {
                // ArtPlayer 控件默认不是 TV 焦点友好：方向键按下时若焦点在 body，
                // 主动把焦点交给播放器容器，避免遥控器"按了没反应"。
                v.evaluateJavascript(
                        "(function(){"
                                + "document.addEventListener('keydown',function(e){"
                                + "var k=e.keyCode;"
                                + "if(k===37||k===39||k===38||k===40){"
                                + "var art=document.querySelector('.art-player')"
                                + "||document.querySelector('video');"
                                + "if(art&&(document.activeElement===document.body"
                                + "||document.activeElement===null)){"
                                + "art.tabIndex=0;art.focus();}"
                                + "}},true);})();", null);
            }
        });

        web.setWebViewClient(new WebViewClient() {
            @Override
            public void onReceivedError(WebView v, WebResourceRequest req, WebResourceError err) {
                if (req != null && req.isForMainFrame()) {
                    showOffline(v);
                }
            }

            @Override
            public void onReceivedError(WebView v, int code, String desc, String failingUrl) {
                if (failingUrl != null && failingUrl.equals(baseUrl)) {
                    showOffline(v);
                }
            }

            @Override
            public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest req) {
                String url = req.getUrl().toString();
                // 外部协议一律拦截，避免电视上调到浏览器后回不来。
                return !(url.startsWith("http://") || url.startsWith("https://"));
            }
        });

        setContentView(web);
        web.loadUrl(baseUrl);
    }

    private void showOffline(WebView v) {
        if (errorShown) {
            return;
        }
        errorShown = true;
        String html = "<body style='background:#000;color:#fff;text-align:center;"
                + "margin:0;padding-top:30%;font-family:sans-serif'>"
                + "<div style='font-size:46px'>无法连接 NAS</div>"
                + "<div style='font-size:26px;opacity:.75;margin-top:28px'>"
                + escapeHtml(baseUrl) + "</div>"
                + "<div style='font-size:24px;opacity:.6;margin-top:18px'>"
                + "检查 NAS 是否开机、地址是否正确、防火墙是否放行</div>"
                + "<div onclick='Android.retry()' style='font-size:28px;color:#5aa9ff;"
                + "margin-top:64px'>按【确定】重试 · 按【返回】进设置</div>"
                + "</body>";
        v.loadDataWithBaseURL(null, html, "text/html", "utf-8", null);
    }

    private static String escapeHtml(String s) {
        if (s == null) {
            return "";
        }
        return s.replace("&", "&amp;").replace("<", "&lt;")
                .replace(">", "&gt;").replace("\"", "&quot;")
                .replace("'", "&#39;");
    }

    private void retry() {
        errorShown = false;
        if (web != null) {
            web.loadUrl(baseUrl);
        }
    }

    private void openSettings() {
        Intent i = new Intent(this, SettingsActivity.class);
        i.putExtra("from_main", true);
        startActivity(i);
    }

    @Override
    public boolean dispatchKeyEvent(KeyEvent event) {
        if (event.getAction() == KeyEvent.ACTION_DOWN) {
            int kc = event.getKeyCode();
            if (kc == KeyEvent.KEYCODE_BACK) {
                if (errorShown) {
                    openSettings();
                    return true;
                }
                if (web != null && web.canGoBack()) {
                    web.goBack();
                    return true;
                }
            } else if (kc == KeyEvent.KEYCODE_DPAD_CENTER || kc == KeyEvent.KEYCODE_ENTER) {
                if (errorShown) {
                    retry();
                    return true;
                }
            } else if (kc == KeyEvent.KEYCODE_MENU || kc == KeyEvent.KEYCODE_SETTINGS) {
                openSettings();
                return true;
            }
        }
        return super.dispatchKeyEvent(event);
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (web != null) {
            web.onResume();
        }
        hideSystemUi();
    }

    @Override
    protected void onPause() {
        if (web != null) {
            web.onPause();
        }
        super.onPause();
    }

    @Override
    protected void onDestroy() {
        if (web != null) {
            web.destroy();
            web = null;
        }
        super.onDestroy();
    }

    private void hideSystemUi() {
        getWindow().getDecorView().setSystemUiVisibility(
                View.SYSTEM_UI_FLAG_FULLSCREEN
                        | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
                        | View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY);
    }

    public class JsBridge {
        @JavascriptInterface
        public void retry() {
            runOnUiThread(new Runnable() {
                @Override
                public void run() {
                    MainActivity.this.retry();
                }
            });
        }

        @JavascriptInterface
        public String getUrl() {
            return baseUrl;
        }
    }
}
