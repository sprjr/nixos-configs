package hermes.widget;

import android.content.Context;
import android.content.SharedPreferences;

/** Last good response and last error, shared by the job, the widget and the activity. */
final class Store {
    static final String BODY = "body";
    static final String ERROR = "error";

    private Store() {}

    static SharedPreferences prefs(Context context) {
        return context.getSharedPreferences("widget", Context.MODE_PRIVATE);
    }

    static void saveBody(Context context, String body) {
        prefs(context).edit().putString(BODY, body).remove(ERROR).commit();
    }

    static void saveError(Context context, String error) {
        prefs(context).edit().putString(ERROR, error).commit();
    }
}
