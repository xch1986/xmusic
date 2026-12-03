package com.xch1986.lunatv_shell;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Bundle;
import android.view.View;
import android.widget.Button;
import android.widget.EditText;
import android.widget.Toast;

/** 首次启动 / 换网段时填写 LunaTV 地址，保存到本地，不写死在 APK 里。 */
public class SettingsActivity extends Activity {

    private EditText urlEdit;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_settings);

        urlEdit = findViewById(R.id.url_edit);
        SharedPreferences sp = getSharedPreferences(MainActivity.PREFS, Context.MODE_PRIVATE);
        String saved = sp.getString(MainActivity.KEY_URL, "");
        if (saved != null && !saved.isEmpty()) {
            urlEdit.setText(saved);
        }

        findViewById(R.id.btn_save).setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                String url = urlEdit.getText().toString().trim();
                if (url.isEmpty()) {
                    Toast.makeText(SettingsActivity.this, "请输入 NAS 地址", Toast.LENGTH_LONG).show();
                    return;
                }
                if (!url.startsWith("http://") && !url.startsWith("https://")) {
                    url = "http://" + url;
                }
                while (url.endsWith("/")) {
                    url = url.substring(0, url.length() - 1);
                }
                SharedPreferences sp2 = getSharedPreferences(MainActivity.PREFS, Context.MODE_PRIVATE);
                sp2.edit().putString(MainActivity.KEY_URL, url).apply();

                startActivity(new Intent(SettingsActivity.this, MainActivity.class));
                finish();
            }
        });

        Button cancel = findViewById(R.id.btn_cancel);
        if (getIntent().getBooleanExtra("from_main", false)) {
            cancel.setText("返回播放");
        }
        cancel.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                finish();
            }
        });
    }
}
