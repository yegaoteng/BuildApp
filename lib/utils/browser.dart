import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// open_url = true / 检查更新 / 落地页兜底时使用：交给系统浏览器。
Future<void> openInBrowser(BuildContext context, String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasScheme) {
    _toast(context, '链接无效：$url');
    return;
  }
  try {
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok) _toast(context, '无法打开浏览器');
  } catch (e) {
    _toast(context, '打开失败：$e');
  }
}

void _toast(BuildContext context, String msg) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));
}
