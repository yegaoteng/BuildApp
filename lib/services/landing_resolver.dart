import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../models/app_item.dart';

/// 落地页解析：
/// version_url = true 时，url 指向一个网页，该页会返回临时签名下载链接。
/// 这里挂载一个 1x1 的静默 WebView 访问落地页，监听下载请求 / 跳转 /
/// 页面内 a[href]，捕获到真实链接后立即返回给下载器。
class LandingResolver {
  LandingResolver._();
  static final LandingResolver instance = LandingResolver._();

  /// 必须挂到 MaterialApp.navigatorKey 上。
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  static const Duration timeout = Duration(seconds: 15);

  Future<String?> resolve(AppItem app) async {
    final nav = navigatorKey.currentState;
    if (nav == null) return null;
    final url = app.url;
    if (url.isEmpty) return null;
    return nav.push<String>(
      PageRouteBuilder<String>(
        opaque: false,
        barrierColor: Colors.transparent,
        barrierDismissible: false,
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, __, ___) => _SilentResolvePage(
          landingUrl: url,
          hint: app.resolveHint,
        ),
      ),
    );
  }
}

class _SilentResolvePage extends StatefulWidget {
  final String landingUrl;
  final String? hint;

  const _SilentResolvePage({required this.landingUrl, this.hint});

  @override
  State<_SilentResolvePage> createState() => _SilentResolvePageState();
}

class _SilentResolvePageState extends State<_SilentResolvePage> {
  bool _done = false;
  Timer? _timer;
  RegExp? _hintRegExp;

  @override
  void initState() {
    super.initState();
    if (widget.hint != null && widget.hint!.isNotEmpty) {
      try {
        _hintRegExp = RegExp(widget.hint!, caseSensitive: false);
      } catch (_) {}
    }
    _timer = Timer(LandingResolver.timeout, () => _finish(null));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _finish(String? url) {
    if (_done) return;
    _done = true;
    _timer?.cancel();
    if (mounted) Navigator.of(context).pop(url);
  }

  String _normalize(String raw) => Uri.decodeFull(raw).toLowerCase();

  /// 判断某个 URL 是不是「临时签名下载链接」。
  bool _isDownloadUrl(String raw) {
    if (raw.isEmpty) return false;
    if (raw == widget.landingUrl) return false;
    final u = _normalize(raw);
    if (!u.startsWith('http')) return false;

    // 1) 明确的 APK 文件
    if (u.contains('.apk')) return true;
    // 2) 落地页注入的自定义规则
    if (_hintRegExp != null && _hintRegExp!.hasMatch(u)) return true;
    // 3) 对象存储 / CDN 的临时签名特征
    const signs = [
      'x-amz-signature=',
      'x-amz-credential=',
      'oss-accesskeyid=',
      'security-token=',
      'signature=',
      'sign=',
      'token=',
      'expires=',
      'e=',
    ];
    final hasSign = signs.any((s) => u.contains(s));
    const downloadWords = ['download', '/file/', '/apk/', 'object', 'getobject'];
    final looksDownload = downloadWords.any((w) => u.contains(w));
    return hasSign && looksDownload;
  }

  Future<void> _scanPage(InAppWebViewController controller) async {
    const js = r'''
      (function () {
        var out = [];
        try {
          var as = document.querySelectorAll('a[href]');
          for (var i = 0; i < as.length && out.length < 100; i++) {
            if (as[i].href) out.push(as[i].href);
          }
          var metas = document.querySelectorAll('meta[http-equiv="refresh"]');
          for (var j = 0; j < metas.length; j++) {
            out.push(metas[j].getAttribute('content') || '');
          }
        } catch (e) {}
        return JSON.stringify({ hrefs: out, loc: location.href,
                               body: (document.body ? document.body.innerText : '').slice(0, 4000) });
      })()
    ''';
    try {
      final result = await controller.evaluateJavascript(source: js);
      if (result == null || _done) return;
      final map = jsonDecode(result.toString()) as Map<String, dynamic>;
      final candidates = <String>[];
      if (map['loc'] != null) candidates.add(map['loc'].toString());
      for (final h in (map['hrefs'] as List<dynamic>? ?? [])) {
        candidates.add(h.toString());
      }
      for (final c in candidates) {
        if (_isDownloadUrl(c)) {
          _finish(c);
          return;
        }
      }
      // 页面正文里直接贴了签名链接的情况
      final body = map['body']?.toString() ?? '';
      final match = RegExp(r'''https?://[^\s"'<>()]+''').firstMatch(body);
      if (match != null) {
        final found = match.group(0)!;
        if (_isDownloadUrl(found)) {
          _finish(found);
          return;
        }
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            width: 1,
            height: 1,
            child: Opacity(
              opacity: 0.01,
              child: InAppWebView(
                initialUrlRequest:
                    URLRequest(url: WebUri(widget.landingUrl)),
                initialSettings: InAppWebViewSettings(
                  javaScriptEnabled: true,
                  domStorageEnabled: true,
                  databaseEnabled: true,
                  useShouldOverrideUrlLoading: true,
                  supportMultipleWindows: false,
                  javaScriptCanOpenWindowsAutomatically: true,
                  transparentBackground: true,
                  cacheEnabled: true,
                  userAgent:
                      'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 '
                      '(KHTML, like Gecko) Chrome/120 Mobile Safari/537.36',
                ),
                // 落地页触发下载 —— 拿到最真实的签名链接
                onDownloadStartRequest: (controller, request) {
                  _finish(request.url.toString());
                },
                // JS 跳转 / 302 到签名链接
                shouldOverrideUrlLoading: (controller, action) async {
                  final u = action.request.url?.toString() ?? '';
                  if (_isDownloadUrl(u)) {
                    _finish(u);
                    return NavigationActionPolicy.CANCEL;
                  }
                  return NavigationActionPolicy.ALLOW;
                },
                onLoadStop: (controller, url) async {
                  if (url != null && _isDownloadUrl(url.toString())) {
                    _finish(url.toString());
                    return;
                  }
                  await _scanPage(controller);
                },
                onReceivedError: (controller, request, error) {
                  // 不立即失败：部分落地页首屏会先报一次资源错误再跳转
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
