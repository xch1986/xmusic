package com.xch1986.lunatv_native

import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.widget.*
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.ui.PlayerView
import com.xch1986.lunatv_native.api.LunaApi
import com.xch1986.lunatv_native.api.Store
import com.xch1986.lunatv_native.model.PlayRecord
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** 播放器：原生 Media3 + 选集侧栏 + 播放进度同步。 */
class PlayerActivity : BaseActivity() {
    private lateinit var api: LunaApi
    private lateinit var player: ExoPlayer
    private lateinit var playerView: PlayerView
    private lateinit var episodeList: LinearLayout
    private lateinit var titleView: TextView
    private lateinit var statusView: TextView

    private var source = ""
    private var videoId = ""
    private var videoTitle = ""
    private var cover = ""
    private lateinit var episodes: List<String>
    private var epTitles = listOf<String>()
    private var currentEp = 1
    private var searchTitle = ""
    private var sidebarOpen = false
    private var saveJob: Job? = null
    private var totalDuration = 0L

    companion object {
        private const val EX_SOURCE = "source"
        private const val EX_ID = "id"
        private const val EX_TITLE = "title"
        private const val EX_COVER = "cover"
        private const val EX_EPS = "eps"
        private const val EX_EP_TITLES = "ep_titles"
        private const val EX_EP = "ep"
        private const val EX_SEARCH = "search"

        fun open(
            ctx: Context, api: LunaApi, source: String, id: String,
            title: String, cover: String, episodes: List<String>,
            startEp: Int, searchTitle: String, epTitles: List<String> = emptyList()
        ) {
            val i = Intent(ctx, PlayerActivity::class.java).apply {
                putExtra(EX_SOURCE, source)
                putExtra(EX_ID, id)
                putExtra(EX_TITLE, title)
                putExtra(EX_COVER, cover)
                putStringArrayListExtra(EX_EPS, ArrayList(episodes))
                putStringArrayListExtra(EX_EP_TITLES, ArrayList(epTitles))
                putExtra(EX_EP, startEp)
                putExtra(EX_SEARCH, searchTitle)
            }
            ctx.startActivity(i)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        api = LunaApi(Store(this))
        source = intent.getStringExtra(EX_SOURCE) ?: ""
        videoId = intent.getStringExtra(EX_ID) ?: ""
        videoTitle = intent.getStringExtra(EX_TITLE) ?: ""
        cover = intent.getStringExtra(EX_COVER) ?: ""
        episodes = intent.getStringArrayListExtra(EX_EPS)?.toList() ?: emptyList()
        epTitles = intent.getStringArrayListExtra(EX_EP_TITLES)?.toList() ?: emptyList()
        currentEp = intent.getIntExtra(EX_EP, 1)
        searchTitle = intent.getStringExtra(EX_SEARCH) ?: videoTitle

        setContentView(R.layout.activity_player)
        playerView = findViewById(R.id.player_view)
        episodeList = findViewById(R.id.episode_list)
        titleView = findViewById(R.id.player_title)
        statusView = findViewById(R.id.player_status)
        titleView.text = videoTitle

        player = ExoPlayer.Builder(this).build().also { p ->
            playerView.player = p
            p.addListener(object : Player.Listener {
                override fun onPlaybackStateChanged(state: Int) {
                    if (state == Player.STATE_READY && p.duration > 0) {
                        totalDuration = p.duration
                        statusView.text = "第 $currentEp 集 · 已就绪"
                    } else if (state == Player.STATE_BUFFERING) {
                        statusView.text = "第 $currentEp 集 · 缓冲中…"
                    } else if (state == Player.STATE_ENDED) {
                        saveProgress()
                        if (currentEp < episodes.size) playEpisode(currentEp + 1)
                    }
                }

                override fun onPlayerError(error: androidx.media3.common.PlaybackException) {
                    statusView.text = "播放失败：${error.message?.take(80)}\n可切换下一集重试"
                }
            })
        }

        buildEpisodes()
        if (episodes.isNotEmpty()) {
            playEpisode(currentEp.coerceIn(1, episodes.size))
        } else {
            statusView.text = "该资源无可用播放地址"
        }
    }

    private fun buildEpisodes() {
        episodeList.removeAllViews()
        episodes.forEachIndexed { idx, _ ->
            val n = idx + 1
            val btn = Button(this).apply {
                text = epTitles.getOrNull(idx)?.take(12) ?: "第 $n 集"
                isFocusable = true
                setBackgroundResource(R.drawable.ep_focus)
                layoutParams = LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, 96
                ).also { it.setMargins(0, 4, 0, 4) }
                setOnFocusChangeListener { v, f ->
                    val s = if (f) 1.06f else 1f
                    v.animate().scaleX(s).scaleY(s).setDuration(120).start()
                }
                setOnClickListener {
                    if (n != currentEp) {
                        saveProgress()
                        playEpisode(n)
                    }
                }
            }
            episodeList.addView(btn)
        }
    }

