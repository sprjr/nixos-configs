package hermes.widget;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.text.format.DateUtils;
import android.util.SizeF;
import android.view.View;
import android.widget.RemoteViews;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.text.DateFormat;
import java.util.HashMap;
import java.util.Map;

/** Draws the stored document. The launcher picks the entry that fits the current size. */
final class Renderer {
    private static final int[] HEIGHTS = {40, 110, 150, 190, 230, 280, 340, 420};
    private static final int WIDTH = 110;

    private Renderer() {}

    static void updateAll(Context context) {
        JSONObject data = document(context);
        String error = Store.prefs(context).getString(Store.ERROR, null);
        Map<SizeF, RemoteViews> sizes = new HashMap<>();
        for (int height : HEIGHTS) {
            sizes.put(new SizeF(WIDTH, height), draw(context, data, error, height));
        }
        AppWidgetManager.getInstance(context).updateAppWidget(
                new ComponentName(context, WidgetProvider.class), new RemoteViews(sizes));
    }

    private static JSONObject document(Context context) {
        String body = Store.prefs(context).getString(Store.BODY, null);
        try {
            return body == null ? null : new JSONObject(body);
        } catch (JSONException e) {
            return null;
        }
    }

    private static RemoteViews draw(Context context, JSONObject data, String error, int height) {
        RemoteViews views = new RemoteViews(context.getPackageName(), R.layout.widget);
        String title = context.getString(R.string.app_name);
        String big = "";
        String caption = error == null ? "Waiting for the first update" : "Can't load. Tap for details";
        JSONArray rows = new JSONArray();
        String tone = "";
        if (data != null) {
            title = data.optString("title", title);
            big = data.optString("big");
            caption = data.optString("caption");
            tone = data.optString("tone");
            rows = data.optJSONArray("rows") == null ? rows : data.optJSONArray("rows");
        }

        boolean compact = height < 100;
        if (compact) {
            int side = px(context, 12);
            views.setViewPadding(android.R.id.background, side, px(context, 4), side, px(context, 4));
            if (!big.isEmpty()) {
                title = title + "  " + big;
            } else if (data == null) {
                title = title + "  " + caption;
            }
        }
        views.setTextViewText(R.id.title, title);

        // Spend the height in priority order: big value, footer, caption, then rows.
        float scale = Math.max(1f, context.getResources().getConfiguration().fontScale);
        float left = compact ? 0 : height - 24 - 32;
        left -= show(views, R.id.big, big, 38 * scale, left);
        left -= show(views, R.id.footer, footer(data, error), 16 * scale, left);
        left -= show(views, R.id.caption, caption, 17 * scale, left);
        tint(views, R.id.big, tone, R.color.text);
        if (data != null && (error != null || isStale(data))) {
            views.setColor(R.id.footer, "setTextColor", R.color.warn);
        }

        int count = Math.min(rows.length(), Math.max(0, (int) (left / (22 * scale))));
        views.removeAllViews(R.id.rows);
        for (int i = 0; i < count; i++) {
            JSONObject row = rows.optJSONObject(i);
            if (row == null) {
                continue;
            }
            RemoteViews line = new RemoteViews(context.getPackageName(), R.layout.row);
            line.setTextViewText(R.id.label, row.optString("label"));
            line.setTextViewText(R.id.value, row.optString("value"));
            tint(line, R.id.value, row.optString("tone"), R.color.text);
            views.addView(R.id.rows, line);
        }

        views.setOnClickPendingIntent(android.R.id.background, open(context, data));
        views.setOnClickPendingIntent(R.id.refresh, PendingIntent.getBroadcast(context, 0,
                new Intent(context, WidgetProvider.class).setAction(WidgetProvider.ACTION_REFRESH),
                PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT));
        return views;
    }

    private static float show(RemoteViews views, int id, String text, float needs, float left) {
        boolean visible = !text.isEmpty() && left >= needs;
        views.setTextViewText(id, text);
        views.setViewVisibility(id, visible ? View.VISIBLE : View.GONE);
        return visible ? needs : 0;
    }

    private static void tint(RemoteViews views, int id, String tone, int fallback) {
        int color = fallback;
        if ("ok".equals(tone)) {
            color = R.color.ok;
        } else if ("warn".equals(tone)) {
            color = R.color.warn;
        } else if ("bad".equals(tone)) {
            color = R.color.bad;
        } else if ("muted".equals(tone)) {
            color = R.color.muted;
        }
        views.setColor(id, "setTextColor", color);
    }

    private static boolean isStale(JSONObject data) {
        long age = System.currentTimeMillis() - data.optLong("updated") * 1000;
        return age > data.optLong("stale_minutes", 180) * 60000;
    }

    private static String footer(JSONObject data, String error) {
        if (data == null) {
            return "";
        }
        String when = DateUtils.formatSameDayTime(data.optLong("updated") * 1000,
                System.currentTimeMillis(), DateFormat.SHORT, DateFormat.SHORT).toString();
        if (error != null) {
            return "Offline · " + when;
        }
        return (isStale(data) ? "Old data · " : "Updated ") + when;
    }

    // With no data yet, a tap opens the app so the error can be read.
    private static PendingIntent open(Context context, JSONObject data) {
        String tap = context.getString(R.string.tap);
        Intent intent = data == null || tap.isEmpty()
                ? new Intent(context, MainActivity.class)
                : new Intent(Intent.ACTION_VIEW, Uri.parse(tap));
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        return PendingIntent.getActivity(context, 0, intent,
                PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
    }

    private static int px(Context context, int dp) {
        return Math.round(dp * context.getResources().getDisplayMetrics().density);
    }
}
