package com.zenstudyo.app

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.os.Build
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import org.json.JSONObject

/**
 * Metin rengini renk kaynağından verir. Android 12+ (API 31) rengi widget çizilirken çözer;
 * böylece telefonun açık/koyu teması değişince widget yeniden güncellenmeden de doğru renge geçer.
 * Daha eski sürümlerde güncelleme anındaki temaya göre sabitlenir.
 */
private fun RemoteViews.setTextColorRes(context: Context, viewId: Int, colorRes: Int) {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        setColorStateList(viewId, "setTextColor", colorRes)
    } else {
        setTextColor(viewId, context.getColor(colorRes))
    }
}

class ZenWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        appWidgetIds.forEach { widgetId ->
            try {
                val views = RemoteViews(context.packageName, R.layout.zen_widget).apply {
                    val statsJson = widgetData.getString("weekly_stats", null)
                    var streak = 0
                    val dayNames = arrayOf("Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz")
                    val dayCounts = IntArray(7) { 0 }
                    
                    if (statsJson != null) {
                        try {
                            val json = JSONObject(statsJson)
                            streak = json.optInt("streak", 0)
                            if (json.has("days")) {
                                val daysObj = json.getJSONObject("days")
                                for (i in 0..6) {
                                    dayCounts[i] = daysObj.optInt(dayNames[i], 0)
                                }
                            }
                        } catch (e: Exception) {
                            e.printStackTrace()
                        }
                    }
                    
                    setTextViewText(R.id.streak_text, if (streak > 0) "$streak günlük seri" else "Seriye bugün başla")

                    // Günleri ve skorları renklendir (renkler colors.xml; koyu modda values-night)
                    val countIds = intArrayOf(R.id.count_0, R.id.count_1, R.id.count_2, R.id.count_3, R.id.count_4, R.id.count_5, R.id.count_6)
                    val dayIds = intArrayOf(R.id.day_0, R.id.day_1, R.id.day_2, R.id.day_3, R.id.day_4, R.id.day_5, R.id.day_6)

                    for (i in 0..6) {
                        val count = dayCounts[i]
                        val countStr = if (count > 0) count.toString() else "-"
                        setTextViewText(countIds[i], countStr)

                        if (count > 0) {
                            setTextColorRes(context, countIds[i], R.color.widget_text)
                            setTextColorRes(context, dayIds[i], R.color.widget_day_active)
                        } else {
                            setTextColorRes(context, countIds[i], R.color.widget_inactive)
                            setTextColorRes(context, dayIds[i], R.color.widget_inactive)
                        }
                    }

                    // Cihazdaki widgeta tıklayınca uygulamayı direkt açacak ve deep link iletecek Intent
                    val intent = android.content.Intent(context, MainActivity::class.java).apply {
                        action = "es.antonborri.home_widget.action.LAUNCH"
                        data = android.net.Uri.parse("zen://focus")
                    }
                    
                    var flags = android.app.PendingIntent.FLAG_UPDATE_CURRENT
                    if (android.os.Build.VERSION.SDK_INT >= 23) {
                        flags = flags or android.app.PendingIntent.FLAG_IMMUTABLE
                    }
                    val pendingIntent = android.app.PendingIntent.getActivity(context, 0, intent, flags)
                    setOnClickPendingIntent(R.id.widget_root, pendingIntent)
                }
                appWidgetManager.updateAppWidget(widgetId, views)
            } catch (e: Exception) {
                e.printStackTrace()
            }
        }
    }
}
