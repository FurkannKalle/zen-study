package com.zenstudyo.app

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.os.Build
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar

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

/** Tekrar zamanı gelmiş (zamanı şimdi ya da geçmiş) soru sayısı; uygulamadaki kuralla aynı */
private fun countDue(reviewTimesJson: String?, nowMillis: Long): Int {
    if (reviewTimesJson.isNullOrEmpty()) return 0
    return try {
        val times = JSONArray(reviewTimesJson)
        (0 until times.length()).count { times.optLong(it, Long.MAX_VALUE) <= nowMillis }
    } catch (e: Exception) {
        0
    }
}

/** Sınava kalan takvim günü (yyyy-MM-dd); tarih yoksa ya da okunamazsa null */
private fun daysUntil(examDate: String?): Int? {
    if (examDate == null || examDate.length != 10) return null
    return try {
        val parts = examDate.split("-").map { it.toInt() }
        val exam = Calendar.getInstance().apply {
            clear()
            set(parts[0], parts[1] - 1, parts[2])
        }
        val today = Calendar.getInstance().apply {
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        // Yaz saati geçişinde gün 23/25 saat olabilir: yuvarlanır
        Math.round((exam.timeInMillis - today.timeInMillis) / 86_400_000.0).toInt()
    } catch (e: Exception) {
        null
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

                    // Bekleyen tekrar ve sınava kalan gün: uygulama ham zamanları yazar, sayılar burada
                    // her güncellemede hesaplanır (uygulama açılmasa da gün dönünce güncel kalsın)
                    if (widgetData.contains("review_times")) {
                        val due = countDue(widgetData.getString("review_times", null), System.currentTimeMillis())
                        setTextViewText(R.id.due_text, if (due > 0) "Bugün $due tekrar var" else "Bugün tekrar yok")
                        setTextColorRes(context, R.id.due_text, if (due > 0) R.color.widget_day_active else R.color.widget_day_label)

                        val daysLeft = daysUntil(widgetData.getString("exam_date", null))
                        if (daysLeft != null && daysLeft > 0) {
                            setTextViewText(R.id.exam_text, "Sınava $daysLeft gün")
                            setViewVisibility(R.id.exam_text, View.VISIBLE)
                        } else {
                            setViewVisibility(R.id.exam_text, View.GONE)
                        }
                        setViewVisibility(R.id.info_row, View.VISIBLE)
                    } else {
                        setViewVisibility(R.id.info_row, View.GONE)
                    }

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
