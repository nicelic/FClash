package com.follow.clash.core

import com.follow.clash.core.mobile.Mobile
import com.follow.clash.core.mobile.ResultHandler
import com.follow.clash.core.mobile.TunHandler
import java.net.InetAddress
import java.net.InetSocketAddress

object Core {
    fun forceGC() = Mobile.forceGC()

    fun updateDNS(
        dns: String,
    ) = Mobile.updateDns(dns)

    fun resetNetwork() = Mobile.resetNetwork()

    private fun parseInetSocketAddress(address: String): InetSocketAddress {
        val trimmed = address.trim()
        val host: String
        val portText: String
        if (trimmed.startsWith('[')) {
            val closeBracket = trimmed.indexOf(']')
            require(
                closeBracket > 1 &&
                    closeBracket + 1 < trimmed.length &&
                    trimmed[closeBracket + 1] == ':',
            ) { "Invalid address: $address" }
            host = trimmed.substring(1, closeBracket)
            portText = trimmed.substring(closeBracket + 2)
        } else {
            val colon = trimmed.lastIndexOf(':')
            require(colon > 0 && colon + 1 < trimmed.length) {
                "Invalid address: $address"
            }
            host = trimmed.substring(0, colon)
            portText = trimmed.substring(colon + 1)
        }
        val port = requireNotNull(portText.toIntOrNull()) { "Invalid port in address: $address" }
        require(port in 0..65535) { "Port out of range in address: $address" }
        val cleanHost = host.substringBefore('%')
        require(cleanHost.isNotEmpty()) { "Missing host in address: $address" }
        return InetSocketAddress(InetAddress.getByName(cleanHost), port)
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
        return Mobile.startTun(
            fd,
            object : TunHandler {
                override fun protect(fd: Int): Boolean = protect(fd)

                override fun resolveUid(
                    protocol: Int,
                    source: String,
                    target: String,
                ): Int {
                    return resolveUid(
                        protocol,
                        parseInetSocketAddress(source),
                        parseInetSocketAddress(target),
                    )
                }

                override fun resolvePackage(uid: Int): String = resolvePackage(uid)
            },
            stack,
            address,
            dns,
            options,
        )
    }

    fun invokeMethod(
        data: String,
        cb: (result: ByteArray?) -> Unit,
    ) {
        Mobile.invokeMethod(data, ResultHandler { result -> cb(result) })
    }

    fun invokeMethodBytes(
        data: ByteArray,
        cb: (result: ByteArray?) -> Unit,
    ) {
        Mobile.invokeMethodBytes(data, ResultHandler { result -> cb(result) })
    }

    fun updateEventListener(
        callback: ((result: ByteArray?) -> Unit)?,
    ) {
        Mobile.setEventListener(
            callback?.let { ResultHandler { result -> it(result) } },
        )
    }

    fun quickSetup(
        initParamsString: String,
        setupParamsString: String,
        callback: (result: String?) -> Unit,
    ) {
        Mobile.quickSetup(
            initParamsString,
            setupParamsString,
            ResultHandler { result -> callback(result?.decodeToString()) },
        )
    }

    fun stopTun() = Mobile.stopTun()

    fun startListener() = Mobile.startListener()

    fun stopListener() = Mobile.stopListener()

    fun getTraffic(): String = Mobile.getTraffic()

    fun getTotalTraffic(): String = Mobile.getTotalTraffic()

    fun getTotalTrafficPair(out: LongArray): Boolean {
        val raw = Mobile.getTotalTrafficPacked() ?: return false
        if (raw.size < 16 || out.size < 2) return false
        out[0] = readLittleEndianLong(raw, 0)
        out[1] = readLittleEndianLong(raw, 8)
        return true
    }

    fun invalidatePackageCache() = Mobile.invalidatePackageCache()

    fun setMemoryBudget(limitBytes: Long) = Mobile.setMemoryBudget(limitBytes)

    private fun readLittleEndianLong(bytes: ByteArray, offset: Int): Long {
        var value = 0L
        for (i in 0 until 8) {
            value = value or ((bytes[offset + i].toLong() and 0xffL) shl (i * 8))
        }
        return value
    }
}
