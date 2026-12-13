package com.uliptracker;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/**
 * Fallback for phones whose job scheduler refuses the app's background job: a repeating alarm runs the same
 * check. Also re-books the schedule after a restart or an app update.
 */
public class AlertAlarm extends BroadcastReceiver {
    static final String ACTION = "com.uliptracker.CHECK";

    @Override
    public void onReceive(final Context c, Intent intent) {
        String a = intent != null ? intent.getAction() : null;
        if (!ACTION.equals(a)) {                  // boot or app update: book the schedule again
            Alerts.schedule(c);
            return;
        }
        final PendingResult pr = goAsync();
        new Thread(new Runnable() {
            @Override public void run() {
                try { AlertWork.run(c.getApplicationContext()); }
                finally { pr.finish(); }
            }
        }).start();
    }
}
