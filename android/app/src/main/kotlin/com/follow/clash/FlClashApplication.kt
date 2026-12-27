package com.follow.clash

import android.app.ActivityManager
import android.app.Application
import android.content.Context
import com.follow.clash.common.GlobalState
import com.follow.clash.core.Core

class FlClashApplication : Application() {
    override fun attachBaseContext(base: Context?) {
        super.attachBaseContext(base)
        GlobalState.init(this)
    }

    override fun onCreate() {
        super.onCreate()
        val manager = getSystemService(ActivityManager::class.java)
        val memoryClassMb = manager?.memoryClass ?: return
        val budgetBytes = (memoryClassMb.toLong() * 1024L * 1024L * 3L / 4L)
            .coerceIn(96L * 1024L * 1024L, 512L * 1024L * 1024L)
        runCatching { Core.setMemoryBudget(budgetBytes) }
    }
}
