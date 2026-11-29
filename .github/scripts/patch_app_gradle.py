#!/usr/bin/env python3
"""在 `flutter create` 生成的 android/app/build.gradle.kts 上打最小补丁。

背景：整文件覆盖 app/build.gradle.kts 会与当前 Flutter 版本的 AGP / KGP
DSL 冲突（AGP 9 + KGP 2.2 下 kotlinOptions / jvmTarget 已弃用，Gradle
Kotlin DSL 脚本编译会把 deprecated 直接判为 error，assembleRelease 失败）。
所以这里以【模板原版】为准，只改 4 处必要配置，其余原封不动。

用法： python3 .github/scripts/patch_app_gradle.py <项目根目录>
"""
import pathlib
import re
import sys

TARGET = "android/app/build.gradle.kts"
APP_ID = "com.xinfan.store"


def patch(path: pathlib.Path) -> None:
    s = path.read_text(encoding="utf-8")
    before = s

    # 1) namespace / applicationId 必须与 MainActivity 的 package、
    #    FileProvider authority（com.xinfan.store.fileprovider）一致
    s = re.sub(r'namespace\s*=\s*"[^"]*"',
               f'namespace = "{APP_ID}"', s, count=1)
    s = re.sub(r'applicationId\s*=\s*"[^"]*"',
               f'applicationId = "{APP_ID}"', s, count=1)

    # 2) release 用 debug 签名，便于直装（模板通常已自带，有则跳过）
    if "signingConfig" not in s:
        m = re.search(r'(release\s*\{\s*\n)', s)
        if m:
            s = s[:m.end()] + \
                '            signingConfig = signingConfigs.getByName("debug")\n' + \
                s[m.end():]

    # 3) FileProvider 需要 androidx.core
    if "androidx.core:core-ktx" not in s:
        s = s.rstrip() + """

// FileProvider（调起系统安装器）需要
dependencies {
    implementation("androidx.core:core-ktx:1.13.1")
}
"""

    if s != before:
        path.write_text(s, encoding="utf-8")
        print(f"[patch] 已更新 {TARGET}")
    else:
        print(f"[patch] {TARGET} 已是目标配置")

    # 校验：绝不改动模板自己的 Kotlin / AGP DSL
    print(f"[patch] namespace / applicationId -> {APP_ID}")
    print("[patch] 保留模板原版 kotlinOptions / compilerOptions / plugins")


def main() -> None:
    if len(sys.argv) < 2:
        print("用法: python3 .github/scripts/patch_app_gradle.py <项目根目录>")
        sys.exit(1)
    p = pathlib.Path(sys.argv[1]) / TARGET
    if not p.exists():
        print(f"未找到 {p}，请先运行 flutter create 生成 android/ 骨架")
        sys.exit(1)
    patch(p)
    print("--- 补丁后前 30 行 ---")
    print("\n".join(p.read_text(encoding="utf-8").splitlines()[:30]))


if __name__ == "__main__":
    main()
