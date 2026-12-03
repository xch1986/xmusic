package com.xch1986.lunatv_native

import android.content.Intent
import android.os.Bundle
import android.view.KeyEvent
import android.view.View
import android.widget.Button
import android.widget.ProgressBar
import android.widget.TextView
import android.widget.Toast
import androidx.recyclerview.widget.LinearLayoutManager
import androidx.recyclerview.widget.RecyclerView
import com.xch1986.lunatv_native.api.LunaApi
import com.xch1986.lunatv_native.api.Store
import com.xch1986.lunatv_native.model.DoubanItem
import com.xch1986.lunatv_native.ui.MediaAdapter
import kotlinx.coroutines.launch

/** 首页：电影/电视剧推荐 + 搜索入口 + 继续观看。 */
class MainActivity : BaseActivity() {
    private lateinit var store: Store
    private lateinit var api: LunaApi
    private lateinit var rowMovie: RecyclerView
    private lateinit var rowTv: RecyclerView
    private lateinit var rowHistory: RecyclerView
    private lateinit var progress: ProgressBar
    private lateinit var hint: TextView
    private lateinit var historySection: View

    private var movieItems = listOf<DoubanItem>()
    private var tvItems = listOf<DoubanItem>()
    private var historyItems = listOf<Pair<String, com.xch1986.lunatv_native.model.PlayRecord>>()
    private var lastBackTime = 0L
    private var loadedOnce = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        store = Store(this)
        if (!store.configured) {
            startActivity(Intent(this, LoginActivity::class.java))
            finish()
            return
        }
        api = LunaApi(store)
        setContentView(R.layout.activity_main)

        rowMovie = findViewById(R.id.row_movie)
        rowTv = findViewById(R.id.row_tv)
        rowHistory = findViewById(R.id.row_history)
        progress = findViewById(R.id.home_progress)
        hint = findViewById(R.id.home_hint)
        historySection = findViewById(R.id.history_section)

        rowMovie.layoutManager = LinearLayoutManager(this, LinearLayoutManager.HORIZONTAL, false)
        rowTv.layoutManager = LinearLayoutManager(this, LinearLayoutManager.HORIZONTAL, false)
        rowHistory.layoutManager = LinearLayoutManager(this, LinearLayoutManager.HORIZONTAL, false)

        setupFocusButtons()
        // 数据加载放在 onResume，避免与首次 onResume 重复请求
    }

    private fun setupFocusButtons() {
        val search = findViewById<Button>(R.id.btn_search)
        val setting = findViewById<Button>(R.id.btn_setting)
        val exit = findViewById<Button>(R.id.btn_exit)
        for (b in listOf(search, setting, exit)) {
            b.isFocusable = true
            b.setOnFocusChangeListener { v, f ->
                val s = if (f) 1.06f else 1f
                v.animate().scaleX(s).scaleY(s).setDuration(140).start()
            }
        }
        search.setOnClickListener { startActivity(Intent(this, SearchActivity::class.java)) }
        setting.setOnClickListener { startActivity(Intent(this, LoginActivity::class.java)) }
        exit.setOnClickListener { finish() }
    }

    private fun load() {
        progress.visibility = View.VISIBLE
        hint.visibility = View.GONE
        scope.launch {
            var ok = 0
            val errs = mutableListOf<String>()
            try {
                val r = api.recommends("movie", 20)
                movieItems = r.list
                rowMovie.adapter = MediaAdapter.fromDouban(movieItems, api) { openByTitle(movieItems[it].title) }
                if (movieItems.isNotEmpty()) ok++
            } catch (e: Exception) { errs += "电影:${e.message}" }

            try {
                val r = api.recommends("tv", 20)
                tvItems = r.list
                rowTv.adapter = MediaAdapter.fromDouban(tvItems, api) { openByTitle(tvItems[it].title) }
                if (tvItems.isNotEmpty()) ok++
            } catch (e: Exception) { errs += "剧集:${e.message}" }

            try {
                val records = api.playRecords()
                historyItems = records.toList().sortedByDescending { it.second.save_time }.take(20)
                if (historyItems.isNotEmpty()) {
                    historySection.visibility = View.VISIBLE
                    val cards = historyItems.map { (key, rec) ->
                        com.xch1986.lunatv_native.ui.MediaCard(
                            rec.title, "看到第${rec.index}集 · ${rec.source_name}", rec.cover,
                            "续播")
                    }
                    rowHistory.adapter = MediaAdapter(cards, api) { i ->
                        val (key, rec) = historyItems[i]
                        val parts = key.split("+", limit = 2)
                        if (parts.size == 2) {
                            PlayerActivity.open(this@MainActivity, api, parts[0], parts[1],
                                rec.title, rec.cover, emptyList(), rec.index, rec.search_title)
                        }
                    }
                } else {
                    historySection.visibility = View.GONE
                }
            } catch (e: Exception) { /* 继续观看失败不影响首页 */ }

            progress.visibility = View.GONE
            if (ok == 0) {
                hint.visibility = View.VISIBLE
                hint.text = "加载失败：${errs.joinToString("; ")}\n\n按菜单键(MENU)重新配置地址"
            }
        }
    }

    /** 豆瓣条目无播放地址：用片名走全源搜索，跳搜索页预填。 */
    private fun openByTitle(title: String) {
        val i = Intent(this, SearchActivity::class.java)
        i.putExtra("query", title)
        startActivity(i)
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        if (keyCode == KeyEvent.KEYCODE_MENU || keyCode == KeyEvent.KEYCODE_SETTINGS) {
            startActivity(Intent(this, LoginActivity::class.java))
            return true
        }
        if (keyCode == KeyEvent.KEYCODE_BACK) {
            val now = System.currentTimeMillis()
            if (now - lastBackTime < 2000) {
                finish()
            } else {
                lastBackTime = now
                Toast.makeText(this, "再按一次返回键退出", Toast.LENGTH_SHORT).show()
            }
            return true
        }
        return super.onKeyDown(keyCode, event)
    }

    override fun onResume() {
        super.onResume()
        // 仅首次加载；从设置页改地址后由 LoginActivity 完成后重新进首页
        if (!loadedOnce) {
            loadedOnce = true
            load()
        }
    }
}
