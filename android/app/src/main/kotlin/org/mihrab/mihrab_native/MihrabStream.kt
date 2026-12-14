package org.mihrab.mihrab_native

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.ProgressiveMediaSource

/**
 * Lessons library audio player ("مكتبة السماع") supporting both HTTPS streaming and local offline
 * MP3 files, with native Android MediaSession + lock-screen & notification transport controls
 * (zero external libraries), AudioFocus handling, and low-overhead state reporting.
 */
@OptIn(UnstableApi::class)
class MihrabStream(private val context: Context) {
    companion object {
        private const val CHANNEL_ID = "mihrab_lessons_playback"
        private const val NOTIF_ID = 42081
        private const val ACT_PLAY_PAUSE = "org.mihrab.mihrab_native.STREAM_PLAY_PAUSE"
        private const val ACT_REW15 = "org.mihrab.mihrab_native.STREAM_REW15"
        private const val ACT_FWD15 = "org.mihrab.mihrab_native.STREAM_FWD15"
        private const val ACT_NEXT = "org.mihrab.mihrab_native.STREAM_NEXT"
        private const val ACT_CLOSE = "org.mihrab.mihrab_native.STREAM_CLOSE"
    }

    var onCommand: ((String) -> Unit)? = null

    private var player: ExoPlayer? = null
    private var remote = false
    private var url: String? = null
    private var title: String = ""
    private var seriesTitle: String = ""
    private var authorName: String = ""
    private var rate = 1f
    private var preparing = false
    private var completed = false
    private var error: String? = null
    private var pendingSeek = 0
    private var autoplay = false

    private var mediaSession: MediaSession? = null
    private var receiverRegistered = false
    private var focusRequest: AudioFocusRequest? = null
    private val audioManager by lazy { context.getSystemService(Context.AUDIO_SERVICE) as AudioManager }
    private val notifManager by lazy { context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager }

    private val focusListener = AudioManager.OnAudioFocusChangeListener { change ->
        when (change) {
            AudioManager.AUDIOFOCUS_LOSS, AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> pause()
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> player?.volume = 0.25f
            AudioManager.AUDIOFOCUS_GAIN -> player?.volume = 1f
        }
    }

