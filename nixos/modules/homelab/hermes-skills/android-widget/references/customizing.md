# Customizing a widget

Edit files in `/opt/data/android-widget/projects/<id>/app/`, never the skill's template. Run `check` after every edit.

## Where things are

| Change | File |
|---|---|
| Colors, light and dark | `res/values/colors.xml`, `res/values-night/colors.xml`; change both |
| Text sizes, spacing, order | `res/layout/widget.xml`, `res/layout/row.xml` |
| Background shape | `res/drawable/background.xml` |
| What shows at each size | `Renderer.java`: `HEIGHTS` and the budget in `draw()` |
| New JSON fields | `Renderer.java`, plus `data_problems()` in the skill's `widget.py` if they need checking |

By default `surface`, `text` and `muted` follow the phone's wallpaper colors. Replace the `@android:color/system_*` references with hex values for a fixed palette.

## Rules of the platform

The launcher draws the layout from another process, through `RemoteViews`.

- **Allowed classes only.** Layouts: `LinearLayout`, `FrameLayout`, `RelativeLayout`, `GridLayout`. Content: `TextView`, `ImageView`, `ProgressBar`, `Chronometer`, `TextClock` and a few more. `check` rejects others, including a plain `View` used as a spacer or divider; use a `FrameLayout` with a background.
- **No custom views, animation or custom fonts.**
- **Setters go through `RemoteViews`,** such as `setTextViewText`, `setProgressBar`, `setImageViewBitmap` and `setColor`.
- **Use color resources, not computed colors.** `setColor` with a resource follows dark mode; a fixed integer does not.
- **Every `PendingIntent` needs `FLAG_IMMUTABLE`.** Two intents that differ only in extras need different request codes.

## Rules of this build

- Java 8 syntax, with no lambdas, method references or `var`.
- No libraries. The Android framework and `org.json` are available; AndroidX is not.
- Keep the package `hermes.widget`. The build gives each widget its own application ID.
- Do not write `@@NAMES@@` values by hand; `build` fills them from `widget.json`.

## Heights

`HEIGHTS` lists heights in dp. For each one, `draw()` spends the space on the big value, then the footer, the caption and the rows. The launcher picks the largest entry that fits. If you change a text size in XML, change its cost in `draw()` too, or text gets cut off. Costs are multiplied by the user's font scale. Android accepts at most 16 entries.

## Common additions

**Progress bar.** Add to `widget.xml` below `caption`:

```xml
<ProgressBar
    android:id="@+id/progress"
    style="@android:style/Widget.DeviceDefault.ProgressBar.Horizontal"
    android:layout_width="match_parent"
    android:layout_height="8dp"
    android:max="100" />
```

In `draw()`, before the rows are counted:

```java
int percent = data == null ? -1 : (int) data.optLong("percent", -1);
boolean bar = percent >= 0 && left >= 8;
views.setProgressBar(R.id.progress, 100, Math.max(0, percent), false);
views.setViewVisibility(R.id.progress, bar ? View.VISIBLE : View.GONE);
left -= bar ? 8 : 0;
```

**Chart or picture.** Have the job in `RefreshJob` download a small PNG from the same host, and pass it to `setImageViewBitmap`. Keep it near 400 by 200 pixels: every size entry carries its own copy, and Android rejects an update whose bitmaps are too large.
