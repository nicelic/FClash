package com.follow.clash.models

import com.follow.clash.common.boolOrDefault
import com.follow.clash.common.parseJsonObjectOrNull
import com.follow.clash.common.stringOrDefault
import com.follow.clash.common.stringOrNull
import com.follow.clash.common.toStringMap
import com.follow.clash.service.models.VpnOptions
import org.json.JSONObject

data class SharedState(
    val startTip: String = "Starting VPN...",
    val stopTip: String = "Stopping VPN...",
    val localNetworkTip: String =
        "Local network permission denied: using the gvisor stack, LAN is unreachable.",
    val currentProfileName: String = "FlClash",
    val stopText: String = "Stop",
    val onlyStatisticsProxy: Boolean = false,
    val showStopAction: Boolean = true,
    val vpnOptions: VpnOptions? = null,
    val setupParams: SetupParams? = null,
) {
    companion object {
        private val defaults = SharedState()

        fun fromJson(raw: String?): SharedState? {
            val obj = parseJsonObjectOrNull(raw) ?: return null
            return SharedState(
                startTip = obj.stringOrDefault("startTip", defaults.startTip),
                stopTip = obj.stringOrDefault("stopTip", defaults.stopTip),
                localNetworkTip = obj.stringOrDefault(
                    "localNetworkTip",
                    defaults.localNetworkTip,
                ),
                currentProfileName = obj.stringOrDefault(
                    "currentProfileName",
                    defaults.currentProfileName,
                ),
                stopText = obj.stringOrDefault("stopText", defaults.stopText),
                onlyStatisticsProxy = obj.boolOrDefault(
                    "onlyStatisticsProxy",
                    defaults.onlyStatisticsProxy,
                ),
                showStopAction = obj.boolOrDefault(
                    "showStopAction",
                    defaults.showStopAction,
                ),
                vpnOptions = obj.optJSONObject("vpnOptions")?.let(VpnOptions::fromJson),
                setupParams = obj.optJSONObject("setupParams")?.let(SetupParams::fromJson),
            )
        }
    }
}

data class SetupParams(
    val testUrl: String,
    val selectedMap: Map<String, String>,
    val skipCertVerify: Boolean = false,
) {
    fun toJson(): String = JSONObject()
        .put("test-url", testUrl)
        .put(
            "selected-map",
            JSONObject().apply {
                selectedMap.forEach { (key, value) -> put(key, value) }
            },
        )
        .put("skip-cert-verify", skipCertVerify)
        .toString()

    companion object {
        fun fromJson(raw: String?): SetupParams? {
            val obj = parseJsonObjectOrNull(raw) ?: return null
            return fromJson(obj)
        }

        fun fromJson(obj: JSONObject): SetupParams? {
            val testUrl = obj.stringOrNull("test-url") ?: return null
            val selectedObj = obj.optJSONObject("selected-map") ?: return null
            return SetupParams(
                testUrl = testUrl,
                selectedMap = selectedObj.toStringMap(),
                skipCertVerify = obj.boolOrDefault("skip-cert-verify", false),
            )
        }
    }
}
