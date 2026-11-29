#!/usr/bin/env python3
"""修补 Pub 缓存里第三方插件的 AGP 9 ProGuard 配置（幂等、通用）。

背景：
  flutter_inappwebview_android 1.1.3 的 android/build.gradle 第 44 行用了
      getDefaultProguardFile('proguard-android.txt')
  AGP 8.x 起只是警告，AGP 9 / Flutter 3.35+ 直接判为配置错误：
      `getDefaultProguardFile('proguard-android.txt')` is no longer supported
      since it includes `-dontoptimize`, which prevents R8 from performing
      many optimizations. Instead use `proguard-android-optimize.txt`.
  评估 :flutter_inappwebview_android 子项目时即失败，assembleRelease 挂掉。

做法：
  不 fork 插件、不改 pubspec，只在 `flutter pub get` 之后扫描 Pub 缓存里
  所有插件的 android/build.gradle(.kts)，把精确的旧文件名替换成新文件名。
  `proguard-android-optimize.txt` 本身不含子串 `proguard-android.txt`，
  因此重复执行不会二次替换，天然幂等。

用法：
  python3 .github/scripts/patch_pub_proguard.py [pub_cache_root ...]
  不传参数时自动探测 PUB_CACHE / ~/.pub-cache / flutter pub cache path。
"""
import os
import pathlib
import subprocess
import sys

OLD = "proguard-android.txt"
NEW = "proguard-android-optimize.txt"


def candidate_roots(argv):
    roots = []
    for a in argv:
        if a and a.strip():
            roots.append(pathlib.Path(a.strip()))

    env = os.environ.get("PUB_CACHE", "").strip()
    if env:
        roots.append(pathlib.Path(env))
    home = pathlib.Path(os.path.expanduser("~"))
    roots += [
        home / ".pub-cache",
        home / ".pub-cache" / "hosted" / "pub.dev",
        home / ".pub-cache" / "hosted" / "pub.flutter-io.cn",
        pathlib.Path("/root/.pub-cache"),
        pathlib.Path(os.getcwd()) / ".pub-cache",
    ]
    # flutter pub cache path 给出的是最准确的路径
    try:
        out = subprocess.run(
            ["flutter", "pub", "cache", "path"],
            capture_output=True, text=True, timeout=30, check=False)
        p = (out.stdout or "").strip().splitlines()
        if p and p[-1]:
            roots.append(pathlib.Path(p[-1].strip()))
    except (FileNotFoundError, subprocess.SubprocessError):
        pass

    seen, uniq = set(), []
    for r in roots:
        try:
            key = str(r.resolve())
            if key not in seen and r.exists() and r.is_dir():
                seen.add(key)
                uniq.append(r)
        except OSError:
            # /root/.pub-cache 等无权限目录直接跳过，不要让补丁脚本自己挂掉
            continue
    return uniq


def main():
    roots = candidate_roots(sys.argv[1:])
    print("[proguard] 扫描根目录：")
    for r in roots:
        print("  -", r)

    changed = []
    for root in roots:
        for pattern in ("**/android/build.gradle", "**/android/build.gradle.kts"):
            try:
                matches = list(root.glob(pattern))
            except OSError:
                continue
            for p in matches:
                try:
                    s = p.read_text(encoding="utf-8")
                except (OSError, UnicodeDecodeError):
                    continue
                if OLD not in s:
                    continue
                new = s.replace(OLD, NEW)
                p.write_text(new, encoding="utf-8")
                changed.append(p)

    if changed:
        print(f"[proguard] 已修补 {len(changed)} 个文件：")
        for p in changed:
            print("  ", p)
    else:
        print("[proguard] 未发现旧配置（插件已修复或缓存路径不同），跳过")
        print("[proguard] 提示：可用 `flutter pub cache path` 查路径后作为参数传入")
    print("[proguard] 完成（不修改业务代码，仅修补 Pub 缓存中的插件配置）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
