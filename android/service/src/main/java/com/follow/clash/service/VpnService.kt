package com.follow.clash.service

import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.ProxyInfo
import android.os.Binder
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.ParcelFileDescriptor
import androidx.core.content.getSystemService
import com.follow.clash.common.AccessControlMode
import com.follow.clash.common.GlobalState
import com.follow.clash.common.R as CommonR
import com.follow.clash.core.ConcordCore
import com.follow.clash.core.Core
import com.follow.clash.core.KernelSelector
import com.follow.clash.core.currentPackageCacheGeneration
import com.follow.clash.service.models.CIDR
import com.follow.clash.service.models.VpnOptions
import com.follow.clash.service.models.getIpv4RouteAddress
import com.follow.clash.service.models.getIpv6RouteAddress
import com.follow.clash.service.models.toCIDR
import com.follow.clash.service.models.tunMtu
import com.follow.clash.service.models.tunOptions
import com.follow.clash.service.modules.ServiceModules
import java.net.Inet4Address
import java.net.Inet6Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicLong
import android.net.VpnService as SystemVpnService

class VpnService : SystemVpnService(), ManagedService {
    private val modules = ServiceModules(this)
    private val binder = LocalBinder()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val tunLock = Any()
    private val tunRunGeneration = AtomicLong(0L)
    private var tunRunning = false

    override fun onDestroy() {
        try {
            cleanup()
        } finally {
            super.onDestroy()
        }
    }

    private val connectivity by lazy {
        getSystemService<ConnectivityManager>()
    }
    private val uidPackageNameMap = ConcurrentHashMap<Int, String>()
    private val lastResolveWarnAt = AtomicLong(0L)
    @Volatile
    private var lastPackageCacheGen = 0L
    @Volatile
    private var preferMappedIpv6 = false

    private fun logResolveFailure(message: () -> String) {
        val now = System.currentTimeMillis()
        val last = lastResolveWarnAt.get()
        if (last != 0L && now - last < RESOLVE_WARN_INTERVAL_MS) return
        if (lastResolveWarnAt.compareAndSet(last, now)) {
            GlobalState.log(message())
        }
    }

    private fun queryConnectionOwnerUid(
        manager: ConnectivityManager,
        protocol: Int,
        source: InetSocketAddress,
        target: InetSocketAddress,
    ): Int = runCatching {
        manager.getConnectionOwnerUid(protocol, source, target)
    }.getOrElse { error ->
        logResolveFailure { "getConnectionOwnerUid failed: $error" }
        -1
    }

    private fun toMappedIpv6(address: InetSocketAddress): InetSocketAddress? {
        val raw = (address.address as? Inet4Address)?.address ?: return null
        val mapped = ByteArray(16)
        mapped[10] = 0xff.toByte()
        mapped[11] = 0xff.toByte()
        System.arraycopy(raw, 0, mapped, 12, 4)
        return runCatching {
            InetSocketAddress(Inet6Address.getByAddress(null, mapped, -1), address.port)
        }.getOrNull()
    }

    private fun toIpv4(address: InetSocketAddress): InetSocketAddress? {
        val raw = (address.address as? Inet6Address)?.address ?: return null
        if (raw.size != 16) return null
        for (i in 0..9) {
            if (raw[i] != 0.toByte()) return null
        }
        if (raw[10] != 0xff.toByte() || raw[11] != 0xff.toByte()) return null
        return runCatching {
            InetSocketAddress(InetAddress.getByAddress(raw.copyOfRange(12, 16)), address.port)
        }.getOrNull()
    }

    private fun alternateSocketPair(
        source: InetSocketAddress,
        target: InetSocketAddress,
    ): Pair<InetSocketAddress, InetSocketAddress>? {
        val src = source.address
        val dst = target.address
        if (src is Inet4Address && dst is Inet4Address) {
            val mappedSource = toMappedIpv6(source) ?: return null
            val mappedTarget = toMappedIpv6(target) ?: return null
            return mappedSource to mappedTarget
        }
        if (src is Inet6Address || dst is Inet6Address) {
            val ipv4Source = if (src is Inet4Address) source else toIpv4(source) ?: return null
            val ipv4Target = if (dst is Inet4Address) target else toIpv4(target) ?: return null
            return ipv4Source to ipv4Target
        }
        return null
    }

