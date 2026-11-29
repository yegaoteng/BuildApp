import 'dart:math' as math;

/// 字节数 -> 人类可读
String formatBytes(num bytes, [int digits = 1]) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  final i = math.min(
      (math.log(bytes) / math.log(1024)).floor(), units.length - 1);
  final v = bytes / math.pow(1024, i);
  return '${v.toStringAsFixed(i == 0 ? 0 : digits)} ${units[i]}';
}

/// 速度：B/s -> xx MB/s
String formatSpeed(double bytesPerSecond) =>
    bytesPerSecond <= 0 ? '—' : '${formatBytes(bytesPerSecond)}/s';

/// 时长 -> 00:00 或 1:02:03
String formatDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60);
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

/// 剩余秒数 -> 「约 3 分 20 秒」
String formatEta(double? seconds) {
  if (seconds == null || seconds.isNaN || seconds.isInfinite) return '计算中';
  if (seconds < 1) return '即将完成';
  final d = Duration(seconds: seconds.ceil());
  if (d.inHours >= 1) return '约 ${d.inHours} 小时 ${d.inMinutes.remainder(60)} 分';
  if (d.inMinutes >= 1) return '约 ${d.inMinutes} 分 ${d.inSeconds.remainder(60)} 秒';
  return '约 ${d.inSeconds} 秒';
}

/// 语义化版本比较：a > b 返回 1，相等返回 0，a < b 返回 -1。
int compareVersion(String a, String b) {
  List<int> parts(String s) => s
      .split(RegExp(r'[.+_-]'))
      .map((e) => int.tryParse(e.trim()) ?? 0)
      .toList();
  final x = parts(a);
  final y = parts(b);
  final n = x.length > y.length ? x.length : y.length;
  for (var i = 0; i < n; i++) {
    final l = i < x.length ? x[i] : 0;
    final r = i < y.length ? y[i] : 0;
    if (l != r) return l > r ? 1 : -1;
  }
  return 0;
}
