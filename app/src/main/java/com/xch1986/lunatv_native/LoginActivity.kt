package com.xch1986.lunatv_native

import android.content.Intent
import android.os.Bundle
import android.view.View
import android.widget.Button
import android.widget.EditText
import android.widget.TextView
import android.widget.Toast
import com.xch1986.lunatv_native.api.LunaApi
import com.xch1986.lunatv_native.api.Store
import kotlinx.coroutines.launch

/** 首次配置：NAS 地址 + 账号密码，登录成功后进首页。 */
class LoginActivity : BaseActivity() {
    private lateinit var store: Store
    private lateinit var api: LunaApi
    private lateinit var urlEdit: EditText
    private lateinit var userEdit: EditText
    private lateinit var passEdit: EditText
    private lateinit var status: TextView
    private lateinit var btn: Button

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_login)

        store = Store(this)
        api = LunaApi(store)
        urlEdit = findViewById(R.id.input_url)
        userEdit = findViewById(R.id.input_user)
        passEdit = findViewById(R.id.input_pass)
        status = findViewById(R.id.login_status)
        btn = findViewById(R.id.btn_login)

        urlEdit.setText(store.baseUrl)
        userEdit.setText(store.username)
        passEdit.setText(store.password)

        FocusUtilAttach(btn)
        btn.setOnClickListener { doLogin() }
    }

    private fun FocusUtilAttach(v: View) {
        v.isFocusable = true
        v.setOnFocusChangeListener { view, f ->
            val s = if (f) 1.05f else 1f
            view.animate().scaleX(s).scaleY(s).setDuration(140).start()
        }
    }

    private fun doLogin() {
        val base = urlEdit.text.toString().trim().trimEnd('/')
        val user = userEdit.text.toString().trim()
        val pass = passEdit.text.toString()
        if (base.isBlank()) {
            Toast.makeText(this, "请填写 NAS 地址", Toast.LENGTH_LONG).show()
            return
        }
        if (!base.startsWith("http://") && !base.startsWith("https://")) {
            Toast.makeText(this, "地址需以 http:// 或 https:// 开头", Toast.LENGTH_LONG).show()
            return
        }
        if (user.isBlank() || pass.isBlank()) {
            Toast.makeText(this, "请填写账号和密码", Toast.LENGTH_LONG).show()
            return
        }

        store.baseUrl = base
        status.text = "正在连接 $base ..."
        btn.isEnabled = false

        scope.launch {
            try {
                api.login(user, pass)
                store.baseUrl = base
                Toast.makeText(this@LoginActivity, "登录成功", Toast.LENGTH_SHORT).show()
                val i = Intent(this@LoginActivity, MainActivity::class.java)
                i.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                startActivity(i)
                finish()
            } catch (e: Exception) {
                status.text = "连接失败：${e.message}\n\n检查：NAS 是否开机 / 地址端口 / 账号密码"
                btn.isEnabled = true
            }
        }
    }
}
