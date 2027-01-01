package com.follow.clash.plugins

import android.app.Activity
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.util.Log
import com.follow.clash.KernelRestartActivity
import com.follow.clash.ServiceController
import com.follow.clash.ServiceState
import com.follow.clash.common.Components
import com.follow.clash.common.GlobalState
import com.follow.clash.core.ConcordCore
import com.follow.clash.core.Core
import com.follow.clash.core.KernelSelector
import com.follow.clash.models.SharedState
import com.follow.clash.service.TrafficHistory
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

class ServicePlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityAware {
    private lateinit var channel: MethodChannel
    private lateinit var scope: CoroutineScope
    private lateinit var invokeExecutor: ExecutorService
    private val mainHandler = Handler(Looper.getMainLooper())
    private var activity: Activity? = null
    private var commandRevision = 0

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        invokeExecutor = Executors.newSingleThreadExecutor { runnable ->
            Thread(runnable, "fclash-core-invoke").apply { isDaemon = true }
        }
        channel = MethodChannel(binding.binaryMessenger, "${Components.PACKAGE_NAME}/service")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        mainHandler.removeCallbacksAndMessages(null)
        activity = null
        invokeExecutor.shutdownNow()
        scope.cancel()
        ServiceController.setEventListener(null)
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivity() {
        activity = null
    }

    override fun onMethodCall(call: MethodCall, rawResult: MethodChannel.Result) {
        // Most handlers below reply from a scope worker on Dispatchers.Default,
        // but a MethodChannel.Result has to be answered on the platform thread.
        // Wrapping once here covers every branch, including notImplemented.
        val result = MainThreadResult(rawResult)
        when (call.method) {
            "init" -> initialize(call, result)
            "initConcord" -> initializeConcord(result)
            "getActiveKernel" -> result.success(KernelSelector.activeKernel)
            "resetActiveKernel" -> resetActiveKernel(result)
            "restartAppWithKernel" -> restartAppWithKernel(call, result)
            "shutdown" -> shutdown(result)
            "invokeMethod" -> invokeMethod(call, result)
            "getRunTime" -> getRunTime(result)
            "getTrafficHistory" -> getTrafficHistory(result)
            "syncState" -> syncState(call, result)
            "start" -> start(call, result)
            "stop" -> stop(call, result)
            else -> result.notImplemented()
        }
    }

    private fun initialize(call: MethodCall, result: MethodChannel.Result) {
        if (KernelSelector.isConcord) {
            result.success("Mihomo kernel is not active in this process")
            return
        }
        scope.launch {
            runCatching { Core.ensureMemoryBudget(GlobalState.application) }
        }
        if (call.arguments == true) {
            result.success("")
            return
        }
        ServiceController.setEventListener(::sendEvent)
            .onSuccess { result.success("") }
            .onFailure { error -> result.success(error.message.orEmpty()) }
    }

    private fun initializeConcord(result: MethodChannel.Result) {
        scope.launch {
            val startResult = runCatching { ConcordCore.start() }
            val error = startResult.exceptionOrNull()
            when {
                error != null -> {
                    val detail =
                        "Failed to start libconcord.so: ${error::class.java.simpleName}: ${error.message.orEmpty()}"
                    runCatching { Log.e(TAG, detail, error) }
                    result.success(detail)
                }

                startResult.getOrDefault(false) -> result.success("")

                else -> {
                    val detail = ConcordCore.lastError?.takeIf { it.isNotBlank() }
                        ?: "Failed to start libconcord.so"
                    result.success(detail)
                }
            }
        }
    }

    private fun resetActiveKernel(result: MethodChannel.Result) {
        scope.launch {
            val cleared = runCatching {
                KernelSelector.clearKernelSync(GlobalState.application)
            }.getOrDefault(false)
            result.success(cleared)
        }
    }

