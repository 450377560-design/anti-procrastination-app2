package com.wenxue.antiprocrastinationapp2

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import androidx.core.app.NotificationCompat

class FocusService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private val session by lazy { FocusSession(this) }
    private val timeout = object : Runnable {
        override fun run() {
            if (session.phase != "running") return stopSelf()
            val time = session.remaining
            if (time > 0) handler.postDelayed(this, time)
            else session.checkDeadline()
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == "stop") {
            if (intent.getLongExtra("id", -1L) == session.id && session.phase == "running")
                session.finish("通知栏结束")
            if (session.phase != "running") stopSelf()
            return START_NOT_STICKY
        }
        if (session.phase != "running") {
            stopSelf()
            return START_NOT_STICKY
        }
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= 26) manager.createNotificationChannel(
            NotificationChannel("focus_channel", "专注计时", NotificationManager.IMPORTANCE_LOW))
        manager.cancel(DONE)
        val stop = PendingIntent.getService(this, 2001,
            Intent(this, FocusService::class.java).setAction("stop")
                .putExtra("id", session.id),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val notice = NotificationCompat.Builder(this, "focus_channel")
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle("专注中 · ${session.minutes} 分钟")
            .setContentText("点按返回计时页")
            .setWhen(System.currentTimeMillis() + session.remaining)
            .setUsesChronometer(true).setChronometerCountDown(true)
            .setOngoing(true).setOnlyAlertOnce(true)
            .setContentIntent(openApp(this)).addAction(0, "提前结束", stop).build()
        startForeground(11001, notice)
        handler.removeCallbacks(timeout)
        timeout.run()
        return START_STICKY
    }

    override fun onDestroy() {
        handler.removeCallbacks(timeout)
        super.onDestroy()
    }

    companion object {
        private const val DONE = 11002
        private fun openApp(context: Context) = PendingIntent.getActivity(context, 2002,
            Intent(context, MainActivity::class.java).putExtra("destination","focus").addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

        fun notifyDone(context: Context, minutes: Int) {
            val manager = context.getSystemService(NotificationManager::class.java)
            if (!manager.areNotificationsEnabled()) return
            if (Build.VERSION.SDK_INT >= 26) manager.createNotificationChannel(
                NotificationChannel("focus_done", "专注完成", NotificationManager.IMPORTANCE_DEFAULT))
            val notice = NotificationCompat.Builder(context, "focus_done")
                .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
                .setContentTitle("完成了 $minutes 分钟专注")
                .setContentText("休息一下，活动活动肩颈吧。")
                .setContentIntent(openApp(context)).setAutoCancel(true).build()
            try { manager.notify(DONE, notice) } catch (_: SecurityException) {
                // Notifications may have been disabled during a session.
            }
        }
    }
}
