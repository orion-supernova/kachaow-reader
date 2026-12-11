package com.kachaow.reader

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.net.Uri
import android.os.Bundle
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import com.example.kachaow_reader.R
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

/**
 * The home-screen reading widget: today's goal ring, the streak flame and
 * the book in progress, with a tap that continues it. Resizable: compact
 * (ring + streak over the title) below ~250dp wide, cover and progress
 * beside the ring from there.
 *
 * RemoteViews rather than Jetpack Glance: one static layout doesn't need
 * Compose, and Glance would bring the Compose compiler plugin and runtime
 * into a build that has neither.
 *
 * The app writes a JSON snapshot ([ReadingWidgetStore], from the Dart
 * `HomeWidgetSnapshot`) and calls [refresh]. The snapshot carries today
 * and the next two days, and "today" is worked out at render time, so an
 * alarm at local midnight is all it takes to empty the ring (and let a
 * lapsed streak go) with the app closed. Colours come from resources
 * (values / values-night), so the launcher's own light / dark wins.
 */
class ReadingWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        ReadingWidget.render(context, manager, ids)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        id: Int,
        newOptions: Bundle,
    ) {
        ReadingWidget.render(context, manager, intArrayOf(id))
    }

    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            ReadingWidget.ACTION_MIDNIGHT,
            Intent.ACTION_DATE_CHANGED,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED -> ReadingWidget.refresh(context)
            else -> super.onReceive(context, intent)
        }
    }

    override fun onDisabled(context: Context) {
        ReadingWidget.cancelMidnight(context)
    }
}

object ReadingWidget {
    const val ACTION_MIDNIGHT = "com.kachaow.reader.widget.MIDNIGHT"

    /** At or above this width (dp) the wide layout is used. */
    private const val WIDE_MIN_DP = 250

    /** Ring geometry, shared with drawable/widget_ring_track.xml. */
    private const val THICKNESS_RATIO = 11f
    private const val INNER_RADIUS_RATIO = 2.6f

    /** Redraws every placed reading widget. */
    fun refresh(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        val ids = manager.getAppWidgetIds(ComponentName(context, ReadingWidgetProvider::class.java))
        if (ids.isEmpty()) {
            cancelMidnight(context)
            return
        }
        render(context, manager, ids)
    }

