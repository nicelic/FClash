package com.follow.clash.core

import android.content.Context

object KernelSelector {
    private const val PREFS_NAME = "FlutterSharedPreferences"
    private const val KEY_ACTIVE_KERNEL = "flutter.active_kernel"
    const val KERNEL_MIHOMO = "mihomo"
    const val KERNEL_CONCORD = "concord"

    @Volatile
    private var cachedKernel: String? = null

    fun init(context: Context): String {
        val existing = cachedKernel
        if (existing != null) {
            return existing
        }
        val value = runCatching {
            val prefs = context.applicationContext.getSharedPreferences(
                PREFS_NAME,
                Context.MODE_PRIVATE,
            )
            when (prefs.getString(KEY_ACTIVE_KERNEL, KERNEL_MIHOMO)) {
                KERNEL_CONCORD -> KERNEL_CONCORD
                else -> KERNEL_MIHOMO
            }
        }.getOrDefault(KERNEL_MIHOMO)
        cachedKernel = value
        return value
    }

    val activeKernel: String
        get() = cachedKernel ?: KERNEL_MIHOMO

    val isConcord: Boolean
        get() = activeKernel == KERNEL_CONCORD

    fun persistKernelSync(context: Context, kernel: String): Boolean {
        val normalized = if (kernel == KERNEL_CONCORD) KERNEL_CONCORD else KERNEL_MIHOMO
        val prefs = context.applicationContext.getSharedPreferences(
            PREFS_NAME,
            Context.MODE_PRIVATE,
        )
        return prefs.edit().putString(KEY_ACTIVE_KERNEL, normalized).commit()
    }
}
