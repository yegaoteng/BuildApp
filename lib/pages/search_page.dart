import 'package:flutter/material.dart';

import '../models/app_item.dart';
import '../services/api_service.dart';
import '../widgets/app_card.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage>
    with AutomaticKeepAliveClientMixin {
  final TextEditingController _controller = TextEditingController();
  late Future<StoreData> _future;
  String _query = '';

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _future = ApiService().fetch();
    _controller.addListener(() {
      if (_controller.text != _query) {
        setState(() => _query = _controller.text);
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 模糊匹配：先判断包含，再退化为子序列匹配（打错字 / 跳字也能命中）。
  static bool _fuzzy(String text, String q) {
    if (q.isEmpty) return true;
    if (text.contains(q)) return true;
    var i = 0;
    for (var j = 0; j < text.length && i < q.length; j++) {
      if (text[j] == q[i]) i++;
    }
    return i == q.length;
  }

  bool _match(AppItem app, String query) {
    final words = query.toLowerCase().trim().split(RegExp(r'\s+'))
      ..removeWhere((e) => e.isEmpty);
    if (words.isEmpty) return true;
    final text = app.searchText;
    return words.every((w) => _fuzzy(text, w));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('搜索', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
            child: TextField(
              controller: _controller,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: '搜索应用名、标签、包名…',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close_rounded, size: 20),
                        onPressed: _controller.clear,
                      ),
                filled: true,
                fillColor: cs.surface,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: cs.outline.withOpacity(0.35)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: cs.outline.withOpacity(0.35)),
                ),
              ),
            ),
          ),
          Expanded(
            child: FutureBuilder<StoreData>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snap.hasError) {
                  return Center(child: Text('加载失败：${snap.error}'));
                }
                final data = snap.data ??
                    const StoreData(store: StoreMeta(), tags: [], apps: []);

                if (_query.trim().isEmpty) {
                  return _Suggestions(
                    tags: data.tags,
                    apps: data.apps.take(6).toList(),
                    onTapTag: (t) => _controller.text = t,
                  );
                }

                final result =
                    data.apps.where((a) => _match(a, _query)).toList();
                if (result.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.search_off_rounded,
                            size: 52, color: cs.outline),
                        const SizedBox(height: 10),
                        const Text('没有找到相关应用'),
                        const SizedBox(height: 4),
                        Text('试试更短的关键词或标签名',
                            style: TextStyle(
                                fontSize: 12, color: cs.outline)),
                      ],
                    ),
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 4),
                      child: Text('找到 ${result.length} 个结果',
                          style: TextStyle(fontSize: 12, color: cs.outline)),
                    ),
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.only(bottom: 16),
                        itemCount: result.length,
                        itemBuilder: (_, i) => AppCard(app: result[i]),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Suggestions extends StatelessWidget {
  final List<String> tags;
  final List<AppItem> apps;
  final ValueChanged<String> onTapTag;

  const _Suggestions(
      {required this.tags, required this.apps, required this.onTapTag});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        if (tags.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Text('热门标签',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: tags
                  .map((t) => ActionChip(
                        label: Text(t),
                        onPressed: () => onTapTag(t),
                        backgroundColor: cs.primaryContainer,
                        labelStyle: TextStyle(
                            fontSize: 12, color: cs.onPrimaryContainer),
                      ))
                  .toList(),
            ),
          ),
        ],
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 20, 16, 4),
          child: Text('为你推荐',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        ),
        ...apps.map((a) => AppCard(app: a)),
      ],
    );
  }
}
