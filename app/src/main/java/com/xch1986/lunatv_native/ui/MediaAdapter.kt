package com.xch1986.lunatv_native.ui

import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import android.widget.ImageView
import android.widget.TextView
import androidx.recyclerview.widget.RecyclerView
import com.bumptech.glide.Glide
import com.xch1986.lunatv_native.R
import com.xch1986.lunatv_native.api.LunaApi
import com.xch1986.lunatv_native.model.DoubanItem
import com.xch1986.lunatv_native.model.SearchResult

/** 统一的海报卡片：首页豆瓣推荐与搜索结果共用。 */
data class MediaCard(
    val title: String,
    val sub: String,
    val poster: String,
    val badge: String = ""
)

class MediaAdapter(
    private val cards: List<MediaCard>,
    private val api: LunaApi,
    private val onClick: (Int) -> Unit
) : RecyclerView.Adapter<MediaAdapter.VH>() {

    class VH(v: View) : RecyclerView.ViewHolder(v) {
        val poster: ImageView = v.findViewById(R.id.card_poster)
        val title: TextView = v.findViewById(R.id.card_title)
        val sub: TextView = v.findViewById(R.id.card_sub)
        val badge: TextView = v.findViewById(R.id.card_badge)
    }

    override fun onCreateViewHolder(parent: ViewGroup, viewType: Int): VH {
        val v = LayoutInflater.from(parent.context).inflate(R.layout.item_media, parent, false)
        return VH(v)
    }

    override fun onBindViewHolder(holder: VH, position: Int) {
        val c = cards[position]
        holder.title.text = c.title
        holder.sub.text = c.sub
        holder.badge.text = c.badge
        holder.badge.visibility = if (c.badge.isBlank()) View.GONE else View.VISIBLE

        val full = api.posterUrl(c.poster)
        if (full.isBlank()) {
            holder.poster.setImageResource(R.drawable.ic_placeholder)
        } else {
            Glide.with(holder.poster.context)
                .load(full)
                .placeholder(R.drawable.ic_placeholder)
                .error(R.drawable.ic_placeholder)
                .centerCrop()
                .into(holder.poster)
        }

        FocusUtil.attach(holder.itemView)
        holder.itemView.setOnClickListener { onClick(position) }
    }

    override fun getItemCount() = cards.size

    companion object {
        fun fromDouban(items: List<DoubanItem>, api: LunaApi, onItem: (Int) -> Unit) =
            MediaAdapter(items.map {
                MediaCard(it.title, "${it.year}  ${it.rate}".trim(), it.poster)
            }, api, onItem)

        fun fromSearch(items: List<SearchResult>, api: LunaApi, onItem: (Int) -> Unit) =
            MediaAdapter(items.map {
                MediaCard(it.title, "${it.year}  ${it.source_name}".trim(), it.poster,
                    "${it.episodes.size}集")
            }, api, onItem)
    }
}
