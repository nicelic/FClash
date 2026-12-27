package com.follow.clash.models

import com.follow.clash.common.AccessControlMode
import org.json.JSONException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * `SharedState` is written by Flutter into `FlutterSharedPreferences` and read back here, so the
 * JSON spelling of every field is a cross-language contract rather than an implementation detail.
 */
class SharedStateTest {
    @Test
    fun `setup params use the kebab-case spelling Flutter writes`() {
        val json = """{"test-url":"https://example.test/204","selected-map":{"GLOBAL":"auto"},"skip-cert-verify":true}"""

        val params = SetupParams.fromJson(json)!!

        assertEquals("https://example.test/204", params.testUrl)
        assertEquals(mapOf("GLOBAL" to "auto"), params.selectedMap)
        assertTrue(params.skipCertVerify)
    }

    @Test
    fun `setup params serialize back to the same spelling`() {
        val encoded = SetupParams(
            testUrl = "https://example.test",
            selectedMap = emptyMap(),
        ).toJson()

        assertTrue(encoded.contains("\"test-url\""))
        assertTrue(encoded.contains("\"selected-map\""))
        assertTrue(encoded.contains("\"skip-cert-verify\""))
        assertTrue(!encoded.contains("testUrl"))
        assertTrue(!encoded.contains("selectedMap"))
    }

    @Test
    fun `a full payload round-trips including nested vpn options`() {
        val json = """
            {
              "startTip": "Starting",
              "stopTip": "Stopping",
              "currentProfileName": "Work",
              "stopText": "Halt",
              "onlyStatisticsProxy": true,
              "showStopAction": false,
              "vpnOptions": {
                "enable": true,
                "port": 7890,
                "ipv6": false,
                "dnsHijacking": true,
                "accessControlProps": {
                  "enable": true,
                  "mode": "rejectSelected",
                  "acceptList": ["a.b"],
                  "rejectList": ["c.d"]
                },
                "allowBypass": false,
                "systemProxy": true,
                "bypassDomain": ["example.test"],
                "stack": "gvisor",
                "routeAddress": ["0.0.0.0/0"]
              },
              "setupParams": {
                "test-url": "https://example.test/204",
                "selected-map": {"GLOBAL": "auto"}
              }
            }
        """.trimIndent()

        val state = SharedState.fromJson(json)!!

        assertEquals("Starting", state.startTip)
        assertEquals("Work", state.currentProfileName)
        assertEquals(true, state.onlyStatisticsProxy)
        assertEquals(false, state.showStopAction)
        assertEquals(7890, state.vpnOptions?.port)
        assertEquals("gvisor", state.vpnOptions?.stack)
        assertEquals(
            AccessControlMode.REJECT_SELECTED,
            state.vpnOptions?.accessControlProps?.mode,
        )
        assertEquals(listOf("0.0.0.0/0"), state.vpnOptions?.routeAddress)
        assertEquals("https://example.test/204", state.setupParams?.testUrl)
    }

    @Test
    fun `the constructed default keeps every fallback Flutter relies on`() {
        val defaults = SharedState()

        assertEquals("FlClash", defaults.currentProfileName)
        assertEquals("Stop", defaults.stopText)
        assertEquals(false, defaults.onlyStatisticsProxy)
        assertEquals(true, defaults.showStopAction)
        assertNull(defaults.vpnOptions)
        assertNull(defaults.setupParams)
    }

    @Test
    fun `an empty document still yields the declared defaults`() {
        val state = SharedState.fromJson("{}")

        assertNotNull(state)
        assertEquals("Starting VPN...", state?.startTip)
        assertEquals("FlClash", state?.currentProfileName)
        assertNull(state?.vpnOptions)
        assertNull(state?.setupParams)
    }

    @Test
    fun `a partial document keeps defaults for omitted and null fields`() {
        val state = SharedState.fromJson(
            """{"currentProfileName":"Work","stopText":null,"stopTip":null}""",
        )!!

        assertEquals("Work", state.currentProfileName)
        assertEquals("Stop", state.stopText)
        assertEquals("Stopping VPN...", state.stopTip)
    }

    @Test
    fun `setup params missing required fields decode to null instead of partial object`() {
        assertNull(SetupParams.fromJson("{}"))
        assertNull(SetupParams.fromJson("""{"test-url":"https://example.test"}"""))
    }

    @Test
    fun `a null json document decodes to null so the caller can fall back`() {
        assertNull(SharedState.fromJson("null"))
        assertNull(SharedState.fromJson(null))
    }

    @Test
    fun `malformed json still throws for callers to reject`() {
        assertThrows(JSONException::class.java) {
            SharedState.fromJson("{broken")
        }
    }

    @Test
    fun `an access control payload without a matching mode drops invalid vpn options`() {
        val json = """
            {"vpnOptions":{"accessControlProps":{"mode":"unknownMode"}}}
        """.trimIndent()

        val state = SharedState.fromJson(json)!!

        assertNull(state.vpnOptions)
    }
}
