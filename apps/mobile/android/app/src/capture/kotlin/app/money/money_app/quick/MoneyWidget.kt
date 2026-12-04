package app.money.money_app.quick

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.util.Log
import android.widget.RemoteViews
import app.money.money_app.Links
import app.money.money_app.R
import app.money.money_app.capture.AiJobWorker
import app.money.money_app.capture.CaptureQueue
import org.json.JSONObject

/**
 * The home-screen widget (T5, capture build): today's spend and three taps
 * ("+", "Cash", "Review"), each a `money://` link through [Links.viewIntent].
 *
 * It reads saved state only: the figure the insights job saved
 * ([TodayFigure.KEY], in the capture queue's encrypted store), never the
 * ledger, and privacy mode ([PrivacyPref]), which hides the amount at once
 * when the privacy tile turns it on. Redrawn when that figure changes ([refresh], from Dart after an
 * insights run or a settings change), within 10 minutes after local midnight
 * (a non-waking window alarm, so it shows "—" rather than yesterday's figure
 * and asks insights for today's), and when the clock or zone changes. Plain RemoteViews:
 * one small layout, no Compose/Glance dependency (decisions.md).
 */
class MoneyWidget : AppWidgetProvider() {

    companion object {
        /** Dart saved a new figure: redraw only. */
        const val ACTION_REFRESH = "app.money.money_app.widget.REFRESH"

        /** Local midnight passed: redraw (stale: "—") and ask insights for today's. */
        const val ACTION_DAY = "app.money.money_app.widget.DAY"

        private fun ids(context: Context): IntArray =
            AppWidgetManager.getInstance(context).getAppWidgetIds(ComponentName(context, MoneyWidget::class.java))

        /** Redraws the placed widgets from the saved figure; nothing when none is placed. */
        fun refresh(context: Context) {
            if (ids(context).isEmpty()) return
            context.sendBroadcast(Intent(ACTION_REFRESH).setClass(context, MoneyWidget::class.java))
        }

        private fun dayAlarm(context: Context): PendingIntent = PendingIntent.getBroadcast(
            context,
            0,
            Intent(ACTION_DAY).setClass(context, MoneyWidget::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

        /** How late the midnight redraw may come: the platform's smallest window (API 31+). */
        const val DAY_WINDOW_MILLIS = 10 * 60_000L

        /**
         * The next midnight's redraw, within [DAY_WINDOW_MILLIS] after it.
         * `setWindow`, not `set`: an inexact `set` may come up to an hour late
         * (75% of the lead time, capped), showing yesterday's figure. RTC (not
         * waking): with the phone asleep it comes when it next wakes. No
         * exact-alarm permission.
         */
        private fun armMidnight(context: Context) {
            val am = context.getSystemService(AlarmManager::class.java) ?: return
            val at = TodayFigure.nextMidnight(System.currentTimeMillis()) + 1_000
            am.setWindow(AlarmManager.RTC, at, DAY_WINDOW_MILLIS, dayAlarm(context))
        }

        private fun readFigure(context: Context): TodayFigure? = try {
            CaptureQueue.get(context).aiGet(TodayFigure.KEY)[TodayFigure.KEY]?.let { json ->
                val o = JSONObject(json)
                TodayFigure.of(
                    o.optInt("v", 0),
                    o.optString("day").takeIf { it.isNotEmpty() },
                    if (o.has("text")) o.getString("text") else null,
                )
            }
        } catch (e: Exception) {
            // Unreadable (e.g. before the first unlock): "—". Never the content.
            Log.w("MoneyWidget", "figure unreadable: ${e.javaClass.simpleName}")
            null
        }

        /** Privacy mode (the tile or the app): on hides the amount; unreadable counts as on. */
        private fun privacy(context: Context): Boolean = try {
            PrivacyPref.decode(CaptureQueue.get(context).aiGet(PrivacyPref.KEY)[PrivacyPref.KEY])
        } catch (e: Exception) {
            Log.w("MoneyWidget", "privacy unreadable: ${e.javaClass.simpleName}")
            true
        }

        private fun pending(context: Context, link: String): PendingIntent = PendingIntent.getActivity(
            context,
            QuickLinks.requestCode(link),
            Links.viewIntent(context, link),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

        private fun views(context: Context, shown: String): RemoteViews =
            RemoteViews(context.packageName, R.layout.money_widget).apply {
                setTextViewText(R.id.widget_amount, shown)
                setContentDescription(
                    R.id.widget_amount,
                    when (shown) {
                        TodayFigure.NONE -> context.getString(R.string.widget_none)
                        TodayFigure.HIDDEN -> context.getString(R.string.widget_hidden)
                        else -> shown
                    },
                )
                setOnClickPendingIntent(R.id.widget_add, pending(context, QuickLinks.ADD))
                setOnClickPendingIntent(R.id.widget_cash, pending(context, QuickLinks.CASH))
                setOnClickPendingIntent(R.id.widget_review, pending(context, QuickLinks.REVIEW))
            }

        /**
         * Draws every placed widget from the saved figure; with [askInsights],
         * a stale figure chains the insights job (which saves today's and
         * calls [refresh]). Our own [ACTION_REFRESH] never asks, so a job
         * that cannot run (no ledger) never loops.
         */
        private fun draw(context: Context, askInsights: Boolean) {
            val ids = ids(context)
            if (ids.isEmpty()) return
            val figure = readFigure(context)
            val today = TodayFigure.dayKey(System.currentTimeMillis())
            AppWidgetManager.getInstance(context).updateAppWidget(ids, views(context, TodayFigure.shown(figure, today, privacy(context))))
            armMidnight(context)
            if (askInsights && TodayFigure.stale(figure, today)) {
                runCatching { AiJobWorker.schedule(context, "insights", null) }
            }
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            AppWidgetManager.ACTION_APPWIDGET_UPDATE, ACTION_REFRESH, ACTION_DAY,
            Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED -> {
                // A small store read and a job enqueue: off the main thread.
                val done = goAsync()
                val app = context.applicationContext
                Thread {
                    try {
                        draw(app, askInsights = intent.action != ACTION_REFRESH)
                    } catch (e: Exception) {
                        Log.w("MoneyWidget", "draw failed: ${e.javaClass.simpleName}")
                    } finally {
                        done.finish()
                    }
                }.start()
            }
            else -> super.onReceive(context, intent)
        }
    }

    override fun onDisabled(context: Context) {
        context.getSystemService(AlarmManager::class.java)?.cancel(dayAlarm(context))
    }
}
