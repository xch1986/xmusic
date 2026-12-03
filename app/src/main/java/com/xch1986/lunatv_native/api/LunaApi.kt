package com.xch1986.lunatv_native.api

import android.content.Context
import android.content.SharedPreferences
import com.google.gson.Gson
import com.google.gson.reflect.TypeToken
import com.xch1986.lunatv_native.model.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.*
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.IOException
import java.net.URLEncoder
import java.util.concurrent.TimeUnit

/** 配置与会话持久化。cookie 与账号都存本地，换网段只需改地址。 */
class Store(ctx: Context) {
    private val sp: SharedPreferences = ctx.getSharedPreferences("lunatv_native", Context.MODE_PRIVATE)

    var baseUrl: String
        get() = sp.getString("base_url", "") ?: ""
        set(v) = sp.edit().putString("base_url", v.trimEnd('/')).apply()

    var username: String
        get() = sp.getString("username", "") ?: ""
        set(v) = sp.edit().putString("username", v).apply()

    var password: String
        get() = sp.getString("password", "") ?: ""
        set(v) = sp.edit().putString("password", v).apply()

    var authCookie: String
        get() = sp.getString("auth_cookie", "") ?: ""
        set(v) = sp.edit().putString("auth_cookie", v).apply()

    val configured: Boolean get() = baseUrl.isNotBlank()

    fun clear() = sp.edit().clear().apply()
}

class ApiException(message: String) : IOException(message)

/**
 * LunaTV 直连客户端。
 * 认证：POST /api/login 取 Set-Cookie: auth=...，后续请求手动带 Cookie 头。
 * 不用 OkHttp CookieJar 是因为 auth 值含 URL 编码 JSON，自己持有更可控、可持久化。
 */
class LunaApi(private val store: Store) {
    private val gson = Gson()
    private val client = OkHttpClient.Builder()
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(20, TimeUnit.SECONDS)
        .writeTimeout(15, TimeUnit.SECONDS)
        .followRedirects(true)
        .build()

    private val jsonMedia = "application/json; charset=utf-8".toMediaType()

    private fun url(path: String): String = store.baseUrl.trimEnd('/') + path

    private fun enc(s: String): String = URLEncoder.encode(s, "UTF-8")

    private fun newRequest(path: String, auth: Boolean = true): Request.Builder {
        val b = Request.Builder().url(url(path))
        if (auth && store.authCookie.isNotBlank()) {
            b.header("Cookie", "auth=${store.authCookie}")
        }
        return b
    }

    private fun exec(req: Request): String = client.newCall(req).execute().use { resp ->
        val body = resp.body?.string().orEmpty()
        if (!resp.isSuccessful) {
            throw ApiException("HTTP ${resp.code}: ${body.take(160)}")
        }
        body
    }

    /** 登录，成功则把 auth cookie 值存本地。 */
    suspend fun login(username: String, password: String) = withContext(Dispatchers.IO) {
        val body = gson.toJson(mapOf("username" to username, "password" to password))
            .toRequestBody(jsonMedia)
        val req = Request.Builder().url(url("/api/login"))
            .post(body).build()
        client.newCall(req).execute().use { resp ->
            val text = resp.body?.string().orEmpty()
            val result = try {
                gson.fromJson(text, OkResponse::class.java)
            } catch (e: Exception) {
                throw ApiException("登录响应解析失败: ${text.take(120)}")
            }
            if (!resp.isSuccessful || result?.ok != true) {
                throw ApiException(result?.error ?: "登录失败 HTTP ${resp.code}")
            }
            // 从所有 Set-Cookie 中找 auth
            val cookie = resp.headers("Set-Cookie").firstOrNull { it.trimStart().startsWith("auth=") }
                ?.substringAfter("auth=")?.substringBefore(";")
            if (cookie.isNullOrBlank()) {
                // localstorage 且未设密码时服务端不种 cookie，也视为可访问
                store.authCookie = ""
            } else {
                store.authCookie = cookie
            }
            store.username = username
            store.password = password
            true
        }
    }

    /** 豆瓣推荐。kind=movie/tv。 */
    suspend fun recommends(kind: String, limit: Int = 20) = withContext(Dispatchers.IO) {
        val text = exec(newRequest("/api/douban/recommends?kind=$kind&limit=$limit").build())
        gson.fromJson(text, DoubanResult::class.java) ?: DoubanResult()
    }

    /** 全源搜索，results 自带 m3u8 地址。 */
    suspend fun search(query: String) = withContext(Dispatchers.IO) {
        val text = exec(newRequest("/api/search?q=${enc(query)}").build())
        gson.fromJson(text, SearchResponse::class.java) ?: SearchResponse()
    }

    /** 播放记录（用于首页"继续观看"）。 */
    suspend fun playRecords(): Map<String, PlayRecord> = withContext(Dispatchers.IO) {
        val text = exec(newRequest("/api/playrecords").build())
        val type = object : TypeToken<Map<String, PlayRecord>>() {}.type
        gson.fromJson<Map<String, PlayRecord>>(text, type) ?: emptyMap()
    }

    /** 上报播放进度。key = source+id。 */
    suspend fun savePlayRecord(key: String, record: PlayRecord) = withContext(Dispatchers.IO) {
        val body = gson.toJson(mapOf("key" to key, "record" to record)).toRequestBody(jsonMedia)
        exec(newRequest("/api/playrecords").post(body).build())
        Unit
    }

    /** 海报代理地址（无需鉴权），豆瓣图片走服务器中转避免直连失败。 */
    fun posterUrl(imageUrl: String): String {
        if (imageUrl.isBlank()) return ""
        return url("/api/image-proxy?url=${enc(imageUrl)}")
    }

    /** m3u8 直链。资源站 m3u8 多为公网直链，原生播放器直连即可。 */
    fun streamUrl(m3u8: String): String = m3u8
}
