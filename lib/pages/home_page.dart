import 'package:flutter/material.dart';

import '../models/app_item.dart';
import '../services/api_service.dart';
import '../services/settings_service.dart';
import '../widgets/app_card.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with AutomaticKeepAliveClientMixin {
  late Future<StoreData> _future;
  String _tag = '全部';

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _future = ApiService().fetch();
  }

  Future<void> _refresh() async {
    final f = ApiService().fetch(force: true);
    setState(() => _future = f);
    await f;
  }

  /// 不同分类用不同入场效果：淡入上滑 / 弹性放大 / 侧向滑入淡出。
  int _effectFor(String tag) =>
      tag.codeUnits.fold(0, (a, b) => (a + b) & 0x7fffffff) % 3;

  Widget _transition(Widget child, Animation<double> animation, int effect) {
    final fade = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
    var w = child;

    switch (effect) {
      case 0: // 淡入 + 轻微上滑
        w = SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.045),
            end: Offset.zero,
          ).animate(fade),
          child: w,
        );
        w = FadeTransition(opacity: fade, child: w);
        break;
      case 1: // 弹性放大
        {
          final elastic = CurvedAnimation(
              parent: animation, curve: Curves.elasticOut);
          w = ScaleTransition(
            scale: Tween<double>(begin: 0.90, end: 1.0).animate(elastic),
            child: w,
          );
          w = FadeTransition(opacity: fade, child: w);
          break;
        }
      default: // 侧向滑入 + 淡出
        w = SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0.06, 0),
            end: Offset.zero,
          ).animate(fade),
          child: w,
        );
        w = FadeTransition(opacity: fade, child: w);
        break;
    }
    // 各类 *Transition 自身监听 animation 重绘，无需额外 AnimatedBuilder
    return w;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final s = SettingsService();
    return Scaffold(
      appBar: AppBar(
        title: const Text('新帆应用商店',
            style: TextStyle(fontWeight: FontWeight.w700)),
        actions: [
          IconButton(
            onPressed: _refresh,
            icon: const Icon(Icons.refresh_rounded),
            tooltip: '刷新应用列表',
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: FutureBuilder<StoreData>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return _ErrorView(onRetry: _refresh, error: '${snap.error}');
          }
          final data = snap.data ??
              const StoreData(store: StoreMeta(), tags: [], apps: []);
          final tags = <String>['全部', ...data.tags];
          if (!tags.contains(_tag)) _tag = '全部';
          final apps = _tag == '全部'
              ? data.apps
              : data.apps.where((a) => a.tags.contains(_tag)).toList();

          final effect = _effectFor(_tag);

          return Column(
            children: [
              if (ApiService().usingFallback)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 7),
                  color: Theme.of(context).colorScheme.secondaryContainer,
                  child: Text(
                    '数据接口暂不可用，正在展示随包内置的应用列表',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: Theme.of(context)
                          .colorScheme
                          .onSecondaryContainer,
                    ),
                  ),
                ),
              // 顶部分类：选中项弹性放大、淡入切换
              SizedBox(
                height: 50,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 8),
                  scrollDirection: Axis.horizontal,
                  itemCount: tags.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    final t = tags[i];
                    final selected = t == _tag;
                    return AnimatedScale(
                      scale: selected ? 1.06 : 1.0,
                      duration: s.animate(300),
                      curve: Curves.elasticOut,
                      child: AnimatedOpacity(
                        opacity: selected ? 1.0 : 0.72,
                        duration: s.animate(240),
                        child: ChoiceChip(
                          label: Text(t),
                          selected: selected,
                          showCheckmark: false,
                          onSelected: (_) => setState(() => _tag = t),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                      ),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    AnimatedSwitcher(
                      duration: s.animate(280),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, a) => FadeTransition(
                          opacity: a,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, 0.3),
                              end: Offset.zero,
                            ).animate(a),
                            child: child,
                          )),
                      child: Text(
                        '$_tag · 共 ${apps.length} 款应用',
                        key: ValueKey(_tag),
                        style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context).colorScheme.outline),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Expanded(
                // 分类切换：淡出旧列表，按分类用淡入 / 弹性 / 滑入呈现新列表
                child: AnimatedSwitcher(
                  duration: s.animate(420),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  layoutBuilder: (currentChild, previousChildren) => Stack(
                    alignment: Alignment.topCenter,
                    children: <Widget>[
                      ...previousChildren,
                      if (currentChild != null) currentChild,
                    ],
                  ),
                  transitionBuilder: (child, animation) =>
                      _transition(child, animation, effect),
                  child: KeyedSubtree(
                    key: ValueKey('$_tag-${apps.length}'),
                    child: RefreshIndicator(
                      onRefresh: _refresh,
                      child: apps.isEmpty
                          ? ListView(
                              physics: const AlwaysScrollableScrollPhysics(),
                              children: const [
                                SizedBox(height: 120),
                                Center(child: Text('该分类下暂无应用')),
                              ],
                            )
                          : ListView.builder(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding:
                                  const EdgeInsets.only(bottom: 16, top: 4),
                              itemCount: apps.length,
                              itemBuilder: (_, i) => AppCard(app: apps[i]),
                            ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  final VoidCallback onRetry;
  final String error;

  const _ErrorView({required this.onRetry, required this.error});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_rounded, size: 54),
            const SizedBox(height: 12),
            const Text('应用列表加载失败'),
            const SizedBox(height: 6),
            Text(error,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 11,
                    color: Theme.of(context).colorScheme.outline)),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('重新加载'),
            ),
          ],
        ),
      ),
    );
  }
}
