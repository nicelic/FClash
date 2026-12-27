package com.follow.clash.models

import org.json.JSONObject

data class InstalledPackage(
    val packageName: String,
    val label: String,
    val system: Boolean,
    val internet: Boolean,
    val lastUpdateTime: Long,
) {
    fun toJsonObject(): JSONObject = JSONObject()
        .put("packageName", packageName)
        .put("label", label)
        .put("system", system)
        .put("internet", internet)
        .put("lastUpdateTime", lastUpdateTime)
}
