package com.wenxue.antiprocrastinationapp2

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.SystemClock
import android.provider.Settings
import androidx.core.content.ContextCompat
import org.json.JSONArray
import org.json.JSONObject

/** All commands and callbacks run on the main thread in the same process. */
class FocusSession(private val context: Context) {
    private val prefs = context.getSharedPreferences("antipro", Context.MODE_PRIVATE)
    private val alarms = context.getSystemService(AlarmManager::class.java)
    private val boot get() = Settings.Global.getInt(context.contentResolver, "boot_count", -1)
    val phase get() = prefs.getString("phase", "idle")!!
    val minutes get() = prefs.getInt("minutes", 25)
    val lock get() = prefs.getBoolean("lock", false)
    val id get() = prefs.getLong("session_id", 0L)
    val remaining: Long get() = when (phase) {
        "paused" -> prefs.getLong("left", 0)
        "running" -> {
            // Changes to the system clock must not shorten a running session.
            val ms = if (prefs.getInt("boot", -2) == boot && boot >= 0)
                prefs.getLong("deadline", 0) - SystemClock.elapsedRealtime()
            else prefs.getLong("wall_end", 0) - System.currentTimeMillis()
            ms.coerceIn(0, minutes * 60000L)
        }
        else -> 0L
    }

    private val deadlineIntent get() = PendingIntent.getBroadcast(context, 12,
        Intent(context, FocusDeadlineReceiver::class.java), PendingIntent.FLAG_IMMUTABLE)

    fun configure(minutes: Int, lock: Boolean) {
        require(minutes in 5..180 && phase == "idle")
        prefs.edit().putInt("minutes", minutes).putBoolean("lock", lock).remove("outcome").apply()
    }

    fun start(taskId: Long, title: String, project: String) {
        check(phase == "idle" || phase == "paused")
        val wasPaused = phase == "paused"
        val ms = if (wasPaused) remaining else minutes * 60000L
        val deadline = SystemClock.elapsedRealtime() + ms
        val edit = prefs.edit().putString("phase", "running")
            .putLong("deadline", deadline).putLong("wall_end", System.currentTimeMillis() + ms)
            .putInt("boot", boot).remove("outcome")
        if (!wasPaused) edit.putLong("session_id", System.currentTimeMillis())
            .putString("token", java.util.UUID.randomUUID().toString())
            .putString("task_project", project)
            .putLong("task_id", taskId).putString("task_title", title)
        edit.apply()
        try {
            // A backup for device sleep. The foreground service also has its own timer.
            alarms.setAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, deadline, deadlineIntent)
            ContextCompat.startForegroundService(context, Intent(context, FocusService::class.java))
        } catch (e: RuntimeException) {
            prefs.edit().putString("phase", if (wasPaused) "paused" else "idle").apply()
            alarms.cancel(deadlineIntent)
            throw e
        }
    }

    fun pause() {
        if (phase != "running") return
        val left = remaining
        if (left == 0L) return finish()
        prefs.edit().putString("phase", "paused").putLong("left", left).apply()
        cancel()
    }

    private fun cancel() {
        alarms.cancel(deadlineIntent)
        context.stopService(Intent(context, FocusService::class.java))
    }

    fun restoreAlarm() {
        checkDeadline()
        if (phase == "running") alarms.setAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP,
            SystemClock.elapsedRealtime() + remaining, deadlineIntent)
    }

    fun checkDeadline() {
        if (phase == "running" && remaining == 0L) finish()
    }

    fun finish(reason: String = "", earlySuccess: Boolean = false) {
        if (phase == "idle") return
        val left = remaining
        val completed = left == 0L || earlySuccess
        val outcome = if (completed) "completed" else "stopped"
        val entries = JSONArray(prefs.getString("history", "[]"))
        val elapsed = (minutes * 60000L - left) / 1000L
        val end = if (left == 0L) prefs.getLong("wall_end", System.currentTimeMillis())
                  else System.currentTimeMillis()
        val entry = JSONObject().put("at", end)
            .put("start", id).put("token", prefs.getString("token", ""))
            .put("taskId", prefs.getLong("task_id", 0L))
            .put("project", prefs.getString("task_project", ""))
            .put("title", prefs.getString("task_title", ""))
            .put("planned", minutes).put("seconds", elapsed)
            .put("rest", ((end - id) / 1000L - elapsed).coerceAtLeast(0))
            .put("completed", completed).put("reason", if (completed) "" else reason.take(30))
        entries.put(entry)
        while (entries.length() > 100) entries.remove(0)
        prefs.edit().putString("phase", "idle").putString("outcome", outcome)
            .putString("history", entries.toString()).apply()
        cancel()
        if (left == 0L) FocusService.notifyDone(context, minutes)
    }

    fun state(): Map<String, Any> {
        checkDeadline()
        return mapOf("phase" to phase, "minutes" to minutes, "lock" to lock,
            "project" to prefs.getString("task_project", "")!!,
            "taskId" to prefs.getLong("task_id", 0L), "title" to prefs.getString("task_title", "")!!,
            "remaining" to remaining, "id" to id,
            "outcome" to prefs.getString("outcome", "")!!,
            "history" to prefs.getString("history", "[]")!!,
            "plannerOn" to prefs.getBoolean("planner_enabled", false),
            "hour" to prefs.getInt("planner_hour", 21),
            "minute" to prefs.getInt("planner_minute", 30),
            "notifications" to NightlyPlanner.canNotify(context))
    }
}

class FocusDeadlineReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        FocusSession(context).checkDeadline()
    }
}
