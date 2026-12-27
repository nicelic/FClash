package com.follow.clash.common

import org.json.JSONArray
import org.json.JSONObject

fun parseJsonObjectOrNull(raw: String?): JSONObject? {
    if (raw.isNullOrBlank()) return null
    val trimmed = raw.trim()
    if (trimmed == "null") return null
    return JSONObject(trimmed)
}

fun JSONObject.stringOrNull(key: String): String? =
    if (!has(key) || isNull(key)) null else opt(key) as? String

fun JSONObject.stringOrDefault(key: String, default: String): String =
    stringOrNull(key) ?: default

fun JSONObject.boolOrDefault(key: String, default: Boolean): Boolean =
    if (!has(key) || isNull(key)) default else opt(key) as? Boolean ?: default

fun JSONObject.intOrDefault(key: String, default: Int): Int =
    when (val value = if (!has(key) || isNull(key)) null else opt(key)) {
        is Number -> value.toInt()
        else -> default
    }

fun JSONObject.longOrDefault(key: String, default: Long): Long =
    when (val value = if (!has(key) || isNull(key)) null else opt(key)) {
        is Number -> value.toLong()
        else -> default
    }

fun JSONObject.stringList(key: String): List<String> {
    val array = optJSONArray(key) ?: return emptyList()
    return buildList(array.length()) {
        for (index in 0 until array.length()) {
            val value = array.opt(index)
            if (value is String) {
                add(value)
            }
        }
    }
}

fun JSONObject.toStringMap(): Map<String, String> = buildMap {
    val iterator = keys()
    while (iterator.hasNext()) {
        val key = iterator.next()
        val value = opt(key)
        if (value is String) {
            put(key, value)
        }
    }
}

fun Iterable<String>.toJsonArray(): JSONArray = JSONArray().apply {
    for (item in this@toJsonArray) {
        put(item)
    }
}

fun Iterable<String>.toJsonArrayString(): String = toJsonArray().toString()
