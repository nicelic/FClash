package com.follow.clash.core

import android.os.ParcelFileDescriptor
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.net.InetSocketAddress
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong

object ConcordCore {
    private const val TAG = "ConcordCore"
    private val jniLoaded = AtomicBoolean(false)
    private val started = AtomicBoolean(false)
    private val totalUp = AtomicLong(0L)
    private val totalDown = AtomicLong(0L)
    private val tunFaultGeneration = AtomicLong(0L)

    @Volatile
    var lastError: String? = null
        private set

    @Volatile
    private var protectCallback: ((Int) -> Boolean)? = null

    @Volatile
    private var resolveUidCallback: ((Int, InetSocketAddress, InetSocketAddress) -> Int)? = null

    @Volatile
    private var resolvePackageCallback: ((Int) -> String)? = null

    @Volatile
    private var tunFaultCallback: ((String) -> Unit)? = null

    private fun ensureLoaded(): Boolean {
        if (jniLoaded.get()) {
            return true
        }
        return try {
            System.loadLibrary("concord_jni")
            jniLoaded.set(true)
            lastError = null
            true
        } catch (error: Throwable) {
            val detail =
                "loadLibrary(concord_jni) failed: ${error::class.java.simpleName}: ${error.message.orEmpty()}"
            lastError = detail
            runCatching { Log.e(TAG, detail, error) }
            false
        }
    }

    @Synchronized
    fun start(): Boolean {
        if (started.get()) {
            return true
        }
        if (!ensureLoaded()) {
            return false
        }
        val ok = nativeStart()
        if (ok) {
            lastError = null
            started.set(true)
        } else {
            val detail = runCatching { nativeLastError() }.getOrNull().orEmpty()
                .ifBlank { "concord_start failed" }
            lastError = detail
            runCatching { Log.e(TAG, detail) }
        }
        return ok
    }

    fun setPlatformHost(
        protect: (Int) -> Boolean,
        resolveUid: (protocol: Int, source: InetSocketAddress, target: InetSocketAddress) -> Int,
        resolvePackage: (uid: Int) -> String,
    ): Boolean {
        if (!start()) {
            return false
        }
        protectCallback = protect
        resolveUidCallback = resolveUid
        resolvePackageCallback = resolvePackage
        return nativeSetPlatformHost(true)
    }

    fun clearPlatformHost() {
        protectCallback = null
        resolveUidCallback = null
        resolvePackageCallback = null
        tunFaultGeneration.incrementAndGet()
        tunFaultCallback = null
        if (started.get()) {
            runCatching { nativeSetPlatformHost(false) }
        }
    }

    fun adoptFd(fd: Int): Long {
        if (fd < 0) {
            return 0L
        }
        if (!start()) {
            runCatching { ParcelFileDescriptor.adoptFd(fd).close() }
            return 0L
        }
        return nativeAdoptFd(fd)
    }

    fun startTun(
        handle: Long,
        mtu: Int,
        ipv6: Boolean,
        congestionController: String?,
        onFault: ((String) -> Unit)? = null,
    ): Boolean {
        if (!started.get() || handle <= 0L) {
            return false
        }
        val generation = tunFaultGeneration.incrementAndGet()
        tunFaultCallback = onFault?.let { callback ->
            { message ->
                if (tunFaultGeneration.get() == generation) {
                    callback(message)
                }
            }
        }
        val normalizedCongestion = when (congestionController) {
            "cubic", "reno", "bbr" -> congestionController
            else -> "cubic"
        }
        val addresses = JSONArray().put("198.18.0.1/30").apply {
            if (ipv6) {
                put("fdfe:dcba:9876::1/126")
            }
        }
        val dns = JSONArray().put("198.18.0.2").apply {
            if (ipv6) {
                put("fdfe:dcba:9876::2")
            }
        }
        val params = JSONObject()
            .put(
                "source",
                JSONObject()
                    .put("kind", "inherited")
                    .put("handle", handle),
            )
            .put("mtu", mtu)
            .put("address", addresses)
            .put("dns", dns)
            .put("congestionController", normalizedCongestion)
        val sent = runCatching {
            nativeSendInternalRpc("tun.start", params.toString())
        }.getOrDefault(false)
        if (!sent) {
            tunFaultGeneration.incrementAndGet()
            tunFaultCallback = null
        }
        return sent
    }

    fun stopTun() {
        tunFaultGeneration.incrementAndGet()
        tunFaultCallback = null
        if (!started.get()) {
            return
        }
        runCatching {
            nativeSendInternalRpc("tun.stop", "{}")
        }
    }

    fun updateDns(dnsServers: List<String>) {
        if (!started.get()) {
            return
        }
        val params = JSONObject()
            .put("dnsServers", JSONArray(dnsServers))
            .put("interfaceChanged", false)
        runCatching {
            nativeSendInternalRpc("network.update", params.toString())
        }
    }

    fun resetNetwork() {
        if (!started.get()) {
            return
        }
        val params = JSONObject().put("interfaceChanged", true)
        runCatching {
            nativeSendInternalRpc("network.update", params.toString())
        }
    }

    fun forceGcIfLoaded() {
        if (!started.get()) {
            return
        }
        runCatching {
            nativeSendInternalRpc("core.releaseMemory", "{}")
        }
    }

    fun getTotalTrafficPair(out: LongArray): Boolean {
        if (!started.get() || out.size < 2) {
            return false
        }
        out[0] = totalUp.get()
        out[1] = totalDown.get()
        return true
    }

    @JvmStatic
    fun onProtect(fd: Int): Boolean = protectCallback?.invoke(fd) ?: false

    @JvmStatic
    fun onResolveUid(protocol: Int, source: String, target: String): Int {
        val resolver = resolveUidCallback ?: return -1
        val src = parseSocketAddress(source) ?: return -1
        val dst = parseSocketAddress(target) ?: return -1
        return resolver(protocol, src, dst)
    }

    @JvmStatic
    fun onResolvePackage(uid: Int): String = resolvePackageCallback?.invoke(uid).orEmpty()

    @JvmStatic
    fun onTrafficTotals(up: Long, down: Long) {
        totalUp.set(up)
        totalDown.set(down)
    }

    @JvmStatic
    fun onTunFault(message: String) {
        tunFaultCallback?.invoke(message)
    }

    private fun parseSocketAddress(raw: String): InetSocketAddress? {
        if (raw.isEmpty()) return null
        val host: String
        val portText: String
        if (raw.startsWith("[")) {
            val end = raw.indexOf(']')
            if (end < 0 || end + 2 >= raw.length || raw[end + 1] != ':') return null
            host = raw.substring(1, end)
            portText = raw.substring(end + 2)
        } else {
            val sep = raw.lastIndexOf(':')
            if (sep <= 0 || sep + 1 >= raw.length) return null
            host = raw.substring(0, sep)
            portText = raw.substring(sep + 1)
        }
        val port = portText.toIntOrNull() ?: return null
        if (port !in 0..65535) return null
        return runCatching { InetSocketAddress(host, port) }.getOrNull()
    }

    @JvmStatic
    private external fun nativeStart(): Boolean

    @JvmStatic
    private external fun nativeLastError(): String

    @JvmStatic
    private external fun nativeSetPlatformHost(enabled: Boolean): Boolean

    @JvmStatic
    private external fun nativeAdoptFd(fd: Int): Long

    @JvmStatic
    private external fun nativeSendInternalRpc(method: String, paramsJson: String): Boolean
}
