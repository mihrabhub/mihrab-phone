package org.mihrab.mihrab_native;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.content.Context;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.Shader;
import android.os.Bundle;
import android.view.View;
import android.widget.RemoteViews;
import org.json.JSONObject;

/** What every Mihrab widget shares: the data the app sent, its colors and direction, the card, and the taps. */
final class MihrabWidgetKit {
    private MihrabWidgetKit() {}

    /** The schedule, labels, colors, Hijri dates and zakat day that AppState.updateWidget saved. */
    static JSONObject data(Context context) {
        try {
            return new JSONObject(context.getSharedPreferences("mihrab_widget", Context.MODE_PRIVATE).getString("schedule", "{}"));
        } catch (Exception e) {
            return new JSONObject();
        }
    }

    static String label(JSONObject data, String key, String fallback) {
        JSONObject labels = data.optJSONObject("labels");
        String v = labels == null ? "" : labels.optString(key, "");
        return v.isEmpty() ? fallback : v;
    }

    static int color(JSONObject data, String key, int fallback) {
        JSONObject colors = data.optJSONObject("colors");
        String v = colors == null ? "" : colors.optString(key, "");
        try {
            return v.matches("#[0-9a-fA-F]{6}") ? Color.parseColor(v) : fallback;
        } catch (Exception e) {
            return fallback;
        }
    }

    /** The app's language direction, not the phone's. */
    static void direction(RemoteViews view, int rootId, JSONObject data) {
        boolean rtl = data.optBoolean("rtl", true);
        view.setInt(rootId, "setLayoutDirection", rtl ? View.LAYOUT_DIRECTION_RTL : View.LAYOUT_DIRECTION_LTR);
    }

    /** The widget's size on the home screen in pixels (portrait: least width, most height). */
    static int[] sizePx(Context context, AppWidgetManager manager, int id, int defW, int defH) {
        Bundle o = manager.getAppWidgetOptions(id);
        float d = context.getResources().getDisplayMetrics().density;
        int w = o == null ? 0 : o.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH);
        int h = o == null ? 0 : o.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT);
        if (w <= 0) w = defW;
        if (h <= 0) h = defH;
        // Kept modest: the picture travels to the launcher with every update.
        float scale = Math.min(d, 2f);
        return new int[]{Math.max(1, Math.round(w * scale)), Math.max(1, Math.round(h * scale)), Math.round(scale * 100)};
    }

    /** The prayer card without its picture: a rounded gradient in the app's colors with a thin border. */
    static Bitmap card(JSONObject data, int w, int h, int scale100) { return card(data, w, h, scale100, -1); }

    /** The card, with the golden progress bar along its bottom edge when [bar] is 0..1. */
    static Bitmap card(JSONObject data, int w, int h, int scale100, float bar) {
        float s = scale100 / 100f;
        Bitmap b = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
        Canvas c = new Canvas(b);
        float r = 22 * s, inset = 0.75f * s;
        RectF box = new RectF(inset, inset, w - inset, h - inset);
        Paint fill = new Paint(Paint.ANTI_ALIAS_FLAG);
        fill.setShader(new LinearGradient(0, 0, 0, h, color(data, "top", 0xFF0B3A2E), color(data, "bottom", 0xFF06201A), Shader.TileMode.CLAMP));
        c.drawRoundRect(box, r, r, fill);
        Paint stroke = new Paint(Paint.ANTI_ALIAS_FLAG);
        stroke.setStyle(Paint.Style.STROKE);
        stroke.setStrokeWidth(1.5f * s);
        stroke.setColor(color(data, "border", 0xFF1D5A49));
        if (bar >= 0) {
            android.graphics.Path clip = new android.graphics.Path();
            clip.addRoundRect(box, r, r, android.graphics.Path.Direction.CW);
            c.save();
            c.clipPath(clip);
            float bh = 5 * s;
            Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
            p.setColor(0x1FFFFFFF);
            c.drawRect(0, h - bh, w, h, p);
            p.setColor(color(data, "gold", 0xFFEF9F27));
            float len = w * Math.max(0f, Math.min(1f, bar));
            boolean rtl = data.optBoolean("rtl", true);
            if (rtl) c.drawRect(w - len, h - bh, w, h, p); else c.drawRect(0, h - bh, len, h, p);
            c.restore();
        }
        c.drawRoundRect(box, r, r, stroke);
        return b;
    }

    /** Opens the app on a page: tab-prayers, tool-tasbih, tool-zakat. */
    static PendingIntent open(Context context, String tabId, int code) {
        Intent i = new Intent(context, MainActivity.class)
                .setAction("org.mihrab.mihrab_native.OPEN_" + tabId)
                .putExtra("tabId", tabId)
                .setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        return PendingIntent.getActivity(context, code, i, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }

    static PendingIntent broadcast(Context context, Class<?> receiver, String action, int code) {
        Intent i = new Intent(context, receiver).setAction(action);
        return PendingIntent.getBroadcast(context, code, i, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }

    /** Every Mihrab widget on the home screen, after the app sent new data. */
    static boolean refreshAll(Context context) {
        boolean ok = MihrabPrayerWidget.refreshPrayers(context);
        MihrabTasbihWidget.refresh(context);
        MihrabZakatWidget.refresh(context);
        return ok;
    }
}
