import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 全局设置：目标 FPS 与多线程下载数。
///
/// - [threadCount] 1..32，默认 2；只对「之后新建」的下载任务生效，
///   已存在的任务沿用自己持久化的分片数，避免断点续传错乱。
/// - [targetFps] 通过 MethodChannel 设置 Android Window.preferredRefreshRate，
///   同时为应用内动画/刷新提供节流基准（见 [frameInterval]）。
class SettingsService extends ChangeNotifier {
  SettingsService._();
  static final SettingsService _instance = SettingsService._();
  factory SettingsService() => _instance;

  static const MethodChannel _channel =
      MethodChannel('com.xinfan.store/native');
  static const String _kFps = 'settings_target_fps_v1';
  static const String _kThreads = 'settings_thread_count_v1';

  static const int minThreads = 1;
  static const int maxThreads = 32;
  static const int defaultThreads = 2;
  static const List<int> fpsOptions = [30, 45, 60, 90, 120];
  static const int defaultFps = 60;

  int _targetFps = defaultFps;
  int _threadCount = defaultThreads;
  bool _ready = false;

  int get targetFps => _targetFps;
  int get threadCount => _threadCount;
  bool get ready => _ready;

  /// 应用内 UI 刷新/动画节流基准（每帧毫秒数）。
  Duration get frameInterval =>
      Duration(microseconds: (1000000 / _targetFps).round());

  /// 动画时长按 FPS 轻微缩放，低帧率下不显得拖沓。
  Duration animate([int ms = 380]) => Duration(
      milliseconds: (ms * (60 / _targetFps)).round().clamp(160, 700));

  Future<void> init() async {
    try {
      final sp = await SharedPreferences.getInstance();
      _targetFps = _clampFps(sp.getInt(_kFps) ?? defaultFps);
      _threadCount =
          (sp.getInt(_kThreads) ?? defaultThreads).clamp(minThreads, maxThreads);
    } catch (_) {}
    _ready = true;
    await applyFps();
    notifyListeners();
  }

  int _clampFps(int v) {
    if (fpsOptions.contains(v)) return v;
    return fpsOptions.reduce(
        (a, b) => (a - v).abs() < (b - v).abs() ? a : b);
  }

  Future<void> setFps(int v) async {
    _targetFps = _clampFps(v);
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setInt(_kFps, _targetFps);
    } catch (_) {}
    await applyFps();
    notifyListeners();
  }

  Future<void> setThreadCount(int v) async {
    _threadCount = v.clamp(minThreads, maxThreads);
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setInt(_kThreads, _threadCount);
    } catch (_) {}
    notifyListeners();
  }

  /// 设置 Android 窗口首选刷新率（API 21+；不支持的设备静默忽略）。
  Future<bool> applyFps() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>(
              'setPreferredFps', {'fps': _targetFps.toDouble()}) ??
          false;
    } on MissingPluginException catch (_) {
      return false;
    } on PlatformException catch (_) {
      return false;
    } catch (_) {
      return false;
    }
  }
}
