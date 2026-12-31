package com.follow.clash.service

import android.app.Service
import android.content.ComponentCallbacks2
import android.os.Build
import android.os.SystemClock
import com.follow.clash.common.BroadcastAction
import com.follow.clash.common.GlobalState
import com.follow.clash.common.sendBroadcast
import com.follow.clash.core.ConcordCore
import com.follow.clash.core.Core
import com.follow.clash.core.KernelSelector
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicLong

private const val TRIM_GC_MIN_INTERVAL_MS = 30_000L
private const val SEVERE_TRIM_GC_MIN_INTERVAL_MS = 5_000L
private val lastTrimGcAtMs = AtomicLong(0L)
private val trimGcExecutor by lazy {
    Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "fclash-trim-gc").apply { isDaemon = true }
    }
}

interface ManagedService {
    fun start()

    fun stop()
}

internal fun Service.notifyVpnStartRequested() {
    GlobalState.log("VPN start requested")
    BroadcastAction.VPN_START_REQUESTED.sendBroadcast()
}

internal fun Service.notifyVpnRevoked() {
    GlobalState.log("VPN permission revoked")
    BroadcastAction.VPN_REVOKED.sendBroadcast()
}

@Suppress("DEPRECATION")
internal fun trimCoreMemory(level: Int) {
    val severe = level == ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW ||
        level == ComponentCallbacks2.TRIM_MEMORY_RUNNING_CRITICAL
    val backgroundFallback = Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE &&
        (level == ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN ||
            level >= ComponentCallbacks2.TRIM_MEMORY_BACKGROUND)
    if (!severe && !backgroundFallback) {
        return
    }
    val minInterval = if (severe) SEVERE_TRIM_GC_MIN_INTERVAL_MS else TRIM_GC_MIN_INTERVAL_MS
    val now = SystemClock.elapsedRealtime()
    val last = lastTrimGcAtMs.get()
    if (last != 0L && now - last < minInterval) {
        return
    }
    if (!lastTrimGcAtMs.compareAndSet(last, now)) {
        return
    }
    trimGcExecutor.execute {
        runCatching {
            if (KernelSelector.isConcord) {
                ConcordCore.forceGcIfLoaded()
            } else {
                Core.forceGcIfLoaded()
            }
        }
    }
}