    private fun resolveUid(
        protocol: Int,
        source: InetSocketAddress,
        target: InetSocketAddress,
    ): Int {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            return -1
        }
        val manager = connectivity ?: return -1
        val isV4Pair = source.address is Inet4Address && target.address is Inet4Address
        if (isV4Pair && preferMappedIpv6) {
            val mappedSource = toMappedIpv6(source)
            val mappedTarget = toMappedIpv6(target)
            if (mappedSource != null && mappedTarget != null) {
                val mappedUid = queryConnectionOwnerUid(
                    manager,
                    protocol,
                    mappedSource,
                    mappedTarget,
                )
                if (mappedUid >= 0) {
                    return mappedUid
                }
            }
            val directUid = queryConnectionOwnerUid(manager, protocol, source, target)
            if (directUid >= 0) {
                preferMappedIpv6 = false
            }
            return directUid
        }
        val uid = queryConnectionOwnerUid(manager, protocol, source, target)
        if (uid >= 0) {
            return uid
        }
        val alternate = alternateSocketPair(source, target) ?: return -1
        val altUid = queryConnectionOwnerUid(manager, protocol, alternate.first, alternate.second)
        if (altUid >= 0 && isV4Pair) {
            preferMappedIpv6 = true
        }
        return altUid
    }

    private fun resolvePackage(uid: Int): String {
        if (uid < 0) return ""
        val gen = currentPackageCacheGeneration()
        if (gen != lastPackageCacheGen) {
            uidPackageNameMap.clear()
            lastPackageCacheGen = gen
        }
        val cached = uidPackageNameMap[uid]
        if (!cached.isNullOrEmpty()) return cached
        val packageName = runCatching {
            packageManager
                .getPackagesForUid(uid)
                ?.firstOrNull()
                ?.takeIf { it.isNotEmpty() }
                .orEmpty()
        }.getOrElse { error ->
            logResolveFailure { "getPackagesForUid($uid) failed: $error" }
            ""
        }
        if (packageName.isEmpty()) return ""
        return uidPackageNameMap.putIfAbsent(uid, packageName) ?: packageName
    }

    private val VpnOptions.tunAddress
        get(): String = buildString {
            append(IPV4_ADDRESS)
            if (ipv6) {
                append(",")
                append(IPV6_ADDRESS)
            }
        }

    private val VpnOptions.tunDns
        get(): String {
            if (dnsHijacking) {
                return NET_ANY
            }
            return buildString {
                append(DNS)
                if (ipv6) {
                    append(",")
                    append(DNS6)
                }
            }
        }

    override fun onLowMemory() {
        if (KernelSelector.isConcord) {
            ConcordCore.forceGcIfLoaded()
        } else {
            Core.forceGcIfLoaded()
        }
        super.onLowMemory()
    }

    override fun onTrimMemory(level: Int) {
        trimCoreMemory(level)
        super.onTrimMemory(level)
    }

    inner class LocalBinder : Binder() {
        val service: VpnService
            get() = this@VpnService
    }

    override fun onBind(intent: Intent): IBinder? =
        if (intent.action == SystemVpnService.SERVICE_INTERFACE) {
            super.onBind(intent)
        } else {
            binder
        }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // Android starts always-on VPN through this callback instead of FlClash's bound-service
        // path. Notify the app layer so it can restore Core and fully initialize the VPN service.
        notifyVpnStartRequested()
        return super.onStartCommand(intent, flags, startId)
    }

    override fun onRevoke() {
        stop()
        notifyVpnRevoked()
    }

    private fun handleStart(options: VpnOptions) {
        val fd = with(Builder()) {
            addAddressAndRoutes(options)
            addDnsServers(options)
            setMtu(options.tunMtu)
            configureAccessControl(options)
            setSession(getString(CommonR.string.app_name))
            setBlocking(false)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                setMetered(false)
            }
            if (options.allowBypass) {
                allowBypass()
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && options.systemProxy) {
                GlobalState.log("Enable VPN HTTP proxy")
                setHttpProxy(
                    ProxyInfo.buildDirectProxy(
                        LOCAL_HOST,
                        options.port,
                        options.bypassDomain,
                    ),
                )
            }
            establish()?.detachFd()
                ?: error("VPN establishment was rejected by the system")
        }
        synchronized(tunLock) {
            val runGen = tunRunGeneration.incrementAndGet()
            tunRunning = true
            try {
                // A Core that fails to take the descriptor leaves the system
                // routes pointing at an interface nothing reads, and it no
                // longer keeps its own sockets out of them: every connection
                // then hangs until it times out. Tear the VPN down instead of
                // reporting a start that only looks successful.
                val accepted = if (KernelSelector.isConcord) {
                    val hostReady = ConcordCore.setPlatformHost(
                        protect = this::protect,
                        resolveUid = this::resolveUid,
                        resolvePackage = this::resolvePackage,
                    )
                    if (!hostReady) {
                        runCatching { ParcelFileDescriptor.adoptFd(fd).close() }
                        false
                    } else {
                        val handle = ConcordCore.adoptFd(fd)
                        if (handle > 0L) {
                            ConcordCore.startTun(
                                handle = handle,
                                mtu = options.tunMtu,
                                ipv6 = options.ipv6,
                                congestionController = options.congestionController,
                                onFault = { message ->
                                    GlobalState.log("Concord TUN fault: $message")
                                    mainHandler.post {
                                        if (synchronized(tunLock) {
                                                tunRunning && tunRunGeneration.get() == runGen
                                            }
                                        ) {
                                            stop()
                                            notifyVpnRevoked()
                                        }
                                    }
                                },
                            )
                        } else {
                            false
                        }
                    }
                } else {
                    Core.startTun(
                        fd = fd,
                        protect = this::protect,
                        resolveUid = this::resolveUid,
                        resolvePackage = this::resolvePackage,
                        stack = options.stack,
                        address = options.tunAddress,
                        dns = options.tunDns,
                        options = options.tunOptions,
                    )
                }
                check(accepted) { "Core rejected the tun file descriptor" }
            } catch (error: Exception) {
                stopTunLocked()
                throw error
            }
        }
    }

    private fun Builder.addAddressAndRoutes(options: VpnOptions) {
        val ipv4Address = IPV4_ADDRESS.toCIDR()
        addAddress(ipv4Address.address, ipv4Address.prefixLength)
        addRoutes(
            routes = options::getIpv4RouteAddress,
            fallbackAddress = NET_ANY,
            routeAll = options.routeAddress.isEmpty(),
        )

        if (options.ipv6) {
            try {
                val ipv6Address = IPV6_ADDRESS.toCIDR()
                addAddress(ipv6Address.address, ipv6Address.prefixLength)
            } catch (_: Exception) {
                GlobalState.log("IPv6 VPN address is not supported")
            }
            addRoutes(
                routes = options::getIpv6RouteAddress,
                fallbackAddress = NET_ANY6,
                routeAll = options.routeAddress.isEmpty(),
            )
        }
    }

    // Flutter lists every family it routes, so a family missing from a
    // non-empty list is one whose routes were all excluded.
    private fun Builder.addRoutes(
        routes: () -> List<CIDR>,
        fallbackAddress: String,
        routeAll: Boolean,
    ) {
        val routeList = runCatching(routes).getOrNull()
        if (routeAll || routeList == null) {
            addRoute(fallbackAddress, 0)
            return
        }
        try {
            routeList.forEach { route ->
                addRoute(route.address, route.prefixLength)
            }
        } catch (_: Exception) {
            addRoute(fallbackAddress, 0)
        }
    }

    private fun Builder.addDnsServers(options: VpnOptions) {
        addDnsServer(DNS)
        if (options.ipv6) {
            addDnsServer(DNS6)
        }
    }

    private fun Builder.configureAccessControl(options: VpnOptions) {
        val accessControl = options.accessControlProps
        if (!accessControl.enable) return
        when (accessControl.mode) {
            AccessControlMode.ACCEPT_SELECTED -> {
                (accessControl.acceptList + packageName).forEach { name ->
                    addApplication(name, ::addAllowedApplication)
                }
            }

            AccessControlMode.REJECT_SELECTED -> {
                (accessControl.rejectList - packageName).forEach { name ->
                    addApplication(name, ::addDisallowedApplication)
                }
            }
        }
    }

    // A selected package that was uninstalled since must not veto the whole tunnel.
    private fun addApplication(name: String, add: (String) -> Unit) {
        try {
            add(name)
        } catch (_: PackageManager.NameNotFoundException) {
            GlobalState.log("Access control skipped an uninstalled package: $name")
        }
    }

    override fun start() {
        if (!KernelSelector.isConcord) {
            Core.ensureMemoryBudget(applicationContext)
        }
        try {
            modules.start()
            handleStart(requireNotNull(ServiceConfig.vpnOptions) { "VPN options are missing" })
        } catch (error: Exception) {
            stop()
            throw error
        }
    }

    override fun stop() {
        try {
            cleanup()
        } finally {
            stopSelf()
        }
    }

    private fun cleanup() {
        try {
            modules.stop()
        } finally {
            stopTun()
        }
    }

    private fun stopTun() = synchronized(tunLock) {
        stopTunLocked()
    }

    private fun stopTunLocked() {
        mainHandler.removeCallbacksAndMessages(null)
        if (tunRunning) {
            if (KernelSelector.isConcord) {
                ConcordCore.stopTun()
                ConcordCore.clearPlatformHost()
            } else {
                Core.stopTun()
            }
            tunRunning = false
        }
        uidPackageNameMap.clear()
        lastPackageCacheGen = currentPackageCacheGeneration()
    }

    companion object {
        // mihomo's own TUN default: 198.18.0.0/15 is benchmarking space no LAN
        // uses, and its fake-ip pool starts at .4, past this /30.
        private const val IPV4_ADDRESS = "198.18.0.1/30"
        private const val IPV6_ADDRESS = "fdfe:dcba:9876::1/126"
        private const val DNS = "198.18.0.2"
        private const val DNS6 = "fdfe:dcba:9876::2"
        private const val NET_ANY = "0.0.0.0"
        private const val NET_ANY6 = "::"
        private const val LOCAL_HOST = "127.0.0.1"
        private const val RESOLVE_WARN_INTERVAL_MS = 30_000L
    }
}
