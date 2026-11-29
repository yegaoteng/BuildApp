import 'dart:async';

import 'package:flutter/material.dart';

import '../services/download_manager.dart';
import '../services/package_service.dart';
import '../services/settings_service.dart';
import '../utils/format.dart';
import '../widgets/app_card.dart' show AppIcon;

class DownloadPage extends StatefulWidget {
  final VoidCallback? onGoHome;

  const DownloadPage({super.key, this.onGoHome});

  @override
  State<DownloadPage> createState() => _DownloadPageState();
}

class _DownloadPageState extends State<DownloadPage>
    with AutomaticKeepAliveClientMixin {
  Timer? _ticker;

  @override
  bool get wantKeepAlive => true;

  Duration get _period {
    final fps = SettingsService().targetFps;
    return Duration(
        milliseconds: (500 * 60 / fps).round().clamp(250, 1200));
  }

  @override
  void initState() {
    super.initState();
    // 按目标 FPS 节流重绘，保证「已用时间 / 预计完成」实时刷新
    _ticker = Timer.periodic(_period, (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('下载', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: AnimatedBuilder(
        animation: DownloadManager(),
        builder: (context, _) {
          final tasks = DownloadManager().tasks;
          if (tasks.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.download_done_outlined,
                      size: 60,
                      color: Theme.of(context).colorScheme.outline),
                  const SizedBox(height: 12),
                  const Text('暂无下载任务', style: TextStyle(fontSize: 15)),
                  const SizedBox(height: 6),
                  Text('在首页挑一款应用开始下载吧',
                      style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.outline)),
                  if (widget.onGoHome != null) ...[
                    const SizedBox(height: 18),
                    FilledButton.tonal(
                        onPressed: widget.onGoHome,
                        child: const Text('去首页逛逛')),
                  ],
                ],
              ),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Text(
                  '${DownloadManager().activeCount} 个进行中 · 共 ${tasks.length} 个任务',
                  style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.outline),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.only(bottom: 12),
                  itemCount: tasks.length,
                  itemBuilder: (_, i) => _TaskCard(task: tasks[i]),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _TaskCard extends StatelessWidget {
  final DownloadTask task;

  const _TaskCard({required this.task});

  Color _statusColor(ColorScheme cs) {
    switch (task.status) {
      case DownloadStatus.downloading:
      case DownloadStatus.connecting:
      case DownloadStatus.resolving:
        return cs.primary;
      case DownloadStatus.completed:
      case DownloadStatus.installed:
        return cs.tertiary;
      case DownloadStatus.failed:
      case DownloadStatus.canceled:
        return cs.error;
      case DownloadStatus.paused:
        return cs.secondary;
      case DownloadStatus.installing:
        return cs.tertiary;
    }
    return cs.primary;
  }

  static String? _finishAtText(double? seconds) {
    if (seconds == null || seconds.isNaN || seconds.isInfinite) return null;
    final at = DateTime.now().add(Duration(seconds: seconds.ceil()));
    final hh = at.hour.toString().padLeft(2, '0');
    final mm = at.minute.toString().padLeft(2, '0');
    return '约 $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dm = DownloadManager();
    final installed = PackageService().isInstalledApp(task.app);
    final active = task.status.isActive;
    final pct = task.total > 0
        ? '${(task.progress * 100).toStringAsFixed(1)}%'
        : '—';

    // 紧凑布局：进度条与百分比同行、字节与剩余同行、三指标压成一行
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      elevation: 0,
      color: cs.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: cs.outline.withOpacity(0.14)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                AppIcon(url: task.app.icon, name: task.app.name, size: 40),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(task.app.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(
                        'v${task.app.version}'
                        '${task.chunkCount > 1 ? '  ·  ${task.chunkCount} 线程' : ''}',
                        style: TextStyle(fontSize: 10.5, color: cs.outline),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: _statusColor(cs).withOpacity(0.12),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    task.status.label,
                    style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: _statusColor(cs)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: LinearProgressIndicator(
                      value: task.total > 0
                          ? task.progress
                          : (active ? null : 0),
                      minHeight: 5,
                      backgroundColor: cs.onSurface.withOpacity(0.08),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 44,
                  child: Text(pct,
                      textAlign: TextAlign.right,
                      style: TextStyle(fontSize: 10.5, color: cs.outline)),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${formatBytes(task.received)} / ${formatBytes(task.total)}'
                    '${task.total > 0 ? '  ·  剩余 ${formatBytes(task.remaining)}' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: cs.outline),
                  ),
                ),
                if (task.usingBackup)
                  Text('镜像 ${task.lineIndex + 1}',
                      style: TextStyle(fontSize: 10, color: cs.secondary)),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                _Metric('速度', formatSpeed(task.speed)),
                _Metric('已用', formatDuration(task.elapsed)),
                _Metric(
                  '预计完成',
                  formatEta(task.etaSeconds),
                  sub: _finishAtText(task.etaSeconds),
                ),
              ],
            ),
            if (task.error != null) ...[
              const SizedBox(height: 6),
              Text(task.error!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10.5, color: cs.error)),
            ],
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: _buttons(context, dm, installed),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buttons(
      BuildContext context, DownloadManager dm, bool installed) {
    final out = <Widget>[];
    final id = task.app.id;

    if (task.status.isActive) {
      out.add(OutlinedButton.icon(
        onPressed: () => dm.pause(id),
        icon: const Icon(Icons.pause, size: 15),
        label: const Text('暂停', style: TextStyle(fontSize: 12)),
        style: _btn,
      ));
    } else if (task.status == DownloadStatus.paused) {
      out.add(_CancelButton(task: task));
      out.add(const SizedBox(width: 6));
      out.add(FilledButton.icon(
        onPressed: () => dm.resume(id),
        icon: const Icon(Icons.play_arrow, size: 15),
        label: const Text('继续下载', style: TextStyle(fontSize: 12)),
        style: _btn,
      ));
    } else if (task.status == DownloadStatus.failed) {
      out.add(_CancelButton(task: task));
      out.add(const SizedBox(width: 6));
      out.add(FilledButton.icon(
        onPressed: () => dm.resume(id),
        icon: const Icon(Icons.refresh, size: 15),
        label: const Text('重试', style: TextStyle(fontSize: 12)),
        style: _btn,
      ));
    } else if (task.status == DownloadStatus.completed ||
        task.status == DownloadStatus.installing) {
      out.add(_CancelButton(task: task));
      out.add(const SizedBox(width: 6));
      out.add(FilledButton.icon(
        onPressed: () => dm.install(id),
        icon: const Icon(Icons.install_mobile, size: 15),
        label: const Text('安装', style: TextStyle(fontSize: 12)),
        style: _btn,
      ));
    } else if (task.status == DownloadStatus.installed || installed) {
      out.add(FilledButton.icon(
        onPressed: () => PackageService()
            .openApp(PackageService().packageOf(task.app) ?? ''),
        icon: const Icon(Icons.launch, size: 15),
        label: const Text('打开', style: TextStyle(fontSize: 12)),
        style: _btn,
      ));
    }
    return out;
  }

  ButtonStyle get _btn => FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        minimumSize: const Size(0, 30),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      );
}

class _Metric extends StatelessWidget {
  final String label;
  final String value;
  final String? sub;

  const _Metric(this.label, this.value, {this.sub});

  @override
  Widget build(BuildContext context) {
    final outline = Theme.of(context).colorScheme.outline;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: TextStyle(fontSize: 10, color: outline)),
          const SizedBox(height: 1),
          Text(value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          if (sub != null)
            Text(sub!, style: TextStyle(fontSize: 9.5, color: outline)),
        ],
      ),
    );
  }
}

/// 暂停 / 失败 / 完成后才出现的取消按钮 —— 必须先提问确认。
class _CancelButton extends StatelessWidget {
  final DownloadTask task;

  const _CancelButton({required this.task});

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: () async {
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('确定取消任务吗？'),
            content: Text(
              '「${task.app.name}」已下载的 ${formatBytes(task.received)} '
              '会被删除，取消后需要重新下载。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('保留任务'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('确定取消'),
              ),
            ],
          ),
        );
        if (ok == true) await DownloadManager().cancel(task.app.id);
      },
      icon: const Icon(Icons.delete_outline, size: 15),
      label: const Text('取消任务', style: TextStyle(fontSize: 12)),
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        minimumSize: const Size(0, 30),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
      ),
    );
  }
}
