package org.mihrab.mihrab_native;

import android.app.AlarmManager;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.os.Bundle;
import android.widget.RemoteViews;
import org.json.JSONObject;
import java.util.Calendar;

/** The zakat widget: days left until the hawl completes (the zakat day) and its Hijri date. Never an amount. */
public class MihrabZakatWidget extends AppWidgetProvider {
    private static final String REFRESH = "org.mihrab.mihrab_native.ZAKAT_REFRESH";

    @Override public void onUpdate(Context context, AppWidgetManager manager, int[] ids) { refresh(context); }
    @Override public void onAppWidgetOptionsChanged(Context context, AppWidgetManager manager, int id, Bundle options) { refresh(context); }
    @Override public void onDisabled(Context context) {
        ((AlarmManager) context.getSystemService(Context.ALARM_SERVICE)).cancel(MihrabWidgetKit.broadcast(context, MihrabZakatWidget.class, REFRESH, 65520));
    }
    @Override public void onReceive(Context context, Intent intent) {
        super.onReceive(context, intent);
        if (REFRESH.equals(intent.getAction())) refresh(context);
    }

    static void refresh(Context context) {
        AppWidgetManager manager = AppWidgetManager.getInstance(context);
        int[] ids = manager.getAppWidgetIds(new ComponentName(context, MihrabZakatWidget.class));
        if (ids.length == 0) return;
        JSONObject data = MihrabWidgetKit.data(context);
        JSONObject z = data.optJSONObject("zakat");
        String day = z == null ? "" : z.optString("day", ""), hijri = z == null ? "" : z.optString("hijri", "");
        long left = -1;
        if (day.matches("\\d{4}-\\d{1,2}-\\d{1,2}")) {
            String[] p = day.split("-");
            Calendar target = Calendar.getInstance();
            target.clear();
            target.set(Integer.parseInt(p[0]), Integer.parseInt(p[1]) - 1, Integer.parseInt(p[2]));
            Calendar today = Calendar.getInstance();
            Calendar t0 = Calendar.getInstance();
            t0.clear();
            t0.set(today.get(Calendar.YEAR), today.get(Calendar.MONTH), today.get(Calendar.DAY_OF_MONTH));
            left = Math.round((target.getTimeInMillis() - t0.getTimeInMillis()) / 86_400_000.0);
        }
        String main;
        if (left > 0) main = MihrabWidgetKit.label(data, "daysLeft", "in {n} days").replace("{n}", String.valueOf(left));
        else if (left == 0) main = MihrabWidgetKit.label(data, "today", "Today");
        else main = MihrabWidgetKit.label(data, "noZakatDay", context.getString(R.string.widget_zakat_none));
        for (int id : ids) {
            try {
                RemoteViews v = new RemoteViews(context.getPackageName(), R.layout.widget_zakat);
                MihrabWidgetKit.direction(v, R.id.widget_root, data);
                int[] size = MihrabWidgetKit.sizePx(context, manager, id, 150, 150);
                v.setImageViewBitmap(R.id.widget_bg, MihrabWidgetKit.card(data, size[0], size[1], size[2]));
                v.setTextViewText(R.id.zakat_label, MihrabWidgetKit.label(data, "hawl", context.getString(R.string.widget_zakat_hawl)));
                v.setTextViewText(R.id.zakat_days, main);
                // The "set your zakat day" sentence is longer than a day count: smaller, on up to three lines.
                v.setTextViewTextSize(R.id.zakat_days, android.util.TypedValue.COMPLEX_UNIT_SP, left < 0 ? 15 : 24);
                v.setInt(R.id.zakat_days, "setMaxLines", left < 0 ? 3 : 2);
                v.setTextViewText(R.id.zakat_hijri, left >= 0 ? hijri : "");
                v.setOnClickPendingIntent(R.id.widget_root, MihrabWidgetKit.open(context, "tool-zakat", 65521));
                manager.updateAppWidget(id, v);
            } catch (Exception error) {
                android.util.Log.e("MihrabWidget", "Could not render zakat widget", error);
            }
        }
        // The count of days changes at midnight.
        Calendar midnight = Calendar.getInstance();
        midnight.add(Calendar.DAY_OF_MONTH, 1);
        midnight.set(Calendar.HOUR_OF_DAY, 0);
        midnight.set(Calendar.MINUTE, 0);
        midnight.set(Calendar.SECOND, 30);
        ((AlarmManager) context.getSystemService(Context.ALARM_SERVICE))
                .set(AlarmManager.RTC, midnight.getTimeInMillis(), MihrabWidgetKit.broadcast(context, MihrabZakatWidget.class, REFRESH, 65520));
    }
}
