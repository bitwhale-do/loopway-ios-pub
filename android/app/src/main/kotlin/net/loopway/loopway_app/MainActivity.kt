package net.loopway.loopway_app

import android.content.Context
import android.content.Intent
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import net.loopway.loopway_app.services.RunSensorService

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "net.loopway/run_sensor"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result -> handle(call, result) }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start", "update" -> {
                val title = call.argument<String>("title") ?: "圈途 · 正在圈地"
                val text = call.argument<String>("text") ?: "GPS 轨迹采集中，锁屏也会继续"
                val intent = Intent(this, RunSensorService::class.java).apply {
                    action = RunSensorService.ACTION_START
                    putExtra(RunSensorService.EXTRA_TITLE, title)
                    putExtra(RunSensorService.EXTRA_TEXT, text)
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    startForegroundService(intent)
                } else {
                    startService(intent)
                }
                result.success(true)
            }
            "stop" -> {
                val intent = Intent(this, RunSensorService::class.java).apply {
                    action = RunSensorService.ACTION_STOP
                }
                startService(intent)
                result.success(true)
            }
            "read" -> {
                result.success(
                    mapOf(
                        "steps" to RunSensorService.stepCount,
                        "cadence" to RunSensorService.stepCadence,
                        "heartRate" to RunSensorService.heartRate,
                        "running" to RunSensorService.running,
                    )
                )
            }
            "supported" -> {
                val sm = getSystemService(Context.SENSOR_SERVICE) as android.hardware.SensorManager
                result.success(
                    mapOf(
                        "stepCounter" to (sm.getDefaultSensor(android.hardware.Sensor.TYPE_STEP_COUNTER) != null),
                        "accelerometer" to (sm.getDefaultSensor(android.hardware.Sensor.TYPE_ACCELEROMETER) != null),
                        "heartRate" to (sm.getDefaultSensor(android.hardware.Sensor.TYPE_HEART_RATE) != null),
                    )
                )
            }
            else -> result.notImplemented()
        }
    }
}
