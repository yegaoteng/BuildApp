import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'pages/main_shell.dart';
import 'services/api_service.dart';
import 'services/app_size_service.dart';
import 'services/download_manager.dart';
import 'services/icon_cache.dart';
import 'services/landing_resolver.dart';
import 'services/package_service.dart';
import 'services/settings_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 状态栏透明、图标深色
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
  ));
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  // 设置（FPS / 线程数）→ 大小探测缓存 → 已安装包名 → 历史下载任务
  await SettingsService().init();
  await AppSizeService().init();
  await ApiService().loadCustomUrl();
  await PackageService().refresh();
  // 图标缓存目录预热，首次滚动到卡片时不必等目录创建
  await IconCache().stats();
  await DownloadManager().restore();

  runApp(const XinfanStoreApp());
}

class XinfanStoreApp extends StatelessWidget {
  const XinfanStoreApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '新帆应用商店',
      debugShowCheckedModeBanner: false,
      // 落地页静默 WebView 需要借助这个 navigatorKey 挂一个透明路由
      navigatorKey: LandingResolver.navigatorKey,
      themeMode: ThemeMode.system,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      home: const MainShell(),
    );
  }

  ThemeData _theme(Brightness brightness) {
    const seed = Color(0xFF2E6BE6);
    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: AppBarTheme(
        centerTitle: true,
        elevation: 0,
        scrolledUnderElevation: 1,
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surface,
        elevation: 0,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}
