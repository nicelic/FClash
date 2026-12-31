package com.follow.clash.core

import android.app.ActivityManager
import android.content.Context
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.UnknownHostException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong

@Volatile
internal var coreNativeLoaded = false

private val packageCacheGeneration = AtomicLong(0L)

fun currentPackageCacheGeneration(): Long = packageCacheGeneration.get()

fun invalidatePackageCacheIfLoaded() {
    if (!KernelSelector.isConcord && coreNativeLoaded) {
        Core.invalidatePackageCache()
    } else {
        packageCacheGeneration.incrementAndGet()
    }
}

fun clearEventListenerIfLoaded() {
    if (!KernelSelector.isConcord && coreNativeLoaded) {
        Core.updateEventListener(null)
    }
}

object Core {
    init {
        System.loadLibrary("clash")
        coreNativeLoaded = true
    }

    private val memoryBudgetApplied = AtomicBoolean(false)
    private val nextRequestId = AtomicLong(1L)
    private val quickSetupCallbacks = ConcurrentHashMap<Long, (String?) -> Unit>()
    private val invokeCallbacks = ConcurrentHashMap<Long, (ByteArray?) -> Unit>()

    @Volatile
    private var protectCallback: ((Int) -> Boolean)? = null

    @Volatile
    private var resolveUidCallback: ((Int, InetSocketAddress, InetSocketAddress) -> Int)? = null

    @Volatile
    private var resolvePackageCallback: ((Int) -> String)? = null

    @Volatile
    private var eventListener: ((ByteArray?) -> Unit)? = null

    @JvmStatic
    external fun nativeStartTun(
        fd: Int,
        stack: String,
        address: String,
        dns: String,
        options: String,
    ): Boolean

    @JvmStatic
    external fun nativeStopTun()

    @JvmStatic
    external fun nativeStartListener()

    @JvmStatic
    external fun nativeStopListener()

    @JvmStatic
    external fun nativeSetEventListener()

    @JvmStatic
    external fun nativeClearEventListener()

    @JvmStatic
    external fun nativeForceGC()

    @JvmStatic
    external fun nativeUpdateDns(dns: String)

    @JvmStatic
    external fun nativeResetNetwork()

    @JvmStatic
    external fun nativeInvalidatePackageCache()

    @JvmStatic
    external fun nativeSetMemoryBudget(limitBytes: Long)

    @JvmStatic
    external fun nativeGetTotalTraffic(out: LongArray): Boolean

    @JvmStatic
    external fun nativeGetTraffic(out: LongArray): Boolean

    @JvmStatic
    external fun nativeGetTrafficJson(): String

    @JvmStatic
    external fun nativeGetTotalTrafficJson(): String

    @JvmStatic
    external fun nativeQuickSetup(
        requestId: Long,
        initParams: String,
        setupParams: String,
    )

    @JvmStatic
    external fun nativeInvokeMethodBytes(
        requestId: Long,
        data: ByteArray,
    )

    @JvmStatic
    fun onProtect(fd: Int): Boolean = protectCallback?.invoke(fd) ?: false

    @JvmStatic
    fun onResolveUidRaw(
        protocol: Int,
        srcHi: Long,
        srcLo: Long,
        srcLen: Int,
        srcPort: Int,
        dstHi: Long,
        dstLo: Long,
        dstLen: Int,
        dstPort: Int,
    ): Int {
        val resolver = resolveUidCallback ?: return -1
        val src = buildInetSocketAddress(srcHi, srcLo, srcLen, srcPort) ?: return -1
        val dst = buildInetSocketAddress(dstHi, dstLo, dstLen, dstPort) ?: return -1
        return resolver(protocol, src, dst)
    }

    @JvmStatic
    fun onResolvePackage(uid: Int): String = resolvePackageCallback?.invoke(uid).orEmpty()

    @JvmStatic
    fun onQuickSetupResult(requestId: Long, result: ByteArray?) {
        quickSetupCallbacks.remove(requestId)?.invoke(result?.decodeToString().orEmpty())
    }

    @JvmStatic
    fun onInvokeResult(requestId: Long, result: ByteArray?) {
        invokeCallbacks.remove(requestId)?.invoke(result)
    }

    @JvmStatic
    fun onEvent(data: ByteArray?) {
        eventListener?.invoke(data)
    }

