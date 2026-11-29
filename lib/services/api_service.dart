import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_item.dart';

class ApiService {
  ApiService._();
  static final ApiService _instance = ApiService._();
  factory ApiService() => _instance;

  /// 数据接口（你给的地址）。
  static const String dataUrl =
      'https://v4.gh-proxy.com/https://raw.githubusercontent.com/yegaoteng/chat2/refs/heads/main/gj.json';

  /// 内置兜底数据：接口 403 / 超时 / 解析失败时仍能看到完整列表。
  static const String fallbackAsset = 'assets/gj.json';

  /// 内置数据里相对路径（./ico/x.png、app/x.apk）的展开基址。
  /// 换成你自己的仓库地址即可。
  static const String fallbackBase =
      'https://v4.gh-proxy.com/https://raw.githubusercontent.com/yegaoteng/chat2/refs/heads/main/gj.json';

  static const String _customUrlKey = 'custom_data_url_v1';

  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 12),
    receiveTimeout: const Duration(seconds: 20),
    responseType: ResponseType.plain,
    headers: const {
      'User-Agent': 'Mozilla/5.0 (Linux; Android 13; Mobile) XinfanStore/1.0',
      'Accept': 'application/json, text/plain, */*',
    },
  ));

  StoreData? _cache;
  bool _usingFallback = false;
  String? _customUrl;

  bool get usingFallback => _usingFallback;
  StoreData? get cached => _cache;
  String get effectiveUrl => _customUrl ?? dataUrl;

  Future<void> loadCustomUrl() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final v = sp.getString(_customUrlKey);
      if (v != null && v.isNotEmpty) _customUrl = v;
    } catch (_) {}
  }

  Future<void> setCustomUrl(String? url) async {
    _customUrl = (url == null || url.trim().isEmpty) ? null : url.trim();
    _cache = null;
    try {
      final sp = await SharedPreferences.getInstance();
      if (_customUrl == null) {
        await sp.remove(_customUrlKey);
      } else {
        await sp.setString(_customUrlKey, _customUrl!);
      }
    } catch (_) {}
  }

  /// [force] = true 强制重新拉取（下拉刷新 / 检查更新）。
  Future<StoreData> fetch({bool force = false}) async {
    if (!force && _cache != null) return _cache!;
    try {
      final resp = await _dio.get<String>(effectiveUrl);
      dynamic body = resp.data;
      if (body is String) body = jsonDecode(body);
      final data = StoreData.parse(body, baseUrl: effectiveUrl);
      if (data.apps.isEmpty) throw const FormatException('empty apps');
      _usingFallback = false;
      return _cache = data;
    } catch (_) {
      // 远程接口异常：gh-proxy 节点 403 时自动回退到随包内置列表
      final local = await rootBundle.loadString(fallbackAsset);
      final data = StoreData.parse(jsonDecode(local), baseUrl: fallbackBase);
      _usingFallback = true;
      return _cache = data;
    }
  }
}
