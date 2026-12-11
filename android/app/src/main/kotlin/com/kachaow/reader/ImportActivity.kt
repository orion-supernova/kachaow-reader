package com.kachaow.reader

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import com.example.kachaow_reader.MainActivity

/**
 * The entry point for books other apps hand to Ka-Chaow: "Open with"
 * (ACTION_VIEW) and the share sheet (ACTION_SEND / ACTION_SEND_MULTIPLE),
 * including web pages shared from a browser (ACTION_SEND text/plain,
 * imported as articles).
 *
 * A transparent, history-less trampoline, so MainActivity can stay
 * `singleTop`: a `singleTask` MainActivity would clear whatever sits above
 * it (the Play purchase sheet, a Custom Tab) whenever the app is
 * relaunched from the home screen.
 *
 * The files are copied into the app's incoming queue here, while this
 * activity still holds the sender's read grant (it can end with this
 * activity, so it isn't handed on). Then the app is brought up exactly as
 * the launcher would: an existing task comes to the front untouched, with
 * anything open over the library still open, and a running app is nudged
 * through [IncomingFilesPlugin.notifyArrived]. Nothing rides on the intent,
 * so a relaunch from Recents can't import the same file twice.
 */
class ImportActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val fromHistory =
            intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        val fresh = savedInstanceState == null && !fromHistory
        val uris = if (fresh) IncomingFiles.urisOf(intent) else emptyList()
        // A page shared from a browser: text (usually the link, sometimes
        // "Title https://…"). The app looks for the link in it.
        val text = if (fresh && uris.isEmpty()) IncomingFiles.sharedTextOf(intent) else null
        if (uris.isEmpty() && text == null) {
            openApp()
            finish()
            return
        }
        val app = applicationContext
        Thread({
            if (text != null) IncomingFiles.stageText(app, text)
            else IncomingFiles.stage(app, uris)
            runOnUiThread {
                IncomingFilesPlugin.notifyArrived()
                // Left during the copy (Home, Back): don't pull the app up
                // uninvited; the files wait in the queue for the next launch.
                if (!isFinishing && !isDestroyed) {
                    openApp()
                    finish()
                }
            }
        }, "kachaow-import").start()
    }

    /**
     * The launcher's own intent (MAIN + LAUNCHER, no package), so an
     * existing task whose root came from the launcher is simply brought to
     * the front instead of getting a second MainActivity on top.
     */
    private fun openApp() {
        val intent = Intent(this, MainActivity::class.java)
            .setAction(Intent.ACTION_MAIN)
            .addCategory(Intent.CATEGORY_LAUNCHER)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            startActivity(intent)
        } catch (_: Exception) {
        }
    }
}