    fun render(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val snapshot = ReadingWidgetStore.load(context)
        val day = snapshot?.let { dayFor(it, Calendar.getInstance()) }
        for (id in ids) {
            val options = manager.getAppWidgetOptions(id)
            val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0)
            val wide = width >= WIDE_MIN_DP
            try {
                manager.updateAppWidget(id, build(context, snapshot, day, wide, id))
            } catch (_: Exception) {
                // A host that refuses the update keeps the last good one.
            }
        }
        scheduleMidnight(context)
    }

    /** The day entry to show at [now]: the latest one whose day has begun. */
    fun dayFor(snapshot: JSONObject, now: Calendar): JSONObject? {
        val days = snapshot.optJSONArray("days") ?: return null
        if (days.length() == 0) return null
        val key = SimpleDateFormat("yyyy-MM-dd", Locale.US).apply { timeZone = now.timeZone }
            .format(now.time)
        var pick: JSONObject = days.getJSONObject(0)
        for (i in 0 until days.length()) {
            val d = days.getJSONObject(i)
            if (d.optString("day") <= key) pick = d
        }
        return pick
    }

    private fun build(
        context: Context,
        snapshot: JSONObject?,
        day: JSONObject?,
        wide: Boolean,
        widgetId: Int,
    ): RemoteViews {
        val res = context.resources
        val labels = snapshot?.optJSONObject("labels")
        fun label(key: String, fallback: Int): String =
            labels?.optString(key)?.takeIf { it.isNotEmpty() } ?: res.getString(fallback)

        val views = RemoteViews(
            context.packageName,
            if (wide) R.layout.reading_widget_medium else R.layout.reading_widget_small,
        )

        // Goal ring.
        val goal = (snapshot?.optInt("goalMinutes", 20) ?: 20).coerceAtLeast(1)
        val minutes = day?.optInt("minutes", 0) ?: 0
        val unit = label("minuteUnit", R.string.widget_minute_unit)
        val ringDp = if (wide) 66f else 58f
        views.setImageViewBitmap(R.id.ring_arc, arcBitmap(context, ringDp, minutes / goal.toFloat()))
        views.setTextViewText(R.id.ring_minutes, minutes.toString())
        views.setTextViewText(R.id.ring_goal, "/$goal $unit")
        views.setContentDescription(R.id.ring, "$minutes/$goal $unit")
        if (wide) {
            val met = minutes >= goal
            views.setViewVisibility(R.id.goal_met, if (met) View.VISIBLE else View.GONE)
            if (met) views.setTextViewText(R.id.goal_met, label("goalMet", R.string.widget_goal_met))
        }

        // Streak.
        val streak = day?.optInt("streak", 0) ?: 0
        val lit = streak > 0
        views.setViewVisibility(R.id.streak_flame_lit, if (lit) View.VISIBLE else View.GONE)
        views.setViewVisibility(R.id.streak_flame_out, if (lit) View.GONE else View.VISIBLE)
        views.setTextViewText(R.id.streak_count, streak.toString())
        views.setTextColor(
            R.id.streak_count,
            context.getColor(if (lit) R.color.widget_ink else R.color.widget_ink_faint),
        )
        day?.optString("streakLabel")?.takeIf { it.isNotEmpty() }?.let {
            views.setContentDescription(R.id.streak, it)
        }

        // Book.
        val book = snapshot?.optJSONObject("book")
        val link: String
        if (book != null) {
            val bookId = book.optString("id")
            link = Uri.Builder().scheme("kachaow").authority("widget").path("/book")
                .appendQueryParameter("id", bookId).build().toString()
            views.setTextViewText(R.id.title, book.optString("title"))
            views.setTextViewText(R.id.action, label("continue", R.string.widget_continue))
            if (wide) {
                val author = book.optString("author")
                views.setTextViewText(R.id.subtitle, author)
                views.setViewVisibility(R.id.subtitle, if (author.isEmpty()) View.GONE else View.VISIBLE)
                val percent = (book.optDouble("progress", 0.0) * 100).toInt().coerceIn(0, 100)
                views.setViewVisibility(R.id.progress_row, View.VISIBLE)
                views.setProgressBar(R.id.progress, 100, percent, false)
                views.setTextViewText(R.id.progress_label, "$percent%")
                val cover = book.optString("coverFile").takeIf { it.isNotEmpty() }
                    ?.let { ReadingWidgetStore.loadCover(context, it) }
                if (cover != null) {
                    views.setImageViewBitmap(R.id.cover, cover)
                    views.setViewVisibility(R.id.cover, View.VISIBLE)
                    views.setViewVisibility(R.id.cover_glyph, View.GONE)
                } else {
                    views.setViewVisibility(R.id.cover, View.GONE)
                    views.setViewVisibility(R.id.cover_glyph, View.VISIBLE)
                }
            }
        } else {
            link = "kachaow://widget/library"
            views.setTextViewText(R.id.title, label("emptyTitle", R.string.widget_empty_title))
            views.setTextViewText(R.id.action, label("openLibrary", R.string.widget_open_library))
            if (wide) {
                views.setTextViewText(R.id.subtitle, label("emptyBody", R.string.widget_empty_body))
                views.setViewVisibility(R.id.subtitle, View.VISIBLE)
                views.setViewVisibility(R.id.progress_row, View.GONE)
                views.setViewVisibility(R.id.cover, View.GONE)
                views.setViewVisibility(R.id.cover_glyph, View.VISIBLE)
            }
        }

        views.setOnClickPendingIntent(R.id.widget_root, launchIntent(context, link, widgetId))
        return views
    }

    /** Opens the app through [WidgetLaunchActivity] with [link]. */
    private fun launchIntent(context: Context, link: String, widgetId: Int): PendingIntent {
        val intent = Intent(context, WidgetLaunchActivity::class.java)
            .setAction(Intent.ACTION_VIEW)
            .setData(Uri.parse(link))
        return PendingIntent.getActivity(
            context,
            widgetId,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    /**
     * The goal arc on the track's circle, white with round caps (tinted by
     * the layout). Past the goal the ring is simply full.
     */
    private fun arcBitmap(context: Context, sizeDp: Float, progress: Float): Bitmap {
        val px = TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_DIP, sizeDp, context.resources.displayMetrics,
        ).toInt().coerceAtLeast(1)
        val bitmap = Bitmap.createBitmap(px, px, Bitmap.Config.ARGB_8888)
        val sweep = 360f * progress.coerceIn(0f, 1f)
        if (sweep <= 0f) return bitmap
        val stroke = px / THICKNESS_RATIO
        val radius = px / INNER_RADIUS_RATIO + stroke / 2
        val c = px / 2f
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = stroke
            strokeCap = Paint.Cap.ROUND
            color = 0xFFFFFFFF.toInt()
        }
        Canvas(bitmap).drawArc(RectF(c - radius, c - radius, c + radius, c + radius), -90f, sweep, false, paint)
        return bitmap
    }

    /** An inexact alarm at the next local midnight: the day turns over. */
    private fun scheduleMidnight(context: Context) {
        val alarms = context.getSystemService(AlarmManager::class.java) ?: return
        val next = Calendar.getInstance().apply {
            add(Calendar.DAY_OF_YEAR, 1)
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 5)
            set(Calendar.MILLISECOND, 0)
        }
        alarms.set(AlarmManager.RTC, next.timeInMillis, midnightIntent(context))
    }

    fun cancelMidnight(context: Context) {
        context.getSystemService(AlarmManager::class.java)?.cancel(midnightIntent(context))
    }

    private fun midnightIntent(context: Context): PendingIntent = PendingIntent.getBroadcast(
        context,
        0,
        Intent(context, ReadingWidgetProvider::class.java).setAction(ACTION_MIDNIGHT),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )
}

