package com.follow.clash.common

enum class QuickAction {
    STOP,
    START,
    TOGGLE,
}

enum class BroadcastAction {
    VPN_START_REQUESTED,
    VPN_REVOKED,
}

enum class AccessControlMode(val wireValue: String) {
    ACCEPT_SELECTED("acceptSelected"),
    REJECT_SELECTED("rejectSelected");

    companion object {
        fun fromWireValue(value: String?): AccessControlMode? =
            entries.firstOrNull { it.wireValue == value }
    }
}
