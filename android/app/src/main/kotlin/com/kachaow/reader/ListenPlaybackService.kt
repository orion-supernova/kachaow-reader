package com.kachaow.reader

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.IBinder
import android.util.Log
import android.view.KeyEvent
import com.example.kachaow_reader.MainActivity
import com.example.kachaow_reader.R

/**
 * Listen mode's media session + ongoing notification, as a `mediaPlayback`
 * foreground service while narration plays (Android 14+ requires the type
 * and the FOREGROUND_SERVICE_MEDIA_PLAYBACK permission, both declared in the
 * manifest).
 *
 * The state comes from Dart through [ListenMediaHub]; every button (lock
 * screen / shade media controls, notification actions, headset keys) goes
 * back to Dart as a ListenCommand name, so the app's own controller stays
 * the single source of truth — including the sleep timer, which the
 * notification edits with its ± actions.
 *
 * Android 13+ media controls take their buttons from the session's
 * PlaybackState (play/pause + custom actions; the first two custom actions
 * fill the previous/next slots); older versions use the notification's
 * actions. Both are built from the same list.
 */
class ListenPlaybackService : Service() {
    companion object {
        const val EXTRA_FOREGROUND = "foreground"
        private const val CHANNEL_ID = "kachow_listen"
        private const val NOTIFICATION_ID = 4107
        private const val ACTION_PREFIX = "com.kachaow.reader.listen."

        /** True while an instance is alive (main thread only). */
        var running = false
            private set
    }

    private var session: MediaSession? = null
    private var isForeground = false
    private var coverPath: String? = null
    private var cover: Bitmap? = null
    private var audioManager: AudioManager? = null
    private var focusRequest: AudioFocusRequest? = null
    private var hasFocus = false
    private var noisyRegistered = false

