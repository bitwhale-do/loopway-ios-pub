import 'dart:io';

import 'package:flutter_baidu_mapapi_base/flutter_baidu_mapapi_base.dart';
import 'package:flutter_baidu_mapapi_map/flutter_baidu_mapapi_map.dart';

import '../config/app_config.dart';

/// 百度地图 SDK 启动初始化。
/// Android 的 AK 在 AndroidManifest / gradle.properties 中配置；
/// Dart 侧只需设置隐私同意与坐标系。AK 未配置时不初始化，避免无谓报错。
abstract final class MapService {
  static Future<void> initialize(AppConfig config) async {
    if (!config.baiduMapEnabled) return;
    BMFMapSDK.setAgreePrivacy(true);
    if (Platform.isAndroid) {
      await BMFAndroidVersion.initAndroidVersion();
      BMFMapSDK.setCoordType(BMF_COORD_TYPE.BD09LL);
    } else if (Platform.isIOS) {
      // iOS 无 AndroidManifest 注入，AK 必须通过 Dart 侧 setApiKey 设置。
      // AK 由 --dart-define=LOOPWAY_IOS_BAIDU_AK 注入（不写入源码仓库）。
      final ak = config.baiduIosAk;
      if (ak.isNotEmpty) {
        BMFMapSDK.setApiKeyAndCoordType(ak, BMF_COORD_TYPE.BD09LL);
      } else {
        // 未配置 AK 时只设坐标系，避免 iOS 侧无谓鉴权报错。
        BMFMapSDK.setCoordType(BMF_COORD_TYPE.BD09LL);
      }
    }
  }
}
