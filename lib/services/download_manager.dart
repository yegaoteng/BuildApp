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
import 'landing_resolver.dart';
import 'package_service.dart';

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

  bool get canCancel =>
      this == DownloadStatus.paused ||
      this == DownloadStatus.failed ||
      this == DownloadStatus.completed ||
      this == DownloadStatus.installing ||
      this == DownloadStatus.installed;
}

class _Sample {
  final DateTime at;
  final int bytes;
  const _Sample(this.at, this.bytes);
}

class DownloadTask {
  final AppItem app;
  final VoidCallback onChanged;

  DownloadStatus status;
  int total = 0;
  int received = 0;
  double speed = 0; // B/s
  Duration elapsed = Duration.zero;
  String? filePath;
  String? resolvedUrl;
  String? error;
  bool usingBackup = false;
  int lineIndex = 0; // 当前使用的候选线路下标（镜像中继）

  CancelToken? cancelToken;
  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);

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

  /// 高频节流：下载流每块都会调，避免整页无意义 rebuild。
  void notify({bool force = false}) {
    final now = DateTime.now();
    if (force || now.difference(_lastNotify).inMilliseconds >= 120) {
      _lastNotify = now;
      onChanged();
    }
  }
}

/// 全局下载管理器：断点续传、暂停/继续、主备线路中继、速度/耗时/ETA。
class DownloadManager extends ChangeNotifier {
  DownloadManager._();
  static final DownloadManager _instance = DownloadManager._();
  factory DownloadManager() => _instance;

  static const String _prefKey = 'download_tasks_v1';

