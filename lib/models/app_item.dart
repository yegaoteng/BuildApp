import 'dart:convert';

/// 应用商店自身信息，供「关于页 - 检查更新」使用。
/// 数据源若是纯数组，则用默认值。
class StoreMeta {
  final String name;
  final String version;
  final String? changelog;
  final String? apkUrl;

  const StoreMeta({
    this.name = '新帆应用商店',
    this.version = '1.0.0',
    this.changelog,
    this.apkUrl,
  });

  factory StoreMeta.fromJson(Map<String, dynamic> json) => StoreMeta(
        name: (json['name'] ?? '新帆应用商店').toString(),
        version: (json['version'] ?? '1.0.0').toString(),
        changelog: json['changelog']?.toString(),
        apkUrl: json['apk_url']?.toString(),
      );
}

/// 单个应用条目。
///
/// 兼容两套字段（真实数据 / 扩展数据）：
/// - `code` ⇄ `id`，`desc` ⇄ `description`，`size` 支持 "12.6MB" 字符串或字节数
/// - `icon` / `url` 支持相对路径（如 `./ico/x.png`、`app/x.apk`），
///   按数据源 URL 的目录自动展开为绝对地址
/// - 可选扩展：`backup_url`、`tags`、`version_url`、`open_url`、
///   `package_name`、`resolve_hint`、`updateDate`
class AppItem {
  final String id;
  final String name;
  final String icon;
  final String version;
  final int versionCode;
  final String url;
  final String? backupUrl;
  final List<String> tags;
  final bool versionUrl;
  final bool openUrl;
  final String? packageName;
  final String? description;
  final int? size;
  final String? updateDate;
  final String? resolveHint;

  /// GitHub 加速镜像候选。gh-proxy 节点失效时下载器会依次中继。
  static const List<String> ghMirrors = [
    'https://ghfast.top/',
    'https://ghproxy.net/',
    'https://mirror.ghproxy.com/',
    'https://gh-proxy.com/',
  ];

  const AppItem({
    required this.id,
    required this.name,
    required this.icon,
    required this.version,
    required this.url,
    this.versionCode = 0,
    this.backupUrl,
    this.tags = const [],
    this.versionUrl = false,
    this.openUrl = false,
    this.packageName,
    this.description,
    this.size,
    this.updateDate,
    this.resolveHint,
  });

