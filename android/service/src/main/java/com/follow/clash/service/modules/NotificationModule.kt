package com.follow.clash.service.modules

import android.app.Notification.FOREGROUND_SERVICE_IMMEDIATE
import android.app.NotificationManager
import android.app.Service
import android.app.Service.STOP_FOREGROUND_REMOVE
import android.content.Intent
import android.os.Build
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.content.getSystemService
import com.follow.clash.common.Components
import com.follow.clash.common.GlobalState
import com.follow.clash.common.QuickAction
import com.follow.clash.common.ensureNotificationChannel
import com.follow.clash.common.quickIntent
import com.follow.clash.common.receiveBroadcastFlow
import com.follow.clash.common.startForeground
import com.follow.clash.common.toPendingIntent
import com.follow.clash.core.ConcordCore
import com.follow.clash.core.Core
import com.follow.clash.core.KernelSelector
import com.follow.clash.service.R
import com.follow.clash.service.ServiceConfig
import com.follow.clash.service.TrafficHistory
import com.follow.clash.service.models.NotificationParams
import com.follow.clash.service.models.Traffic
import com.follow.clash.service.models.TrafficSpeedTracker
import com.follow.clash.service.models.speedText
import com.follow.clash.service.models.totalText
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

private const val REFRESH_INTERVAL_MS = 1_000L
private const val SCREEN_RECOVERY_CHECK_MS = 5_000L
private val ZERO_SPEED_TEXT = Traffic(0L, 0L).speedText

private enum class ScreenSignal {
    OFF,
    ON,
    UNLOCKED,
}

private data class ExtendedNotificationParams(
    val title: String,
    val stopText: String,
    val showStopAction: Boolean,
    val speedText: String,
    val totalText: String,
)

