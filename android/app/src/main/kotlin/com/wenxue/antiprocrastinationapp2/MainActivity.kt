package com.wenxue.antiprocrastinationapp2

import android.Manifest
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val filesBridge by lazy { PlanFiles(this) }
    private val session by lazy { FocusSession(this) }
    private var permissionResult: MethodChannel.Result? = null
    private var channel: MethodChannel? = null
    private val listener = SharedPreferences.OnSharedPreferenceChangeListener { _, key ->
        if (key == "phase") channel?.invokeMethod("changed", null)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        channel?.invokeMethod("changed", null)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "plan_files")
            .setMethodCallHandler(filesBridge::call)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "focus_service")
        channel?.setMethodCallHandler(::command)
        getSharedPreferences("antipro", MODE_PRIVATE).registerOnSharedPreferenceChangeListener(listener)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        getSharedPreferences("antipro", MODE_PRIVATE).unregisterOnSharedPreferenceChangeListener(listener)
        channel?.setMethodCallHandler(null)
        channel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun command(call: MethodCall, result: MethodChannel.Result) {
        try {
            session.checkDeadline()
            when (call.method) {
                "state" -> Unit
                "destination" -> {
                    val target = intent.getStringExtra("destination")
                    intent.removeExtra("destination")
                    return result.success(target)
                }
                "remind" -> return result.success(TaskReminder.update(this,
                    call.argument<Number>("id")!!.toInt(), call.argument<String>("when"),
                    call.argument<String>("title") ?: ""))
                "configure" -> session.configure(call.argument<Int>("minutes")!!, call.argument<Boolean>("lock")!!)
                "startFocus", "resumeFocus" -> {
                    check(session.phase == if (call.method == "startFocus") "idle" else "paused")
                    session.start(
                        call.argument<Number>("taskId")?.toLong() ?: 0L,
                        call.argument<String>("title") ?: "",
                        call.argument<String>("project") ?: ""
                    )
                    if (session.lock) startActivity(Intent(this, LockActivity::class.java))
                }
                "pauseFocus" -> session.pause()
                "stopFocus" -> session.finish(call.argument<String>("reason") ?: "", call.argument<Boolean>("success") == true)
                "planner" -> {
                    val enabled = call.argument<Boolean>("enabled")!!
                    if (enabled && !NightlyPlanner.canNotify(this))
                        return result.error("notifications", "请先允许晚间提醒通知", null)
                    NightlyPlanner.set(this, enabled, call.argument<Int>("hour")!!, call.argument<Int>("minute")!!)
                }
                "permission" -> {
                    if (Build.VERSION.SDK_INT >= 33 &&
                        checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                        check(permissionResult == null)
                        permissionResult = result
                        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 81)
                        return
                    }
                }
                "settings" -> startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.fromParts("package", packageName, null)))
                else -> return result.notImplemented()
            }
            result.success(session.state())
        } catch (e: RuntimeException) {
            result.error("command", "未能执行操作，请检查应用权限后重试", null)
        }
    }

    @Deprecated("Uses the Android document picker")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (!filesBridge.handle(requestCode, resultCode, data)) super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 81) {
            permissionResult?.success(session.state())
            permissionResult = null
        }
    }
}
