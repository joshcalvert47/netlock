package com.joshc.netlock.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews
import com.joshc.netlock.MainActivity
import com.joshc.netlock.R
import com.joshc.netlock.data.AppRules
import com.joshc.netlock.data.Prefs
import com.joshc.netlock.data.Stats
import com.joshc.netlock.vpn.FilterState

/**
 * The home screen widget: protection status, today's blocked count and the
 * daily limit, kept up to date whenever the filter starts, stops or pauses,
 * whenever a batch of lookups is written to the daily stats, and every 30
 * minutes so the limit and reconnect countdown stay fresh. Tapping it opens
 * Netlock.
 */
class NetlockWidget : AppWidgetProvider() {

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) {
            manager.updateAppWidget(id, views(context))
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_UPDATE) update(context)
    }

    companion object {
        const val ACTION_UPDATE = "com.joshc.netlock.WIDGET_UPDATE"

        fun update(context: Context) {
            val manager = AppWidgetManager.getInstance(context) ?: return
            val ids = manager.getAppWidgetIds(ComponentName(context, NetlockWidget::class.java))
            if (ids.isEmpty()) return
            val views = views(context)
            for (id in ids) manager.updateAppWidget(id, views)
        }

        private fun status(context: Context): String = when {
            !Prefs.onboardingDone -> context.getString(R.string.widget_not_set_up)
            Prefs.paused -> context.getString(R.string.widget_paused)
            Prefs.revoked || FilterState.revoked.value -> context.getString(R.string.widget_bypassed)
            FilterState.running.value -> context.getString(R.string.widget_protected)
            Prefs.wanted -> context.getString(R.string.widget_connecting)
            else -> context.getString(R.string.widget_off)
        }

        /** A short second line under the status, or null when there is nothing to add. */
        private fun detail(context: Context): String? {
            if (!Prefs.onboardingDone) return null
            if (Prefs.paused) {
                return if (Prefs.scheduled) {
                    context.getString(R.string.widget_quiet_hours)
                } else {
                    context.getString(R.string.widget_paused_detail)
                }
            }
            val reconnectAt = Prefs.reconnectAt
            if (Prefs.wanted && reconnectAt > System.currentTimeMillis()) {
                val minutes = ((reconnectAt - System.currentTimeMillis() + 59_999L) / 60_000L).toInt().coerceAtLeast(1)
                return context.getString(R.string.widget_reconnect_in, minutes)
            }
            return null
        }

        /** Today's screen time against the parent's daily limit, or null when no limit is set. */
        private fun limitLine(context: Context): String? {
            if (!Prefs.onboardingDone) return null
            val limit = AppRules.parentDailyLimit
            if (limit <= 0) return null
            if (!AppRules.hasUsageAccess(context)) {
                return context.getString(R.string.widget_limit_only, limit)
            }
            val usedMinutes = (AppRules.totalUsedTodayMillis(context) / 60_000L).toInt()
            if (usedMinutes >= limit) return context.getString(R.string.widget_limit_reached)
            return context.getString(R.string.widget_limit_usage, usedMinutes, limit)
        }

        private fun views(context: Context): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_netlock)
            views.setTextViewText(R.id.widget_status, status(context))
            val blocked = Stats.recent().lastOrNull()?.blocked ?: 0L
            views.setTextViewText(
                R.id.widget_blocked,
                context.getString(R.string.widget_blocked_today, blocked)
            )
            val limit = limitLine(context)
            if (limit != null) {
                views.setViewVisibility(R.id.widget_limit, View.VISIBLE)
                views.setTextViewText(R.id.widget_limit, limit)
            } else {
                views.setViewVisibility(R.id.widget_limit, View.GONE)
            }
            val detail = detail(context)
            if (detail != null) {
                views.setViewVisibility(R.id.widget_detail, View.VISIBLE)
                views.setTextViewText(R.id.widget_detail, detail)
            } else {
                views.setViewVisibility(R.id.widget_detail, View.GONE)
            }
            val open = PendingIntent.getActivity(
                context,
                0,
                Intent(context, MainActivity::class.java),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
            views.setOnClickPendingIntent(R.id.widget_root, open)
            return views
        }
    }
}
