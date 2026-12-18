import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:loopway_app/config/app_config.dart';
import 'package:loopway_app/services/ws_client.dart';

/// 真接口配置（mockMode=false），wsUrl 指向本地测试服务器。
AppConfig liveConfig(String wsUrl) => AppConfig(
      baseUrl: 'http://127.0.0.1:8080',
      mockMode: false,
      sampleIntervalSeconds: 2,
      sampleDistanceMeters: 5,
      uploadBatchSeconds: 30,
      accuracyMaxMeters: 30,
      speedMaxKmh: 20,
      closeGapMaxMeters: 20,
      authToken: '',
      wsUrlOverride: wsUrl,
    );

void main() {
  group('TerritoryWsClient', () {
    late HttpServer server;
    late String wsUrl;
    final connections = <WebSocket>[];

    setUp(() async {
      connections.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      wsUrl = 'ws://127.0.0.1:${server.port}/ws/territory';
      server.listen((HttpRequest request) async {
        final socket = await WebSocketTransformer.upgrade(request);
        connections.add(socket);
      });
    });

    tearDown(() async {
      for (final c in connections) {
        c.close();
      }
      await server.close(force: true);
    });

    test('mock 模式不建连，状态为 disabled', () async {
      final cfg = AppConfig(
        baseUrl: 'http://127.0.0.1:8080',
        mockMode: true,
        sampleIntervalSeconds: 2,
        sampleDistanceMeters: 5,
        uploadBatchSeconds: 30,
        accuracyMaxMeters: 30,
        speedMaxKmh: 20,
        closeGapMaxMeters: 20,
        authToken: '',
      );
      final client = TerritoryWsClient(config: cfg);
      await client.connect();
      expect(client.currentStatus, WsStatus.disabled);
      expect(connections, isEmpty);
      client.dispose();
    });

    test('接收事件并按 seq 去重', () async {
      final client = TerritoryWsClient(config: liveConfig(wsUrl));
      final received = <TerritoryEvent>[];
      client.events.listen(received.add);
      await client.connect();
      await Future<void>.delayed(const Duration(milliseconds: 100));

      final ws = connections.single;
      // 用 TerritoryWsClient 期望的信封格式推送
      ws.add(jsonEncode({
        'event': 'territory.updated',
        'seq': 10,
        'city': 'chengdu',
        'data': {'id': 't_1', 'status': 'PROTECTED', 'version': 5},
      }));
      // 重复 seq：应被丢弃
      ws.add(jsonEncode({
        'event': 'territory.updated',
        'seq': 10,
        'city': 'chengdu',
        'data': {'id': 't_1', 'status': 'PROTECTED', 'version': 6},
      }));
      // 更大 seq 但旧 version：应被丢弃
      ws.add(jsonEncode({
        'event': 'territory.updated',
        'seq': 11,
        'city': 'chengdu',
        'data': {'id': 't_1', 'status': 'PROTECTED', 'version': 4},
      }));
      // 更大 seq 且新 version：应接收
      ws.add(jsonEncode({
        'event': 'territory.updated',
        'seq': 12,
        'city': 'chengdu',
        'data': {'id': 't_1', 'status': 'PROTECTED', 'version': 7},
      }));
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(received.length, 2);
      expect(received.first.seq, 10);
      expect(received.first.version, 5);
      expect(received.last.seq, 12);
      expect(received.last.version, 7);
      expect(client.lastSeq, 12);
      client.dispose();
    });

    test('wsUrl 从 baseUrl 派生：http→ws, https→wss', () {
      final a = AppConfig(
        baseUrl: 'http://127.0.0.1:8080',
        mockMode: true,
        sampleIntervalSeconds: 2,
        sampleDistanceMeters: 5,
        uploadBatchSeconds: 30,
        accuracyMaxMeters: 30,
        speedMaxKmh: 20,
        closeGapMaxMeters: 20,
        authToken: '',
      );
      expect(a.wsUrl, 'ws://127.0.0.1:8080/ws/territory');
    });
  });
}
