package com.xch1986.lunatv_native

import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.view.KeyEvent
import android.view.View
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.*
import androidx.recyclerview.widget.GridLayoutManager
import androidx.recyclerview.widget.RecyclerView
import com.xch1986.lunatv_native.api.LunaApi
import com.xch1986.lunatv_native.api.Store
import com.xch1986.lunatv_native.model.SearchResult
import com.xch1986.lunatv_native.ui.MediaAdapter
import kotlinx.coroutines.launch

/** 搜索页：从首页点片名进入时预填并自动搜索；也可手动输入。 */
class SearchActivity : BaseActivity() {
    private lateinit var api: LunaApi
    private lateinit var edit: EditText
    private lateinit var btn: Button
    private lateinit var grid: RecyclerView
    private lateinit var progress: ProgressBar
    private lateinit var hint: TextView
    private var results = listOf<SearchResult>()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        api = LunaApi(Store(this))
        setContentView(R.layout.activity_search)

        edit = findViewById(R.id.search_input)
        btn = findViewById(R.id.btn_search_go)
        grid = findViewById(R.id.search_grid)
        progress = findViewById(R.id.search_progress)
        hint = findViewById(R.id.search_hint)

        grid.layoutManager = GridLayoutManager(this, 5)
        for (v in listOf(btn, edit)) {
            v.isFocusable = true
            v.setOnFocusChangeListener { view, f ->
                val s = if (f) 1.04f else 1f
                view.animate().scaleX(s).scaleY(s).setDuration(140).start()
            }
        }

        btn.setOnClickListener { doSearch() }
        edit.setOnEditorActionListener { _, actionId, event ->
            if (actionId == EditorInfo.IME_ACTION_SEARCH ||
                (event?.keyCode == KeyEvent.KEYCODE_ENTER && event.action == KeyEvent.ACTION_DOWN)) {
                doSearch()
                true
            } else false
        }

        val q = intent.getStringExtra("query") ?: ""
        if (q.isNotBlank()) {
            edit.setText(q)
            doSearch()
        }
    }

    private fun doSearch() {
        val q = edit.text.toString().trim()
        if (q.isBlank()) {
            Toast.makeText(this, "请输入片名", Toast.LENGTH_LONG).show()
            return
        }
        progress.visibility = View.VISIBLE
        hint.visibility = View.GONE
        hint.text = ""
        btn.isEnabled = false

        scope.launch {
            try {
                val resp = api.search(q)
                results = resp.results
                if (results.isEmpty()) {
                    hint.visibility = View.VISIBLE
                    hint.text = "未找到「$q」的播放源。\n确认 LunaTV 后台已配置资源站。"
                    grid.adapter = null
                } else {
                    grid.adapter = MediaAdapter.fromSearch(results, api) { open(it) }
                    grid.requestFocus()
                }
            } catch (e: Exception) {
                hint.visibility = View.VISIBLE
                hint.text = "搜索失败：${e.message}"
            } finally {
                progress.visibility = View.GONE
                btn.isEnabled = true
                hideKeyboard()
            }
        }
    }

    /** 打开选集页；搜索结果已含 m3u8 列表，无需再请求详情接口。 */
    private fun open(index: Int) {
        val r = results[index]
        PlayerActivity.open(
            this, api, r.source, r.id, r.title, r.poster,
            r.episodes, 1, r.title
        )
    }

    private fun hideKeyboard() {
        val imm = getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager
        imm.hideSoftInputFromWindow(edit.windowToken, 0)
    }
}
