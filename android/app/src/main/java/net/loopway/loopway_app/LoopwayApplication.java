package net.loopway.loopway_app;

import com.baidu.mapapi.base.BmfMapApplication;

/// 圈途 Android Application。
/// 继承插件提供的 BmfMapApplication 完成百度地图 SDK 初始化；
/// AK 由 AndroidManifest 的 com.baidu.lbsapi.API_KEY 注入。
/// Dart 侧 MapService 在启用地图时会调用 BMFMapSDK.setAgreePrivacy(true)；
/// 未配置 AK 时 SDK 初始化异常被插件内部吞掉，App 回退到占位地图层。
public class LoopwayApplication extends BmfMapApplication {
}
