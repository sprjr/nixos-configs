package hermes.widget;

import android.app.Activity;
import android.appwidget.AppWidgetManager;
import android.content.ComponentName;
import android.content.SharedPreferences;
import android.os.Bundle;
import android.view.View;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;

/** Adds the widget to the home screen and shows the last error. */
public class MainActivity extends Activity
        implements SharedPreferences.OnSharedPreferenceChangeListener {
    private TextView status;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setFitsSystemWindows(true);

        Button add = new Button(this);
        add.setText("Add to home screen");
        add.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View view) {
                getSystemService(AppWidgetManager.class).requestPinAppWidget(
                        new ComponentName(MainActivity.this, WidgetProvider.class), null, null);
            }
        });
        root.addView(add);

        Button refresh = new Button(this);
        refresh.setText("Refresh now");
        refresh.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View view) {
                RefreshJob.refreshNow(MainActivity.this);
            }
        });
        root.addView(refresh);

        status = new TextView(this);
        status.setTextIsSelectable(true);
        int pad = Math.round(16 * getResources().getDisplayMetrics().density);
        status.setPadding(pad, pad, pad, pad);
        root.addView(status);
        setContentView(root);
    }

    @Override
    protected void onStart() {
        super.onStart();
        Store.prefs(this).registerOnSharedPreferenceChangeListener(this);
        showStatus();
        RefreshJob.refreshNow(this);
    }

    @Override
    protected void onStop() {
        Store.prefs(this).unregisterOnSharedPreferenceChangeListener(this);
        super.onStop();
    }

    @Override
    public void onSharedPreferenceChanged(SharedPreferences prefs, String key) {
        runOnUiThread(new Runnable() {
            @Override
            public void run() {
                showStatus();
            }
        });
    }

    private void showStatus() {
        SharedPreferences prefs = Store.prefs(this);
        String error = prefs.getString(Store.ERROR, null);
        status.setText(getString(R.string.url) + "\n\n"
                + (error == null ? "Last refresh worked." : error) + "\n\n"
                + prefs.getString(Store.BODY, "No data yet."));
    }
}
