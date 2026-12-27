package com.follow.clash.service

import com.follow.clash.service.models.Traffic

class TrafficHistorySnapshot(
    val samples: LongArray,
    val lastTotalUp: Long,
    val lastTotalDown: Long,
    val ageMillis: Long,
)

object TrafficHistory {
    // Coupled to trafficSampleLength in lib/common/constant.dart.
    const val CAPACITY = 30

    private val lock = Any()
    private val upSamples = LongArray(CAPACITY)
    private val downSamples = LongArray(CAPACITY)
    private var head = 0
    private var count = 0
    private var lastTotalUp = -1L
    private var lastTotalDown = -1L
    private var lastTimestampNanos = 0L
    private var hasTotal = false

    fun record(speed: Traffic, total: Traffic, nowNanos: Long = System.nanoTime()) {
        synchronized(lock) {
            if (count < CAPACITY) {
                val index = (head + count) % CAPACITY
                upSamples[index] = speed.up
                downSamples[index] = speed.down
                count++
            } else {
                upSamples[head] = speed.up
                downSamples[head] = speed.down
                head = (head + 1) % CAPACITY
            }
            lastTotalUp = total.up
            lastTotalDown = total.down
            lastTimestampNanos = nowNanos
            hasTotal = true
        }
    }

    fun recordBaselineIfEmpty(total: Traffic, nowNanos: Long = System.nanoTime()) {
        synchronized(lock) {
            if (hasTotal) {
                return
            }
            lastTotalUp = total.up
            lastTotalDown = total.down
            lastTimestampNanos = nowNanos
            hasTotal = true
        }
    }

    fun reset() {
        synchronized(lock) {
            head = 0
            count = 0
            lastTotalUp = -1L
            lastTotalDown = -1L
            lastTimestampNanos = 0L
            hasTotal = false
        }
    }

    fun snapshot(nowNanos: Long = System.nanoTime()): TrafficHistorySnapshot {
        synchronized(lock) {
            val packed = LongArray(count * 2)
            for (i in 0 until count) {
                val index = (head + i) % CAPACITY
                packed[i * 2] = upSamples[index]
                packed[i * 2 + 1] = downSamples[index]
            }
            val ageMillis = if (hasTotal && nowNanos >= lastTimestampNanos) {
                (nowNanos - lastTimestampNanos) / 1_000_000L
            } else {
                -1L
            }
            return TrafficHistorySnapshot(
                samples = packed,
                lastTotalUp = lastTotalUp,
                lastTotalDown = lastTotalDown,
                ageMillis = ageMillis,
            )
        }
    }
}
