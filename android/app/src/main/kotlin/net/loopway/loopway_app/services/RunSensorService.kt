package net.loopway.loopway_app.services

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log

/**
 * 圈途跑步前台服务：
 *  - 前台常驻通知（锁屏可见），让 GPS 采样在后台/锁屏继续，满足"后台保活、锁屏可见状态"；
 *  - 注册计步器 / 加速度计，统计步数并推算步频；心率在支持 TYPE_HEART_RATE 的设备上读取，
 *    没有硬件时返回 0，由 Dart 层显示"—"，不伪造数据。
 *  - WakeLock 防止 CPU 休眠打断采样。
 */
class RunSensorService : Service(), SensorEventListener {
    companion object {
        private const val TAG = "LW.RunSvc"
        const val CHANNEL_ID = "loopway_run"
        const val ACTION_START = "net.loopway.loopway_app.START_RUN"
        const val ACTION_STOP = "net.loopway.loopway_app.STOP_RUN"
        const val EXTRA_TITLE = "title"
        const val EXTRA_TEXT = "text"

        @Volatile
        var stepCount: Long = 0L
            private set

        @Volatile
        var stepCadence: Int = 0
            private set

        @Volatile
        var heartRate: Int = 0
            private set

        @Volatile
        var running: Boolean = false
            private set

        private var stepBaseline = -1L
        private var lastStepValue = 0L
        private var lastStepAt = 0L
    }

    private lateinit var sensorManager: SensorManager
    private var wakeLock: PowerManager.WakeLock? = null
    private var stepCounter: Sensor? = null
    private var accel: Sensor? = null
    private var heart: Sensor? = null
    private var accelLastAt = 0L
    private var accelMagnitude = 0f
    private var accelSteps = 0L
    private var accelStepAt = 0L

    override fun onCreate() {
        super.onCreate()
        sensorManager = getSystemService(Context.SENSOR_SERVICE) as SensorManager
        createChannel()
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "loopway:run").apply {
            setReferenceCounted(false)
            acquire(10 * 60 * 1000L) // 10 小时上限，结束 or STOP 时释放
        }
        stepCounter = sensorManager.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)
        accel = sensorManager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
        heart = sensorManager.getDefaultSensor(Sensor.TYPE_HEART_RATE)
        stepCounter?.let { sensorManager.registerListener(this, it, SensorManager.SENSOR_DELAY_UI) }
        accel?.let { sensorManager.registerListener(this, it, SensorManager.SENSOR_DELAY_UI) }
        heart?.let { sensorManager.registerListener(this, it, SensorManager.SENSOR_DELAY_UI) }
        running = true
        Log.d(TAG, "created stepCounter=${stepCounter != null} accel=${accel != null} heart=${heart != null}")
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopSelf()
                return START_NOT_STICKY
            }
            else -> {
                val title = intent?.getStringExtra(EXTRA_TITLE) ?: "圈途 · 正在圈地"
                val text = intent?.getStringExtra(EXTRA_TEXT) ?: "GPS 轨迹采集中，锁屏也会继续"
                startForeground(1001, buildNotification(title, text))
            }
        }
        return START_STICKY
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val ch = NotificationChannel(CHANNEL_ID, "跑步轨迹采集", NotificationManager.IMPORTANCE_LOW).apply {
                description = "GPS 轨迹与运动传感器采样状态"
                setShowBadge(false)
            }
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.createNotificationChannel(ch)
        }
    }

    private fun buildNotification(title: String, text: String): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        return builder
            .setSmallIcon(android.R.drawable.ic_menu_mylocation)
            .setContentTitle(title)
            .setContentText(text)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setVisibility(Notification.VISIBILITY_PUBLIC) // 锁屏可见
            .build()
    }

    override fun onSensorChanged(event: SensorEvent) {
        when (event.sensor.type) {
            Sensor.TYPE_STEP_COUNTER -> {
                val v = event.values[0].toLong()
                val now = System.currentTimeMillis()
                if (stepBaseline < 0) {
                    stepBaseline = v
                    lastStepValue = v
                    lastStepAt = now
                } else if (v > lastStepValue) {
                    val delta = v - lastStepValue
                    stepCount += delta
                    val seconds = (now - lastStepAt) / 1000f
                    if (seconds > 0f) {
                        stepCadence = (delta * 60f / seconds).toInt().coerceIn(0, 300)
                    }
                    lastStepValue = v
                    lastStepAt = now
                }
            }
            Sensor.TYPE_ACCELEROMETER -> {
                val now = System.currentTimeMillis()
                val x = event.values[0]; val y = event.values[1]; val z = event.values[2]
                val mag = kotlin.math.sqrt(x * x + y * y + z * z)
                // 简单峰值检测：只在无计步器硬件时兜底估算步数/步频。
                if (stepCounter == null && now - accelLastAt > 200) {
                    if (mag > accelMagnitude + 2.2f && now - accelStepAt > 280) {
                        accelSteps++
                        stepCount++
                        stepCadence = (60_000 / (now - accelStepAt).coerceAtLeast(1)).toInt().coerceIn(0, 300)
                        accelStepAt = now
                    }
                    accelMagnitude = mag
                    accelLastAt = now
                }
            }
            Sensor.TYPE_HEART_RATE -> {
                val v = event.values[0].toInt()
                if (v in 30..220) heartRate = v
            }
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    override fun onDestroy() {
        sensorManager.unregisterListener(this)
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
        stepBaseline = -1L
        running = false
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
