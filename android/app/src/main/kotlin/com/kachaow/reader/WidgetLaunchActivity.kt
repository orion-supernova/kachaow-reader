package com.kachaow.reader

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import com.example.kachaow_reader.MainActivity

/**
 * Where a tap on the reading widget lands: a transparent, history-less
 * trampoline like [ImportActivity]. It queues the widget's link
 * (`kachaow://widget/book?id=…` or `…/library`) for Dart, then brings the
 * app up the way the launcher does, so MainActivity stays `singleTop` and
 * an existing task comes to the front rather than getting a second copy.
 * Dart then opens the book (or the library). Not exported: only the
 * widget's own PendingIntent starts it.
 */
class WidgetLaunchActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val fromHistory =
            intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        val link = intent.data?.toString()
        if (savedInstanceState == null && !fromHistory && link != null &&
            link.startsWith("kachaow://widget")
        ) {
            ReadingWidgetStore.setPendingLink(applicationContext, link)
            HomeWidgetPlugin.notifyLink()
        }
        val open = Intent(this, MainActivity::class.java)
            .setAction(Intent.ACTION_MAIN)
            .addCategory(Intent.CATEGORY_LAUNCHER)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            startActivity(open)
        } catch (_: Exception) {
        }
        finish()
    }
}