internal class NotificationModule(
    private val service: Service,
    private val scope: CoroutineScope,
) : ServiceModule {
    private val notificationLock = Any()
    private val speedTracker = TrafficSpeedTracker()
    private val trafficPair = LongArray(2)
    private var lastTotalUp = -1L
    private var lastTotalDown = -1L
    private var lastTotalText = ""
    private var lastSpeedText = ""
    private val notificationManager: NotificationManager? by lazy {
        service.getSystemService<NotificationManager>()
    }
    private val powerManager: PowerManager? by lazy {
        service.getSystemService<PowerManager>()
    }
    private val bigTextStyle by lazy { NotificationCompat.BigTextStyle() }

    override fun start() {
        TrafficHistory.reset()
        service.ensureNotificationChannel()
        update(
            params = ServiceConfig.notificationParams.value,
            promoteForeground = true,
            force = true,
        )
        scope.launch {
            // Some ROMs, vivo's among them, drop updates posted behind the
            // keyguard, so unlocking restarts the loop to post once more.
            // SystemUI, an app, sends USER_PRESENT, which a receiver that is
            // not exported never gets; all three actions are protected.
            service.receiveBroadcastFlow(exported = true) {
                addAction(Intent.ACTION_SCREEN_ON)
                addAction(Intent.ACTION_SCREEN_OFF)
                addAction(Intent.ACTION_USER_PRESENT)
            }.map { intent ->
                when (intent.action) {
                    Intent.ACTION_SCREEN_OFF -> ScreenSignal.OFF
                    Intent.ACTION_USER_PRESENT -> ScreenSignal.UNLOCKED
                    else -> ScreenSignal.ON
                }
            }.onStart {
                emit(if (isScreenOn()) ScreenSignal.ON else ScreenSignal.OFF)
            }.collectLatest { signal ->
                if (signal == ScreenSignal.OFF) {
                    waitUntilScreenOn()
                }
                val forceNext = AtomicBoolean(
                    signal == ScreenSignal.UNLOCKED || signal == ScreenSignal.OFF,
                )
                combine(
                    flow {
                        while (currentCoroutineContext().isActive) {
                            emit(Unit)
                            delay(REFRESH_INTERVAL_MS)
                            if (!isScreenOn()) {
                                waitUntilScreenOn()
                                forceNext.set(true)
                            }
                        }
                    },
                    ServiceConfig.notificationParams,
                ) { _, params ->
                    params
                }.collect { params ->
                    update(
                        params = params,
                        promoteForeground = false,
                        force = forceNext.getAndSet(false),
                    )
                }
            }
        }
    }

    private suspend fun waitUntilScreenOn() {
        // Fallback when OEM Doze drops ACTION_SCREEN_ON; delay() pauses during
        // deep sleep and does not wake the CPU.
        while (currentCoroutineContext().isActive) {
            delay(SCREEN_RECOVERY_CHECK_MS)
            if (isScreenOn()) {
                synchronized(notificationLock) {
                    speedTracker.reset()
                    TrafficHistory.reset()
                    lastSpeedText = ""
                }
                return
            }
        }
    }

    private fun isScreenOn() = powerManager?.isInteractive ?: true

    private val notificationBuilder: NotificationCompat.Builder by lazy {
        val intent = Intent().setComponent(Components.mainActivity)

        NotificationCompat.Builder(
            service,
            GlobalState.NOTIFICATION_CHANNEL,
        ).apply {
            setSmallIcon(R.drawable.ic_service)
            setContentTitle("FlClash")
            setContentIntent(intent.toPendingIntent)
            setPriority(NotificationCompat.PRIORITY_LOW)
            setCategory(NotificationCompat.CATEGORY_SERVICE)
            setOngoing(true)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                foregroundServiceBehavior = FOREGROUND_SERVICE_IMMEDIATE
            }
            setShowWhen(true)
            setOnlyAlertOnce(true)
        }
    }

    private val stopIntent by lazy { QuickAction.STOP.quickIntent.toPendingIntent }
    private var lastActionSignature: Pair<Boolean, String>? = null
    private var lastPosted: ExtendedNotificationParams? = null
    private var stopped = false

    private fun NotificationParams.toExtended(): ExtendedNotificationParams {
        val loaded = runCatching {
            if (KernelSelector.isConcord) {
                ConcordCore.getTotalTrafficPair(trafficPair)
            } else {
                Core.getTotalTrafficPair(trafficPair)
            }
        }.onFailure { error ->
            GlobalState.log("Unable to read traffic: $error")
        }.getOrDefault(false)
        val totalTraffic = if (loaded) Traffic(trafficPair[0], trafficPair[1]) else null
        val totalText = if (totalTraffic != null) {
            if (totalTraffic.up != lastTotalUp || totalTraffic.down != lastTotalDown) {
                lastTotalUp = totalTraffic.up
                lastTotalDown = totalTraffic.down
                lastTotalText = totalTraffic.totalText
            }
            lastTotalText
        } else {
            lastTotalText
        }
        val sampledSpeed = totalTraffic?.let { total ->
            val speed = speedTracker.sample(total)
            if (speed != null) {
                TrafficHistory.record(speed, total)
            } else {
                TrafficHistory.recordBaselineIfEmpty(total)
            }
            speed
        }
        val speedText = if (totalTraffic != null) {
            sampledSpeed?.speedText?.also { lastSpeedText = it }
                ?: lastSpeedText.ifEmpty { ZERO_SPEED_TEXT }
        } else {
            lastSpeedText
        }
        return ExtendedNotificationParams(
            title = title,
            stopText = stopText,
            showStopAction = showStopAction,
            speedText = speedText,
            totalText = totalText,
        )
    }

    private fun buildNotification(params: ExtendedNotificationParams) =
        with(notificationBuilder) {
            val expandedText = when {
                params.speedText.isEmpty() -> params.totalText
                params.totalText.isEmpty() -> params.speedText
                else -> "${params.speedText}\n${params.totalText}"
            }
            val actionSignature = params.showStopAction to params.stopText
            setContentTitle(params.title)
            setSubText(params.totalText.ifEmpty { null })
            setContentText(params.speedText)
            setStyle(bigTextStyle.bigText(expandedText))
            if (lastActionSignature != actionSignature) {
                lastActionSignature = actionSignature
                clearActions()
                if (params.showStopAction) {
                    addAction(0, params.stopText, stopIntent)
                }
            }
            build()
        }

    private fun update(
        params: NotificationParams,
        promoteForeground: Boolean,
        force: Boolean = false,
    ) {
        synchronized(notificationLock) {
            if (stopped) {
                return
            }
            val extended = params.toExtended()
            if (!force && !promoteForeground && extended == lastPosted) {
                return
            }
            val notification = buildNotification(extended)
            if (promoteForeground) {
                service.startForeground(notification)
                lastPosted = extended
                return
            }
            val manager = notificationManager
            runCatching {
                if (manager != null) {
                    manager.notify(GlobalState.NOTIFICATION_ID, notification)
                } else {
                    service.startForeground(notification)
                }
            }.onSuccess {
                lastPosted = extended
            }.onFailure { error ->
                GlobalState.log("Unable to update notification: $error")
            }
        }
    }

    @Suppress("DEPRECATION")
    override fun stop() {
        synchronized(notificationLock) {
            stopped = true
            speedTracker.reset()
            TrafficHistory.reset()
            lastTotalUp = -1L
            lastTotalDown = -1L
            lastTotalText = ""
            lastSpeedText = ""
            lastPosted = null
            lastActionSignature = null
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            service.stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            service.stopForeground(true)
        }
    }
}
