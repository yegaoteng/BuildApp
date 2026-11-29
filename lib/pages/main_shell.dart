import 'package:flutter/material.dart';

import '../services/download_manager.dart';
import '../services/package_service.dart';
import '../services/settings_service.dart';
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
    final raw = <Widget>[
      const HomePage(),
      const SearchPage(),
      DownloadPage(onGoHome: () => _switchTo(0)),
      const AboutPage(),
    ];
    // 用 IndexedStack 保留各页滚动位置 / 输入内容，外层叠加切换动效
    _pages = [
      for (var i = 0; i < raw.length; i++)
        _AnimatedPage(
          index: i,
          active: i == _index,
          child: raw[i],
        ),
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
    if (!mounted || i == _index) return;
    setState(() {
      // 重建 _pages 让对应 _AnimatedPage 收到 active 变化
      final raw = <Widget>[
        const HomePage(),
        const SearchPage(),
        DownloadPage(onGoHome: () => _switchTo(0)),
        const AboutPage(),
      ];
      _index = i;
      _pages
        ..clear()
        ..addAll([
          for (var k = 0; k < raw.length; k++)
            _AnimatedPage(index: k, active: k == i, child: raw[k]),
        ]);
    });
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
              _dest(0, Icons.home_outlined, Icons.home_rounded, '首页'),
              _dest(1, Icons.search_outlined, Icons.search_rounded, '搜索'),
              NavigationDestination(
                icon: _BouncyIcon(
                  active: _index == 2,
                  index: 2,
                  child: Badge(
                    isLabelVisible: n > 0,
                    label: Text('$n'),
                    child: const Icon(Icons.download_outlined),
                  ),
                ),
                selectedIcon: _BouncyIcon(
                  active: _index == 2,
                  index: 2,
                  child: Badge(
                    isLabelVisible: n > 0,
                    label: Text('$n'),
                    child: const Icon(Icons.download_rounded),
                  ),
                ),
                label: '下载',
              ),
              _dest(3, Icons.info_outline, Icons.info_rounded, '关于'),
            ],
          );
        },
      ),
    );
  }

  NavigationDestination _dest(
          int index, IconData outline, IconData rounded, String label) =>
      NavigationDestination(
        icon: _BouncyIcon(
            active: _index == index,
            index: index,
            child: Icon(outline)),
        selectedIcon: _BouncyIcon(
            active: _index == index,
            index: index,
            child: Icon(rounded)),
        label: label,
      );
}

/// 底部 tab 图标：选中时弹性放大 + 淡入。
class _BouncyIcon extends StatelessWidget {
  final bool active;
  final int index;
  final Widget child;

  const _BouncyIcon(
      {required this.active, required this.index, required this.child});

  @override
  Widget build(BuildContext context) {
    final s = SettingsService();
    return AnimatedScale(
      scale: active ? 1.12 : 1.0,
      duration: s.animate(340),
      curve: Curves.elasticOut,
      child: AnimatedOpacity(
        opacity: active ? 1.0 : 0.78,
        duration: s.animate(220),
        child: child,
      ),
    );
  }
}

/// 页面级切换动效：按 index 轮换「淡入」「弹性放大」「侧向滑入 + 淡出」。
/// 由 IndexedStack 承载，页面状态不会因切换而丢失。
class _AnimatedPage extends StatefulWidget {
  final int index;
  final bool active;
  final Widget child;

  const _AnimatedPage(
      {required this.index, required this.active, required this.child});

  @override
  State<_AnimatedPage> createState() => _AnimatedPageState();
}

class _AnimatedPageState extends State<_AnimatedPage> {
  late bool _shown = widget.active;

  @override
  void didUpdateWidget(_AnimatedPage old) {
    super.didUpdateWidget(old);
    if (widget.active != old.active) {
      _shown = widget.active;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = SettingsService();
    final dur = s.animate(400);
    final mode = widget.index % 3;

    Widget w = widget.child;

    // 淡出 / 淡入（所有页都有）
    w = AnimatedOpacity(
      opacity: _shown ? 1.0 : 0.0,
      duration: dur,
      curve: Curves.easeOutCubic,
      child: w,
    );

    if (mode == 1) {
      // 弹性放大
      w = AnimatedScale(
        scale: _shown ? 1.0 : 0.90,
        duration: s.animate(520),
        curve: Curves.elasticOut,
        child: w,
      );
    } else if (mode == 2) {
      // 侧向滑入
      w = AnimatedSlide(
        offset: _shown ? Offset.zero : const Offset(0.045, 0),
        duration: dur,
        curve: Curves.easeOutCubic,
        child: w,
      );
    } else {
      // 轻微上浮
      w = AnimatedSlide(
        offset: _shown ? Offset.zero : const Offset(0, 0.02),
        duration: dur,
        curve: Curves.easeOutCubic,
        child: w,
      );
    }
    return w;
  }
}
