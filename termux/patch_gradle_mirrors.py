#!/usr/bin/env python3
"""把国内镜像仓库注入 flutter create 生成的 Gradle 模板（幂等）。

用法： python3 patch_gradle_mirrors.py <项目根目录>
"""
import pathlib
import sys

BLOCK = """        maven { url = uri("https://maven.aliyun.com/repository/google") }
        maven { url = uri("https://maven.aliyun.com/repository/public") }
        maven { url = uri("https://maven.aliyun.com/repository/gradle-plugin") }
"""

GROOVY_BLOCK = """        maven { url 'https://maven.aliyun.com/repository/google' }
        maven { url 'https://maven.aliyun.com/repository/public' }
        maven { url 'https://maven.aliyun.com/repository/gradle-plugin' }
"""

FILES = [
    "android/settings.gradle.kts",
    "android/build.gradle.kts",
    "android/settings.gradle",
    "android/build.gradle",
]


def patch(path: pathlib.Path) -> bool:
    if not path.exists():
        return False
    src = path.read_text(encoding="utf-8")
    if "maven.aliyun.com" in src:
        return False
    block = GROOVY_BLOCK if path.suffix == ".gradle" else BLOCK
    out = []
    count = 0
    for line in src.splitlines(keepends=True):
        out.append(line)
        if "repositories {" in line and count < 2:
            # flutter 模板里 pluginManagement / allprojects 各有一个 repositories 块
            out.append("\n" + block)
            count += 1
    if count == 0:
        return False
    path.write_text("".join(out), encoding="utf-8")
    return True


def main() -> None:
    if len(sys.argv) < 2:
        print("用法: python3 patch_gradle_mirrors.py <项目根目录>")
        sys.exit(1)
    root = pathlib.Path(sys.argv[1])
    changed = False
    for rel in FILES:
        p = root / rel
        if patch(p):
            print(f"[mirror] 已注入 {rel}")
            changed = True
    if not changed:
        print("[mirror] 模板已包含镜像或无需修改")


if __name__ == "__main__":
    main()