  factory AppItem.fromJson(Map<String, dynamic> j, {String baseUrl = ''}) {
    final rawTags = _toStringList(j['tags']);
    final desc = (j['description'] ?? j['desc'])?.toString();
    final name = (j['name'] ?? '未命名应用').toString();
    final id = (j['id'] ?? j['code'] ?? j['package_name'] ?? name).toString();

    return AppItem(
      id: id,
      name: name,
      icon: _abs((j['icon'] ?? '').toString(), baseUrl),
      version: (j['version'] ?? '1.0').toString(),
      versionCode: _toInt(j['version_code']),
      url: _abs((j['url'] ?? '').toString(), baseUrl),
      backupUrl: j['backup_url'] == null
          ? null
          : _abs(j['backup_url'].toString(), baseUrl),
      tags: rawTags.isEmpty ? inferTags(name, desc, id) : rawTags,
      versionUrl: _toBool(j['version_url']),
      openUrl: _toBool(j['open_url']),
      packageName: j['package_name']?.toString(),
      description: desc,
      size: _parseSize(j['size']),
      updateDate: j['updateDate']?.toString() ?? j['update_date']?.toString(),
      resolveHint: j['resolve_hint']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'icon': icon,
        'version': version,
        'version_code': versionCode,
        'url': url,
        'backup_url': backupUrl,
        'tags': tags,
        'version_url': versionUrl,
        'open_url': openUrl,
        'package_name': packageName,
        'description': description,
        'size': size,
        'updateDate': updateDate,
        'resolve_hint': resolveHint,
      };

  /// 下载落盘用的安全文件名。
  String get fileName =>
      '${id.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_')}_$version.apk';

  String get searchText =>
      '$name ${packageName ?? ''} ${tags.join(' ')} ${description ?? ''} '
      '$version $id ${updateDate ?? ''}'.toLowerCase();

  /// 下载候选地址：主链接 → 各 GitHub 加速镜像 → GitHub 直连 → 备用链接。
  /// 任一线路失败都会自动切换，且已下载字节全部保留（Range 续传）。
  List<String> downloadCandidates() {
    final out = <String>[];
    void add(String? u) {
      if (u == null || u.isEmpty || out.contains(u)) return;
      out.add(u);
    }

    add(url);
    final inner = _extractGithubInner(url);
    if (inner != null) {
      for (final m in ghMirrors) {
        add('$m$inner');
      }
      add(inner); // GitHub 直连兜底
      // 备用链接若也是 gh-proxy 地址，同样展开镜像
      if (backupUrl != null && backupUrl!.contains('github.com')) {
        final b = _extractGithubInner(backupUrl!);
        if (b != null) {
          for (final m in ghMirrors) {
            add('$m$b');
          }
          add(b);
        }
      }
    }
    add(backupUrl);
    return out;
  }

  /// 从 `https://xxx/https://github.com/...` 中剥出内层 GitHub 地址。
  static String? _extractGithubInner(String u) {
    const marker = 'https://github.com/';
    final i = u.indexOf(marker);
    if (i < 0) return null;
    return u.substring(i);
  }

  /// 相对路径按数据源所在目录展开；绝对地址原样返回。
  ///
  /// 刻意用字符串拼接而不是 Uri.resolve：gh-proxy 的 URL 形如
  /// `https://host/https://github.com/...`，Uri 规范化会把内层 `https://`
  /// 压成 `https:/`，导致代理链接失效。
  static String _abs(String value, String baseUrl) {
    if (value.isEmpty) return '';
    if (value.startsWith('http://') || value.startsWith('https://')) {
      return value;
    }
    if (baseUrl.isEmpty) return value;

    final clean = baseUrl.split(RegExp(r'[?#]')).first;
    final cut = clean.lastIndexOf('/');
    var dir = cut >= 0 ? clean.substring(0, cut + 1) : '$clean/';

    var rel = value;
    while (rel.startsWith('./')) {
      rel = rel.substring(2);
    }
    // 有限的 ../ 回退（按目录段处理，不破坏 scheme 里的 //）
    while (rel.startsWith('../')) {
      rel = rel.substring(3);
      final end = dir.endsWith('/') ? dir.length - 1 : dir.length;
      final prev = dir.lastIndexOf('/', end - 1);
      if (prev <= 'https://'.length - 1) break;
      dir = dir.substring(0, prev + 1);
    }
    return dir + rel;
  }

  /// 无 tags 字段时按名称 / 简介关键字自动归类，保证首页顶部分类可用。
  static List<String> inferTags(String name, String? desc, String id) {
    final text = '$name ${desc ?? ''} $id'.toLowerCase();
    final out = <String>[];
    void hit(List<String> keys, String tag) {
      if (keys.any(text.contains) && !out.contains(tag)) out.add(tag);
    }

    hit(['影视', '视频', '电影', '追剧', '资源网站', 'yetv'], '影音');
    hit(['音乐', '酷狗', '歌曲', 'svip', 'kgg', 'freenote'], '音乐');
    hit(['解析', '提取', '下载', '解锁', '无水印', '工具', 'tqm'], '工具');
    hit(['vpn', 'clash', '代理', '节点', '网络', 'meta'], '网络');
    hit(['笔记', '阅读', 'note', '书'], '阅读');
    if (out.isEmpty) out.add('其他');
    return out;
  }

  /// "12.6MB" / "111.8MB" / "42MB" / 字节数 → 字节。
  static int? _parseSize(dynamic v) {
    if (v == null) return null;
    if (v is int) return v > 0 ? v : null;
    final s = v.toString().trim();
    if (s.isEmpty) return null;
    final m = RegExp(r'^([\d.]+)\s*([KMGT]?B)?$', caseSensitive: false)
        .firstMatch(s.replaceAll(' ', ''));
    if (m == null) return null;
    final n = double.tryParse(m.group(1)!) ?? 0;
    final unit = (m.group(2) ?? 'B').toUpperCase();
    const map = {
      'B': 1,
      'KB': 1024,
      'MB': 1024 * 1024,
      'GB': 1024 * 1024 * 1024,
      'TB': 1024 * 1024 * 1024 * 1024,
    };
    final bytes = (n * (map[unit] ?? 1)).round();
    return bytes > 0 ? bytes : null;
  }

  /// tags 兼容数组与逗号/空格分隔字符串。
  static List<String> _toStringList(dynamic v) {
    if (v == null) return const [];
    if (v is List) {
      return v
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }
    return v
        .toString()
        .split(RegExp(r'[,，\s]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  static int _toInt(dynamic v) =>
      v is int ? v : int.tryParse(v?.toString() ?? '') ?? 0;

  static bool _toBool(dynamic v) =>
      v == true || v == 1 || v == 'true' || v == '1';
}

/// 接口返回的整包数据。
class StoreData {
  final StoreMeta store;
  final List<String> tags;
  final List<AppItem> apps;

  const StoreData({
    required this.store,
    required this.tags,
    required this.apps,
  });

  /// 兼容三种形态：完整对象 / 只有 apps 的对象 / 纯数组。
  /// [baseUrl] 用于展开 icon / url 里的相对路径。
  factory StoreData.parse(dynamic raw, {String baseUrl = ''}) {
    dynamic data = raw;
    if (data is String) data = jsonDecode(data);

    Map<String, dynamic>? root;
    List<dynamic>? list;
    if (data is Map) {
      root = Map<String, dynamic>.from(data);
      final a = data['apps'];
      if (a is List) list = a;
    } else if (data is List) {
      list = data;
    }

    final apps = (list ?? [])
        .whereType<Map>()
        .map((e) => AppItem.fromJson(
            Map<String, dynamic>.from(e), baseUrl: baseUrl))
        .where((a) => a.id.isNotEmpty)
        .toList();

    final declared = <String>[];
    if (root != null) {
      final t = root['tags'];
      if (t is List) declared.addAll(t.map((e) => e.toString()));
    }
    for (final a in apps) {
      for (final t in a.tags) {
        if (!declared.contains(t)) declared.add(t);
      }
    }

    return StoreData(
      store: root == null
          ? const StoreMeta()
          : StoreMeta.fromJson(root['store'] is Map
              ? Map<String, dynamic>.from(root['store'] as Map)
              : <String, dynamic>{}),
      tags: declared,
      apps: apps,
    );
  }
}
