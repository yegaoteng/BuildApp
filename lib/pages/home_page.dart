import 'package:flutter/material.dart';

import '../models/app_item.dart';
import '../services/api_service.dart';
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

  @override
  Widget build(BuildContext context) {
    super.build(context);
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
          final data = snap.data ?? const StoreData(store: StoreMeta(), tags: [], apps: []);
          final tags = <String>['全部', ...data.tags];
          if (!tags.contains(_tag)) _tag = '全部';
          final apps = _tag == '全部'
              ? data.apps
              : data.apps.where((a) => a.tags.contains(_tag)).toList();

          return Column(
            children: [
              if (ApiService().usingFallback)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 7),
                  color: Theme.of(context)
                      .colorScheme
                      .secondaryContainer,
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
                    return ChoiceChip(
                      label: Text(t),
                      selected: t == _tag,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _tag = t),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Text('$_tag · 共 ${apps.length} 款应用',
                        style: TextStyle(
                            fontSize: 12,
                            color: Theme.of(context).colorScheme.outline)),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Expanded(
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
                          padding: const EdgeInsets.only(bottom: 16, top: 4),
                          itemCount: apps.length,
                          itemBuilder: (_, i) => AppCard(app: apps[i]),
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
