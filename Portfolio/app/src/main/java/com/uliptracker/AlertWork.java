package com.uliptracker;

import android.content.Context;

/** The background check itself: refresh prices, then post alerts. Shared by AlertJob and AlertAlarm. */
final class AlertWork {
    private AlertWork() { }

    /** Returns true if it should be retried soon (e.g. no network). */
    static boolean run(Context c) {
        try {
            Store store = new Store(c);
            // background auto-refresh only (no alerts to check) can be limited to market hours
            if (!Alerts.needAlerts(c) && Alerts.autoMarketOnly(c) && !Alerts.marketWindow(store.refreshedAt)) return false;
            int[] r = Updater.run(store, Updater.online(store, null), null);
            boolean retry = r[0] == 0 && r[1] > 0;
            Alerts.check(c, store);
            return retry;
        } catch (Throwable t) {
            Crash.save(c, t);
            return true;
        }
    }
}
