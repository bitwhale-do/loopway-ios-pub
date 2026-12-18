import 'package:flutter/services.dart';

/// 跑步运动传感器 + 前台保活服务（Android MethodChannel 封装）。
///
/// 对应原生 RunSensorService：
///  - start/stop：开/关前台服务（锁屏可见通知 + WakeLock 保活）；
///  - read：读取步数、步频、心率；无心率硬件时 heartRate=0，UI 显示「—」不伪造；
///  - supported：设备支持情况。
/// 非 Android 或通道不可用时静默降级，不影响 GPS 主链路。
class RunSensorService {
  RunSensorService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('net.loopway/run_sensor');

  final MethodChannel _channel;
  bool _started = false;

  bool get started => _started;

  Future<Map<String, dynamic>> supported() async {
    try {
      final r = await _channel.invokeMapMethod<String, dynamic>('supported');
      return r ?? const <String, dynamic>{};
    } on MissingPluginException {
      return const <String, dynamic>{};
    } catch (_) {
      return const <String, dynamic>{};
    }
  }

  Future<void> start({String? title, String? text}) async {
    try {
      await _channel.invokeMethod<bool>('start', <String, dynamic>{
        'title': title ?? '圈途 · 正在圈地',
        'text': text ?? 'GPS 轨迹采集中，锁屏也会继续',
      });
      _started = true;
    } on MissingPluginException {
      _started = false;
    } catch (_) {
      _started = false;
    }
  }

  Future<void> updateNotification(String title, String text) async {
    if (!_started) return;
    try {
      await _channel.invokeMethod<bool>('update', <String, dynamic>{
        'title': title,
        'text': text,
      });
    } catch (_) {}
  }

  Future<MotionReading> read() async {
    try {
      final r = await _channel.invokeMapMethod<String, dynamic>('read');
      if (r == null) return MotionReading.empty();
      return MotionReading(
        steps: (r['steps'] as num?)?.toInt() ?? 0,
        cadence: (r['cadence'] as num?)?.toInt() ?? 0,
        heartRate: (r['heartRate'] as num?)?.toInt() ?? 0,
        serviceRunning: r['running'] == true,
      );
    } catch (_) {
      return MotionReading.empty();
    }
  }

  Future<void> stop() async {
    try {
      await _channel.invokeMethod<bool>('stop');
    } catch (_) {}
    _started = false;
  }
}

class MotionReading {
  const MotionReading({
    required this.steps,
    required this.cadence,
    required this.heartRate,
    required this.serviceRunning,
  });

  factory MotionReading.empty() => const MotionReading(
        steps: 0, cadence: 0, heartRate: 0, serviceRunning: false);

  final int steps;
  final int cadence;
  final int heartRate;
  final bool serviceRunning;

  String get cadenceLabel => cadence > 0 ? '$cadence 步/分' : '—';
  String get heartLabel => heartRate > 0 ? '$heartRate bpm' : '—';
}
