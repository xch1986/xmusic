package com.xch1986.lunatv_shell;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;

/** 开机自启：仅在已配置地址时拉起主界面，避免首次开机弹空页面。 */
public class BootReceiver extends BroadcastReceiver {

    @Override
    public void onReceive(Context context, Intent intent) {
        if (!Intent.ACTION_BOOT_COMPLETED.equals(intent.getAction())) {
            return;
        }
        SharedPreferences sp = context.getSharedPreferences(
                MainActivity.PREFS, Context.MODE_PRIVATE);
        String url = sp.getString(MainActivity.KEY_URL, "");
        if (url == null || url.isEmpty()) {
            return;
        }
        Intent main = new Intent(context, MainActivity.class);
        main.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        context.startActivity(main);
    }
}