    private fun restartAppWithKernel(call: MethodCall, result: MethodChannel.Result) {
        val target = call.arguments as? String
        if (target != KernelSelector.KERNEL_MIHOMO && target != KernelSelector.KERNEL_CONCORD) {
            result.error("INVALID_ARGUMENT", "Invalid kernel identifier", null)
            return
        }
        scope.launch {
            runCatching {
                withTimeoutOrNull(3_000L) {
                    ServiceState.requestStop().await()
                }
            }
            if (!isActive) {
                return@launch
            }
            val app = GlobalState.application
            val previousKernel = KernelSelector.activeKernel
            val saved = KernelSelector.persistKernelSync(app, target)
            if (!saved) {
                result.success(false)
                return@launch
            }
            var launchDispatched = false
            try {
                withContext(Dispatchers.Main.immediate) {
                    val restartIntent = KernelRestartActivity.createIntent(app, Process.myPid())
                    val launcher = activity?.takeIf { !it.isFinishing && !it.isDestroyed } ?: app
                    launcher.startActivity(restartIntent)
                    launchDispatched = true
                }
                result.success(true)
            } catch (error: CancellationException) {
                if (!launchDispatched) {
                    KernelSelector.persistKernelSync(app, previousKernel)
                }
                throw error
            } catch (error: Throwable) {
                val detail = "Failed to launch kernel restart: ${error::class.java.simpleName}: ${error.message.orEmpty()}"
                runCatching { Log.e(TAG, detail, error) }
                if (!launchDispatched) {
                    KernelSelector.persistKernelSync(app, previousKernel)
                }
                result.error("RESTART_FAILED", detail, null)
            }
        }
    }

    private fun shutdown(result: MethodChannel.Result) {
        ServiceController.setEventListener(null)
        result.success(true)
    }

    private fun invokeMethod(call: MethodCall, result: MethodChannel.Result) {
        val data = when (val arguments = call.arguments) {
            is ByteArray -> arguments
            is String -> arguments.encodeToByteArray()
            else -> {
                result.error("INVALID_ARGUMENT", "Method call payload must be bytes or string", null)
                return
            }
        }
        // Keeps arrival order for watchRoute seq while running off the main thread.
        try {
            invokeExecutor.execute {
                ServiceController.invokeMethodBytes(data) { response ->
                    result.success(response)
                }.onFailure { error ->
                    result.error("CORE_ERROR", error.message, null)
                }
            }
        } catch (_: RejectedExecutionException) {
            result.error("ENGINE_DETACHED", "Service plugin is detached", null)
        }
    }

    private fun getRunTime(result: MethodChannel.Result) {
        scope.launch {
            result.success(ServiceState.awaitRunTime())
        }
    }

    private fun getTrafficHistory(result: MethodChannel.Result) {
        val snapshot = TrafficHistory.snapshot()
        result.success(
            mapOf(
                "samples" to snapshot.samples,
                "lastTotalUp" to snapshot.lastTotalUp,
                "lastTotalDown" to snapshot.lastTotalDown,
                "ageMillis" to snapshot.ageMillis,
            ),
        )
    }

    private fun syncState(call: MethodCall, result: MethodChannel.Result) {
        val data = call.arguments as? String
        scope.launch {
            val state = runCatching {
                SharedState.fromJson(data)
            }.getOrNull()
            if (state == null) {
                result.success("Invalid shared state")
                return@launch
            }
            GlobalState.application
                .getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                .edit()
                .putString("flutter.sharedState", data)
                .apply()
            ServiceState.syncSharedState(state)
            result.success("")
        }
    }

    private fun start(call: MethodCall, result: MethodChannel.Result) {
        commandRevision = call.arguments as? Int ?: commandRevision
        ServiceState.requestStart()
        result.success(true)
    }

    private fun stop(call: MethodCall, result: MethodChannel.Result) {
        commandRevision = call.arguments as? Int ?: commandRevision
        ServiceState.requestStop()
        result.success(true)
    }

    // Read on the platform thread, where start and stop arrive: revision and intent are one instant.
    fun notifyStopped() {
        mainHandler.post {
            if (!ServiceState.isRunRequested) {
                channel.invokeMethod("stopped", commandRevision)
            }
        }
    }

    private fun sendEvent(value: ByteArray?) {
        mainHandler.post {
            channel.invokeMethod("event", value)
        }
    }

    private companion object {
        const val TAG = "ServicePlugin"
    }
}
