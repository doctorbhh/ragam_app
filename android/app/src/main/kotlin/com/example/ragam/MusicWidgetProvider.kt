package com.example.ragam

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetBackgroundIntent
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

class MusicWidgetProvider : HomeWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, R.layout.widget_music_player).apply {

                // Get Data
                val title = widgetData.getString("widget_title", "Not Playing")
                val artist = widgetData.getString("widget_artist", "Ragam Music")
                val isPlaying = widgetData.getBoolean("widget_is_playing", false)
                
                // Progress Data
                val progress = widgetData.getInt("widget_progress", 0)
                val currTime = widgetData.getString("widget_curr_time", "0:00")
                val totalTime = widgetData.getString("widget_total_time", "0:00")
                val artPath = widgetData.getString("widget_album_art_path", null)

                // Set Text
                setTextViewText(R.id.widget_title, title)
                setTextViewText(R.id.widget_artist, artist)
                setTextViewText(R.id.widget_current_time, currTime)
                setTextViewText(R.id.widget_total_time, totalTime)
                
                // Set Progress
                setProgressBar(R.id.widget_progress_bar, 100, progress, false)
                
                // Set Album Art
                if (artPath != null) {
                    val bitmap = android.graphics.BitmapFactory.decodeFile(artPath)
                    if (bitmap != null) {
                         // Round the bitmap
                         try {
                             val rounded = getRoundedCornerBitmap(bitmap, 32f) // 12dp approx 32px
                             setImageViewBitmap(R.id.widget_album_art, rounded)
                         } catch (e: Exception) {
                             setImageViewBitmap(R.id.widget_album_art, bitmap)
                         }
                    }
                }

                // Set Play/Pause Icon
                setImageViewResource(
                    R.id.widget_play_pause,
                    if (isPlaying) R.drawable.ic_pause_filled else R.drawable.ic_play_filled
                )

                // Open App on Album Art Click
                val pendingIntent = HomeWidgetLaunchIntent.getActivity(
                    context,
                    MainActivity::class.java
                )
                setOnClickPendingIntent(R.id.widget_album_art, pendingIntent)

                // Native Media Controls getMediaIntent is the same
                setOnClickPendingIntent(R.id.widget_prev, getMediaIntent(context, android.view.KeyEvent.KEYCODE_MEDIA_PREVIOUS))
                setOnClickPendingIntent(R.id.widget_play_pause, getMediaIntent(context, android.view.KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE))
                setOnClickPendingIntent(R.id.widget_next, getMediaIntent(context, android.view.KeyEvent.KEYCODE_MEDIA_NEXT))
            }

            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }

    private fun getRoundedCornerBitmap(bitmap: android.graphics.Bitmap, pixels: Float): android.graphics.Bitmap {
        val output = android.graphics.Bitmap.createBitmap(bitmap.width, bitmap.height, android.graphics.Bitmap.Config.ARGB_8888)
        val canvas = android.graphics.Canvas(output)
        val color = -0xbdbdbe
        val paint = android.graphics.Paint()
        val rect = android.graphics.Rect(0, 0, bitmap.width, bitmap.height)
        val rectF = android.graphics.RectF(rect)
        val roundPx = pixels

        paint.isAntiAlias = true
        canvas.drawARGB(0, 0, 0, 0)
        paint.color = color
        canvas.drawRoundRect(rectF, roundPx, roundPx, paint)

        paint.xfermode = android.graphics.PorterDuffXfermode(android.graphics.PorterDuff.Mode.SRC_IN)
        canvas.drawBitmap(bitmap, rect, rect, paint)

        return output
    }

    private fun getMediaIntent(context: Context, keyCode: Int): android.app.PendingIntent {
        val intent = android.content.Intent(android.content.Intent.ACTION_MEDIA_BUTTON)
        intent.setComponent(android.content.ComponentName(context, "com.ryanheise.audioservice.MediaButtonReceiver"))
        intent.putExtra(android.content.Intent.EXTRA_KEY_EVENT, android.view.KeyEvent(android.view.KeyEvent.ACTION_DOWN, keyCode))
        
        return android.app.PendingIntent.getBroadcast(
            context,
            keyCode, // Request code must be unique
            intent,
            android.app.PendingIntent.FLAG_IMMUTABLE or android.app.PendingIntent.FLAG_UPDATE_CURRENT
        )
    }
}