    private fun buildInetSocketAddress(
        hi: Long,
        lo: Long,
        len: Int,
        port: Int,
    ): InetSocketAddress? {
        if (port !in 0..65535) {
            return null
        }
        val bytes = when (len) {
            4 -> ByteArray(4) { i -> ((lo ushr ((3 - i) * 8)) and 0xffL).toByte() }
            16 -> ByteArray(16) { i ->
                val word = if (i < 8) hi else lo
                val shift = (7 - (i and 7)) * 8
                ((word ushr shift) and 0xffL).toByte()
            }
            else -> return null
        }
        return try {
            InetSocketAddress(InetAddress.getByAddress(bytes), port)
        } catch (_: UnknownHostException) {
            null
        }
    }

    fun forceGC() = nativeForceGC()

    fun forceGcIfLoaded() {
        if (coreNativeLoaded) {
            nativeForceGC()
        }
    }

    fun updateDNS(dns: String) = nativeUpdateDns(dns)

    fun resetNetwork() = nativeResetNetwork()

    fun invalidatePackageCache() {
        packageCacheGeneration.incrementAndGet()
        nativeInvalidatePackageCache()
    }

    fun setMemoryBudget(limitBytes: Long) = nativeSetMemoryBudget(limitBytes)

    fun ensureMemoryBudget(context: Context) {
        if (!memoryBudgetApplied.compareAndSet(false, true)) {
            return
        }
        val manager = context.getSystemService(ActivityManager::class.java) ?: return
        val memInfo = ActivityManager.MemoryInfo()
        manager.getMemoryInfo(memInfo)
        val budgetBytes = if (memInfo.totalMem > 0L) {
            if (manager.isLowRamDevice) {
                (memInfo.totalMem / 16L).coerceIn(64L * 1024L * 1024L, 128L * 1024L * 1024L)
            } else {
                (memInfo.totalMem / 12L).coerceIn(96L * 1024L * 1024L, 512L * 1024L * 1024L)
            }
        } else {
            (manager.memoryClass.toLong() * 1024L * 1024L / 2L)
                .coerceIn(64L * 1024L * 1024L, 256L * 1024L * 1024L)
        }
        runCatching { setMemoryBudget(budgetBytes) }
    }

    fun startTun(
        fd: Int,
        protect: (Int) -> Boolean,
        resolveUid: (protocol: Int, source: InetSocketAddress, target: InetSocketAddress) -> Int,
        resolvePackage: (uid: Int) -> String,
        stack: String,
        address: String,
        dns: String,
        options: String,
    ): Boolean {
        protectCallback = protect
        resolveUidCallback = resolveUid
        resolvePackageCallback = resolvePackage
        val started = nativeStartTun(fd, stack, address, dns, options)
        if (!started) {
            protectCallback = null
            resolveUidCallback = null
            resolvePackageCallback = null
        }
        return started
    }

    fun invokeMethod(
        data: String,
        cb: (result: ByteArray?) -> Unit,
    ) {
        invokeMethodBytes(data.encodeToByteArray(), cb)
    }

    fun invokeMethodBytes(
        data: ByteArray,
        cb: (result: ByteArray?) -> Unit,
    ) {
        val id = nextRequestId.getAndIncrement()
        invokeCallbacks[id] = cb
        nativeInvokeMethodBytes(id, data)
    }

    fun updateEventListener(
        callback: ((result: ByteArray?) -> Unit)?,
    ) {
        eventListener = callback
        if (callback == null) {
            nativeClearEventListener()
        } else {
            nativeSetEventListener()
        }
    }

    fun quickSetup(
        initParamsString: String,
        setupParamsString: String,
        callback: (result: String?) -> Unit,
    ) {
        val id = nextRequestId.getAndIncrement()
        quickSetupCallbacks[id] = callback
        nativeQuickSetup(id, initParamsString, setupParamsString)
    }

    fun stopTun() {
        try {
            nativeStopTun()
        } finally {
            protectCallback = null
            resolveUidCallback = null
            resolvePackageCallback = null
        }
    }

    fun startListener() = nativeStartListener()

    fun stopListener() = nativeStopListener()

    fun getTraffic(): String = nativeGetTrafficJson()

    fun getTotalTraffic(): String = nativeGetTotalTrafficJson()

    fun getTotalTrafficPair(out: LongArray): Boolean {
        if (out.size < 2) return false
        return nativeGetTotalTraffic(out)
    }

    fun getTrafficPair(out: LongArray): Boolean {
        if (out.size < 2) return false
        return nativeGetTraffic(out)
    }
}
