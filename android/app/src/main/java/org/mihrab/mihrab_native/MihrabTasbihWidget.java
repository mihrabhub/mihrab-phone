package org.mihrab.mihrab_native;

import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.os.Bundle;
import android.widget.RemoteViews;
import org.json.JSONObject;

/**
 * The tasbih widget: a tap counts, a ring that never closes (it starts out of 100; on reaching half, the whole
 * doubles), a reset button, and "open the app" to the tasbih page. The count stays on the phone, in this widget.
 */
public class MihrabTasbihWidget extends AppWidgetProvider {
    private static final String COUNT = "org.mihrab.mihrab_native.TASBIH_COUNT", RESET = "org.mihrab.mihrab_native.TASBIH_RESET";

    private static SharedPreferences prefs(Context c) { return c.getSharedPreferences("mihrab_tasbih_widget", Context.MODE_PRIVATE); }

    @Override public void onUpdate(Context context, AppWidgetManager manager, int[] ids) { refresh(context); }
    @Override public void onAppWidgetOptionsChanged(Context context, AppWidgetManager manager, int id, Bundle options) { refresh(context); }
    @Override public void onReceive(Context context, Intent intent) {
        super.onReceive(context, intent);
        String a = intent.getAction();
        if (COUNT.equals(a)) {
            SharedPreferences p = prefs(context);
            long n = p.getLong("n", 0) + 1, total = Math.max(100, p.getLong("total", 100));
            if (n * 2 >= total) total *= 2;
            p.edit().putLong("n", n).putLong("total", total).apply();
            refresh(context);
        } else if (RESET.equals(a)) {
            prefs(context).edit().putLong("n", 0).putLong("total", 100).apply();
            refresh(context);
        }
    }

    static void refresh(Context context) {
        AppWidgetManager manager = AppWidgetManager.getInstance(context);
        int[] ids = manager.getAppWidgetIds(new ComponentName(context, MihrabTasbihWidget.class));
        if (ids.length == 0) return;
        JSONObject data = MihrabWidgetKit.data(context);
        SharedPreferences p = prefs(context);
        long n = p.getLong("n", 0), total = Math.max(100, p.getLong("total", 100));
        for (int id : ids) {
            try {
                RemoteViews v = new RemoteViews(context.getPackageName(), R.layout.widget_tasbih);
                MihrabWidgetKit.direction(v, R.id.widget_root, data);
                int[] size = MihrabWidgetKit.sizePx(context, manager, id, 150, 150);
                v.setImageViewBitmap(R.id.widget_bg, MihrabWidgetKit.card(data, size[0], size[1], size[2]));
                int side = Math.max(1, Math.round(Math.min(size[0], size[1]) * 0.72f));
                v.setImageViewBitmap(R.id.tasbih_ring, ring(data, side, n / (float) total));
                v.setTextViewText(R.id.tasbih_count, String.valueOf(n));
                v.setTextViewText(R.id.tasbih_open, MihrabWidgetKit.label(data, "openApp", context.getString(R.string.widget_open_app)));
                v.setOnClickPendingIntent(R.id.widget_root, MihrabWidgetKit.broadcast(context, MihrabTasbihWidget.class, COUNT, 65510));
                v.setOnClickPendingIntent(R.id.tasbih_reset, MihrabWidgetKit.broadcast(context, MihrabTasbihWidget.class, RESET, 65511));
                v.setOnClickPendingIntent(R.id.tasbih_open, MihrabWidgetKit.open(context, "tool-tasbih", 65512));
                manager.updateAppWidget(id, v);
            } catch (Exception error) {
                android.util.Log.e("MihrabWidget", "Could not render tasbih widget", error);
            }
        }
    }

    /** The ring: a faint full track and the app's accent over the counted share, from the top. */
    private static Bitmap ring(JSONObject data, int side, float share) {
        Bitmap b = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888);
        Canvas c = new Canvas(b);
        float stroke = side * 0.065f, r = side / 2f - stroke;
        RectF box = new RectF(side / 2f - r, side / 2f - r, side / 2f + r, side / 2f + r);
        Paint track = new Paint(Paint.ANTI_ALIAS_FLAG);
        track.setStyle(Paint.Style.STROKE);
        track.setStrokeWidth(stroke);
        track.setColor(0x14FFFFFF);
        c.drawOval(box, track);
        if (share > 0) {
            Paint arc = new Paint(track);
            arc.setStrokeCap(Paint.Cap.ROUND);
            arc.setColor(MihrabWidgetKit.color(data, "accent", 0xFF5EE3B5));
            c.drawArc(box, -90, 360 * Math.min(1f, share), false, arc);
        }
        return b;
    }
}
