package org.mihrab.mihrab_native;

import android.app.AlarmManager;
import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.res.ColorStateList;
import android.os.Build;
import android.os.Bundle;
import android.os.SystemClock;
import android.view.View;
import android.widget.RemoteViews;
import org.json.JSONArray;
import org.json.JSONObject;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import java.util.TimeZone;

/**
 * The prayer widget, medium size (4×2): the app's prayer card without its picture. Small and large are the
 * subclasses below it; all three are drawn here. No WebView, GPS, network or per-second service: Android's
 * Chronometer counts, and an alarm redraws when the shown prayer changes (and every 15 minutes for the bar).
 */
public class MihrabPrayerWidget extends AppWidgetProvider {
    static final int SMALL = 0, MEDIUM = 1, LARGE = 2;
    private static final String REFRESH = "org.mihrab.mihrab_native.WIDGET_REFRESH";
    private static final String[] IDS = {"fajr", "sunrise", "dhuhr", "asr", "maghrib", "isha"};
    private static final int[] TILE = {R.id.t0, R.id.t1, R.id.t2, R.id.t3, R.id.t4, R.id.t5};
    private static final int[] TILE_NAME = {R.id.n0, R.id.n1, R.id.n2, R.id.n3, R.id.n4, R.id.n5};
    private static final int[] TILE_TIME = {R.id.v0, R.id.v1, R.id.v2, R.id.v3, R.id.v4, R.id.v5};

    private static PendingIntent refreshIntent(Context context) {
        return MihrabWidgetKit.broadcast(context, MihrabPrayerWidget.class, REFRESH, 65500);
    }

    @Override public void onUpdate(Context context, AppWidgetManager manager, int[] ids) { refreshPrayers(context); }
    @Override public void onEnabled(Context context) { refreshPrayers(context); }
    @Override public void onAppWidgetOptionsChanged(Context context, AppWidgetManager manager, int id, Bundle options) { refreshPrayers(context); }
    @Override public void onReceive(Context context, Intent intent) {
        super.onReceive(context, intent);
        String action = intent.getAction();
        if (REFRESH.equals(action) || Intent.ACTION_BOOT_COMPLETED.equals(action) || Intent.ACTION_TIME_CHANGED.equals(action)
                || Intent.ACTION_TIMEZONE_CHANGED.equals(action) || Intent.ACTION_MY_PACKAGE_REPLACED.equals(action)) {
            MihrabWidgetKit.refreshAll(context);
        }
    }

    /** Kept for MainActivity's "updateWidget": every Mihrab widget. */
    public static boolean refreshAll(Context context) { return MihrabWidgetKit.refreshAll(context); }

    private static int[] ids(Context context, AppWidgetManager manager, Class<?> c) {
        return manager.getAppWidgetIds(new ComponentName(context, c));
    }

    static boolean refreshPrayers(Context context) {
        AppWidgetManager manager = AppWidgetManager.getInstance(context);
        int[] small = ids(context, manager, MihrabPrayerSmallWidget.class);
        int[] medium = ids(context, manager, MihrabPrayerWidget.class);
        int[] large = ids(context, manager, MihrabPrayerLargeWidget.class);
        AlarmManager alarm = (AlarmManager) context.getSystemService(Context.ALARM_SERVICE);
        if (small.length + medium.length + large.length == 0) {
            alarm.cancel(refreshIntent(context));
            return true;
        }
        try {
            JSONObject data = MihrabWidgetKit.data(context);
            long now = System.currentTimeMillis();
            Shown shown = Shown.of(data, now);
            for (int id : small) manager.updateAppWidget(id, render(context, manager, id, SMALL, data, shown, now));
            for (int id : medium) manager.updateAppWidget(id, render(context, manager, id, MEDIUM, data, shown, now));
            for (int id : large) manager.updateAppWidget(id, render(context, manager, id, LARGE, data, shown, now));
            alarm.cancel(refreshIntent(context));
            long next = Math.min(shown.changeAt > now ? shown.changeAt : Long.MAX_VALUE, now + 15 * 60_000L);
            long trigger = SystemClock.elapsedRealtime() + Math.max(1000, next - now + 1000);
            if (shown.changeAt > now && next == shown.changeAt && (Build.VERSION.SDK_INT < 31 || alarm.canScheduleExactAlarms())) {
                alarm.setExact(AlarmManager.ELAPSED_REALTIME, trigger, refreshIntent(context));
            } else {
                alarm.set(AlarmManager.ELAPSED_REALTIME, trigger, refreshIntent(context));
            }
            return true;
        } catch (Exception error) {
            android.util.Log.e("MihrabWidget", "Could not render prayer widget", error);
            return false;
        }
    }

