package com.wenxue.antiprocrastinationapp2

import android.app.Activity
import android.graphics.Color
import android.os.Bundle
import android.view.Gravity
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import java.util.Locale

/** A read-only view above the keyguard. Never dismiss the system lock screen. */
class LockActivity : Activity() {
    private val session by lazy { FocusSession(this) }
    private lateinit var clock: TextView
    private val tick = object : Runnable {
        override fun run() {
            session.checkDeadline()
            if (session.phase != "running" || !session.lock) return finish()
            val seconds = (session.remaining + 999) / 1000
            clock.text = String.format(Locale.ROOT, "%02d:%02d", seconds / 60, seconds % 60)
            clock.postDelayed(this, 500)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        clock = TextView(this).apply {
            textSize = 64f
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
        }
        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(Color.rgb(12, 47, 44))
            addView(TextView(context).apply {
                text = "专注中"
                textSize = 18f
                setTextColor(Color.rgb(184, 232, 218))
            })
            addView(clock)
            addView(Button(context).apply {
                text = "返回计时页"
                setOnClickListener { finish() }
            })
        })
    }

    override fun onStart() {
        super.onStart()
        tick.run()
    }

    override fun onStop() {
        clock.removeCallbacks(tick)
        super.onStop()
    }
}
