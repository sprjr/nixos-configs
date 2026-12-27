package hermes.widget;

import android.app.job.JobInfo;
import android.app.job.JobParameters;
import android.app.job.JobScheduler;
import android.app.job.JobService;
import android.content.ComponentName;
import android.content.Context;
import android.net.ConnectivityManager;

import org.json.JSONException;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;

/** Fetches the data document and redraws the widget. */
public class RefreshJob extends JobService {
    private static final int PERIODIC = 1;
    private static final int NOW = 2;
    private static final int MAX_BYTES = 64 * 1024;

    static void schedule(Context context) {
        JobScheduler jobs = context.getSystemService(JobScheduler.class);
        long period = context.getResources().getInteger(R.integer.refresh_minutes) * 60000L;
        JobInfo pending = jobs.getPendingJob(PERIODIC);
        if (pending != null && pending.getIntervalMillis() == period) {
            return;
        }
        jobs.schedule(new JobInfo.Builder(PERIODIC, new ComponentName(context, RefreshJob.class))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setPeriodic(period)
                .build());
    }

    static void refreshNow(Context context) {
        if (context.getSystemService(ConnectivityManager.class).getActiveNetwork() == null) {
            Store.saveError(context, "The phone has no network connection.");
            Renderer.updateAll(context);
            return;
        }
        context.getSystemService(JobScheduler.class).schedule(
                new JobInfo.Builder(NOW, new ComponentName(context, RefreshJob.class))
                        .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                        .setExpedited(true)
                        .build());
    }

    static void cancel(Context context) {
        context.getSystemService(JobScheduler.class).cancelAll();
    }

    @Override
    public boolean onStartJob(final JobParameters params) {
        new Thread(new Runnable() {
            @Override
            public void run() {
                try {
                    Store.saveBody(RefreshJob.this, fetch(getString(R.string.url)));
                } catch (IOException | JSONException | RuntimeException e) {
                    Store.saveError(RefreshJob.this, e.getClass().getSimpleName() + ": " + e.getMessage());
                }
                Renderer.updateAll(RefreshJob.this);
                jobFinished(params, false);
            }
        }).start();
        return true;
    }

    @Override
    public boolean onStopJob(JobParameters params) {
        return true;
    }

    private static String fetch(String url) throws IOException, JSONException {
        HttpURLConnection connection = (HttpURLConnection) new URL(url).openConnection();
        try {
            connection.setConnectTimeout(10000);
            connection.setReadTimeout(10000);
            connection.setUseCaches(false);
            connection.setRequestProperty("Accept", "application/json");
            int status = connection.getResponseCode();
            if (status != HttpURLConnection.HTTP_OK) {
                throw new IOException("HTTP " + status + " from " + url);
            }
            String body = read(connection.getInputStream());
            new JSONObject(body);
            return body;
        } finally {
            connection.disconnect();
        }
    }

    private static String read(InputStream in) throws IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        byte[] buffer = new byte[8192];
        int n;
        while ((n = in.read(buffer)) != -1) {
            out.write(buffer, 0, n);
            if (out.size() > MAX_BYTES) {
                throw new IOException("Response is larger than 64 KB");
            }
        }
        return out.toString("UTF-8");
    }
}