/**
 * Where the snapshot and the cover thumbnail live: the app's own private
 * storage (the provider runs in the app's process).
 */
object ReadingWidgetStore {
    private const val PREFS = "kachaow_home_widget"
    private const val KEY_SNAPSHOT = "snapshot"
    private const val KEY_LINK = "pending_link"
    private const val DIR = "home_widget"
    private const val COVER_MAX_PX = 320

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun load(context: Context): JSONObject? = try {
        prefs(context).getString(KEY_SNAPSHOT, null)?.let { JSONObject(it) }
    } catch (_: Exception) {
        null
    }

    /**
     * Stores the Dart snapshot, swapping the cover's source path for a
     * small rounded thumbnail of our own. Blocking: call off the main
     * thread.
     */
    fun save(context: Context, json: String, bookId: String?, coverPath: String?): Boolean {
        val root = try {
            JSONObject(json)
        } catch (_: Exception) {
            return false
        }
        val dir = File(context.filesDir, DIR).apply { mkdirs() }
        var keep: String? = null
        root.optJSONObject("book")?.let { book ->
            book.remove("coverPath")
            if (bookId != null && coverPath != null) keep = thumbnail(dir, bookId, coverPath)
            if (keep != null) book.put("coverFile", keep) else book.remove("coverFile")
        }
        dir.listFiles()?.forEach { f ->
            if (f.name.startsWith("cover-") && f.name != keep) f.delete()
        }
        return prefs(context).edit().putString(KEY_SNAPSHOT, root.toString()).commit()
    }

    fun loadCover(context: Context, name: String): Bitmap? {
        val f = File(File(context.filesDir, DIR), name)
        return if (f.exists()) BitmapFactory.decodeFile(f.path) else null
    }

    private fun thumbnail(dir: File, bookId: String, source: String): String? {
        val src = File(source)
        if (!src.exists()) return null
        val safe = bookId.replace(Regex("[^A-Za-z0-9_-]"), "_")
        val name = "cover-$safe.png"
        val dest = File(dir, name)
        if (dest.exists() && dest.lastModified() >= src.lastModified()) return name
        return try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(source, bounds)
            var sample = 1
            while (maxOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= COVER_MAX_PX) sample *= 2
            val decoded = BitmapFactory.decodeFile(
                source, BitmapFactory.Options().apply { inSampleSize = sample },
            ) ?: return null
            val scale = minOf(1f, COVER_MAX_PX / maxOf(decoded.width, decoded.height).toFloat())
            val w = (decoded.width * scale).toInt().coerceAtLeast(1)
            val h = (decoded.height * scale).toInt().coerceAtLeast(1)
            // Rounded corners baked in: RemoteViews can't clip before API 31.
            val out = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(out)
            val r = w * 0.09f
            val clip = Path().apply { addRoundRect(RectF(0f, 0f, w.toFloat(), h.toFloat()), r, r, Path.Direction.CW) }
            canvas.clipPath(clip)
            canvas.drawBitmap(
                decoded, null, RectF(0f, 0f, w.toFloat(), h.toFloat()),
                Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG),
            )
            if (decoded !== out) decoded.recycle()
            FileOutputStream(dest).use { out.compress(Bitmap.CompressFormat.PNG, 100, it) }
            out.recycle()
            name
        } catch (_: Exception) {
            null
        }
    }

    /** The latest widget tap Dart hasn't handled; kept across process death. */
    fun setPendingLink(context: Context, link: String) {
        prefs(context).edit().putString(KEY_LINK, link).apply()
    }

    fun takePendingLink(context: Context): String? {
        val p = prefs(context)
        val link = p.getString(KEY_LINK, null) ?: return null
        p.edit().remove(KEY_LINK).apply()
        return link
    }
}
