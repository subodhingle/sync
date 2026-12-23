package io.syncwave.syncwave

import android.app.*
import android.content.Intent
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.IBinder

/** Playback lifetime follows the Flutter engine. No sticky audio restart. */
class MediaService : Service() {
    companion object {
        internal var dispatch: ((String) -> Unit)? = null
        internal var active: MediaService? = null
        internal var title = "SyncWave"
        internal var artist = ""
        internal var durationMs = 0L
        internal var positionMs = 0L
        internal var playing = false
    }

    private lateinit var session: MediaSession
    override fun onCreate() {
        super.onCreate()
        active = this
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel("playback", "Music playback", NotificationManager.IMPORTANCE_LOW)
        )
        session = MediaSession(this, "SyncWave").apply {
            setCallback(object : MediaSession.Callback() {
                override fun onPlay() { dispatch?.invoke("play") }
                override fun onPause() { dispatch?.invoke("pause") }
                override fun onStop() { dispatch?.invoke("stop") }
                override fun onSkipToNext() { dispatch?.invoke("next") }
                override fun onSkipToPrevious() { dispatch?.invoke("previous") }
            })
            isActive = true
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        publish()
        val command = intent?.action
        if (dispatch == null) stopSelf() else if (command != null) dispatch?.invoke(command)
        return START_NOT_STICKY
    }

    fun publish() {
        session.setMetadata(MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_TITLE, title)
            .putString(MediaMetadata.METADATA_KEY_ARTIST, artist)
            .putLong(MediaMetadata.METADATA_KEY_DURATION, durationMs).build())
        session.setPlaybackState(PlaybackState.Builder()
            .setActions(PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or
                PlaybackState.ACTION_PLAY_PAUSE or PlaybackState.ACTION_SKIP_TO_NEXT or
                PlaybackState.ACTION_SKIP_TO_PREVIOUS or PlaybackState.ACTION_STOP)
            .setState(if (playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                positionMs, if (playing) 1f else 0f).build())

        fun action(icon: Int, name: String): Notification.Action {
            val intent = Intent(this, MediaService::class.java).setAction(name)
            return Notification.Action.Builder(android.graphics.drawable.Icon.createWithResource(this,icon),
                name, PendingIntent.getService(this,0,intent,PendingIntent.FLAG_IMMUTABLE)).build()
        }
        val open = Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val note = Notification.Builder(this,"playback")
            .setSmallIcon(R.drawable.wave_mark)
            .setContentTitle(title).setContentText(artist)
            .setContentIntent(PendingIntent.getActivity(this,0,open,PendingIntent.FLAG_IMMUTABLE))
            .setStyle(Notification.MediaStyle().setMediaSession(session.sessionToken)
                .setShowActionsInCompactView(0,1,2))
            .setOnlyAlertOnce(true).setOngoing(playing)
            .addAction(action(android.R.drawable.ic_media_previous,"previous"))
            .addAction(if (playing) action(android.R.drawable.ic_media_pause,"pause")
                else action(android.R.drawable.ic_media_play,"play"))
            .addAction(action(android.R.drawable.ic_media_next,"next"))
            .addAction(action(android.R.drawable.ic_menu_close_clear_cancel,"stop"))
            .build()
        startForeground(42,note)
        if (!playing) stopForeground(STOP_FOREGROUND_DETACH)
    }

    override fun onDestroy() {
        active = null
        session.release()
        stopForeground(STOP_FOREGROUND_REMOVE)
        getSystemService(NotificationManager::class.java).cancel(42)
        super.onDestroy()
    }
}
