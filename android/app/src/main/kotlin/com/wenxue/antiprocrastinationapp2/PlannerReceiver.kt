package com.wenxue.antiprocrastinationapp2

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class PlannerReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent?.action == null) NightlyPlanner.showReminder(context)
        NightlyPlanner.rescheduleFromPrefs(context)
        FocusSession(context).restoreAlarm()
        if (intent?.action != null) TaskReminder.restore(context)
    }
}
