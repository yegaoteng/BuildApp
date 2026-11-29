import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../services/api_service.dart';
import '../services/settings_service.dart';
import '../utils/browser.dart';
import '../utils/format.dart';
import 'settings_page.dart';

class AboutPage extends StatefulWidget {
  const AboutPage({super.key});

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  String _version = '—';
  String _build = '';
  bool _checking = false;

  static const List<String> _techStack = [
    'Flutter / Dart 3',
    'Dio 流式下载 + Range 断点续传',
    'InAppWebView 静默落地页解析',
    'MethodChannel 原生能力',
    'Android FileProvider 安装 APK',
    'PackageManager 读取包名',
    '多线程分片 · 最大 32 线程',
    'GitHub 加速镜像中继下载',
    '图标落盘缓存 · 大小自动探测',
    'FPS 调节 · 弹性动效',
    'url_launcher 浏览器打开',
    'SharedPreferences 任务持久化',
    'Termux 构建 · Gradle 国内镜像',
  ];

  @override
  void initState() {
    super.initState();
    _loadVersion();
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() {
        _version = info.version;
        _build = info.buildNumber;
      });
    } catch (_) {}
  }

  Future<void> _checkUpdate() async {
    if (_checking) return;
    setState(() => _checking = true);
    try {
      final data = await ApiService().fetch(force: true);
      final info = await PackageInfo.fromPlatform();
      final hasUpdate =
          compareVersion(data.store.version, info.version) > 0;
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(hasUpdate ? '发现新版本 v${data.store.version}' : '已是最新版本'),
          content: Text(
            hasUpdate
                ? '当前版本 v${info.version}\n\n'
                    '${data.store.changelog ?? '修复若干问题，优化下载体验。'}'
                : '当前版本 v${info.version}（$_build），无需更新。',
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('知道了')),
            if (hasUpdate && data.store.apkUrl != null)
              FilledButton(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  openInBrowser(context, data.store.apkUrl!);
                },
                child: const Text('前往下载'),
              ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('检查更新失败：$e')));
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('关于', style: TextStyle(fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            onPressed: () => Navigator.of(context).push(
              PageRouteBuilder<void>(
                pageBuilder: (_, animation, __) => const SettingsPage(),
                transitionsBuilder: (_, animation, __, child) {
                  return FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(
                      scale: Tween<double>(begin: 0.94, end: 1.0).animate(
                        CurvedAnimation(
                            parent: animation, curve: Curves.easeOutCubic),
                      ),
                      child: child,
                    ),
                  );
                },
                transitionDuration: SettingsService().animate(320),
              ),
            ),
            icon: const Icon(Icons.settings_outlined),
            tooltip: '设置',
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: cs.primary.withOpacity(0.25),
                      blurRadius: 18,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: Image.asset(
                    'assets/icon.png',
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      color: cs.primary,
                      alignment: Alignment.center,
                      child: const Icon(Icons.sailing,
                          size: 52, color: Colors.white),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              const Text('新帆应用商店',
                  style: TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text('版本 $_version${_build.isEmpty ? '' : ' (构建 $_build)'}',
                  style: TextStyle(fontSize: 13, color: cs.outline)),
              const SizedBox(height: 20),
              _checking
                  ? const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2.5))
                  : FilledButton.tonalIcon(
                      onPressed: _checkUpdate,
                      icon: const Icon(Icons.system_update_alt, size: 18),
                      label: const Text('检查更新'),
                    ),
              const SizedBox(height: 28),
              Align(
                alignment: Alignment.centerLeft,
                child: Text('技术栈',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: cs.outline)),
              ),
              const SizedBox(height: 10),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 7,
                runSpacing: 7,
                children: _techStack
                    .map((t) => Chip(
                          label: Text(t, style: const TextStyle(fontSize: 11)),
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          visualDensity: VisualDensity.compact,
                        ))
                    .toList(),
              ),
              const SizedBox(height: 30),
              const Divider(height: 1),
              const SizedBox(height: 16),
              const Text('©️ 2026 by 新帆 lnc',
                  style: TextStyle(fontSize: 12, letterSpacing: 0.3)),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}
