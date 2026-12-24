package com.engage.ads.core

import com.engage.ads.AdFormat
import com.engage.ads.ContentMetadata
import com.engage.ads.ContentSource
import org.json.JSONArray
import org.json.JSONObject

private fun String?.clean() = this?.trim()?.takeIf { it.isNotEmpty() }

private fun ContentMetadata.categoryIds() =
    (listOfNotNull(category) + categories).mapNotNull { it.clean() }.distinct()

private fun ContentSource.toObject() = JSONObject()
    .put("id", id.clean()).put("name", name.clean()).put("domain", domain.clean())
    .takeIf { it.length() > 0 }

internal fun ContentMetadata.openRtbContent(): JSONObject? {
    val result = JSONObject()
        .put("id", id.clean()).put("title", title.clean()).put("url", url.clean())
        .put("series", series.clean()).put("season", season.clean()).put("genre", genre.clean())
        .put("episode", episode?.takeIf { it >= 0 }).put("len", lengthSeconds?.takeIf { it >= 0 })
        .put("artist", artist.clean()).put("album", album.clean()).put("contentrating", contentRating.clean())
        .put("context", context?.takeIf { it > 0 }).put("prodq", productionQuality?.takeIf { it >= 0 })
        .put("channel", channel?.toObject()).put("network", network?.toObject()).put("producer", producer?.toObject())
    liveStream?.let { result.put("livestream", if (it) 1 else 0) }
    realTime?.let { result.put("realtime", if (it) 1 else 0) }
    firstBroadcast?.let { result.put("firstbroadcast", if (it) 1 else 0) }
    language.clean()?.let {
        when {
            it.matches(Regex("[a-zA-Z]{2}")) -> result.put("language", it.lowercase())
            it.matches(Regex("[a-zA-Z]{2,8}(-[a-zA-Z0-9]{1,8})*")) -> result.put("langb", it)
        }
    }
    val ids = categoryIds()
    if (ids.isNotEmpty()) {
        result.put("cat", JSONArray(ids))
        categoryTaxonomy?.takeIf { it > 0 }?.let { result.put("cattax", it) }
    }
    keywords.mapNotNull { it.clean() }.joinToString(",").clean()?.let { result.put("keywords", it) }
    return result.takeIf { it.length() > 0 }
}

internal fun ContentMetadata?.vastContentMacros(format: AdFormat?): Map<String, String?> {
    val stream = this?.takeIf { format == AdFormat.INSTREAM }
    val registry = stream?.idRegistry.clean()
    val id = stream?.id.clean()
    return mapOf(
        "[CONTENTID]" to if (registry != null && id != null) "$registry $id" else null,
        "[CONTENTURI]" to stream?.url.clean(),
        "[CONTENTCAT]" to this?.takeIf { it.categoryTaxonomy in setOf(2, 5, 6) }
            ?.categoryIds()?.joinToString(",").clean(),
    )
}
