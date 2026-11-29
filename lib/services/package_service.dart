import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_item.dart';

/// 与 Android 原生通信：读取已安装包名 / 打开应用 / 调起安装器 / 解析 APK 包名。
/// MethodChannel 名称需与 MainActivity.kt 保持一致。
class PackageService extends ChangeNotifier {
  PackageService._();
  static final PackageService _instance = PackageService._();
  factory PackageService() => _instance;

  static const MethodChannel _channel =
      MethodChannel('com.xinfan.store/native');
  static const String _cacheKey = 'app_package_map_v1';

  final Set<String> _installed = <String>{};
  final Map<String, String> _packageCache = <String, String>{};
  bool _ready = false;

  bool get ready => _ready;
  Set<String> get installed => Set.unmodifiable(_installed);

  /// 刷新已安装包名集合。App 回到前台时调用，安装完 APK 立刻能看到「打开」。
  Future<void> refresh() async {
    await _loadCache();
    if (!Platform.isAndroid) {
      _ready = true;
      notifyListeners();
      return;
    }
    try {
      final list = await _channel.invokeMethod<List<dynamic>>(
          'getInstalledPackages');
      _installed
        ..clear()
        ..addAll((list ?? []).map((e) => e.toString()));
    } on PlatformException catch (_) {
      // 保持上一次结果，避免闪退式清空
    } catch (_) {}
    _ready = true;
    notifyListeners();
  }

  Future<void> _loadCache() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(_cacheKey);
      if (raw == null) return;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      _packageCache
        ..clear()
        ..addAll(m.map((k, v) => MapEntry(k, v.toString())));
    } catch (_) {}
  }

  /// JSON 里没写 package_name 时，下载完成后从 APK 读出包名并记住。
  Future<void> rememberPackage(String appId, String packageName) async {
    if (packageName.isEmpty) return;
    _packageCache[appId] = packageName;
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_cacheKey, jsonEncode(_packageCache));
    } catch (_) {}
    notifyListeners();
  }

  /// 从已下载的 APK 读取包名（PackageManager.getPackageArchiveInfo）。
  Future<String?> getApkPackageName(String path) async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>(
          'getApkPackageName', {'path': path});
    } catch (_) {
      return null;
    }
  }

  /// 解析某个应用实际使用的包名：
  /// JSON 的 package_name → 从 APK 读到的缓存 → 已安装包名里按 code 模糊匹配。
  String? packageOf(AppItem app) {
    if (app.packageName != null && app.packageName!.isNotEmpty) {
      return app.packageName;
    }
    final cached = _packageCache[app.id];
    if (cached != null && cached.isNotEmpty) return cached;

    final code = _normalize(app.id);
    if (code.length >= 3) {
      for (final p in _installed) {
        if (_normalize(p).contains(code)) return p;
      }
    }
    return null;
  }

  static String _normalize(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  bool isInstalled(String? packageName) =>
      packageName != null &&
      packageName.isNotEmpty &&
      _installed.contains(packageName);

  /// UI 统一用这个判断「已安装」。
  bool isInstalledApp(AppItem app) => isInstalled(packageOf(app));

  /// 读取已安装版本号（用于判断是否需要更新）。
  Future<String?> installedVersion(String packageName) async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>(
          'getInstalledVersion', {'package': packageName});
    } catch (_) {
      return null;
    }
  }

  /// 点击「打开」：按包名启动应用。
  Future<bool> openApp(String packageName) async {
    if (!Platform.isAndroid || packageName.isEmpty) return false;
    try {
      return await _channel.invokeMethod<bool>(
              'openApp', {'package': packageName}) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// 是否拥有「安装未知来源应用」权限（Android 8+）。
  Future<bool> canInstallPackages() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('canInstallPackages') ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<void> openInstallSettings() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('openInstallSettings');
    } catch (_) {}
  }

  /// 下载完成后调起手机端应用安装器。
  Future<bool> installApk(String filePath) async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>(
              'installApk', {'path': filePath}) ??
          false;
    } on PlatformException catch (_) {
      return false;
    } catch (_) {
      return false;
    }
  }
}