    private val actionReceiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context?, intent: Intent?) {
            when (intent?.action) {
                ACT_PLAY_PAUSE -> {
                    val p = player
                    if (p != null && !preparing && p.isPlaying) pause() else play()
                }
                ACT_REW15 -> seek((currentPositionMs() - 15000).coerceAtLeast(0))
                ACT_FWD15 -> seek(currentPositionMs() + 15000)
                ACT_NEXT -> onCommand?.invoke("next")
                ACT_CLOSE -> {
                    release()
                    onCommand?.invoke("close")
                }
            }
        }
    }

    private fun ensureSession() {
        if (Build.VERSION.SDK_INT >= 26) {
            val ch = NotificationChannel(
                CHANNEL_ID,
                "مكتبة السماع",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "التحكم في تشغيل الدروس الصوتية"
                setShowBadge(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
            notifManager.createNotificationChannel(ch)
        }

        if (mediaSession == null) {
            mediaSession = MediaSession(context, "MihrabLessons").apply {
                setCallback(object : MediaSession.Callback() {
                    override fun onPlay() = play()
                    override fun onPause() = pause()
                    override fun onSeekTo(pos: Long) = seek(pos.toInt())
                    override fun onRewind() = seek((currentPositionMs() - 15000).coerceAtLeast(0))
                    override fun onFastForward() = seek(currentPositionMs() + 15000)
                    override fun onSkipToNext() { onCommand?.invoke("next") }
                    override fun onSkipToPrevious() { onCommand?.invoke("prev") }
                    override fun onStop() {
                        release()
                        onCommand?.invoke("close")
                    }
                })
                isActive = true
            }
        } else {
            mediaSession?.isActive = true
        }

        if (!receiverRegistered) {
            val filter = IntentFilter().apply {
                addAction(ACT_PLAY_PAUSE)
                addAction(ACT_REW15)
                addAction(ACT_FWD15)
                addAction(ACT_NEXT)
                addAction(ACT_CLOSE)
            }
            if (Build.VERSION.SDK_INT >= 33) {
                context.registerReceiver(actionReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                @Suppress("UnspecifiedRegisterReceiverFlag")
                context.registerReceiver(actionReceiver, filter)
            }
            receiverRegistered = true
        }
    }

    private fun currentPositionMs(): Int {
        val p = player
        return if (p != null && !preparing && error == null) {
            runCatching { p.currentPosition.toInt() }.getOrDefault(pendingSeek)
        } else {
            pendingSeek
        }
    }

    private fun currentDurationMs(): Int {
        val p = player
        return if (p != null && !preparing && error == null) {
            runCatching { p.duration.let { if (it == C.TIME_UNSET) 0 else it.toInt() } }.getOrDefault(0).coerceAtLeast(0)
        } else {
            0
        }
    }

    private fun requestFocus() {
        val attrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
            .build()
        if (Build.VERSION.SDK_INT >= 26) {
            val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(attrs)
                .setOnAudioFocusChangeListener(focusListener)
                .build()
            focusRequest = req
            audioManager.requestAudioFocus(req)
        } else {
            @Suppress("DEPRECATION")
            audioManager.requestAudioFocus(focusListener, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN)
        }
    }

    private fun abandonFocus() {
        if (Build.VERSION.SDK_INT >= 26) {
            focusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
            focusRequest = null
        } else {
            @Suppress("DEPRECATION")
            audioManager.abandonAudioFocus(focusListener)
        }
    }

    private fun updateMediaSessionAndNotification() {
        val session = mediaSession ?: return
        val p = player
        val isPlaying = p != null && !preparing && error == null && runCatching { p.isPlaying }.getOrDefault(false)
        val pos = currentPositionMs().toLong()
        val dur = currentDurationMs().toLong()

        val stateCode = when {
            preparing -> PlaybackState.STATE_BUFFERING
            error != null -> PlaybackState.STATE_ERROR
            isPlaying -> PlaybackState.STATE_PLAYING
            else -> PlaybackState.STATE_PAUSED
        }

        val actions = PlaybackState.ACTION_PLAY or
            PlaybackState.ACTION_PAUSE or
            PlaybackState.ACTION_PLAY_PAUSE or
            PlaybackState.ACTION_SEEK_TO or
            PlaybackState.ACTION_REWIND or
            PlaybackState.ACTION_FAST_FORWARD or
            PlaybackState.ACTION_SKIP_TO_NEXT or
            PlaybackState.ACTION_SKIP_TO_PREVIOUS or
            PlaybackState.ACTION_STOP

        session.setPlaybackState(
            PlaybackState.Builder()
                .setActions(actions)
                .setState(stateCode, pos, if (isPlaying) rate else 0f)
                .build(),
        )

        val meta = MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_TITLE, title.ifBlank { "مكتبة السماع" })
            .putString(MediaMetadata.METADATA_KEY_ARTIST, authorName.ifBlank { seriesTitle })
            .putString(MediaMetadata.METADATA_KEY_ALBUM, seriesTitle)
            .putLong(MediaMetadata.METADATA_KEY_DURATION, dur)
            .build()
        session.setMetadata(meta)

        postNotification(session, isPlaying)
    }

    private fun pendingBroadcast(action: String, reqCode: Int): PendingIntent {
        val intent = Intent(action).setPackage(context.packageName)
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        return PendingIntent.getBroadcast(context, reqCode, intent, flags)
    }

    private fun postNotification(session: MediaSession, isPlaying: Boolean) {
        if (Build.VERSION.SDK_INT >= 33 &&
            context.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) !=
            android.content.pm.PackageManager.PERMISSION_GRANTED
        ) {
            return
        }

        val openIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra("tabId", "tab-lessons")
        }
        val contentPi = PendingIntent.getActivity(
            context,
            42080,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val builder = if (Build.VERSION.SDK_INT >= 26) {
            Notification.Builder(context, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }

        val playPauseIcon = if (isPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play
        val playPauseLabel = if (isPlaying) "إيقاف مؤقت" else "تشغيل"

        val notif = builder
            .setSmallIcon(R.drawable.ic_stat_mihrab)
            .setContentTitle(title.ifBlank { "مكتبة السماع" })
            .setContentText(listOf(authorName, seriesTitle).filter { it.isNotBlank() }.joinToString(" · "))
            .setContentIntent(contentPi)
            .setOngoing(isPlaying)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .addAction(Notification.Action.Builder(android.R.drawable.ic_media_rew, "-15s", pendingBroadcast(ACT_REW15, 1)).build())
            .addAction(Notification.Action.Builder(playPauseIcon, playPauseLabel, pendingBroadcast(ACT_PLAY_PAUSE, 2)).build())
            .addAction(Notification.Action.Builder(android.R.drawable.ic_media_ff, "+15s", pendingBroadcast(ACT_FWD15, 3)).build())
            .addAction(Notification.Action.Builder(android.R.drawable.ic_media_next, "التالي", pendingBroadcast(ACT_NEXT, 4)).build())
            .setStyle(
                Notification.MediaStyle()
                    .setMediaSession(session.sessionToken)
                    .setShowActionsInCompactView(0, 1, 2),
            )
            .build()

        runCatching { notifManager.notify(NOTIF_ID, notif) }
    }

    fun load(
        source: String,
        startMs: Int,
        play: Boolean,
        title: String = "",
        series: String = "",
        author: String = "",
    ) {
        releasePlayerOnly()
        ensureSession()
        url = source
        this.title = title
        this.seriesTitle = series
        this.authorName = author
        preparing = true
        completed = false
        error = null
        pendingSeek = startMs.coerceAtLeast(0)
        autoplay = play

        // Remote lessons go through the audio cache; saved lessons play straight from their file.
        remote = source.startsWith("http")
        val factory = if (remote) MihrabAudioCache.dataSourceFactory(context) else DefaultDataSource.Factory(context)
        if (remote) MihrabAudioCache.pin(source)
        val p = ExoPlayer.Builder(context).build()
        p.setWakeMode(C.WAKE_MODE_NETWORK)
        p.setAudioAttributes(
            androidx.media3.common.AudioAttributes.Builder()
                .setUsage(C.USAGE_MEDIA)
                .setContentType(C.AUDIO_CONTENT_TYPE_SPEECH)
                .build(),
            false,
        )
        p.playbackParameters = PlaybackParameters(rate, 1f)
        p.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(state: Int) {
                when (state) {
                    Player.STATE_READY -> if (preparing) {
                        preparing = false
                        if (autoplay) start(p) else updateMediaSessionAndNotification()
                    }
                    Player.STATE_ENDED -> {
                        completed = true
                        stoppedNow()
                        updateMediaSessionAndNotification()
                    }
                }
            }

            override fun onPlayerError(e: PlaybackException) {
                preparing = false
                error = "media_error ${e.errorCodeName}"
                stoppedNow()
                updateMediaSessionAndNotification()
            }
        })
        try {
            val item = MediaItem.Builder().setUri(source).setCustomCacheKey(source).build()
            p.setMediaSource(ProgressiveMediaSource.Factory(factory).createMediaSource(item), pendingSeek.toLong())
            p.prepare()
            player = p
            updateMediaSessionAndNotification()
        } catch (e: Exception) {
            preparing = false
            error = e.message ?: "load_error"
            p.release()
            updateMediaSessionAndNotification()
        }
    }

    /** Playback stopped: the cache pin on this lesson lifts after a minute unless it resumes. */
    private fun stoppedNow() {
        val u = url ?: return
        if (remote) MihrabAudioCache.unpinLater(context, u)
    }

    private fun start(p: ExoPlayer) {
        completed = false
        url?.let { if (remote) MihrabAudioCache.pin(it) }
        requestFocus()
        p.playbackParameters = PlaybackParameters(rate, 1f)
        p.volume = 1f
        p.play()
        updateMediaSessionAndNotification()
    }

    fun play() {
        val p = player ?: return
        if (preparing) {
            autoplay = true
            return
        }
        start(p)
    }

    fun pause() {
        autoplay = false
        player?.takeIf { !preparing && it.isPlaying }?.pause()
        stoppedNow()
        updateMediaSessionAndNotification()
    }

    fun seek(ms: Int) {
        val p = player ?: return
        val target = ms.coerceAtLeast(0)
        if (preparing) {
            pendingSeek = target
            return
        }
        completed = false
        p.seekTo(target.toLong())
        updateMediaSessionAndNotification()
    }

    fun setRate(r: Double) {
        val clamped = r.toFloat().coerceIn(0.5f, 2.0f)
        if (kotlin.math.abs(clamped - rate) < 0.005f) return
        rate = clamped
        val p = player ?: return
        // Pitch-preserving speed change (Sonic time-stretching inside ExoPlayer).
        p.playbackParameters = PlaybackParameters(rate, 1f)
        if (!preparing) updateMediaSessionAndNotification()
    }

    fun state(): Map<String, Any?> {
        val p = player
        val ready = p != null && !preparing && error == null
        return mapOf(
            "url" to url,
            "preparing" to preparing,
            "position" to (if (ready) currentPositionMs() else pendingSeek),
            "duration" to (if (ready) currentDurationMs() else 0),
            "playing" to (ready && runCatching { p!!.isPlaying }.getOrDefault(false)),
            "completed" to completed,
            "error" to error,
        )
    }

    private fun releasePlayerOnly() {
        stoppedNow()
        runCatching { player?.release() }
        player = null
        url = null
        preparing = false
    }

    fun release() {
        releasePlayerOnly()
        abandonFocus()
        runCatching { notifManager.cancel(NOTIF_ID) }
        mediaSession?.isActive = false
        mediaSession?.release()
        mediaSession = null
        if (receiverRegistered) {
            runCatching { context.unregisterReceiver(actionReceiver) }
            receiverRegistered = false
        }
    }
}
