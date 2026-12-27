package hermes.widget;

import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.Context;
import android.content.Intent;

/** Receives system widget events and refresh taps. */
public class WidgetProvider extends AppWidgetProvider {
    static final String ACTION_REFRESH = "hermes.widget.REFRESH";

    @Override
    public void onReceive(Context context, Intent intent) {
        if (ACTION_REFRESH.equals(intent.getAction())) {
            RefreshJob.refreshNow(context);
        } else {
            super.onReceive(context, intent);
        }
    }

    // Also runs after a reboot and after an app update, so it restores the periodic job.
    @Override
    public void onUpdate(Context context, AppWidgetManager manager, int[] ids) {
        Renderer.updateAll(context);
        RefreshJob.schedule(context);
        RefreshJob.refreshNow(context);
    }

    @Override
    public void onDisabled(Context context) {
        RefreshJob.cancel(context);
    }
}