    private val noisyReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY) {
                ListenMediaHub.send("pause")
            }
        }
    }

    private val focusListener = AudioManager.OnAudioFocusChangeListener { change ->
        when (change) {
            AudioManager.AUDIOFOCUS_LOSS -> {
                hasFocus = false
                ListenMediaHub.send("pause")
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT,
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {
                // Speech shouldn't duck under navigation prompts — words
                // would be lost. Pause and pick up again afterwards.
                ListenMediaHub.send("interruptionBegan")
            }
            AudioManager.AUDIOFOCUS_GAIN -> {
                hasFocus = true
                ListenMediaHub.send("interruptionEnded")
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        running = true
        audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        createChannel()
        session = MediaSession(this, "KaChaowListen").apply {
            setCallback(sessionCallback)
            setSessionActivity(contentIntent())
            isActive = true
        }
        ListenMediaHub.onStateChanged = { render() }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action
        if (action != null && action.startsWith(ACTION_PREFIX)) {
            val command = action.removePrefix(ACTION_PREFIX)
            ListenMediaHub.send(command)
            if (command == "stop") {
                // The card was swiped away (only possible while paused):
                // end the service; the next play brings it back.
                stopSelf()
                return START_NOT_STICKY
            }
        }
        if (intent?.getBooleanExtra(EXTRA_FOREGROUND, false) == true) {
            // Started with startForegroundService: must go foreground now,
            // whatever the state turned into meanwhile.
            goForeground(buildNotification())
        }
        if (!ListenMediaHub.active) {
            stopSelf()
            return START_NOT_STICKY
        }
        render()
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // Swiped away from recents while paused: nothing left to control.
        if (ListenMediaHub.state["isPlaying"] != true) stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        running = false
        if (ListenMediaHub.onStateChanged != null) ListenMediaHub.onStateChanged = null
        abandonFocus()
        setNoisyReceiver(false)
        session?.isActive = false
        session?.release()
        session = null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
            .cancel(NOTIFICATION_ID)
        super.onDestroy()
    }

    // ---- State → session + notification ----------------------------------

    private fun str(key: String): String = ListenMediaHub.state[key] as? String ?: ""
    private fun dbl(key: String): Double = (ListenMediaHub.state[key] as? Number)?.toDouble() ?: 0.0
    private fun bool(key: String): Boolean = ListenMediaHub.state[key] == true

    private fun render() {
        if (!ListenMediaHub.active) {
            stopSelf()
            return
        }
        val playing = bool("isPlaying")
        updateFocus(playing)
        setNoisyReceiver(playing)
        updateSession(playing)
        val notification = buildNotification()
        if (playing) {
            goForeground(notification)
        } else {
            if (isForeground) {
                // Paused: leave the foreground but keep the card, dismissible.
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    stopForeground(STOP_FOREGROUND_DETACH)
                } else {
                    @Suppress("DEPRECATION")
                    stopForeground(false)
                }
                isForeground = false
            }
            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
                .notify(NOTIFICATION_ID, notification)
        }
    }

    private fun goForeground(notification: Notification) {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            isForeground = true
        } catch (e: Exception) {
            // ForegroundServiceStartNotAllowedException from the background:
            // keep the card as a plain notification.
            Log.w("ListenMedia", "startForeground refused: $e")
            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
                .notify(NOTIFICATION_ID, notification)
        }
    }

    private fun loadCover(): Bitmap? {
        val path = ListenMediaHub.state["coverPath"] as? String
        if (path == coverPath) return cover
        coverPath = path
        cover = path?.let { decodeScaled(it, 512) }
        return cover
    }

    private fun decodeScaled(path: String, maxSide: Int): Bitmap? = try {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        var sample = 1
        while (bounds.outWidth / sample > maxSide * 2 || bounds.outHeight / sample > maxSide * 2) {
            sample *= 2
        }
        BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
    } catch (e: Exception) {
        null
    }

    /** One button, used for both the notification and the session. */
    private data class Control(val command: String, val icon: Int, val label: String)

    private fun controls(playing: Boolean): List<Control> {
        val rich = bool("richControls")
        val sleepArmed = str("sleepMode") != "off"
        val back = Control("skipBackward", R.drawable.ic_listen_back15, ListenMediaHub.label("skipBack", "Back 15 seconds"))
        val fwd = Control("skipForward", R.drawable.ic_listen_forward15, ListenMediaHub.label("skipForward", "Forward 15 seconds"))
        val play = if (playing) {
            Control("pause", R.drawable.ic_listen_pause, ListenMediaHub.label("pause", "Pause"))
        } else {
            Control("play", R.drawable.ic_listen_play, ListenMediaHub.label("play", "Play"))
        }
        val speed = Control("cycleSpeed", R.drawable.ic_listen_speed, ListenMediaHub.label("speed", "Speed"))
        val sleepMinus = Control("sleepMinus", R.drawable.ic_listen_sleep_minus, ListenMediaHub.label("sleepMinus", "Sleep timer −5 min"))
        val sleepPlus = Control("sleepPlus", R.drawable.ic_listen_sleep_plus, ListenMediaHub.label("sleepPlus", "Sleep timer +5 min"))
        // Five slots at most (MediaStyle). With the timer running, its ±
        // flank the transport; otherwise speed and "+" (which starts one).
        return when {
            rich && sleepArmed -> listOf(sleepMinus, back, play, fwd, sleepPlus)
            rich -> listOf(speed, back, play, fwd, sleepPlus)
            else -> listOf(speed, back, play, fwd)
        }
    }

    private fun updateSession(playing: Boolean) {
        val s = session ?: return
        val title = str("title")
        val chapter = str("chapterTitle")
        val author = str("author")
        val sleepLabel = str("sleepLabel")
        val artist = if (str("sleepMode") != "off" && sleepLabel.isNotEmpty()) {
            if (author.isEmpty()) sleepLabel else "$sleepLabel · $author"
        } else {
            author
        }
        val meta = MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_TITLE, chapter.ifEmpty { title })
            .putString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE, chapter.ifEmpty { title })
            .putString(MediaMetadata.METADATA_KEY_ARTIST, artist)
            .putString(MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE, artist)
            .putString(MediaMetadata.METADATA_KEY_ALBUM, title)
            .putLong(MediaMetadata.METADATA_KEY_DURATION, (dbl("durationSec") * 1000).toLong())
        loadCover()?.let {
            meta.putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART, it)
            meta.putBitmap(MediaMetadata.METADATA_KEY_DISPLAY_ICON, it)
        }
        s.setMetadata(meta.build())

        val state = PlaybackState.Builder()
            .setActions(
                PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or
                    PlaybackState.ACTION_PLAY_PAUSE or PlaybackState.ACTION_STOP or
                    PlaybackState.ACTION_FAST_FORWARD or PlaybackState.ACTION_REWIND,
            )
            .setState(
                if (playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                (dbl("elapsedSec") * 1000).toLong(),
                if (playing) 1f else 0f,
            )
        // Order matters on Android 13+: the first two custom actions take
        // the previous/next slots, so the 15 s skips go first.
        val custom = controls(playing).filter { it.command != "play" && it.command != "pause" }
            .sortedBy { if (it.command == "skipBackward") 0 else if (it.command == "skipForward") 1 else 2 }
        for (c in custom) {
            state.addCustomAction(
                PlaybackState.CustomAction.Builder(c.command, c.label, c.icon).build(),
            )
        }
        s.setPlaybackState(state.build())
    }

    private fun buildNotification(): Notification {
        val playing = bool("isPlaying")
        val list = controls(playing)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val chapter = str("chapterTitle")
        builder
            .setSmallIcon(R.drawable.ic_listen_notification)
            .setContentTitle(str("title").ifEmpty { "Ka-Chaow" })
            .setContentText(chapter.ifEmpty { str("author") })
            .setSubText(str("speedLabel"))
            .setContentIntent(contentIntent())
            .setDeleteIntent(commandIntent("stop"))
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOnlyAlertOnce(true)
            .setOngoing(playing)
            .setCategory(Notification.CATEGORY_TRANSPORT)
        loadCover()?.let { builder.setLargeIcon(it) }

        // A live countdown in the header while a sleep countdown runs.
        val sleepEnds = (ListenMediaHub.state["sleepEndsAtMs"] as? Number)?.toLong()
        if (str("sleepMode") == "countdown" && sleepEnds != null &&
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.N
        ) {
            builder.setWhen(sleepEnds)
                .setShowWhen(true)
                .setUsesChronometer(true)
                .setChronometerCountDown(true)
            builder.setSubText(str("sleepLabel"))
        } else {
            builder.setShowWhen(false)
        }

        for (c in list) {
            @Suppress("DEPRECATION")
            builder.addAction(Notification.Action.Builder(c.icon, c.label, commandIntent(c.command)).build())
        }
        val playIndex = list.indexOfFirst { it.command == "play" || it.command == "pause" }
        val style = Notification.MediaStyle()
            .setShowActionsInCompactView(playIndex - 1, playIndex, playIndex + 1)
        session?.let { style.setMediaSession(it.sessionToken) }
        builder.setStyle(style)
        return builder.build()
    }

    private fun contentIntent(): PendingIntent {
        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT
        }
        return PendingIntent.getActivity(this, 0, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    }

    private fun commandIntent(command: String): PendingIntent {
        val intent = Intent(this, ListenPlaybackService::class.java).setAction(ACTION_PREFIX + command)
        return PendingIntent.getService(this, command.hashCode(), intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channel = NotificationChannel(
            CHANNEL_ID,
            ListenMediaHub.label("channelName", "Listening"),
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            setShowBadge(false)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        }
        manager.createNotificationChannel(channel)
    }

    // ---- Audio focus / becoming noisy --------------------------------------

    private fun updateFocus(playing: Boolean) {
        val am = audioManager ?: return
        if (playing && !hasFocus) {
            val granted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val request = focusRequest ?: AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                    .setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_MEDIA)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                            .build(),
                    )
                    .setWillPauseWhenDucked(true)
                    .setOnAudioFocusChangeListener(focusListener)
                    .build()
                    .also { focusRequest = it }
                am.requestAudioFocus(request)
            } else {
                @Suppress("DEPRECATION")
                am.requestAudioFocus(focusListener, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN)
            }
            hasFocus = granted == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        }
    }

    private fun abandonFocus() {
        val am = audioManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            focusRequest?.let { am.abandonAudioFocusRequest(it) }
        } else {
            @Suppress("DEPRECATION")
            am.abandonAudioFocus(focusListener)
        }
        hasFocus = false
    }

    private fun setNoisyReceiver(on: Boolean) {
        if (on == noisyRegistered) return
        if (on) {
            val filter = IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(noisyReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                registerReceiver(noisyReceiver, filter)
            }
        } else {
            try {
                unregisterReceiver(noisyReceiver)
            } catch (_: Exception) {
            }
        }
        noisyRegistered = on
    }

    // ---- Session callbacks -------------------------------------------------

    private val sessionCallback = object : MediaSession.Callback() {
        override fun onPlay() = ListenMediaHub.send("play")
        override fun onPause() = ListenMediaHub.send("pause")
        override fun onStop() = ListenMediaHub.send("stop")
        override fun onFastForward() = ListenMediaHub.send("skipForward")
        override fun onRewind() = ListenMediaHub.send("skipBackward")
        override fun onSkipToNext() = ListenMediaHub.send("skipForward")
        override fun onSkipToPrevious() = ListenMediaHub.send("skipBackward")
        override fun onCustomAction(action: String, extras: android.os.Bundle?) {
            ListenMediaHub.send(action)
        }

        override fun onMediaButtonEvent(mediaButtonIntent: Intent): Boolean {
            val event = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                mediaButtonIntent.getParcelableExtra(Intent.EXTRA_KEY_EVENT, KeyEvent::class.java)
            } else {
                @Suppress("DEPRECATION")
                mediaButtonIntent.getParcelableExtra(Intent.EXTRA_KEY_EVENT)
            }
            if (event == null || event.action != KeyEvent.ACTION_DOWN) {
                return super.onMediaButtonEvent(mediaButtonIntent)
            }
            when (event.keyCode) {
                KeyEvent.KEYCODE_MEDIA_NEXT -> ListenMediaHub.send("skipForward")
                KeyEvent.KEYCODE_MEDIA_PREVIOUS -> ListenMediaHub.send("skipBackward")
                KeyEvent.KEYCODE_HEADSETHOOK, KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE -> ListenMediaHub.send("toggle")
                else -> return super.onMediaButtonEvent(mediaButtonIntent)
            }
            return true
        }
    }
}
