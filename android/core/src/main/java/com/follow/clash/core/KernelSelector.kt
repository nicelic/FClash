package com.follow.clash.core

import android.content.Context
import android.content.SharedPreferences
import android.util.Log

class KernelSelectorState {
    @Volatile
    private var cachedKernel: String? = null

    @Volatile
    var lastError: Throwable? = null
        private set

    val activeKernel: String
        get() = cachedKernel ?: KernelSelector.KERNEL_MIHOMO

    val isConcord: Boolean
        get() = activeKernel == KernelSelector.KERNEL_CONCORD

    @Synchronized
    fun init(readRaw: () -> String?, onError: (Throwable) -> Unit = {}): String {
        cachedKernel?.let { return it }
        val resolved = runCatching {
            KernelSelector.normalize(readRaw())
        }.onFailure { error ->
            lastError = error
            onError(error)
        }.getOrNull()
        if (resolved != null) {
            lastError = null
            cachedKernel = resolved
            return resolved
        }
        return KernelSelector.KERNEL_MIHOMO
    }
}

object KernelSelector {
    private const val TAG = "KernelSelector"
    private const val PREFS_NAME = "FlutterSharedPreferences"
    private const val KEY_ACTIVE_KERNEL = "flutter.active_kernel"
    const val KERNEL_MIHOMO = "mihomo"
    const val KERNEL_CONCORD = "concord"

    const val PREFS_NAME_PUBLIC = PREFS_NAME
    const val KEY_ACTIVE_KERNEL_PUBLIC = KEY_ACTIVE_KERNEL

    private val state = KernelSelectorState()

    fun normalize(raw: String?): String = when (raw) {
        KERNEL_CONCORD -> KERNEL_CONCORD
        else -> KERNEL_MIHOMO
    }

    fun <T : Any> resolveContext(applicationContext: T?, fallback: T): T =
        applicationContext ?: fallback

    private fun sharedPreferences(context: Context): SharedPreferences =
        resolveContext(context.applicationContext, context).getSharedPreferences(
            PREFS_NAME,
            Context.MODE_PRIVATE,
        )

    fun init(context: Context): String = state.init(
        readRaw = {
            sharedPreferences(context).getString(KEY_ACTIVE_KERNEL, KERNEL_MIHOMO)
        },
        onError = { error ->
            runCatching { Log.e(TAG, "Failed to read active kernel", error) }
        },
    )

    val activeKernel: String
        get() = state.activeKernel

    val isConcord: Boolean
        get() = state.isConcord

    val lastInitError: String?
        get() = state.lastError?.let { "${it::class.java.simpleName}: ${it.message.orEmpty()}" }

    fun persistKernelSync(context: Context, kernel: String): Boolean {
        val normalized = normalize(kernel)
        return runCatching {
            sharedPreferences(context)
                .edit()
                .putString(KEY_ACTIVE_KERNEL, normalized)
                .commit()
        }.onFailure { error ->
            runCatching { Log.e(TAG, "Failed to persist active kernel: $normalized", error) }
        }.getOrDefault(false)
    }

    fun clearKernelSync(context: Context): Boolean {
        return runCatching {
            sharedPreferences(context)
                .edit()
                .remove(KEY_ACTIVE_KERNEL)
                .commit()
        }.onFailure { error ->
            runCatching { Log.e(TAG, "Failed to clear active kernel", error) }
        }.getOrDefault(false)
    }
}
