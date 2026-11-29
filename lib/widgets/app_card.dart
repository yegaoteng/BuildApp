import 'package:flutter/material.dart';

import '../models/app_item.dart';
import '../services/download_manager.dart';
import '../services/package_service.dart';
import '../utils/browser.dart';
import '../utils/format.dart';

/// 应用图标：网络加载失败时退回首字母占位。
class AppIcon extends StatelessWidget {
  final String url;
  final String name;
  final double size;

  const AppIcon({
    super.key,
    required this.url,
    required this.name,
    this.size = 54,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final placeholder = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: cs.primaryContainer,
        borderRadius: BorderRadius.circular(size * 0.26),
      ),
      alignment: Alignment.center,
      child: Text(
        name.isEmpty ? '?' : name.substring(0, 1).toUpperCase(),
        style: TextStyle(
          color: cs.onPrimaryContainer,
          fontSize: size * 0.42,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    if (url.isEmpty) return placeholder;
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.26),
      child: Image.network(
        url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => placeholder,
        loadingBuilder: (context, child, progress) {
          if (progress == null) return child;
          return SizedBox(
            width: size,
            height: size,
            child: Center(
              child: SizedBox(
                width: size * 0.35,
                height: size * 0.35,
                child: const CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 首页 / 搜索页共用的应用卡片。
class AppCard extends StatelessWidget {
  final AppItem app;

  const AppCard({super.key, required this.app});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([DownloadManager(), PackageService()]),
      builder: (context, _) {
        final dm = DownloadManager();
        final pkg = PackageService();
        final task = dm.taskOf(app.id);
        final installed = pkg.isInstalledApp(app);
        final cs = Theme.of(context).colorScheme;

        return Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          elevation: 0,
          color: cs.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: cs.outline.withOpacity(0.14)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppIcon(url: app.icon, name: app.name),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            app.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'v${app.version}',
                                style: TextStyle(
                                    fontSize: 11.5, color: cs.outline),
                              ),
                              if (installed)
                                _TinyBadge(
                                  text: '已安装',
                                  color: cs.tertiary,
                                  icon: Icons.check_circle_outline,
                                ),
                              if (app.versionUrl)
                                _TinyBadge(
                                  text: '落地页',
                                  color: cs.secondary,
                                  icon: Icons.link,
                                ),
                              if (app.openUrl)
                                _TinyBadge(
                                  text: '网页',
                                  color: cs.secondary,
                                  icon: Icons.public,
                                ),
                            ],
                          ),
                          if (app.description != null &&
                              app.description!.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              app.description!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 11.5, color: cs.outline),
                            ),
                          ],
                          const SizedBox(height: 5),
                          Text(
                            [
                              if (app.size != null) formatBytes(app.size!),
                              if (app.updateDate != null)
                                '更新 ${app.updateDate}',
                            ].join('  ·  '),
                            style: TextStyle(fontSize: 10.5, color: cs.outline),
                          ),
                          if (app.tags.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              app.tags.take(3).map((e) => '#$e').join('  '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 11, color: cs.primary),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),

                // 下载中 / 已暂停的进度条
                if (task != null &&
                    (task.status.isActive ||
                        task.status == DownloadStatus.paused)) ...[
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: task.total > 0 ? task.progress : null,
                      minHeight: 5,
                      backgroundColor: cs.onSurface.withOpacity(0.08),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${(task.progress * 100).toStringAsFixed(1)}%  ·  '
                    '${formatBytes(task.received)} / ${formatBytes(task.total)}  ·  '
                    '${formatSpeed(task.speed)}',
                    style: TextStyle(fontSize: 11, color: cs.outline),
                  ),
                ],

                if (task?.status == DownloadStatus.failed &&
                    task?.error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    task!.error!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: cs.error),
                  ),
                ],

                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: _actions(context, task, installed),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  List<Widget> _actions(
      BuildContext context, DownloadTask? task, bool installed) {
    final dm = DownloadManager();
    final pkg = PackageService();
    final status = task?.status;
    final cs = Theme.of(context).colorScheme;

    // open_url = true：只显示「在浏览器中打开」，不下载
    if (app.openUrl) {
      return [
        FilledButton.tonalIcon(
          onPressed: () => openInBrowser(context, app.url),
          icon: const Icon(Icons.open_in_browser, size: 17),
          label: const Text('在浏览器中打开', style: TextStyle(fontSize: 12.5)),
          style: _btnStyle(),
        ),
      ];
    }

    final List<Widget> out = [];

    // 已安装：提供「打开」；同时保留「更新」入口
    if (installed && (status == null || status == DownloadStatus.canceled)) {
      out.add(TextButton.icon(
        onPressed: () => dm.start(app, restart: true),
        icon: const Icon(Icons.system_update_alt, size: 16),
        label: const Text('更新', style: TextStyle(fontSize: 12)),
      ));
      out.add(const SizedBox(width: 4));
      out.add(FilledButton.icon(
        onPressed: () async {
          final ok = await pkg.openApp(pkg.packageOf(app) ?? '');
          if (!ok && context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('未找到可启动的应用')));
          }
        },
        icon: const Icon(Icons.launch, size: 16),
        label: const Text('打开', style: TextStyle(fontSize: 12.5)),
        style: _btnStyle(),
      ));
      return out;
    }

