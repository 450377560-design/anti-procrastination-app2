package com.wenxue.antiprocrastinationapp2

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.database.sqlite.SQLiteDatabase
import android.view.View
import android.widget.RemoteViews
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors

class PlanWidget : AppWidgetProvider() {
    companion object {
        private val worker = Executors.newSingleThreadExecutor()
        private const val CHECK = "com.wenxue.antiprocrastinationapp2.CHECK"
        fun refresh(context: Context) {
            val app = context.applicationContext
            worker.execute { runCatching { update(app,null) } }
        }
        // Use only existing databases. The Flutter app owns creation and migrations.
        private fun update(c: Context, command: Intent?) {
            val manager = AppWidgetManager.getInstance(c)
            val widgets = manager.getAppWidgetIds(ComponentName(c,PlanWidget::class.java))
            if (widgets.isEmpty()) return
            val day = SimpleDateFormat("yyyy-MM-dd",Locale.ROOT).format(Date())
            val view = RemoteViews(c.packageName,R.layout.plan_widget)
            val rows = intArrayOf(R.id.plan1,R.id.plan2,R.id.plan3)
            rows.forEach { view.setViewVisibility(it,View.GONE) }
            val open = PendingIntent.getActivity(c,52,Intent(c,MainActivity::class.java)
                .setAction("today").putExtra("destination",day).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            view.setOnClickPendingIntent(R.id.heading,open)
            view.setTextViewText(R.id.heading,"打开应用加载今日计划")
            runCatching {
                val file = c.getDatabasePath("anti_procrastination_app2.db")
                if (!file.isFile) return@runCatching
                SQLiteDatabase.openDatabase(file.path,null,SQLiteDatabase.OPEN_READWRITE).use { db ->
                    if (db.version != 5) return@use
                    if(command?.action==CHECK && command.getStringExtra("day")==day){
                        val id=command.getIntExtra("id",-1)
                        val title=command.getStringExtra("title") ?: ""
                        val changed=db.compileStatement("UPDATE tasks SET done=1 WHERE id=? AND date=? AND title=? AND done=0").use {
                            it.bindLong(1,id.toLong())
                            it.bindString(2,day)
                            it.bindString(3,title)
                            it.executeUpdateDelete()
                        }
                        if(changed>0) TaskReminder.update(c,id,null,"")
                    }
                    db.rawQuery("SELECT COUNT(*),COALESCE(SUM(done),0) FROM tasks WHERE date=?",arrayOf(day)).use {
                        it.moveToFirst()
                        val total=it.getInt(0)
                        val done=it.getInt(1)
                        view.setTextViewText(R.id.heading, "今日计划   $done / $total    ·    查看全部")
                        if(total==done){
                            view.setViewVisibility(rows[0],View.VISIBLE)
                            view.setTextViewText(rows[0],if(total==0)"点此安排今天" else "今天的计划已完成")
                            view.setOnClickPendingIntent(rows[0],open)
                        }
                    }
                    db.rawQuery("""SELECT id,title,star FROM tasks WHERE date=? AND done=0
                        ORDER BY star DESC,rank_day IS NULL,rank_day,priority,start_time IS NULL,start_time,id LIMIT 3""",arrayOf(day)).use {
                        var i=0
                        while(it.moveToNext()){
                            val row=rows[i++]
                            val id=it.getInt(0)
                            val title=it.getString(1)
                            val prefix=if(it.getInt(2)==1)"要事 · " else ""
                            view.setViewVisibility(row,View.VISIBLE)
                            view.setTextViewText(row,"□   $prefix$title")
                            view.setContentDescription(row,"勾选完成：$title")
                            val intent=Intent(c,PlanWidget::class.java).setAction(CHECK)
                                .putExtra("id",id).putExtra("day",day).putExtra("title",title)
                            view.setOnClickPendingIntent(row,PendingIntent.getBroadcast(c,id,intent,
                                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
                        }
                    }
                }
            }.onFailure { view.setTextViewText(R.id.heading,"打开应用刷新计划") }
            manager.updateAppWidget(widgets,view)
        }
    }
    override fun onReceive(context: Context, intent: Intent){
        val pending=goAsync()
        worker.execute{
            try{runCatching { update(context.applicationContext,intent) }}finally{ pending.finish() }
        }
    }
}
