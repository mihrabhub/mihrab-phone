package org.mihrab.mihrab_native;

import android.app.AlarmManager;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.media.AudioAttributes;
import android.net.Uri;
import android.os.Build;
import android.app.Notification;
import java.text.SimpleDateFormat;
import java.util.Locale;
import java.util.TimeZone;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * Hands the core's notification plan (notify_plan: id, title, body, schedule.at, channelId, sound) to the
 * system. The plan is kept so alarms survive a reboot or an update; Flutter replaces it whenever it changes.
 * Adhan audio is the adhan channel's sound, as in the phone app.
 */
public class MihrabAlarms extends BroadcastReceiver {
    static final String ADHAN = "mihrab-adhan-v2";
    /** With sound: adhan without its audio, and the user's custom reminders. */
    static final String VISIBLE = "mihrab-visible-v2";
    /** Silent, shade only: pre-prayer, wird, lesson, adhkar. */
    static final String QUIET = "mihrab-quiet-v1";
    private static final String GROUP = "org.mihrab.ALERTS";
    private static final String TAG = "mihrab:";
    private static final String PREFS = "mihrab_alarms";
    private static final String FIRE = "org.mihrab.mihrab_native.ALARM";

    static void channels(Context context) {
        if (Build.VERSION.SDK_INT < 26) return;
        NotificationManager manager = ((NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE));
        NotificationChannel adhan = new NotificationChannel(ADHAN, context.getString(R.string.channel_adhan), NotificationManager.IMPORTANCE_HIGH);
        Uri sound = Uri.parse("android.resource://" + context.getPackageName() + "/" + R.raw.adhan);
        adhan.setSound(sound, new AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build());
        NotificationChannel visible = new NotificationChannel(VISIBLE, context.getString(R.string.channel_visible), NotificationManager.IMPORTANCE_HIGH);
        visible.enableVibration(true);
        NotificationChannel quiet = new NotificationChannel(QUIET, context.getString(R.string.channel_quiet), NotificationManager.IMPORTANCE_LOW);
        quiet.setSound(null, null);
        quiet.enableVibration(false);
        manager.createNotificationChannel(adhan);
        manager.createNotificationChannel(visible);
        manager.createNotificationChannel(quiet);
    }

