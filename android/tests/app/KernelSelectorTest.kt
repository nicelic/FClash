package com.follow.clash.core

import org.junit.Assert.assertEquals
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
}
