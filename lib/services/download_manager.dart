import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_item.dart';
import 'app_size_service.dart';
import 'landing_resolver.dart';
import 'package_service.dart';
import 'settings_service.dart';

enum DownloadStatus {
  resolving,
  connecting,
  downloading,
  paused,
  completed,
  installing,
  installed,
  failed,
  canceled,
}

extension DownloadStatusX on DownloadStatus {
  String get label => switch (this) {
        DownloadStatus.resolving => '正在解析下载链接',
        DownloadStatus.connecting => '正在连接',
        DownloadStatus.downloading => '下载中',
        DownloadStatus.paused => '已暂停',
        DownloadStatus.completed => '下载完成',
        DownloadStatus.installing => '正在调起安装器',
        DownloadStatus.installed => '已安装',
        DownloadStatus.failed => '下载失败',
        DownloadStatus.canceled => '已取消',
      };

  bool get isActive =>
      this == DownloadStatus.resolving ||
      this == DownloadStatus.connecting ||
      this == DownloadStatus.downloading;

  bool get isStopped =>
      this == DownloadStatus.paused || this == DownloadStatus.canceled;

  bool get canCancel =>
      this == DownloadStatus.paused ||
      this == DownloadStatus.failed ||
      this == DownloadStatus.completed ||
      this == DownloadStatus.installing ||
      this == DownloadStatus.installed;
}

/// 一个下载分片：[start, end] 闭区间，独立文件、独立 Range 请求。
class _Chunk {
  final int index;
  final int start;
  final int end;
  final String path;
  int have = 0;

  _Chunk({required this.index, required this.start, required this.end,
      required this.path});

  int get size => end - start + 1;
}

class DownloadTask {
  final AppItem app;
  final VoidCallback onChanged;

  DownloadStatus status;
  int total = 0;
  int received = 0;
  double speed = 0; // B/s，所有分片合计
  Duration elapsed = Duration.zero;
  String? filePath;
  String? resolvedUrl;
  String? error;
  bool usingBackup = false;
  int lineIndex = 0;

  /// 本任务实际使用的线程数 / 分片数。
  /// 恢复时沿用旧值，避免设置变更后分片边界错位。
  int threadCount = SettingsService.defaultThreads;
  int chunkCount = 0; // 0 = 单线程普通流式下载

  final Set<CancelToken> tokens = <CancelToken>{};
  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastSample = DateTime.now();
  int _lastBytes = 0;

  DownloadTask({
    required this.app,
    required this.onChanged,
    this.status = DownloadStatus.connecting,
  });

  double get progress =>
      total > 0 ? (received / total).clamp(0.0, 1.0).toDouble() : 0.0;
  int get remaining => total > received ? total - received : 0;
  double? get etaSeconds =>
      speed > 0 && remaining > 0 ? remaining / speed : null;

  void setStatus(DownloadStatus s) {
    status = s;
    notify(force: true);
  }

  /// 高频节流：分片流每块都会调，避免整页无意义 rebuild。
  void notify({bool force = false}) {
    final now = DateTime.now();
    if (force || now.difference(_lastNotify).inMilliseconds >= 120) {
      _lastNotify = now;
      onChanged();
    }
  }

  void cancelAll([String reason = 'paused']) {
    for (final t in tokens.toList()) {
      try {
        if (!t.isCancelled) t.cancel(reason);
      } catch (_) {}
    }
    tokens.clear();
  }
}

/// 全局下载管理器：多线程分片、断点续传、暂停/继续、主备镜像中继、
/// 速度/耗时/ETA、跨启动任务恢复。
class DownloadManager extends ChangeNotifier {
  DownloadManager._();
  static final DownloadManager _instance = DownloadManager._();
  factory DownloadManager() => _instance;

  static const String _prefKey = 'download_tasks_v2';
  static const int _minChunkBytes = 512 * 1024;

