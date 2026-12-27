package com.follow.clash.service.models

import com.follow.clash.common.GlobalState
import com.follow.clash.common.longOrDefault
import com.follow.clash.common.parseJsonObjectOrNull
import com.follow.clash.core.Core
import kotlin.math.roundToLong

private const val BYTES_PER_KB = 1024L
private const val BYTES_PER_MB = BYTES_PER_KB * 1024L
private const val BYTES_PER_GB = BYTES_PER_MB * 1024L
private const val KB_SCALE = 100L
private const val LARGE_UNIT_SCALE = 1000L

data class Traffic(
    val up: Long,
    val down: Long,
)

private fun formatScaled(whole: Long, frac: Long, decimals: Int, unit: String): String =
    "$whole.${frac.toString().padStart(decimals, '0')}$unit"

private fun formatBinaryAmount(bytes: Long, allowGb: Boolean, suffix: String): String {
    if (bytes <= 0L) {
        return "0.00KB$suffix"
    }
    if (bytes < BYTES_PER_MB) {
        var whole = bytes / BYTES_PER_KB
        val rem = bytes % BYTES_PER_KB
        var frac = (rem * KB_SCALE + BYTES_PER_KB / 2L) / BYTES_PER_KB
        if (frac == KB_SCALE) {
            whole++
            frac = 0L
        }
        if (whole == 0L && frac == 0L) {
            return "<0.01KB$suffix"
        }
        if (whole < 1024L) {
            return formatScaled(whole, frac, 2, "KB$suffix")
        }
    }
    var mbWhole = bytes / BYTES_PER_MB
    val mbRem = bytes % BYTES_PER_MB
    var mbFrac = (mbRem * LARGE_UNIT_SCALE + BYTES_PER_MB / 2L) / BYTES_PER_MB
    if (mbFrac == LARGE_UNIT_SCALE) {
        mbWhole++
        mbFrac = 0L
    }
    if (!allowGb || mbWhole < 1024L) {
        return formatScaled(mbWhole, mbFrac, 3, "MB$suffix")
    }
    var gbWhole = bytes / BYTES_PER_GB
    val gbRem = bytes % BYTES_PER_GB
    var gbFrac = (gbRem * LARGE_UNIT_SCALE + BYTES_PER_GB / 2L) / BYTES_PER_GB
    if (gbFrac == LARGE_UNIT_SCALE) {
        gbWhole++
        gbFrac = 0L
    }
    return formatScaled(gbWhole, gbFrac, 3, "GB$suffix")
}

val Traffic.speedText: String
    get() = "${formatBinaryAmount(up, allowGb = false, suffix = "/s")}↑  ${formatBinaryAmount(down, allowGb = false, suffix = "/s")}↓"

val Traffic.totalText: String
    get() = "${formatBinaryAmount(up, allowGb = true, suffix = "")}↑  ${formatBinaryAmount(down, allowGb = true, suffix = "")}↓"

internal class TrafficSpeedTracker(
    private val nowNanos: () -> Long = System::nanoTime,
) {
    private var lastTotal: Traffic? = null
    private var lastTimestampNanos: Long? = null

    fun reset() {
        lastTotal = null
        lastTimestampNanos = null
    }

    fun sample(total: Traffic): Traffic? {
        val now = nowNanos()
        val prev = lastTotal
        val prevAt = lastTimestampNanos
        if (prev == null || prevAt == null) {
            lastTotal = total
            lastTimestampNanos = now
            return null
        }
        val elapsedNanos = now - prevAt
        if (total.up < prev.up ||
            total.down < prev.down ||
            elapsedNanos < 0L ||
            elapsedNanos > MAX_SAMPLE_GAP_NANOS
        ) {
            lastTotal = total
            lastTimestampNanos = now
            return Traffic(0L, 0L)
        }
        if (elapsedNanos < MIN_SAMPLE_GAP_NANOS) {
            return null
        }
        val upSpeed = ((total.up - prev.up).toDouble() * NANOS_PER_SECOND / elapsedNanos.toDouble())
            .roundToLong()
            .coerceAtLeast(0L)
        val downSpeed = ((total.down - prev.down).toDouble() * NANOS_PER_SECOND / elapsedNanos.toDouble())
            .roundToLong()
            .coerceAtLeast(0L)
        lastTotal = total
        lastTimestampNanos = now
        return Traffic(upSpeed, downSpeed)
    }

    companion object {
        const val MIN_SAMPLE_GAP_NANOS = 250_000_000L
        const val MAX_SAMPLE_GAP_NANOS = 10_000_000_000L
        private const val NANOS_PER_SECOND = 1_000_000_000.0
    }
}

internal fun parseTraffic(raw: String): Traffic? {
    if (raw.isBlank()) return null
    return runCatching {
        val obj = parseJsonObjectOrNull(raw) ?: return null
        Traffic(
            up = obj.longOrDefault("up", 0L),
            down = obj.longOrDefault("down", 0L),
        )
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

fun Core.getSpeedTrafficText(): String =
    parseTraffic(getTraffic())?.speedText.orEmpty()