    private fun playEpisode(n: Int) {
        if (n < 1 || n > episodes.size) return
        currentEp = n
        val url = api.streamUrl(episodes[n - 1])
        player.setMediaItem(MediaItem.fromUri(url))
        player.prepare()
        player.play()
        statusView.text = "第 $n 集 · 加载中…"
        highlightEpisode(n)
    }

    private fun highlightEpisode(n: Int) {
        for (i in 0 until episodeList.childCount) {
            val b = episodeList.getChildAt(i) as Button
            val title = epTitles.getOrNull(i)?.take(12) ?: "第 ${i + 1} 集"
            b.text = if (i + 1 == n) "▶ $title" else title
        }
    }

    private fun toggleSidebar() {
        sidebarOpen = !sidebarOpen
        findViewById<View>(R.id.episode_panel).visibility =
            if (sidebarOpen) View.VISIBLE else View.GONE
        if (sidebarOpen) {
            val target = episodeList.getChildAt(currentEp - 1) ?: episodeList.getChildAt(0)
            target?.requestFocus()
        } else {
            playerView.requestFocus()
        }
    }

    private fun saveProgress() {
        if (source.isBlank() || videoId.isBlank()) return
        val pos = player.currentPosition.coerceAtLeast(0)
        val dur = if (player.duration > 0) player.duration else totalDuration
        val record = PlayRecord(
            title = videoTitle,
            source_name = source,
            cover = cover,
            year = "",
            index = currentEp,
            total_episodes = episodes.size,
            play_time = pos,
            total_time = dur,
            save_time = System.currentTimeMillis(),
            search_title = searchTitle
        )
        val key = "$source+$videoId"
        saveJob = scope.launch {
            try {
                api.savePlayRecord(key, record)
            } catch (e: Exception) {
                statusView.text = "进度同步失败：${e.message?.take(60)}"
            }
        }
    }

    private fun startProgressSaver() {
        scope.launch {
            while (true) {
                delay(5000)
                if (player.isPlaying) saveProgress()
            }
        }
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        when (keyCode) {
            KeyEvent.KEYCODE_MENU, KeyEvent.KEYCODE_SETTINGS -> {
                toggleSidebar()
                return true
            }
            KeyEvent.KEYCODE_DPAD_RIGHT -> {
                if (!sidebarOpen && player.currentPosition >= 0) {
                    player.seekTo(player.currentPosition + 10000)
                    return true
                }
            }
            KeyEvent.KEYCODE_DPAD_LEFT -> {
                if (!sidebarOpen && player.currentPosition >= 0) {
                    player.seekTo((player.currentPosition - 10000).coerceAtLeast(0))
                    return true
                }
            }
            KeyEvent.KEYCODE_BACK -> {
                if (sidebarOpen) {
                    toggleSidebar()
                    return true
                }
            }
        }
        return super.onKeyDown(keyCode, event)
    }

    override fun onStart() {
        super.onStart()
        startProgressSaver()
    }

    override fun onPause() {
        saveProgress()
        player.pause()
        super.onPause()
    }

    override fun onDestroy() {
        saveProgress()
        player.release()
        super.onDestroy()
    }
}