    /** The prayer the widgets show now: for 25 minutes after its adhan the one that came in, else the next. */
    static final class Shown {
        JSONObject prayer; long at; boolean elapsed; long changeAt; long fromAt; List<JSONObject> day = new ArrayList<>();
        TimeZone zone;

        static Shown of(JSONObject data, long now) throws Exception {
            Shown s = new Shown();
            s.zone = TimeZone.getTimeZone(data.optString("timeZone", TimeZone.getDefault().getID()));
            JSONArray all = data.optJSONArray("prayers");
            if (all == null) all = new JSONArray();
            List<JSONObject> prayers = new ArrayList<>();
            for (int i = 0; i < all.length(); i++) prayers.add(all.getJSONObject(i));
            List<JSONObject> five = new ArrayList<>();
            for (JSONObject p : prayers) if (!"sunrise".equals(p.optString("id"))) five.add(p);
            long[] times = new long[five.size()];
            for (int i = 0; i < times.length; i++) times[i] = five.get(i).optLong("at");
            long grace = Math.max(0, Math.min(1_800_000L, data.optLong("graceMs", 1_500_000L)));
            WidgetPrayerState st = WidgetPrayerState.select(now, times, grace);
            if (st.index < 0) return s;
            s.prayer = five.get(st.index);
            s.at = times[st.index];
            s.elapsed = st.elapsed;
            s.changeAt = st.changeAt;
            // The bar runs from the prayer before the shown one (or from its adhan while it is in its 25 minutes).
            long before = 0;
            for (long t : times) if (t < s.at && t > before) before = t;
            s.fromAt = before;
            // The six times of the shown prayer's day, for the large widget.
            String key = dayKey(s.at, s.zone);
            for (JSONObject p : prayers) if (dayKey(p.optLong("at"), s.zone).equals(key)) s.day.add(p);
            return s;
        }

        static String dayKey(long at, TimeZone zone) {
            SimpleDateFormat f = new SimpleDateFormat("yyyy-MM-dd", Locale.US);
            f.setTimeZone(zone);
            return f.format(new Date(at));
        }
    }

    private static String clock(JSONObject p, TimeZone zone) {
        String t = p.optString("time24", "");
        if (t.matches("(?:[01][0-9]|2[0-3]):[0-5][0-9]")) return t;
        SimpleDateFormat f = new SimpleDateFormat("HH:mm", Locale.US);
        f.setTimeZone(zone);
        return f.format(new Date(p.optLong("at")));
    }

    private static String hijriToday(JSONObject data) {
        JSONObject h = data.optJSONObject("hijri");
        if (h == null) return "";
        Calendar c = Calendar.getInstance();
        return h.optString(c.get(Calendar.YEAR) + "-" + (c.get(Calendar.MONTH) + 1) + "-" + c.get(Calendar.DAY_OF_MONTH), "");
    }

