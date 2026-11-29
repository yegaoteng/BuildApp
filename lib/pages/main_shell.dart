import 'package:flutter/material.dart';

import '../services/download_manager.dart';
import '../services/package_service.dart';
import 'about_page.dart';
import 'download_page.dart';
import 'home_page.dart';
import 'search_page.dart';

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> with WidgetsBindingObserver {
  int _index = 0;
  late final List<Widget> _pages;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pages = [
      const HomePage(),
      const SearchPage(),
      DownloadPage(onGoHome: () => _switchTo(0)),
      const AboutPage(),
    ];
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // 从系统安装器返回后刷新已安装包名，卡片立即变成「打开」
      PackageService().refresh().then((_) {
        DownloadManager().syncInstalledState();
      });
    }
  }

  void _switchTo(int i) {
    if (mounted) setState(() => _index = i);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: _index, children: _pages),
      bottomNavigationBar: AnimatedBuilder(
        animation: DownloadManager(),
        builder: (context, _) {
          final n = DownloadManager().activeCount;
          return NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: _switchTo,
            height: 64,
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home_rounded),
                label: '首页',
              ),
              const NavigationDestination(
                icon: Icon(Icons.search_outlined),
                selectedIcon: Icon(Icons.search_rounded),
                label: '搜索',
              ),
              NavigationDestination(
                icon: Badge(
                  isLabelVisible: n > 0,
                  label: Text('$n'),
                  child: const Icon(Icons.download_outlined),
                ),
                selectedIcon: Badge(
                  isLabelVisible: n > 0,
                  label: Text('$n'),
                  child: const Icon(Icons.download_rounded),
                ),
                label: '下载',
              ),
              const NavigationDestination(
                icon: Icon(Icons.info_outline),
                selectedIcon: Icon(Icons.info_rounded),
                label: '关于',
              ),
            ],
          );
        },
      ),
    );
  }
}
