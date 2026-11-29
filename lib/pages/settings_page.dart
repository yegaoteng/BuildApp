import 'package:flutter/material.dart';

import '../services/app_size_service.dart';
import '../services/icon_cache.dart';
import '../services/settings_service.dart';
import '../utils/format.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final SettingsService _s = SettingsService();
  int _cachedIcons = 0;
  int _iconBytes = 0;
  int _cachedSizes = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _s.addListener(_onChanged);
    _loadCacheInfo();
  }

  @override
  void dispose() {
    _s.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadCacheInfo() async {
    final icons = await IconCache().stats();
    final sizes = await AppSizeService().count();
    if (mounted) {
      setState(() {
        _cachedIcons = icons.files;
        _iconBytes = icons.bytes;
        _cachedSizes = sizes;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('设置', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
        children: [
          _SectionTitle('画面', Icons.speed_rounded),
          _Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text('目标 FPS',
                          style: TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w600)),
                    ),
                    Text('${_s.targetFps} FPS',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: cs.primary)),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: SettingsService.fpsOptions.map((f) {
                    final selected = f == _s.targetFps;
                    return ChoiceChip(
                      label: Text('$f'),
                      selected: selected,
                      showCheckmark: false,
                      onSelected: (_) => _s.setFps(f),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      labelStyle: TextStyle(
                        fontSize: 12,
                        fontWeight: selected ? FontWeight.w700 : null,
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                Text(
                  '通过系统窗口首选刷新率生效（设备不支持时自动降级）；'
                  '应用内动画与刷新节奏也按该值节流。默认 60 FPS。',
                  style: TextStyle(fontSize: 11, color: cs.outline, height: 1.5),
                ),
              ],
            ),
          ),

          _SectionTitle('下载', Icons.download_rounded),
          _Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text('多线程下载',
                          style: TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w600)),
                    ),
                    Text('${_s.threadCount} 线程',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: cs.primary)),
                  ],
                ),
                const SizedBox(height: 4),
                Slider(
                  value: _s.threadCount.toDouble(),
                  min: SettingsService.minThreads.toDouble(),
                  max: SettingsService.maxThreads.toDouble(),
                  divisions: SettingsService.maxThreads -
                      SettingsService.minThreads,
                  label: '${_s.threadCount}',
                  onChanged: (v) => _s.setThreadCount(v.round()),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('1', style: TextStyle(fontSize: 10, color: cs.outline)),
                      Text('最大 32',
                          style: TextStyle(fontSize: 10, color: cs.outline)),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  children: [1, 2, 4, 8, 16, 32]
                      .map((n) => ActionChip(
                            label: Text('$n'),
                            onPressed: () => _s.setThreadCount(n),
                            backgroundColor: n == _s.threadCount
                                ? cs.primaryContainer
                                : null,
                            labelStyle: const TextStyle(fontSize: 11),
                            visualDensity: VisualDensity.compact,
                          ))
                      .toList(),
                ),
                const SizedBox(height: 10),
                Text(
                  '按文件总大小自动分片，并发 Range 下载后合并；'
                  '分片各自支持断点续传与镜像中继。默认 2 线程，最大 32。\n'
                  '修改只对之后新建的任务生效，进行中的任务沿用原分片数。',
                  style: TextStyle(fontSize: 11, color: cs.outline, height: 1.5),
                ),
              ],
            ),
          ),

          _SectionTitle('缓存', Icons.cached_rounded),
          _Card(
            child: Column(
              children: [
                _InfoRow(
                  icon: Icons.image_outlined,
                  title: '应用图标缓存',
                  value: _loading
                      ? '统计中…'
                      : '$_cachedIcons 张 · ${formatBytes(_iconBytes)}',
                ),
                const Divider(height: 16),
                _InfoRow(
                  icon: Icons.data_usage_outlined,
                  title: '应用大小探测缓存',
                  value: _loading ? '统计中…' : '$_cachedSizes 条',
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          await IconCache().clear();
                          await _loadCacheInfo();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('图标缓存已清空')));
                          }
                        },
                        icon: const Icon(Icons.delete_outline, size: 16),
                        label: const Text('清空图标',
                            style: TextStyle(fontSize: 12)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          await AppSizeService().clear();
                          await _loadCacheInfo();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                                content: Text('大小缓存已清空，将重新探测')));
                          }
                        },
                        icon: const Icon(Icons.refresh, size: 16),
                        label: const Text('重新探测',
                            style: TextStyle(fontSize: 12)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '图标首次加载后落盘，下次打开直接命中本地文件；'
                  '应用大小由链接 HEAD / Range 自动探测并缓存，不再依赖 JSON 里的 size 字段。',
                  style: TextStyle(fontSize: 11, color: cs.outline, height: 1.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  final IconData icon;

  const _SectionTitle(this.text, this.icon);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
      child: Row(
        children: [
          Icon(icon, size: 16, color: cs.primary),
          const SizedBox(width: 7),
          Text(text,
              style: const TextStyle(
                  fontSize: 12.5, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final Widget child;

  const _Card({required this.child});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cs.outline.withOpacity(0.14)),
      ),
      child: child,
    );
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;

  const _InfoRow(
      {required this.icon, required this.title, required this.value});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(icon, size: 18, color: cs.outline),
        const SizedBox(width: 10),
        Expanded(
            child: Text(title, style: const TextStyle(fontSize: 13))),
        Text(value, style: TextStyle(fontSize: 12, color: cs.outline)),
      ],
    );
  }
}