    private static RemoteViews render(Context context, AppWidgetManager manager, int id, int kind, JSONObject data, Shown shown, long now) {
        int layout = kind == SMALL ? R.layout.widget_prayer_small : kind == LARGE ? R.layout.widget_prayer_large : R.layout.prayer_widget;
        RemoteViews v = new RemoteViews(context.getPackageName(), layout);
        MihrabWidgetKit.direction(v, R.id.widget_root, data);
        int[] size = MihrabWidgetKit.sizePx(context, manager, id, kind == SMALL ? 110 : 250, kind == LARGE ? 180 : 110);
        v.setOnClickPendingIntent(R.id.widget_root, MihrabWidgetKit.open(context, "tab-prayers", 65501));

        JSONObject p = shown.prayer;
        if (p == null) {
            v.setImageViewBitmap(R.id.widget_bg, MihrabWidgetKit.card(data, size[0], size[1], size[2]));
            v.setTextViewText(R.id.widget_prayer, MihrabWidgetKit.label(data, "empty", context.getString(R.string.widget_refresh)));
            v.setViewVisibility(R.id.widget_countdown, View.GONE);
            v.setViewVisibility(R.id.widget_remaining, View.GONE);
            return v;
        }
        v.setTextViewText(R.id.widget_prayer, p.optString("name"));
        v.setViewVisibility(R.id.widget_countdown, View.VISIBLE);
        v.setViewVisibility(R.id.widget_remaining, View.VISIBLE);
        v.setTextViewText(R.id.widget_remaining, shown.elapsed
                ? MihrabWidgetKit.label(data, "elapsed", context.getString(R.string.widget_elapsed))
                : MihrabWidgetKit.label(data, "remaining", context.getString(R.string.widget_remaining)));
        int gold = MihrabWidgetKit.color(data, "gold", 0xFFEF9F27);
        v.setTextColor(R.id.widget_remaining, shown.elapsed ? gold : 0xD9FFFFFF);
        v.setBoolean(R.id.widget_countdown, "setCountDown", !shown.elapsed);
        v.setChronometer(R.id.widget_countdown, SystemClock.elapsedRealtime() + shown.at - now, "%s", true);

        // The bar: the share of the time from the prayer before to the shown one (25 minutes after the adhan, of
        // those 25 minutes).
        int progress;
        if (shown.elapsed) progress = (int) Math.min(100, Math.max(2, (now - shown.at) * 100 / Math.max(1, shown.changeAt - shown.at)));
        else if (shown.fromAt > 0) progress = (int) Math.min(100, Math.max(2, (now - shown.fromAt) * 100 / Math.max(1, shown.at - shown.fromAt)));
        else progress = 35;
        v.setImageViewBitmap(R.id.widget_bg, MihrabWidgetKit.card(data, size[0], size[1], size[2], progress / 100f));

        if (kind == SMALL) {
            v.setTextViewText(R.id.widget_label, MihrabWidgetKit.label(data, "next", context.getString(R.string.widget_next_prayer)));
            v.setViewVisibility(R.id.widget_label, shown.elapsed ? View.INVISIBLE : View.VISIBLE);
            return v;
        }
        String hijri = hijriToday(data), city = data.optString("city", "");
        v.setTextViewText(R.id.widget_hijri, kind == LARGE && !city.isEmpty() ? hijri + "  ·  " + city : hijri);
        v.setViewVisibility(R.id.widget_hijri, hijri.isEmpty() ? View.GONE : View.VISIBLE);
        String time = clock(p, shown.zone);
        v.setTextViewText(R.id.widget_time_city, kind == MEDIUM && !city.isEmpty() ? time + " · " + city : time);
        if (kind == LARGE) {
            int accent = MihrabWidgetKit.color(data, "accent", 0xFF5EE3B5), onAccent = MihrabWidgetKit.color(data, "onAccent", 0xFF073326);
            JSONObject names = data.optJSONObject("prayerNames");
            for (int i = 0; i < 6; i++) {
                JSONObject t = null;
                for (JSONObject d : shown.day) if (IDS[i].equals(d.optString("id"))) t = d;
                boolean on = t != null && t.optLong("at") == shown.at;
                String name = t != null ? t.optString("name") : names != null ? names.optString(IDS[i], "") : "";
                v.setTextViewText(TILE_NAME[i], name);
                v.setTextViewText(TILE_TIME[i], t == null ? "—" : clock(t, shown.zone));
                v.setTextColor(TILE_NAME[i], on ? onAccent : 0xD9FFFFFF);
                v.setTextColor(TILE_TIME[i], on ? onAccent : 0xFFFFFFFF);
                if (Build.VERSION.SDK_INT >= 31) {
                    v.setColorStateList(TILE[i], "setBackgroundTintList", ColorStateList.valueOf(on ? accent : 0x38000000));
                } else {
                    v.setInt(TILE[i], "setBackgroundResource", on ? R.drawable.widget_tile_on : R.drawable.widget_tile);
                }
            }
        }
        return v;
    }
}
