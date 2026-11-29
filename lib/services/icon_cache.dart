import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 应用图标落盘缓存：首次网络加载后写进应用私有目录，
/// 下次打开 App 直接命中本地文件，不再走网络。
class IconCache {
  IconCache._();
  static final IconCache _instance = IconCache._();
  factory IconCache() => _instance;

  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 8),
    receiveTimeout: const Duration(seconds: 12),
    responseType: ResponseType.bytes,
  ));

  final Map<String, File> _memory = <String, File>{};
  final Map<String, Future<File?>> _inflight = <String, Future<File?>>{};
  Directory? _dir;

  Future<Directory> _cacheDir() async {
    final d = _dir;
    if (d != null) return d;
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'icon_cache'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return _dir = dir;
  }

  /// 稳定的字符串哈希（djb2），避免引入额外依赖。
  static String _hash(String s) {
    var h = 5381;
    for (final unit in s.codeUnits) {
      h = ((h << 5) + h + unit) & 0x7fffffff;
    }
    return '${h.toRadixString(16)}_${s.length}';
  }

  Future<File> _fileFor(String url) async =>
      File(p.join((await _cacheDir()).path, '${_hash(url)}.img'));

  /// 同步查内存里已命中的缓存（build 里用，避免一帧闪烁）。
  File? peek(String url) => _memory[url];

  /// 返回本地缓存文件；未命中则联网下载并落盘，失败返回 null。
  Future<File?> get(String url) {
    if (url.isEmpty) return Future.value(null);
    final hit = _memory[url];
    if (hit != null) return Future.value(hit);
    final running = _inflight[url];
    if (running != null) return running;

    final f = _fetch(url);
    _inflight[url] = f;
    return f.whenComplete(() => _inflight.remove(url));
  }

  Future<File?> _fetch(String url) async {
    final file = await _fileFor(url);
    try {
      if (await file.exists() && await file.length() > 0) {
        _memory[url] = file;
        return file;
      }
      final resp = await _dio.get<List<int>>(url);
      final bytes = resp.data;
      if (bytes == null || bytes.isEmpty) return null;
      // 先写临时文件再原子改名，避免中断留下半张图
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(file.path);
      _memory[url] = file;
      return file;
    } catch (_) {
      return null;
    }
  }

  /// 缓存统计：文件数 / 总字节。
  Future<IconCacheStats> stats() async {
    try {
      final dir = await _cacheDir();
      var files = 0;
      var bytes = 0;
      await for (final e in dir.list()) {
        if (e is File && !e.path.endsWith('.tmp')) {
          files++;
          bytes += await e.length();
        }
      }
      return IconCacheStats(files: files, bytes: bytes);
    } catch (_) {
      return const IconCacheStats(files: 0, bytes: 0);
    }
  }

  Future<void> clear() async {
    _memory.clear();
    _inflight.clear();
    try {
      final dir = await _cacheDir();
      await for (final e in dir.list()) {
        if (e is File) await e.delete();
      }
    } catch (_) {}
  }
}

class IconCacheStats {
  final int files;
  final int bytes;

  const IconCacheStats({required this.files, required this.bytes});
}