    switch (status) {
      case null:
      case DownloadStatus.canceled:
        out.add(FilledButton.icon(
          onPressed: () => dm.start(app),
          icon: const Icon(Icons.download, size: 16),
          label: const Text('下载', style: TextStyle(fontSize: 12.5)),
          style: _btnStyle(),
        ));
        break;
      case DownloadStatus.resolving:
      case DownloadStatus.connecting:
      case DownloadStatus.downloading:
        out.add(OutlinedButton.icon(
          onPressed: () => dm.pause(app.id),
          icon: const Icon(Icons.pause, size: 16),
          label: const Text('暂停', style: TextStyle(fontSize: 12.5)),
          style: _btnStyle(),
        ));
        break;
      case DownloadStatus.paused:
        out.add(TextButton.icon(
          onPressed: () => _confirmCancel(context, dm),
          icon: const Icon(Icons.close, size: 16),
          label: const Text('取消', style: TextStyle(fontSize: 12)),
        ));
        out.add(const SizedBox(width: 4));
        out.add(FilledButton.icon(
          onPressed: () => dm.resume(app.id),
          icon: const Icon(Icons.play_arrow, size: 16),
          label: const Text('继续', style: TextStyle(fontSize: 12.5)),
          style: _btnStyle(),
        ));
        break;
      case DownloadStatus.failed:
        out.add(TextButton.icon(
          onPressed: () => _confirmCancel(context, dm),
          icon: const Icon(Icons.close, size: 16),
          label: const Text('取消', style: TextStyle(fontSize: 12)),
        ));
        out.add(const SizedBox(width: 4));
        out.add(FilledButton.icon(
          onPressed: () => dm.resume(app.id),
          icon: const Icon(Icons.refresh, size: 16),
          label: const Text('重试', style: TextStyle(fontSize: 12.5)),
          style: _btnStyle(),
        ));
        break;
      case DownloadStatus.completed:
      case DownloadStatus.installing:
        out.add(TextButton.icon(
          onPressed: () => _confirmCancel(context, dm),
          icon: const Icon(Icons.delete_outline, size: 16),
          label: const Text('删除', style: TextStyle(fontSize: 12)),
        ));
        out.add(const SizedBox(width: 4));
        out.add(FilledButton.icon(
          onPressed: () => dm.install(app.id),
          icon: const Icon(Icons.install_mobile, size: 16),
          label: const Text('安装', style: TextStyle(fontSize: 12.5)),
          style: _btnStyle(),
        ));
        break;
      case DownloadStatus.installed:
        out.add(FilledButton.icon(
          onPressed: () => pkg.openApp(pkg.packageOf(app) ?? ''),
          icon: const Icon(Icons.launch, size: 16),
          label: const Text('打开', style: TextStyle(fontSize: 12.5)),
          style: _btnStyle(),
        ));
        break;
    }

    // 落地页应用始终留一个「浏览器打开」兜底入口
    if (app.versionUrl && out.isNotEmpty) {
      out.insert(
        0,
        IconButton(
          onPressed: () => openInBrowser(context, app.url),
          icon: Icon(Icons.open_in_browser, size: 18, color: cs.outline),
          tooltip: '在浏览器中打开落地页',
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
        ),
      );
    }
    return out;
  }

  ButtonStyle _btnStyle() => FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        minimumSize: const Size(0, 34),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      );

  /// 暂停后取消任务：必须先提问确认。
  Future<void> _confirmCancel(
      BuildContext context, DownloadManager dm) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('取消下载任务？'),
        content: Text(
          '「${app.name}」已下载的 ${formatBytes(dm.taskOf(app.id)?.received ?? 0)} '
          '将被删除，之后需要重新下载。确定要取消吗？',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('再想想')),
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('确定取消')),
        ],
      ),
    );
    if (ok == true) await dm.cancel(app.id);
  }
}

class _TinyBadge extends StatelessWidget {
  final String text;
  final Color color;
  final IconData icon;

  const _TinyBadge(
      {required this.text, required this.color, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withOpacity(0.14),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 10, color: color),
          const SizedBox(width: 3),
          Text(text,
              style: TextStyle(
                  fontSize: 10, color: color, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
