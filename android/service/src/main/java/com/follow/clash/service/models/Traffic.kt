package com.follow.clash.service.models

import com.follow.clash.common.GlobalState
import com.follow.clash.core.Core
import com.google.gson.Gson

private val gson = Gson()
private val byteUnits = arrayOf("B", "KB", "MB", "GB", "TB")

data class Traffic(
    val up: Long,
    val down: Long,
)

private val Long.formatBytes: String
    get() {
        var value = toDouble()
        var unit = 0
        while (value >= 1024 && unit < byteUnits.lastIndex) {
            value /= 1024
            unit++
        }
        return if (unit == 0) {
            "${value.toLong()}${byteUnits[unit]}"
        } else {
            "%.1f${byteUnits[unit]}".format(value)
        }
    }

val Traffic.speedText: String
    get() = "${up.formatBytes}/s↑  ${down.formatBytes}/s↓"

val Traffic.totalText: String
    get() = "${up.formatBytes}↑  ${down.formatBytes}↓"

internal fun parseTraffic(raw: String): Traffic? {
    if (raw.isBlank()) return null
    return runCatching {
        gson.fromJson(raw, Traffic::class.java)
    }.onFailure { error ->
        GlobalState.log("Unable to read traffic: $error")
    }.getOrNull()
}

internal class TrafficTextCache(
    private val formatter: (Traffic) -> String,
) {
    private var lastRaw: String? = null
    private var lastText: String = ""

    val currentText: String
        get() = lastText

    fun format(raw: String): String {
        if (raw == lastRaw) {
            return lastText
        }
        val traffic = parseTraffic(raw) ?: return lastText
        val formatted = formatter(traffic)
        lastRaw = raw
        lastText = formatted
        return formatted
    }
}

fun Core.getSpeedTrafficText(onlyStatisticsProxy: Boolean): String =
    parseTraffic(getTraffic(onlyStatisticsProxy))?.speedText.orEmpty()
