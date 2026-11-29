import 'dart:async';

import 'package:flutter/material.dart';

import '../services/download_manager.dart';
import '../services/package_service.dart';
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

  @override
  void initState() {
    super.initState();
    // 每秒重绘一次，保证「已用时间 / 预计完成」实时刷新
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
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
                  const Text('暂无下载任务',
                      style: TextStyle(fontSize: 15)),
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
                  padding: const EdgeInsets.only(bottom: 16),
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

  /// 由剩余秒数推算「几点几分下载完成」。
  static String? _finishAtText(double? seconds) {
    if (seconds == null || seconds.isNaN || seconds.isInfinite) return null;
    final at = DateTime.now().add(Duration(seconds: seconds.ceil()));
    final hh = at.hour.toString().padLeft(2, '0');
    final mm = at.minute.toString().padLeft(2, '0');
    return '约 $hh:$mm 完成';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dm = DownloadManager();
    final installed = PackageService().isInstalledApp(task.app);
    final active = task.status.isActive;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      elevation: 0,
      color: cs.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: cs.outline.withOpacity(0.14)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AppIcon(url: task.app.icon, name: task.app.name, size: 46),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(task.app.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600)),
                      const SizedBox(height: 3),
                      Text('v${task.app.version}',
                          style:
                              TextStyle(fontSize: 11, color: cs.outline)),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: _statusColor(cs).withOpacity(0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    task.status.label,
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: _statusColor(cs)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: task.total > 0 ? task.progress : (active ? null : 0),
                minHeight: 6,
                backgroundColor: cs.onSurface.withOpacity(0.08),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${formatBytes(task.received)} / ${formatBytes(task.total)}'
                  '${task.total > 0 ? '  (${(task.progress * 100).toStringAsFixed(1)}%)' : ''}',
                  style: TextStyle(fontSize: 11, color: cs.outline),
                ),
                if (task.usingBackup)
                  Text('镜像中继 ${task.lineIndex + 1}',
                      style: TextStyle(fontSize: 11, color: cs.secondary)),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _Metric('下载速度', formatSpeed(task.speed)),
                _Metric('已下载时间', formatDuration(task.elapsed)),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                _Metric(
                  '预计完成',
                  formatEta(task.etaSeconds),
                  sub: _finishAtText(task.etaSeconds),
                ),
                _Metric(
                  '剩余大小',
                  task.total > 0 ? formatBytes(task.remaining) : '未知',
                ),
              ],
            ),
            if (task.error != null) ...[
              const SizedBox(height: 10),
              Text(task.error!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: cs.error)),
            ],
            const SizedBox(height: 12),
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
        icon: const Icon(Icons.pause, size: 16),
        label: const Text('暂停', style: TextStyle(fontSize: 12.5)),
      ));
    } else if (task.status == DownloadStatus.paused) {
      out.add(_CancelButton(task: task));
      out.add(const SizedBox(width: 8));
      out.add(FilledButton.icon(
        onPressed: () => dm.resume(id),
        icon: const Icon(Icons.play_arrow, size: 16),
        label: const Text('继续下载', style: TextStyle(fontSize: 12.5)),
      ));
    } else if (task.status == DownloadStatus.failed) {
      out.add(_CancelButton(task: task));
      out.add(const SizedBox(width: 8));
      out.add(FilledButton.icon(
        onPressed: () => dm.resume(id),
        icon: const Icon(Icons.refresh, size: 16),
        label: const Text('重试', style: TextStyle(fontSize: 12.5)),
      ));
    } else if (task.status == DownloadStatus.completed ||
        task.status == DownloadStatus.installing) {
      out.add(_CancelButton(task: task));
      out.add(const SizedBox(width: 8));
      out.add(FilledButton.icon(
        onPressed: () => dm.install(id),
        icon: const Icon(Icons.install_mobile, size: 16),
        label: const Text('安装', style: TextStyle(fontSize: 12.5)),
      ));
    } else if (task.status == DownloadStatus.installed || installed) {
      out.add(FilledButton.icon(
        onPressed: () => PackageService()
            .openApp(PackageService().packageOf(task.app) ?? ''),
        icon: const Icon(Icons.launch, size: 16),
        label: const Text('打开', style: TextStyle(fontSize: 12.5)),
      ));
    }
    return out;
  }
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
        children: [
          Text(label, style: TextStyle(fontSize: 10.5, color: outline)),
          const SizedBox(height: 2),
          Text(value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          if (sub != null) ...[
            const SizedBox(height: 2),
            Text(sub!, style: TextStyle(fontSize: 10, color: outline)),
          ],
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
      icon: const Icon(Icons.delete_outline, size: 16),
      label: const Text('取消任务', style: TextStyle(fontSize: 12.5)),
    );
  }
}