  final LinkedHashMap<String, DownloadTask> _tasks =
      LinkedHashMap<String, DownloadTask>();

  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 45),
  ));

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
              milliseconds: int.tryParse(m['elapsed_ms']?.toString() ?? '') ?? 0);
          t.usingBackup = m['using_backup'] == true;
          t.lineIndex = int.tryParse(m['line_index']?.toString() ?? '') ?? 0;
          if (t.filePath != null) {
            final f = File(t.filePath!);
            t.received = await f.exists() ? await f.length() : 0;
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
                }))
            .toList(),
      );
    } catch (_) {}
  }

  /// 新建下载任务。[restart] = true 会删除已下载文件重新下载。
  Future<void> start(AppItem app, {bool restart = false}) async {
    if (app.openUrl || app.url.isEmpty) return;
    final existing = _tasks[app.id];
    if (existing != null && existing.status.isActive) return;

    late final DownloadTask task;
    if (existing == null || restart) {
      if (existing?.filePath != null) {
        try {
          final f = File(existing!.filePath!);
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
      task = DownloadTask(app: app, onChanged: notifyListeners);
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

  /// 暂停：CancelToken 取消当前流式请求，已写入的字节全部保留。
  Future<void> pause(String id) async {
    final t = _tasks[id];
    if (t == null || !t.status.isActive) return;
    t.cancelToken?.cancel('paused');
    t.cancelToken = null;
    t.status = DownloadStatus.paused;
    t.speed = 0;
    t.notify(force: true);
    notifyListeners();
    await _persist();
  }

  /// 继续 / 中继下载：从文件已有长度发 Range 请求续传。
  Future<void> resume(String id) async {
    final t = _tasks[id];
    if (t == null || t.status.isActive) return;
    t.error = null;
    notifyListeners();
    await _drive(t);
  }

  /// 取消任务（调用方必须先弹二次确认）。删除临时文件并移除任务。
  Future<void> cancel(String id) async {
    final t = _tasks.remove(id);
    if (t == null) return;
    t.cancelToken?.cancel('canceled');
    t.cancelToken = null;
    t.status = DownloadStatus.canceled;
    if (t.filePath != null) {
      try {
        final f = File(t.filePath!);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    t.notify(force: true);
    await _persist();
    notifyListeners();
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
    //    gh-proxy 节点 403 / 解析失败时自动中继，已下载字节不丢弃（Range 续传）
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

    final start = t.lineIndex > 0 && t.lineIndex < candidates.length
        ? t.lineIndex
        : 0;
    for (var i = start; i < candidates.length; i++) {
      t.lineIndex = i;
      t.usingBackup = i > 0;
      t.setStatus(DownloadStatus.connecting);
      try {
        await _downloadOnce(t, candidates[i]);
        if (t.status == DownloadStatus.completed) {
          notifyListeners();
          return;
        }
        return; // 暂停 / 取消
      } on DioException catch (e) {
        // Dio 5.x 的取消令牌没有「传入异常对象判取消」的静态方法；
        // 暂停 / 取消触发的异常用 type == DioExceptionType.cancel 判断。
        if (e.type == DioExceptionType.cancel ||
            t.status == DownloadStatus.paused ||
            t.status == DownloadStatus.canceled) {
          return;
        }
        if (i + 1 < candidates.length) {
          t.setStatus(DownloadStatus.connecting);
          continue; // 切换备用线路，Range 从已下载字节继续
        }
        _fail(t, '下载失败：${e.message ?? e.type.name}');
        return;
      } catch (e) {
        if (t.status == DownloadStatus.paused ||
            t.status == DownloadStatus.canceled) {
          return;
        }
        if (i + 1 < candidates.length) {
          continue;
        }
        _fail(t, '下载失败：$e');
        return;
      }
    }
    _fail(t, '没有可用的下载地址');
  }

  Future<void> _downloadOnce(DownloadTask t, String url) async {
    final file = File(t.filePath!);
    int start = await file.exists() ? await file.length() : 0;
    if (t.total > 0 && start > t.total) {
      try {
        await file.delete();
      } catch (_) {}
      start = 0;
    }

    final token = CancelToken();
    t.cancelToken = token;
    t.setStatus(DownloadStatus.connecting);

    final resp = await _dio.get<ResponseBody>(
      url,
      cancelToken: token,
      options: Options(
        responseType: ResponseType.stream,
        followRedirects: true,
        receiveTimeout: const Duration(seconds: 45),
        validateStatus: (c) => c != null && c >= 200 && c < 400,
        headers: start > 0
            ? <String, dynamic>{HttpHeaders.rangeHeader: 'bytes=$start-'}
            : null,
      ),
    );

    if (token.isCancelled) {
      t.cancelToken = null;
      return;
    }

    final code = resp.statusCode ?? 0;
    final append = code == 206 && start > 0;

    // 服务端不支持 Range（返回 200）：从头重下，避免文件拼接损坏
    if (start > 0 && code != 206) {
      try {
        await file.delete();
      } catch (_) {}
      start = 0;
      t.received = 0;
    }

    int? full;
    final cr = resp.headers.value('content-range');
    if (cr != null) {
      final m = RegExp(r'/(\d+)\s*$').firstMatch(cr);
      if (m != null) full = int.tryParse(m.group(1)!);
    }
    full ??= int.tryParse(resp.headers.value('content-length') ?? '');

    if (full != null) {
      t.total = append ? full : start + full;
    } else if (t.app.size != null && t.total == 0) {
      t.total = t.app.size!;
    }
    t.received = start;
    t.setStatus(DownloadStatus.downloading);

    RandomAccessFile? raf;
    final samples = <_Sample>[];
    final startedAt = DateTime.now();
    final baseElapsed = t.elapsed;
    var finished = false;

    try {
      raf = await file.open(
          mode: append ? FileMode.writeOnlyAppend : FileMode.write);
      await for (final chunk in resp.data!.stream) {
        if (token.isCancelled) break;
        await raf.writeFrom(chunk);
        t.received += chunk.length;
        final now = DateTime.now();
        t.elapsed = baseElapsed + now.difference(startedAt);

        samples.add(_Sample(now, t.received));
        while (samples.length > 2 &&
            now.difference(samples.first.at).inMilliseconds > 2000) {
          samples.removeAt(0);
        }
        if (samples.length >= 2) {
          final dt =
              now.difference(samples.first.at).inMilliseconds / 1000.0;
          if (dt > 0) {
            final instant = (t.received - samples.first.bytes) / dt;
            t.speed = t.speed <= 0 ? instant : t.speed * 0.65 + instant * 0.35;
          }
        }
        t.notify();
      }
      finished = !token.isCancelled;
    } finally {
      await raf?.close();
      t.cancelToken = null;
      t.speed = 0;
      t.elapsed = baseElapsed + DateTime.now().difference(startedAt);
      t.notify(force: true);
      await _persist();
    }

    if (!finished) return; // 暂停 / 取消
    if (t.total > 0 && t.received < t.total) {
      throw StateError('数据流提前结束（${t.received}/${t.total}）');
    }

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
