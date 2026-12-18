// ignore: deprecated_member_use // Flutter 3.50 建议迁往 material_ui，MVP 沿用 SDK 内置 Material
import 'package:flutter_test/flutter_test.dart';

import 'package:loopway_app/utils/coord.dart';

void main() {
  test('WGS84 → BD09LL 北京坐标落在公开参考值附近', () {
    // 天安门 WGS84 参考值（116.397428, 39.90923），
    // BD09LL 结果约 (116.41004, 39.91697)；GCJ02 中间值约 (116.40387, 39.91090)。
    final bd = LoopwayCoord.wgs84ToBd09(116.397428, 39.90923);
    expect((bd.lng - 116.41004).abs(), lessThan(0.0005));
    expect((bd.lat - 39.91697).abs(), lessThan(0.0005));
  });

  test('境外坐标不做偏移', () {
    final bd = LoopwayCoord.wgs84ToBd09(-122.4194, 37.7749);
    expect(bd.lng, -122.4194);
    expect(bd.lat, 37.7749);
  });

  test('成都领地中心转换后保持合理偏移', () {
    final bd = LoopwayCoord.wgs84ToBd09(104.07, 30.67);
    expect(bd.lng, greaterThan(104.07));
    expect(bd.lng, lessThan(104.09));
    expect(bd.lat, greaterThan(30.67));
    expect(bd.lat, lessThan(30.69));
  });
}
