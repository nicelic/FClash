package com.follow.clash

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Process
import android.util.Log
import java.io.File
import java.io.FileNotFoundException
import java.util.concurrent.atomic.AtomicBoolean

class KernelRestartActivity : Activity() {
    private val started = AtomicBoolean(false)
    private val relaunched = AtomicBoolean(false)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState != null) {
            finish()
        }
    }

    override fun onResume() {
        super.onResume()
        if (!started.compareAndSet(false, true)) {
            return
        }
        val oldPid = intent.getIntExtra(EXTRA_OLD_PID, -1)
        val nextIntent = resolveNextIntent(intent)
        Thread(
            {
                if (oldPid > 0 && oldPid != Process.myPid()) {
                    runCatching { Process.killProcess(oldPid) }
                    waitForProcessExit(oldPid, EXIT_WAIT_TIMEOUT_MS)
                    runCatching { Thread.sleep(EXIT_SETTLE_MS) }
                }
                runOnUiThread {
                    val launchResult = runCatching {
                        startActivity(nextIntent)
                    }.onFailure { error ->
                        runCatching { Log.e(TAG, "Failed to relaunch main activity", error) }
                    }
                    relaunched.set(launchResult.isSuccess)
                    finish()
                }
            },
            "fclash-kernel-restart",
        ).apply {
            isDaemon = true
            start()
        }
    }

    override fun onDestroy() {
        val shouldExitProcess = isFinishing && relaunched.get() &&
            FlClashApplication.isRestartProcess(this)
        super.onDestroy()
        if (shouldExitProcess) {
            Process.killProcess(Process.myPid())
        }
    }

    private fun resolveNextIntent(source: Intent): Intent {
        val candidate: Intent? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            source.getParcelableExtra(EXTRA_NEXT_INTENT, Intent::class.java)
        } else {
            @Suppress("DEPRECATION")
            source.getParcelableExtra<Intent>(EXTRA_NEXT_INTENT)
        }
        val valid = candidate?.takeIf { it.component?.packageName == packageName }
        val resolved = valid ?: fallbackLaunchIntent(this)
        resolved.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
        return resolved
    }

    private fun waitForProcessExit(pid: Int, timeoutMs: Long) {
        val deadline = System.nanoTime() + timeoutMs * 1_000_000L
        while (System.nanoTime() < deadline) {
            val stat = readProcStat(pid)
            if (isProcStatDead(stat)) {
                return
            }
            runCatching { Thread.sleep(EXIT_POLL_INTERVAL_MS) }
        }
    }

    private fun readProcStat(pid: Int): String? {
        val file = File("/proc/$pid/stat")
        if (!file.exists()) {
            return null
        }
        return try {
            file.inputStream().use { stream ->
                val buffer = ByteArray(512)
                val read = stream.read(buffer)
                if (read <= 0) null else String(buffer, 0, read, Charsets.UTF_8)
            }
        } catch (_: FileNotFoundException) {
            null
        } catch (_: Throwable) {
            "running"
        }
    }

    companion object {
        private const val TAG = "KernelRestartActivity"
        private const val EXTRA_OLD_PID = "old_pid"
        private const val EXTRA_NEXT_INTENT = "next_intent"
        private const val EXIT_WAIT_TIMEOUT_MS = 1_500L
        private const val EXIT_POLL_INTERVAL_MS = 25L
        private const val EXIT_SETTLE_MS = 50L

        internal fun isProcStatDead(statContent: String?): Boolean {
            if (statContent.isNullOrEmpty()) {
                return true
            }
            val closeParen = statContent.lastIndexOf(')')
            if (closeParen < 0) {
                return false
            }
            val state = statContent
                .substring(closeParen + 1)
                .firstOrNull { !it.isWhitespace() }
                ?: return false
            return state == 'Z' || state == 'X' || state == 'x'
        }

        private fun fallbackLaunchIntent(context: Context): Intent =
            Intent(context, MainActivity::class.java).apply {
                action = Intent.ACTION_MAIN
                addCategory(Intent.CATEGORY_LAUNCHER)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
            }

        fun createIntent(context: Context, oldPid: Int): Intent {
            val launch = context.packageManager
                .getLaunchIntentForPackage(context.packageName)
                ?.apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
                }
                ?: fallbackLaunchIntent(context)
            return Intent(context, KernelRestartActivity::class.java).apply {
                putExtra(EXTRA_OLD_PID, oldPid)
                putExtra(EXTRA_NEXT_INTENT, launch)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_NO_ANIMATION)
            }
        }
    }
}
