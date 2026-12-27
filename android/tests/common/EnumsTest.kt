package com.follow.clash.common

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/**
 * The Flutter layer exchanges these enums as JSON, so the serialized spelling is a cross-language
 * contract rather than an implementation detail.
 */
class EnumsTest {
    @Test
    fun `access control mode serializes to the Dart spelling`() {
        assertEquals("acceptSelected", AccessControlMode.ACCEPT_SELECTED.wireValue)
        assertEquals("rejectSelected", AccessControlMode.REJECT_SELECTED.wireValue)
    }

    @Test
    fun `access control mode deserializes from the Dart spelling`() {
        assertEquals(
            AccessControlMode.ACCEPT_SELECTED,
            AccessControlMode.fromWireValue("acceptSelected"),
        )
        assertEquals(
            AccessControlMode.REJECT_SELECTED,
            AccessControlMode.fromWireValue("rejectSelected"),
        )
        assertNull(AccessControlMode.fromWireValue("unknownMode"))
        assertNull(AccessControlMode.fromWireValue(null))
    }

    @Test
    fun `quick action names back the intent action suffixes`() {
        assertEquals(
            listOf("STOP", "START", "TOGGLE"),
            QuickAction.entries.map { it.name },
        )
    }

    @Test
    fun `broadcast action names back the intent action suffixes`() {
        assertEquals(
            listOf("VPN_START_REQUESTED", "VPN_REVOKED"),
            BroadcastAction.entries.map { it.name },
        )
    }
}
