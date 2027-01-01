package com.follow.clash.core

import com.follow.clash.KernelRestartActivity
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class KernelSelectorTest {
    @Test
    fun `normalize accepts only exact concord identifier and defaults otherwise`() {
        assertEquals(KernelSelector.KERNEL_CONCORD, KernelSelector.normalize("concord"))
        assertEquals(KernelSelector.KERNEL_MIHOMO, KernelSelector.normalize("mihomo"))
        assertEquals(KernelSelector.KERNEL_MIHOMO, KernelSelector.normalize(null))
        assertEquals(KernelSelector.KERNEL_MIHOMO, KernelSelector.normalize(""))
        assertEquals(KernelSelector.KERNEL_MIHOMO, KernelSelector.normalize("\"concord\""))
        assertEquals(KernelSelector.KERNEL_MIHOMO, KernelSelector.normalize("CONCORD"))
        assertEquals(KernelSelector.KERNEL_MIHOMO, KernelSelector.normalize("unknown"))
    }

    @Test
    fun `shared preferences key matches Flutter convention`() {
        assertEquals("FlutterSharedPreferences", KernelSelector.PREFS_NAME_PUBLIC)
        assertEquals("flutter.active_kernel", KernelSelector.KEY_ACTIVE_KERNEL_PUBLIC)
    }

    @Test
    fun `resolveContext falls back when applicationContext is null during attachBaseContext`() {
        val fallback = Any()
        val appContext = Any()

        assertEquals(fallback, KernelSelector.resolveContext<Any>(null, fallback))
        assertEquals(appContext, KernelSelector.resolveContext(appContext, fallback))
    }

    @Test
    fun `state caches first successful read and keeps process kernel stable`() {
        val state = KernelSelectorState()
        var current = "concord"

        assertEquals("concord", state.init(readRaw = { current }))
        assertTrue(state.isConcord)
        assertNull(state.lastError)

        current = "mihomo"
        assertEquals("concord", state.init(readRaw = { current }))
        assertEquals("concord", state.activeKernel)
    }

    @Test
    fun `state reports init failure without latching fallback permanently`() {
        val state = KernelSelectorState()
        val errors = mutableListOf<Throwable>()
        var attempts = 0

        val first = state.init(
            readRaw = {
                attempts++
                if (attempts == 1) {
                    throw NullPointerException("applicationContext was null")
                }
                "concord"
            },
            onError = { errors.add(it) },
        )

        assertEquals("mihomo", first)
        assertEquals(1, errors.size)
        assertTrue(errors.first() is NullPointerException)
        assertTrue(state.lastError is NullPointerException)

        val second = state.init(readRaw = { "concord" }, onError = { errors.add(it) })
        assertEquals("concord", second)
        assertTrue(state.isConcord)
        assertNull(state.lastError)
        assertEquals(1, errors.size)
    }

    @Test
    fun `proc stat dead check handles missing zombie and comm with parentheses`() {
        assertTrue(KernelRestartActivity.isProcStatDead(null))
        assertTrue(KernelRestartActivity.isProcStatDead(""))
        assertTrue(KernelRestartActivity.isProcStatDead("1234 (com.follow (clash)) Z 1 2"))
        assertTrue(KernelRestartActivity.isProcStatDead("1234 (flclash) X 1 2"))
        assertFalse(KernelRestartActivity.isProcStatDead("1234 (com.follow (clash)) S 1 2"))
        assertFalse(KernelRestartActivity.isProcStatDead("1234 (flclash) R 1 2"))
        assertFalse(KernelRestartActivity.isProcStatDead("malformed"))
    }
}
