package com.wenxue.antiprocrastinationapp2

import android.app.*
import android.content.*
import android.os.Build
import androidx.core.app.NotificationCompat
import java.text.SimpleDateFormat
import java.util.Locale
import org.json.JSONObject

/** Keep local civil times so changing time zones doesn't shift plans. */
class TaskReminder : BroadcastReceiver() {
    companion object {
        private const val CHANNEL = "tasks"
        private fun storage(c: Context) = c.getSharedPreferences("task_alarms", Context.MODE_PRIVATE)
        private fun allowed(c: Context): Boolean {
            val manager = c.getSystemService(NotificationManager::class.java)
            if (Build.VERSION.SDK_INT >= 26) {
                manager.createNotificationChannel(NotificationChannel(CHANNEL, "计划开始提醒", NotificationManager.IMPORTANCE_HIGH))
                if (manager.getNotificationChannel(CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE) return false
            }
            return manager.areNotificationsEnabled()
        }

        fun update(c: Context, id: Int, date: String?, title: String): Boolean {
            val intent = Intent(c, TaskReminder::class.java).putExtra("id", id)
            val pi = PendingIntent.getBroadcast(c, id, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            val alarm = c.getSystemService(AlarmManager::class.java)
            val key = id.toString()
            alarm.cancel(pi)
            c.getSystemService(NotificationManager::class.java).cancel(CHANNEL, id)
            val time = date?.let { SimpleDateFormat("yyyy-MM-dd HH:mm", Locale.ROOT).parse(it)?.time }
            if (time == null || time <= System.currentTimeMillis()) {
                storage(c).edit().remove(key).apply()
                return true
            }
            val data = JSONObject().put("date", date).put("title", title)
            storage(c).edit().putString(key, data.toString()).apply()
            alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, time, pi)
            return allowed(c)
        }

        fun clear(c: Context) {
            for (key in storage(c).all.keys) update(c, key.toInt(), null, "")
        }

        fun restore(c: Context) {
            for ((key, value) in storage(c).all) {
                val data = JSONObject(value as String)
                update(c, key.toInt(), data.getString("date"), data.getString("title"))
            }
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getIntExtra("id", -1)
        val data = JSONObject(storage(context).getString(id.toString(), null) ?: return)
        val date = data.getString("date")
        val time = SimpleDateFormat("yyyy-MM-dd HH:mm", Locale.ROOT).parse(date)?.time ?: return
        if (time > System.currentTimeMillis()) return
        storage(context).edit().remove(id.toString()).apply()
        if (!allowed(context)) return
        val open = PendingIntent.getActivity(context,id,
            Intent(context,MainActivity::class.java).setAction("task").putExtra("destination",date.take(10))
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val notice = NotificationCompat.Builder(context,CHANNEL)
            .setSmallIcon(android.R.drawable.ic_menu_today)
            .setContentTitle(data.getString("title"))
            .setContentText("计划开始时间 · " + date.takeLast(5))
            .setContentIntent(open).setAutoCancel(true).build()
        try { context.getSystemService(NotificationManager::class.java).notify(CHANNEL,id,notice) }
        catch (_: SecurityException) { /* Permission revoked. */ }
    }
}