  final LinkedHashMap<String, DownloadTask> _tasks =
      LinkedHashMap<String, DownloadTask>();

  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 45),
  ));

  Timer? _ticker;

  List<DownloadTask> get tasks => _tasks.values.toList().reversed.toList();
  DownloadTask? taskOf(String id) => _tasks[id];
  int get activeCount => _tasks.values.where((t) => t.status.isActive).length;
  int get taskCount => _tasks.length;

  /// App 启动时恢复历史任务 -> 全部置为「已暂停」，点继续即从中继位置续传。
  Future<void> restore() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getStringList(_prefKey) ?? <String>[];
      for (final s in raw) {
        try {
          final m = jsonDecode(s) as Map<String, dynamic>;
          final appMap = m['app'];
          if (appMap is! Map) continue;
          final app = AppItem.fromJson(Map<String, dynamic>.from(appMap));
          final t = DownloadTask(
            app: app,
            onChanged: notifyListeners,
            status: DownloadStatus.paused,
          );
          t.filePath = m['file_path']?.toString();
          t.resolvedUrl = m['resolved_url']?.toString();
          t.total = int.tryParse(m['total']?.toString() ?? '') ?? 0;
          t.elapsed = Duration(
              milliseconds:
                  int.tryParse(m['elapsed_ms']?.toString() ?? '') ?? 0);
          t.usingBackup = m['using_backup'] == true;
          t.lineIndex = int.tryParse(m['line_index']?.toString() ?? '') ?? 0;
          t.threadCount = (int.tryParse(m['thread_count']?.toString() ?? '') ??
                  SettingsService.defaultThreads)
              .clamp(SettingsService.minThreads, SettingsService.maxThreads);
          t.chunkCount =
              int.tryParse(m['chunk_count']?.toString() ?? '') ?? 0;

          if (t.filePath != null) {
            var anyPart = false;
            var sum = 0;
            if (t.chunkCount > 0) {
              for (var i = 0; i < t.chunkCount; i++) {
                final f = File('${t.filePath}.part$i');
                if (await f.exists()) {
                  anyPart = true;
                  sum += await f.length();
                }
              }
            }
            if (anyPart) {
              t.received = sum;
            } else {
              final f = File(t.filePath!);
              t.received = await f.exists() ? await f.length() : 0;
            }
          }
          if (t.total > 0 && t.received >= t.total) {
            t.status = DownloadStatus.completed;
          }
          _tasks[app.id] = t;
        } catch (_) {}
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<Directory> _apkDir() async {
    final base = await getExternalStorageDirectory() ??
        await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'apk'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<void> _persist() async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setStringList(
        _prefKey,
        _tasks.values
            .map((t) => jsonEncode({
                  'app': t.app.toJson(),
                  'file_path': t.filePath,
                  'resolved_url': t.resolvedUrl,
                  'total': t.total,
                  'elapsed_ms': t.elapsed.inMilliseconds,
                  'using_backup': t.usingBackup,
                  'line_index': t.lineIndex,
                  'thread_count': t.threadCount,
                  'chunk_count': t.chunkCount,
                }))
            .toList(),
      );
    } catch (_) {}
  }

  /// 新建下载任务。[restart] = true 会删除已下载文件与分片重新下载。
  Future<void> start(AppItem app, {bool restart = false}) async {
    if (app.openUrl || app.url.isEmpty) return;
    final existing = _tasks[app.id];
    if (existing != null && existing.status.isActive) return;

    late final DownloadTask task;
    if (existing == null || restart) {
      if (existing?.filePath != null) await _deleteFiles(existing!.filePath!);
      task = DownloadTask(app: app, onChanged: notifyListeners);
      task.threadCount = SettingsService().threadCount;
      _tasks[app.id] = task;
    } else {
      task = existing;
    }
    task.error = null;
    task.usingBackup = false;
    task.lineIndex = 0;
    notifyListeners();
    await _drive(task);
  }

  /// 暂停：取消全部分片请求，已写入的字节全部保留。
  Future<void> pause(String id) async {
    final t = _tasks[id];
    if (t == null || !t.status.isActive) return;
    t.setStatus(DownloadStatus.paused);
    t.cancelAll('paused');
    t.speed = 0;
    t.notify(force: true);
    notifyListeners();
    await _persist();
  }

  /// 继续 / 中继下载：从各分片已有长度发 Range 请求续传。
  Future<void> resume(String id) async {
    final t = _tasks[id];
    if (t == null || t.status.isActive) return;
    t.error = null;
    notifyListeners();
    await _drive(t);
  }

  /// 取消任务（调用方必须先弹二次确认）。删除 APK 与全部分片并移除任务。
  Future<void> cancel(String id) async {
    final t = _tasks.remove(id);
    if (t == null) return;
    t.setStatus(DownloadStatus.canceled);
    t.cancelAll('canceled');
    if (t.filePath != null) await _deleteFiles(t.filePath!);
    t.notify(force: true);
    await _persist();
    notifyListeners();
  }

  Future<void> _deleteFiles(String filePath) async {
    try {
      final f = File(filePath);
      if (await f.exists()) await f.delete();
    } catch (_) {}
    try {
      final dir = Directory(p.dirname(filePath));
      final prefix = '${p.basename(filePath)}.part';
      await for (final e in dir.list()) {
        if (e is File && p.basename(e.path).startsWith(prefix)) {
          await e.delete();
        }
      }
    } catch (_) {}
  }

  /// 调起手机端应用安装器。
  Future<bool> install(String id) async {
    final t = _tasks[id];
    if (t == null || t.filePath == null) return false;
    if (!await File(t.filePath!).exists()) return false;

    final pkg = PackageService();
    if (!await pkg.canInstallPackages()) {
      await pkg.openInstallSettings();
      return false;
    }
    final ok = await pkg.installApk(t.filePath!);
    if (ok) {
      t.status = DownloadStatus.installing;
      t.notify(force: true);
      await _persist();
    }
    return ok;
  }

  /// App 回到前台：把已调起安装且确实装上的任务标记为已安装。
  void syncInstalledState() {
    final pkg = PackageService();
    var changed = false;
    for (final t in _tasks.values) {
      if (t.status == DownloadStatus.installing &&
          pkg.isInstalledApp(t.app)) {
        t.status = DownloadStatus.installed;
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }

  void _fail(DownloadTask t, String msg) {
    t.error = msg;
    t.status = DownloadStatus.failed;
    t.speed = 0;
    t.notify(force: true);
    notifyListeners();
    _persist();
  }

  /// 速度 / 耗时统一在这里算：所有分片的字节自然求和，暂停期间不计时。
  void _ensureTicker() {
    if (_ticker != null) return;
    _ticker = Timer.periodic(const Duration(milliseconds: 500), (_) {
      var any = false;
      final now = DateTime.now();
      for (final t in _tasks.values) {
        if (t.status != DownloadStatus.downloading) {
          t.speed = 0;
          continue;
        }
        any = true;
        final dt = now.difference(t._lastSample).inMicroseconds / 1000000.0;
        if (dt > 0) {
          final delta = t.received - t._lastBytes;
          final instant = (delta / dt).clamp(0.0, double.infinity).toDouble();
          t.speed = t.speed <= 0 ? instant : t.speed * 0.6 + instant * 0.4;
          t.elapsed += Duration(microseconds: (dt * 1000000).round());
        }
        t._lastSample = now;
        t._lastBytes = t.received;
        t.notify();
      }
      if (!any) {
        _ticker?.cancel();
        _ticker = null;
      }
      notifyListeners();
    });
  }

  Future<void> _drive(DownloadTask t) async {
    // 1) version_url = true：静默 WebView 访问落地页，拿临时签名下载链接
    if (t.app.versionUrl && t.resolvedUrl == null) {
      t.setStatus(DownloadStatus.resolving);
      String? url;
      try {
        url = await LandingResolver.instance.resolve(t.app);
      } catch (e) {
        _fail(t, '落地页解析异常：$e');
        return;
      }
      if (url == null || url.isEmpty) {
        _fail(t, '未能从落地页获取下载链接，可改用「浏览器打开」');
        return;
      }
      t.resolvedUrl = url;
      await _persist();
    }

    // 2) 落盘路径
    try {
      final dir = await _apkDir();
      t.filePath = p.join(dir.path, t.app.fileName);
    } catch (e) {
      _fail(t, '无法创建下载目录：$e');
      return;
    }

    // 3) 候选线路：主链接 → GitHub 加速镜像 → 直连 → backup_url
    final candidates = <String>[];
    if (t.resolvedUrl != null && t.resolvedUrl!.isNotEmpty) {
      candidates.add(t.resolvedUrl!);
      final backup = t.app.backupUrl;
      if (backup != null && backup.isNotEmpty && backup != t.resolvedUrl) {
        candidates.add(backup);
      }
    } else {
      candidates.addAll(t.app.downloadCandidates());
    }
    if (candidates.isEmpty) {
      _fail(t, '没有可用的下载地址');
      return;
    }

    // 4) 自动探测真实总大小（HEAD / Range bytes=0-0），并回写缓存
    t.setStatus(DownloadStatus.connecting);
    final probed = await _probeTotal(candidates, t.lineIndex);
    if (probed != null && probed > 0) {
      t.total = probed;
      await AppSizeService().put(t.app.url, probed);
    } else if (t.total <= 0 && t.app.size != null) {
      t.total = t.app.size!; // 探测失败才用 JSON 里的兜底值
    }

    // 5) 分片并并发下载；不支持 Range / 探测不到大小时退化为单线程
    final int n;
    if (t.chunkCount > 0) {
      n = t.chunkCount; // 恢复旧任务，沿用原分片边界
    } else {
      n = _chunkCount(t.total, t.threadCount);
    }

    if (n > 1 && t.total > 0) {
      t.chunkCount = n;
      final unsupported = await _downloadMulti(t, candidates, n);
      if (t.status.isStopped || t.status == DownloadStatus.completed) return;
      if (!unsupported) return; // 已完成或已失败
      // 服务端不支持 Range：清掉分片，退化单线程
      await _deleteParts(t.filePath!);
      t.chunkCount = 0;
      t.received = 0;
    } else {
      t.chunkCount = 0;
    }

    if (t.status.isStopped) return;
    await _downloadSingle(t, candidates);
  }

  static int _chunkCount(int total, int threads) {
    if (total <= 0 || threads <= 1) return 1;
    final bySize = total ~/ _minChunkBytes;
    return threads.clamp(1, bySize < 1 ? 1 : bySize);
  }

  /// 用 HEAD / Range 探测总大小；遍历候选线路，成功即止。
  Future<int?> _probeTotal(List<String> urls, int from) async {
    final start = from > 0 && from < urls.length ? from : 0;
    for (var i = start; i < urls.length; i++) {
      final url = urls[i];
      // a) HEAD
      try {
        final head = await _dio.head<dynamic>(
          url,
          options: Options(
            followRedirects: true,
            validateStatus: (c) => c != null && c >= 200 && c < 400,
          ),
        );
        final n = int.tryParse(head.headers.value('content-length') ?? '');
        if (n != null && n > 0) return n;
      } catch (_) {}
      // b) Range 0-0，流式响应拿到 headers 立刻取消，不读正文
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
          final n = m == null ? null : int.tryParse(m.group(1)!);
          if (n != null && n > 0) return n;
        }
        final n = int.tryParse(resp.headers.value('content-length') ?? '');
        if (n != null && n > 0) return n;
      } catch (_) {
      } finally {
        try {
          if (!token.isCancelled) token.cancel('probe done');
        } catch (_) {}
      }
    }
    return null;
  }

  Future<void> _deleteParts(String filePath) async {
    try {
      final dir = Directory(p.dirname(filePath));
      final prefix = '${p.basename(filePath)}.part';
      await for (final e in dir.list()) {
        if (e is File && p.basename(e.path).startsWith(prefix)) {
          await e.delete();
        }
      }
    } catch (_) {}
  }

  /// 多线程分片下载。返回 true 表示「服务端不支持 Range，需退化单线程」。
  Future<bool> _downloadMulti(
      DownloadTask t, List<String> candidates, int n) async {
    final base = t.total ~/ n;
    final chunks = <_Chunk>[];
    for (var i = 0; i < n; i++) {
      final start = i * base;
      final end = i == n - 1 ? t.total - 1 : (i + 1) * base - 1;
      chunks.add(_Chunk(
          index: i, start: start, end: end, path: '${t.filePath}.part$i'));
    }

    t.received = 0;
    for (final c in chunks) {
      final f = File(c.path);
      c.have = await f.exists() ? await f.length() : 0;
      if (c.have > c.size) {
        await f.delete();
        c.have = 0;
      }
      t.received += c.have;
    }

    t._lastSample = DateTime.now();
    t._lastBytes = t.received;
    t.setStatus(DownloadStatus.downloading);
    _ensureTicker();

    final errors = <String>[];
    var unsupported = false;

    await Future.wait(chunks.map((c) async {
      if (c.have >= c.size) return; // 该分片已续传完成
      try {
        await _downloadChunk(t, c, candidates);
      } on _RangeUnsupported catch (_) {
        unsupported = true;
      } catch (e) {
        if (!t.status.isStopped && e is! DioException) {
          errors.add('分片 ${c.index}: $e');
        } else if (e is DioException && e.type != DioExceptionType.cancel) {
          errors.add('分片 ${c.index}: ${e.message ?? e.type.name}');
        }
      }
    }));

    if (t.status.isStopped) return false;
    if (unsupported) return true;
    if (errors.isNotEmpty) {
      _fail(t, '下载失败：${errors.first}');
      return false;
    }

    // 全部完成 -> 校验并合并
    for (final c in chunks) {
      final f = File(c.path);
      final len = await f.exists() ? await f.length() : 0;
      if (len != c.size) {
        _fail(t, '分片 ${c.index} 不完整（$len/${c.size}），请重试续传');
        return false;
      }
    }

    t.setStatus(DownloadStatus.connecting);
    try {
      final out = File(t.filePath!).openWrite();
      for (final c in chunks) {
        await out.addStream(File(c.path).openRead().cast<List<int>>());
      }
      await out.close();
      await _deleteParts(t.filePath!);
    } catch (e) {
      _fail(t, '合并分片失败：$e');
      return false;
    }
    await _complete(t);
    return false;
  }

  Future<void> _downloadChunk(
      DownloadTask t, _Chunk c, List<String> candidates) async {
    if (t.status.isStopped) return;
    final file = File(c.path);

    final startLine = t.lineIndex > 0 && t.lineIndex < candidates.length
        ? t.lineIndex
        : 0;
    Object? lastError;

    for (var i = startLine; i < candidates.length; i++) {
      if (t.status.isStopped) return;
      // 换线路时按已写入字节重新计算，避免重复下载或拼接错位
      final start = c.start + c.have;
      if (start > c.end) return;
      final url = candidates[i];
      final token = CancelToken();
      t.tokens.add(token);
      // 多分片并发，只向前推进线路序号，避免互相覆盖回退
      if (i > t.lineIndex) {
        t.lineIndex = i;
        t.usingBackup = i > 0;
      }
      RandomAccessFile? raf;
      try {
        final resp = await _dio.get<ResponseBody>(
          url,
          cancelToken: token,
          options: Options(
            responseType: ResponseType.stream,
            followRedirects: true,
            receiveTimeout: const Duration(seconds: 45),
            validateStatus: (c) => c != null && c >= 200 && c < 400,
            headers: <String, dynamic>{'Range': 'bytes=$start-${c.end}'},
          ),
        );
        if (token.isCancelled) return;
        if (resp.statusCode != 206) {
          throw _RangeUnsupported();
        }
        raf = await file.open(mode: FileMode.writeOnlyAppend);
        await for (final chunk in resp.data!.stream) {
          if (token.isCancelled || t.status.isStopped) break;
          await raf.writeFrom(chunk);
          t.received += chunk.length;
          c.have += chunk.length;
          t.notify();
        }
        await raf.close();
        raf = null;
        if (token.isCancelled || t.status.isStopped) return;
        if (c.have >= c.size) return; // 完成
        // 流提前结束：换下一条线路继续 Range 续传
        lastError = StateError('数据流提前结束');
      } on _RangeUnsupported {
        rethrow;
      } on DioException catch (e) {
        if (e.type == DioExceptionType.cancel || t.status.isStopped) return;
        lastError = e;
      } catch (e) {
        if (t.status.isStopped) return;
        lastError = e;
      } finally {
        try {
          await raf?.close();
        } catch (_) {}
        t.tokens.remove(token);
      }
    }
    if (lastError != null && !t.status.isStopped) throw lastError!;
  }

  /// 单线程流式下载（不支持 Range / 探测不到总大小时的退路）。
  Future<void> _downloadSingle(DownloadTask t, List<String> candidates) async {
    final file = File(t.filePath!);
    int start = await file.exists() ? await file.length() : 0;
    if (t.total > 0 && start > t.total) {
      try {
        await file.delete();
      } catch (_) {}
      start = 0;
    }
    t.received = start;
    t._lastSample = DateTime.now();
    t._lastBytes = start;

    final first = t.lineIndex > 0 && t.lineIndex < candidates.length
        ? t.lineIndex
        : 0;
    for (var i = first; i < candidates.length; i++) {
      if (t.status.isStopped) return;
      t.lineIndex = i;
      t.usingBackup = i > 0;
      t.setStatus(DownloadStatus.connecting);
      // 每条线路都从「文件当前长度」续传，切镜像不丢已下载字节
      start = await file.exists() ? await file.length() : 0;
      try {
        await _singleOnce(t, file, candidates[i], start);
        if (t.status.isStopped) return;
        await _complete(t);
        return;
      } on DioException catch (e) {
        if (e.type == DioExceptionType.cancel || t.status.isStopped) return;
        if (i + 1 < candidates.length) continue;
        _fail(t, '下载失败：${e.message ?? e.type.name}');
        return;
      } catch (e) {
        if (t.status.isStopped) return;
        if (i + 1 < candidates.length) continue;
        _fail(t, '下载失败：$e');
        return;
      }
    }
    _fail(t, '没有可用的下载地址');
  }

  Future<void> _singleOnce(
      DownloadTask t, File file, String url, int start) async {
    final token = CancelToken();
    t.tokens.add(token);
    RandomAccessFile? raf;
    try {
      final resp = await _dio.get<ResponseBody>(
        url,
        cancelToken: token,
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: true,
          receiveTimeout: const Duration(seconds: 45),
          validateStatus: (c) => c != null && c >= 200 && c < 400,
          headers: start > 0
              ? <String, dynamic>{'Range': 'bytes=$start-'}
              : null,
        ),
      );
      if (token.isCancelled) return;

      final append = resp.statusCode == 206 && start > 0;
      var writeStart = start;
      if (start > 0 && !append) {
        // 服务端忽略 Range：从头重下，避免拼接出坏 APK
        await raf?.close();
        raf = null;
        try {
          await file.delete();
        } catch (_) {}
        writeStart = 0;
        t.received = 0;
      }

      int? full;
      final cr = resp.headers.value('content-range');
      if (cr != null) {
        final m = RegExp(r'/\s*(\d+)\s*$').firstMatch(cr);
        if (m != null) full = int.tryParse(m.group(1)!);
      }
      final cl = int.tryParse(resp.headers.value('content-length') ?? '');
      if (full != null) {
        t.total = full;
      } else if (cl != null && !append) {
        t.total = cl;
      }
      if (t.total > 0) {
        await AppSizeService().put(t.app.url, t.total);
      }

      t.setStatus(DownloadStatus.downloading);
      _ensureTicker();
      raf = await file.open(
          mode: append ? FileMode.writeOnlyAppend : FileMode.write);
      await for (final chunk in resp.data!.stream) {
        if (token.isCancelled || t.status.isStopped) break;
        await raf.writeFrom(chunk);
        t.received += chunk.length;
        t.notify();
      }
      await raf.close();
      raf = null;
      if (token.isCancelled || t.status.isStopped) return;
      if (t.total > 0 && t.received < t.total) {
        throw StateError('数据流提前结束（${t.received}/${t.total}）');
      }
    } finally {
      try {
        await raf?.close();
      } catch (_) {}
      t.tokens.remove(token);
    }
    // 未写完的残片保留，下次续传；此处不抛，由外层决定切线路
    if (t.total > 0 && t.received < t.total && !t.status.isStopped) {
      throw StateError('等待切换线路续传');
    }
  }

  Future<void> _complete(DownloadTask t) async {
    final f = File(t.filePath!);
    final len = await f.exists() ? await f.length() : 0;
    if (len == 0) {
      _fail(t, '下载内容为空');
      return;
    }
    if (t.total <= 0) t.total = len;
    t.received = len;
    await AppSizeService().put(t.app.url, len);
    t.speed = 0;
    t.status = DownloadStatus.completed;
    t.notify(force: true);
    notifyListeners();
    await _persist();

    // JSON 未写 package_name 时，从 APK 反查并记住，供「已安装 / 打开」使用
    if (t.app.packageName == null || t.app.packageName!.isEmpty) {
      final name = await PackageService().getApkPackageName(t.filePath!);
      if (name != null && name.isNotEmpty) {
        await PackageService().rememberPackage(t.app.id, name);
      }
    }
  }
}

/// 服务端不返回 206：整体退化为单线程下载。
class _RangeUnsupported implements Exception {
  const _RangeUnsupported();
}
