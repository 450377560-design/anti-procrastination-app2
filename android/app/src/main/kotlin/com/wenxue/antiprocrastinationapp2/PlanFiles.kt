package com.wenxue.antiprocrastinationapp2

import android.app.Activity
import android.content.Context
import android.content.Intent
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import kotlin.concurrent.thread

class PlanFiles(private val activity: Activity) {
    private var pending: MethodChannel.Result? = null
    private var payload: String? = null

    fun call(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "widgets" -> {
                PlanWidget.refresh(activity)
                result.success(null)
            }
            "reset" -> {
                val prefs = activity.getSharedPreferences("antipro", Context.MODE_PRIVATE)
                if (prefs.getString("phase", "idle") != "idle") return result.error("running", "请先结束专注", null)
                prefs.edit().remove("history").remove("outcome").remove("task_id")
                    .remove("task_title").remove("task_project").apply()
                var ok = true
                try {
                    TaskReminder.clear(activity)
                    for (task in call.arguments as List<*>) {
                        val row = task as Map<*, *>
                        if (!TaskReminder.update(activity,(row["id"] as Number).toInt(),
                                row["when"] as String,row["title"] as String)) ok = false
                    }
                } catch (_: Exception) { ok = false }
                PlanWidget.refresh(activity)
                result.success(ok)
            }
            "export", "import" -> {
                if (pending != null) return result.error("busy","请先关闭文件选择器",null)
                val save = call.method == "export"
                pending = result
                payload = if (save) call.arguments as String else null
                val intent = Intent(if (save) Intent.ACTION_CREATE_DOCUMENT else Intent.ACTION_OPEN_DOCUMENT)
                    .addCategory(Intent.CATEGORY_OPENABLE)
                    .setType(if (save) "application/json" else "*/*")
                if (save) intent.putExtra(Intent.EXTRA_TITLE, "Plan-${System.currentTimeMillis()}.json")
                try {
                    activity.startActivityForResult(intent, 8120)
                } catch (_: Exception) {
                    pending = null
                    payload = null
                    result.error("picker","系统未提供文件选择器",null)
                }
            }
            else -> result.notImplemented()
        }
    }

    fun handle(code: Int, status: Int, intent: Intent?): Boolean {
        if (code != 8120) return false
        val callback = pending ?: return true
        val raw = payload
        pending = null
        payload = null
        val uri = intent?.data
        if (status != Activity.RESULT_OK || uri == null) {
            callback.success(null)
            return true
        }
        thread {
            try {
                val resolver = activity.contentResolver
                val response: Any = if (raw != null) {
                    requireNotNull(resolver.openOutputStream(uri,"wt")).use { it.write(raw.toByteArray()) }
                    true
                } else {
                    val bytes = ByteArrayOutputStream()
                    requireNotNull(resolver.openInputStream(uri)).use { stream ->
                        val buffer = ByteArray(8192)
                        while (true) {
                            val size = stream.read(buffer)
                            if (size < 0) break
                            require(bytes.size() + size <= 24 * 1024 * 1024)
                            bytes.write(buffer,0,size)
                        }
                    }
                    bytes.toString("UTF-8")
                }
                activity.runOnUiThread { callback.success(response) }
            } catch (_: Exception) {
                activity.runOnUiThread { callback.error("io","无法读写备份文件",null) }
            }
        }
        return true
    }
}
