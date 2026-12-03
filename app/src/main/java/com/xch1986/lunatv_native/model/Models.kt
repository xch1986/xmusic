package com.xch1986.lunatv_native.model

/** 搜索结果：LunaTV /api/search 的 results[] 元素，episodes 已是 m3u8 直链。 */
data class SearchResult(
    val id: String = "",
    val title: String = "",
    val poster: String = "",
    val episodes: List<String> = emptyList(),
    val episodes_titles: List<String> = emptyList(),
    val source: String = "",
    val source_name: String = "",
    val year: String = "",
    val desc: String? = null,
    val type_name: String? = null
)

/** 豆瓣条目：/api/douban/recommends 或 categories 的 list[] 元素。 */
data class DoubanItem(
    val id: String = "",
    val title: String = "",
    val poster: String = "",
    val rate: String = "",
    val year: String = ""
)

data class DoubanResult(
    val code: Int = 0,
    val message: String = "",
    val list: List<DoubanItem> = emptyList()
)

data class SearchResponse(
    val results: List<SearchResult> = emptyList(),
    val error: String? = null
)

data class PlayRecord(
    val title: String = "",
    val source_name: String = "",
    val cover: String = "",
    val year: String = "",
    val index: Int = 1,
    val total_episodes: Int = 0,
    val play_time: Long = 0,
    val total_time: Long = 0,
    val save_time: Long = 0,
    val search_title: String = ""
)

data class OkResponse(
    val ok: Boolean = false,
    val error: String? = null
)

/** 播放记录 GET 返回 {source+id: PlayRecord}，Gson 解析为 Map。 */
typealias PlayRecordMap = Map<String, PlayRecord>