    private static PendingIntent intent(Context context, int id, String payload) {
        Intent fire = new Intent(context, MihrabAlarms.class).setAction(FIRE).putExtra("id", id);
        if (payload != null) fire.putExtra("payload", payload);
        return PendingIntent.getBroadcast(context, id, fire, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }

    /** The core's instants: `2026-11-30T06:21:00.000Z` (milliseconds optional). */
    static long parseIso(String value) {
        String[] patterns = {"yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", "yyyy-MM-dd'T'HH:mm:ss'Z'"};
        for (String pattern : patterns) {
            try {
                SimpleDateFormat format = new SimpleDateFormat(pattern, Locale.US);
                format.setTimeZone(TimeZone.getTimeZone("UTC"));
                format.setLenient(false);
                return format.parse(value).getTime();
            } catch (Exception ignored) {
            }
        }
        return 0;
    }

    // ----- Lifecycle: one slot per category (a new one replaces the old), and an expiry tied to its meaning -----

    /** The slot a notification occupies: prayer | pre | wird | lesson | adhkar | custom:<title>. */
    static String slot(JSONObject item) {
        JSONObject extra = item.optJSONObject("extra");
        String type = extra == null ? "" : extra.optString("type");
        switch (type) {
            case "prayer": return "prayer";
            case "pre_prayer": return "pre";
            case "quran_reading": case "quran_hifz": return "wird";
            case "adhkar": return "adhkar";
            // The daily lesson carries its channel/series; a custom video reminder only its videoId.
            case "lesson": return extra.has("seriesId") || extra.has("audioLesson") || extra.has("channelId")
                    ? "lesson" : "custom:" + item.optString("title");
            default: return "custom:" + item.optString("title");
        }
    }

    /** Channel by sound policy: adhan (its audio) or sound for adhan/custom; everything else silent. */
    static String channelFor(JSONObject item, String slot) {
        if ("prayer".equals(slot)) return item.optString("channelId", VISIBLE);
        if (slot.startsWith("custom:")) return VISIBLE;
        return QUIET;
    }

    /** When the notification stops being useful (ms since epoch), or 0 for none. */
    static long expiry(Context context, JSONObject item, String slot, long at) {
        try {
            JSONArray plan = new JSONArray(context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString("plan", "[]"));
            JSONObject extra = item.optJSONObject("extra");
            String prayerId = extra == null ? "" : extra.optString("prayerId");
            long next = 0;
            for (int i = 0; i < plan.length(); i++) {
                JSONObject other = plan.getJSONObject(i);
                JSONObject ox = other.optJSONObject("extra");
                if (ox == null || !"prayer".equals(ox.optString("type"))) continue;
                JSONObject w = other.optJSONObject("schedule");
                long t = w == null ? 0 : parseIso(w.optString("at"));
                if (t <= at) continue;
                // pre-prayer: until its own adhan; adhan: until the next prayer's adhan.
                if ("pre".equals(slot) && !prayerId.equals(ox.optString("prayerId"))) continue;
                if (next == 0 || t < next) next = t;
            }
            switch (slot) {
                case "prayer": return next > 0 ? next : at + 6 * 3600_000L;
                case "pre": return next > 0 ? next : at + 60 * 60_000L;
                case "wird": {
                    java.util.Calendar end = java.util.Calendar.getInstance();
                    end.setTimeInMillis(at);
                    end.set(java.util.Calendar.HOUR_OF_DAY, 23);
                    end.set(java.util.Calendar.MINUTE, 59);
                    return end.getTimeInMillis();
                }
                case "lesson": return at + 3 * 3600_000L;
                default: return at + 23 * 3600_000L; // custom: replaced by its next occurrence anyway
            }
        } catch (Exception ignored) {
            return 0;
        }
    }

    /** Removes the given slots (e.g. the page the user just opened). "custom" clears every custom slot. */
    static void clearSlots(Context context, java.util.List<String> slots) {
        NotificationManager manager = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
        if (Build.VERSION.SDK_INT >= 23) {
            for (android.service.notification.StatusBarNotification sbn : manager.getActiveNotifications()) {
                String tag = sbn.getTag();
                if (tag == null || !tag.startsWith(TAG)) continue;
                String s = tag.substring(TAG.length());
                for (String want : slots) {
                    if (s.equals(want) || ("custom".equals(want) && s.startsWith("custom:"))) manager.cancel(tag, sbn.getId());
                }
            }
        } else {
            for (String want : slots) manager.cancel(TAG + want, 1);
        }
        summary(context);
    }

    /** One collapsed bundle in the shade once two or more Mihrab alerts are showing. */
    static void summary(Context context) {
        if (Build.VERSION.SDK_INT < 24) return;
        NotificationManager manager = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
        int count = 0;
        for (android.service.notification.StatusBarNotification sbn : manager.getActiveNotifications()) {
            String tag = sbn.getTag();
            if (tag != null && tag.startsWith(TAG) && !tag.equals(TAG + "summary")) count++;
        }
        if (count < 2) {
            manager.cancel(TAG + "summary", 1);
            return;
        }
        Notification.Builder b = Build.VERSION.SDK_INT >= 26 ? new Notification.Builder(context, QUIET) : new Notification.Builder(context);
        b.setSmallIcon(R.drawable.ic_stat_mihrab)
                .setContentTitle(context.getString(R.string.notif_summary))
                .setGroup(GROUP)
                .setGroupSummary(true)
                .setOnlyAlertOnce(true)
                .setAutoCancel(true);
        manager.notify(TAG + "summary", 1, b.build());
    }

    /** Replaces every scheduled alarm with [plan] (a JSON array from the core). Returns how many were set. */
    static int schedule(Context context, String plan) throws Exception {
        channels(context);
        SharedPreferences prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
        AlarmManager alarms = (AlarmManager) context.getSystemService(Context.ALARM_SERVICE);
        JSONArray previous = new JSONArray(prefs.getString("plan", "[]"));
        for (int i = 0; i < previous.length(); i++) alarms.cancel(intent(context, previous.getJSONObject(i).optInt("id"), null));
        JSONArray items = new JSONArray(plan);
        int count = 0;
        long now = System.currentTimeMillis();
        boolean exactAllowed = Build.VERSION.SDK_INT < 31 || alarms.canScheduleExactAlarms();
        for (int i = 0; i < items.length(); i++) {
            JSONObject item = items.getJSONObject(i);
            JSONObject when = item.optJSONObject("schedule");
            if (when == null) continue;
            long at = parseIso(when.optString("at"));
            if (at <= 0) continue;
            if (at <= now) continue;
            PendingIntent pending = intent(context, item.optInt("id"), item.toString());
            if (item.optBoolean("isExactNotification", false) && exactAllowed) {
                alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending);
            } else {
                alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pending);
            }
            count++;
        }
        prefs.edit().putString("plan", items.toString()).apply();
        return count;
    }

    @Override
    public void onReceive(Context context, Intent intent) {
        String action = intent.getAction();
        if (Intent.ACTION_BOOT_COMPLETED.equals(action) || Intent.ACTION_MY_PACKAGE_REPLACED.equals(action)
                || Intent.ACTION_TIME_CHANGED.equals(action) || Intent.ACTION_TIMEZONE_CHANGED.equals(action)) {
            try {
                schedule(context, context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString("plan", "[]"));
            } catch (Exception error) {
                android.util.Log.w("MihrabAlarms", "reschedule failed", error);
            }
            MihrabPrayerWidget.refreshAll(context);
            return;
        }
        if (!FIRE.equals(action)) return;
        try {
            JSONObject item = new JSONObject(intent.getStringExtra("payload"));
            channels(context);
            String slot = slot(item);
            String channel = channelFor(item, slot);
            JSONObject when = item.optJSONObject("schedule");
            long at = when == null ? System.currentTimeMillis() : parseIso(when.optString("at"));
            if (at <= 0) at = System.currentTimeMillis();
            long expires = expiry(context, item, slot, at);
            Intent open = new Intent(context, MainActivity.class).setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
            JSONObject extra = item.optJSONObject("extra");
            if (extra != null) open.putExtra("tabId", extra.optString("tabId"));
            Notification.Builder built = Build.VERSION.SDK_INT >= 26
                    ? new Notification.Builder(context, channel)
                    : new Notification.Builder(context);
            built.setSmallIcon(R.drawable.ic_stat_mihrab)
                    .setContentTitle(item.optString("title"))
                    .setContentText(item.optString("body"))
                    .setStyle(new Notification.BigTextStyle().bigText(item.optString("body")))
                    .setCategory(ADHAN.equals(channel) ? Notification.CATEGORY_ALARM : Notification.CATEGORY_REMINDER)
                    .setAutoCancel(true)
                    .setGroup(GROUP)
                    .setContentIntent(PendingIntent.getActivity(context, item.optInt("id"), open, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
            long left = expires - System.currentTimeMillis();
            if (expires > 0 && left <= 0) return; // fired too late to still mean anything
            if (Build.VERSION.SDK_INT >= 26 && expires > 0) built.setTimeoutAfter(left);
            if (Build.VERSION.SDK_INT < 26) {
                if (QUIET.equals(channel)) {
                    built.setPriority(Notification.PRIORITY_LOW);
                } else {
                    built.setPriority(Notification.PRIORITY_HIGH);
                    built.setDefaults(Notification.DEFAULT_ALL);
                }
                if (ADHAN.equals(channel)) built.setSound(Uri.parse("android.resource://" + context.getPackageName() + "/" + R.raw.adhan));
            }
            NotificationManager manager = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
            // The adhan replaces the pre-prayer notice; a slot keeps one notification per category.
            if ("prayer".equals(slot)) manager.cancel(TAG + "pre", 1);
            manager.notify(TAG + slot, 1, built.build());
            summary(context);
            MihrabPrayerWidget.refreshAll(context);
        } catch (SecurityException denied) {
            android.util.Log.w("MihrabAlarms", "notification permission denied");
        } catch (Exception error) {
            android.util.Log.w("MihrabAlarms", "could not show notification", error);
        }
    }
}
