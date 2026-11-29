import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_item.dart';

/// 应用大小自动探测：不再信 JSON 里的 size 字段，改为对下载链接发
/// HEAD（或 `Range: bytes=0-0` 回退）读取真实 Content-Length / Content-Range，
/// 结果持久化，下次打开直接命中缓存。
class AppSizeService extends ChangeNotifier {
  AppSizeService._();
  static final AppSizeService _instance = AppSizeService._();
  factory AppSizeService() => _instance;

  static const String _prefKey = 'app_size_probe_v1';

  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 8),
    receiveTimeout: const Duration(seconds: 10),
  ));

  final Map<String, int> _cache = <String, int>{};
  final Map<String, Future<int?>> _inflight = <String, Future<int?>>{};
  bool _ready = false;

  bool get ready => _ready;

  Future<void> init() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(_prefKey);
      if (raw != null) {
        final m = jsonDecode(raw) as Map<String, dynamic>;
        _cache
          ..clear()
          ..addAll(m.map((k, v) => MapEntry(k, int.tryParse('$v') ?? 0)))
          ..removeWhere((_, v) => v <= 0);
      }
    } catch (_) {}
    _ready = true;
    notifyListeners();
  }

  static String _key(String url) {
    var h = 5381;
    for (final u in url.codeUnits) {
      h = ((h << 5) + h + u) & 0x7fffffff;
    }
    return '${h.toRadixString(16)}_${url.length}';
  }

  /// 已缓存的值（同步），没有返回 null。
  int? peek(String url) => _cache[_key(url)];

  /// 探测大小。命中缓存直接返回；失败返回 null，由 UI 回退到 JSON 的 size。
  Future<int?> sizeOf(AppItem app) {
    // 落地页返回的是网页而不是 APK，探测到的 Content-Length 无意义
    if (app.url.isEmpty || app.openUrl || app.versionUrl) {
      return Future.value(null);
    }
    final url = app.url;
    final hit = peek(url);
    if (hit != null) return Future.value(hit);
    final running = _inflight[url];
    if (running != null) return running;

    final f = _probe(url);
    _inflight[url] = f;
    return f.whenComplete(() => _inflight.remove(url));
  }

  /// 下载管理器拿到真实总大小后回写，避免卡片再发一次探测请求。
  Future<void> put(String url, int bytes) async {
    if (url.isEmpty || bytes <= 0) return;
    if (_cache[_key(url)] == bytes) return;
    _cache[_key(url)] = bytes;
    notifyListeners();
    await _save();
  }

  Future<int?> _probe(String url) async {
    int? total;

    // 1) HEAD 最快，读 Content-Length
    try {
      final head = await _dio.head<dynamic>(
        url,
        options: Options(
          followRedirects: true,
          validateStatus: (c) => c != null && c >= 200 && c < 400,
        ),
      );
      total = _parseLength(head.headers.value('content-length'));
    } catch (_) {}

    // 2) 很多 CDN 禁 HEAD，用 Range: bytes=0-0 拿 Content-Range 的 /总大小。
    //    必须用 stream 响应：服务端若忽略 Range 返回 200，绝不能把整个
    //    APK 读进内存，拿到 headers 后立刻 cancel 连接。
    if (total == null) {
      final token = CancelToken();
      try {
        final resp = await _dio.get<ResponseBody>(
          url,
          cancelToken: token,
          options: Options(
            responseType: ResponseType.stream,
            followRedirects: true,
            validateStatus: (c) => c != null && c >= 200 && c < 400,
            headers: <String, dynamic>{'Range': 'bytes=0-0'},
          ),
        );
        final cr = resp.headers.value('content-range');
        if (cr != null) {
          final m = RegExp(r'/\s*(\d+)\s*$').firstMatch(cr);
          if (m != null) total = int.tryParse(m.group(1)!);
        }
        // 服务端忽略 Range 且返回 Content-Length 时的兜底
        total ??= _parseLength(resp.headers.value('content-length'));
      } catch (_) {
      } finally {
        try {
          if (!token.isCancelled) token.cancel('size probe done');
        } catch (_) {}
      }
    }

    if (total != null && total > 0) {
      await put(url, total);
      return total;
    }
    return null;
  }

  static int? _parseLength(String? v) {
    final n = int.tryParse(v ?? '');
    return (n != null && n > 0) ? n : null;
  }

  Future<void> _save() async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_prefKey, jsonEncode(_cache));
    } catch (_) {}
  }

  Future<int> count() async {
    if (!_ready) await init();
    return _cache.length;
  }

  Future<void> clear() async {
    _cache.clear();
    _inflight.clear();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.remove(_prefKey);
    } catch (_) {}
    notifyListeners();
  }
}
