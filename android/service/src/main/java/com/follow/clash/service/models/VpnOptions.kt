package com.follow.clash.service.models

import com.follow.clash.common.AccessControlMode
import com.follow.clash.common.boolOrDefault
import com.follow.clash.common.intOrDefault
import com.follow.clash.common.stringList
import com.follow.clash.common.stringOrDefault
import com.follow.clash.common.stringOrNull
import com.follow.clash.common.toJsonArray
import org.json.JSONObject
import java.net.Inet4Address
import java.net.Inet6Address
import java.net.InetAddress

data class AccessControlProps(
    val enable: Boolean,
    val mode: AccessControlMode,
    val acceptList: List<String>,
    val rejectList: List<String>,
) {
    companion object {
        fun fromJson(obj: JSONObject): AccessControlProps? {
            val mode = AccessControlMode.fromWireValue(obj.stringOrNull("mode")) ?: return null
            return AccessControlProps(
                enable = obj.boolOrDefault("enable", false),
                mode = mode,
                acceptList = obj.stringList("acceptList"),
                rejectList = obj.stringList("rejectList"),
            )
        }
    }
}

data class VpnOptions(
    val enable: Boolean,
    val port: Int,
    val ipv6: Boolean,
    val dnsHijacking: Boolean,
    val accessControlProps: AccessControlProps,
    val allowBypass: Boolean,
    val systemProxy: Boolean,
    val bypassDomain: List<String>,
    val stack: String,
    val routeAddress: List<String>,
    val disableIcmpForwarding: Boolean = false,
    val autoRoute: Boolean = false,
    val strictRoute: Boolean = false,
    val autoDetectInterface: Boolean = false,
    val interfaceName: String = "",
    val dnsHijack: List<String> = emptyList(),
    val dnsMode: String = "hijack",
    val mtu: Int = 0,
    val congestionController: String? = null,
) {
    companion object {
        fun fromJson(obj: JSONObject): VpnOptions? {
            val accessControlObj = obj.optJSONObject("accessControlProps") ?: return null
            val accessControlProps = AccessControlProps.fromJson(accessControlObj) ?: return null
            return VpnOptions(
                enable = obj.boolOrDefault("enable", false),
                port = obj.intOrDefault("port", 0),
                ipv6 = obj.boolOrDefault("ipv6", false),
                dnsHijacking = obj.boolOrDefault("dnsHijacking", false),
                accessControlProps = accessControlProps,
                allowBypass = obj.boolOrDefault("allowBypass", false),
                systemProxy = obj.boolOrDefault("systemProxy", false),
                bypassDomain = obj.stringList("bypassDomain"),
                stack = obj.stringOrDefault("stack", ""),
                routeAddress = obj.stringList("routeAddress"),
                disableIcmpForwarding = obj.boolOrDefault("disableIcmpForwarding", false),
                autoRoute = obj.boolOrDefault("autoRoute", false),
                strictRoute = obj.boolOrDefault("strictRoute", false),
                autoDetectInterface = obj.boolOrDefault("autoDetectInterface", false),
                interfaceName = obj.stringOrDefault("interfaceName", ""),
                dnsHijack = obj.stringList("dnsHijack"),
                dnsMode = obj.stringOrDefault("dnsMode", "hijack"),
                mtu = obj.intOrDefault("mtu", 0),
                congestionController = obj.stringOrNull("congestionController"),
            )
        }
    }
}

private const val DEFAULT_TUN_MTU = 9000

// FlClash keeps the user-facing MTU range within 1280..9000; below 1280
// the kernel drops the IPv6 address.
private val TUN_MTU_RANGE = 1280..9000

val VpnOptions.tunMtu: Int
    get() = if (mtu > 0) mtu.coerceIn(TUN_MTU_RANGE) else DEFAULT_TUN_MTU

val VpnOptions.tunOptions: String
    get() = JSONObject()
        .put("mtu", tunMtu)
        .put("congestion-controller", congestionController.orEmpty())
        .put("disable-icmp-forwarding", disableIcmpForwarding)
        .put("dns-hijacking", dnsHijacking)
        .put("auto-route", autoRoute)
        .put("strict-route", strictRoute)
        .put("auto-detect-interface", autoDetectInterface)
        .put("interface-name", interfaceName)
        .put("dns-hijack", dnsHijack.toJsonArray())
        .put("dns-mode", dnsMode)
        .toString()

data class CIDR(
    val address: InetAddress,
    val prefixLength: Int,
)

fun VpnOptions.getIpv4RouteAddress(): List<CIDR> = routeAddress
    .map(String::toCIDR)
    .filter { it.address is Inet4Address }

fun VpnOptions.getIpv6RouteAddress(): List<CIDR> = routeAddress
    .map(String::toCIDR)
    .filter { it.address is Inet6Address }

fun String.toCIDR(): CIDR {
    val parts = split("/")
    require(parts.size == 2) { "Invalid CIDR format: $this" }
    val ipAddress = parts[0]
    val prefixLength = parts[1].toIntOrNull()
        ?: throw IllegalArgumentException("Invalid prefix length: ${parts[1]}")

    val address = InetAddress.getByName(ipAddress)
    val maxPrefix = if (address.address.size == 4) 32 else 128
    require(prefixLength in 0..maxPrefix) {
        "Invalid prefix length $prefixLength for $ipAddress"
    }

    return CIDR(address, prefixLength)
}
