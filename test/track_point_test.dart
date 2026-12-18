import 'package:flutter_test/flutter_test.dart';
import 'package:loopway_app/models/run_finish.dart';
import 'package:loopway_app/models/track_point.dart';
import 'package:loopway_app/utils/geo.dart';

void main() {
  test('TrackPoint.toJson 对齐 openapi.yaml 字段名', () {
    final point = TrackPoint(
      seq: 1,
      lng: 104.07,
      lat: 30.66,
      accuracyM: 12,
      speedMps: 2.8,
      recordedAt: DateTime.utc(2026, 12, 6, 8, 0, 0),
    );
    expect(
      point.toJson(),
      <String, dynamic>{
        'seq': 1,
        'lng': 104.07,
        'lat': 30.66,
        'accuracy_m': 12,
        'speed_mps': 2.8,
        'recorded_at': '2026-12-06T08:00:00.000Z',
      },
    );
  });

  test('track_hash 对同一序列稳定', () {
    final points = <TrackPoint>[
      TrackPoint(
        seq: 1,
        lng: 104.07,
        lat: 30.66,
        accuracyM: 9,
        recordedAt: DateTime.utc(2026, 12, 6, 8, 0, 0),
      ),
      TrackPoint(
        seq: 2,
        lng: 104.0701,
        lat: 30.6601,
        accuracyM: 9,
        recordedAt: DateTime.utc(2026, 12, 6, 8, 0, 2),
      ),
    ];
    expect(trackHash(points), trackHash(points));
    expect(trackHash(points).length, 8);
  });

  test('RunValidity 码与文案互转', () {
    expect(RunValidity.fromCode('VALID'), RunValidity.valid);
    expect(RunValidity.noClose.code, 'NO_CLOSE');
    expect(RunValidity.valid.label, '圈地成功');
  });
}
