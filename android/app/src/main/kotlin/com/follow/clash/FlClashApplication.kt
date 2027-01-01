package com.follow.clash

import android.app.Application
import android.content.Context
import android.os.Build
import com.follow.clash.common.GlobalState
import com.follow.clash.core.KernelSelector
import java.io.File

class FlClashApplication : Application() {
    private var restartProcess = false

    override fun attachBaseContext(base: Context?) {
        super.attachBaseContext(base)
        val appContext = base ?: this
        restartProcess = isRestartProcess(appContext)
        GlobalState.init(this)
        if (!restartProcess) {
            KernelSelector.init(appContext)
        }
    }

    override fun onCreate() {
        super.onCreate()
        if (!restartProcess) {
            KernelSelector.init(this)
        }
    }

    companion object {
        const val RESTART_PROCESS_SUFFIX = ":restart"

        internal fun currentProcessName(): String? = runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                Application.getProcessName()
            } else {
                File("/proc/self/cmdline").inputStream().use { stream ->
                    val buffer = ByteArray(256)
                    val read = stream.read(buffer)
                    if (read <= 0) {
                        null
                    } else {
                        val end = (0 until read).firstOrNull { buffer[it] == 0.toByte() } ?: read
                        String(buffer, 0, end, Charsets.UTF_8).trim()
                    }
                }
            }
        }.getOrNull()

        internal fun isRestartProcess(context: Context): Boolean {
            val name = currentProcessName() ?: return false
            return name == "${context.packageName}$RESTART_PROCESS_SUFFIX"
        }
    }
}
