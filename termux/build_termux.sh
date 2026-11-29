#!/data/data/com.termux/files/usr/bin/bash
# ============================================================================
# 新帆应用商店 · Termux 一键构建脚本
#
# 运行方式（Termux 里必须用 bash 开头，别用 sh）：
#     bash termux/build_termux.sh
#
# 做的事：
#   1. 安装 Termux 依赖（git / curl / unzip / openjdk-17 / python3 ...）
#   2. 装 Flutter SDK，并把 dart-sdk 换成 Linux ARM64 版（Termux 是 aarch64）
#   3. 装 Android SDK commandline-tools + platform/build-tools
#   4. 配置 Gradle 国内镜像：发行包 + Maven 仓库 + Flutter/Pub 存储
#   5. flutter pub get && flutter build apk --release --split-per-abi
#
# 说明：Termux 默认 shell 不一定是 bash，flutter / gradlew / sdkmanager 都是
#       bash 脚本，因此下面所有关键指令都显式用 `bash` 调用，gradlew 的
#       shebang 也会被改成 Termux 的 bash。
# ============================================================================
set -Eeuo pipefail

PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOME_DIR="${HOME:-/data/data/com.termux/files/home}"

FLUTTER_DIR="${FLUTTER_DIR:-$HOME_DIR/flutter}"
SDK_DIR="${ANDROID_SDK_DIR:-$HOME_DIR/android-sdk}"
GRADLE_USER_HOME="${GRADLE_USER_HOME:-$HOME_DIR/.gradle}"
OUT_DIR="${OUT_DIR:-$PROJECT_DIR/output}"

# ---- 镜像站（可用环境变量覆盖）--------------------------------------------
export PUB_HOSTED_URL="${PUB_HOSTED_URL:-https://pub.flutter-io.cn}"
export FLUTTER_STORAGE_BASE_URL="${FLUTTER_STORAGE_BASE_URL:-https://storage.flutter-io.cn}"
export GRADLE_USER_HOME
# Gradle 发行包镜像站：华为云 / 腾讯云二选一
GRADLE_DIST_MIRROR="${GRADLE_DIST_MIRROR:-https://repo.huaweicloud.com/gradle/}"
# Dart ARM64 SDK（Google 官方 archive；不通时把 DART_SDK_URL 换成你的镜像）
DART_SDK_URL="${DART_SDK_URL:-https://storage.googleapis.com/dart-archive/channels/stable/release/latest/sdk/dartsdk-linux-arm64-release.zip}"
# Android cmdline-tools（dl.google.com 不通时可用 ANDROID_CMDLINE_URL 覆盖）
ANDROID_CMDLINE_URL="${ANDROID_CMDLINE_URL:-https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip}"
ANDROID_PLATFORM="${ANDROID_PLATFORM:-android-35}"
ANDROID_BUILD_TOOLS="${ANDROID_BUILD_TOOLS:-35.0.0}"
FLUTTER_CHANNEL="${FLUTTER_CHANNEL:-stable}"

log() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m[!] %s\033[0m\n' "$*"; }

# ---- 0. 环境检查 -----------------------------------------------------------
if [ ! -d "$PREFIX/bin" ]; then
    echo "请在 Termux 中运行本脚本（未找到 $PREFIX/bin）"
    exit 1
fi
if [ ! -f "$PROJECT_DIR/pubspec.yaml" ]; then
    echo "未找到 pubspec.yaml，请确认项目目录结构完整：$PROJECT_DIR"
    exit 1
fi
log "项目目录：$PROJECT_DIR"
log "镜像配置：PUB_HOSTED_URL=$PUB_HOSTED_URL"
log "          FLUTTER_STORAGE_BASE_URL=$FLUTTER_STORAGE_BASE_URL"
log "          Gradle 发行包=$GRADLE_DIST_MIRROR"

# ---- 1. Termux 依赖 --------------------------------------------------------
log "1/6 安装 Termux 依赖"
log "这一步要联网下载 openjdk-17 等包，首次或默认源较慢时可能要几分钟"
log "下面 pkg/apt 的输出是【实时】的；若超过 2 分钟一行都不动，看 termux/README.md「卡在依赖安装」"

export DEBIAN_FRONTEND=noninteractive

# 心跳：apt 长时间静默时也能确认脚本没死。sleep 拆成 1 秒，
# 这样 kill 后不用等一整个周期。
_hb() {
    local waited=0 tick=0
    while :; do
        sleep 1
        waited=$((waited + 1)); tick=$((tick + 1))
        if [ "$tick" -ge 20 ]; then
            tick=0
            printf '\033[1;33m[..] 依赖安装仍在进行（已等待 %ss），Ctrl+C 可中断\033[0m\n' "$waited"
        fi
    done
}
_hb &
_HB_PID=$!
trap 'kill "$_HB_PID" 2>/dev/null || true' EXIT

# timeout 在 Termux coreutils 里才有，首次可能没装，做个降级包装
maybe_timeout() {
    local secs="$1"; shift
    if command -v timeout >/dev/null 2>&1; then
        timeout "$secs" "$@"
    else
        "$@"
    fi
}

# 只刷一次索引（原来循环 7 次 pkg install 会重复刷 7 次，慢得像卡死）
log "[1/2] 刷新 apt 索引（pkg update -y）"
maybe_timeout 600 pkg update -y </dev/null ||
    warn "pkg update 返回非 0，继续尝试安装；若源不可达会在下一步明确报错"

# 一次性装完：不重定向输出、关闭 stdin 防止 apt 弹交互把脚本挂住
log "[2/2] 安装 git curl wget unzip zip tar openjdk-17 python3"
_PKG_RC=0
maybe_timeout 1800 pkg install -y \
    git curl wget unzip zip tar openjdk-17 python3 </dev/null || _PKG_RC=$?

kill "$_HB_PID" 2>/dev/null || true
wait "$_HB_PID" 2>/dev/null || true
trap - EXIT

if [ "$_PKG_RC" -ne 0 ]; then
    echo ""
    echo "依赖安装失败（exit $_PKG_RC）。按下面顺序排查："
    echo "  1) 默认源太慢/被墙 → 另开会话执行 termux-change-repo，选清华 / 北外镜像"
    echo "  2) 另一个 Termux 会话正在用 apt（锁被占用）→ 关掉它或等它结束"
    echo "  3) 包名变了 → pkg search openjdk 查本源里的实际包名"
    echo "  4) 空间不足 → df -h \$HOME"
    echo "手动装好后重跑： bash termux/build_termux.sh"
    exit 1
fi

# 逐项校验，缺哪个说哪个，别等走到 Flutter 那步才炸
_MISSING=""
for c in git curl wget unzip zip tar java python3; do
    command -v "$c" >/dev/null 2>&1 || _MISSING="$_MISSING $c"
done
if [ -n "$_MISSING" ]; then
    echo "以下命令仍不可用：$_MISSING"
    echo "请手动执行： pkg install -y git curl wget unzip zip tar openjdk-17 python3"
    exit 1
fi
log "依赖就绪"
export JAVA_HOME="$(dirname "$(dirname "$(readlink -f "$(command -v java)")")")"
export ANDROID_HOME="$SDK_DIR"
export ANDROID_SDK_ROOT="$SDK_DIR"
export PATH="$JAVA_HOME/bin:$FLUTTER_DIR/bin:$SDK_DIR/platform-tools:$PATH"
log "JAVA_HOME=$JAVA_HOME"

# ---- 2. Flutter SDK（替换 ARM64 dart-sdk）----------------------------------
log "2/6 准备 Flutter SDK（$FLUTTER_CHANNEL）"
if [ ! -f "$FLUTTER_DIR/bin/flutter" ]; then
    rm -rf "$FLUTTER_DIR"
    # GitHub 不通时可把这里换成 gitee 镜像或 gh 加速地址
    git clone --depth 1 -b "$FLUTTER_CHANNEL" \
        https://github.com/flutter/flutter.git "$FLUTTER_DIR"
fi
# 浅克隆没有 tag，Flutter 版本探测可能失败，补一次 tags（失败不影响构建）
git -C "$FLUTTER_DIR" fetch --depth=1 --tags origin "$FLUTTER_CHANNEL" \
    >/dev/null 2>&1 || true
mkdir -p "$FLUTTER_DIR/bin/cache"

DART_BIN="$FLUTTER_DIR/bin/cache/dart-sdk/bin/dart"
if ! "$DART_BIN" --version >/dev/null 2>&1; then
    warn "替换 dart-sdk 为 Linux ARM64 版（Termux aarch64 跑不了官方 x64 版）"
    rm -rf "$FLUTTER_DIR/bin/cache/dart-sdk"
    TMP_ZIP="$HOME_DIR/dart-arm64.zip"
    curl -fL --retry 3 --connect-timeout 20 -o "$TMP_ZIP" "$DART_SDK_URL" \
        || { echo "Dart SDK 下载失败，请设置 DART_SDK_URL 指向可用镜像后重跑"; exit 1; }
    unzip -q -o "$TMP_ZIP" -d "$FLUTTER_DIR/bin/cache"
    rm -f "$TMP_ZIP"
    chmod +x "$FLUTTER_DIR/bin/cache/dart-sdk/bin/"* 2>/dev/null || true
fi

# 避免 flutter 工具误判版本后重新下载 x64 dart-sdk 覆盖掉 ARM64 版
if [ -f "$FLUTTER_DIR/bin/internal/engine.version" ]; then
    cp -f "$FLUTTER_DIR/bin/internal/engine.version" \
        "$FLUTTER_DIR/bin/cache/engine-dart-sdk.version" 2>/dev/null || true
fi
# x64 dart 编译的 snapshot 在 arm64 上跑不了，删掉让 dart 重新生成
rm -f "$FLUTTER_DIR/bin/cache/flutter_tools.snapshot" \
      "$FLUTTER_DIR/bin/cache/flutter_tools.stamp"
chmod +x "$FLUTTER_DIR/bin/flutter" 2>/dev/null || true

log "校验 Flutter（首次会编译 flutter_tools，约 1-3 分钟）"
bash "$FLUTTER_DIR/bin/flutter" --version || {
    warn "Flutter 自检未通过。常见原因：dart-sdk 架构不匹配 / 磁盘不足。"
    warn "可手动把 ARM64 Dart SDK 解压到 $FLUTTER_DIR/bin/cache/dart-sdk 后重跑。"
    exit 1
}

# ---- 3. Android SDK -------------------------------------------------------
log "3/6 准备 Android SDK"
mkdir -p "$SDK_DIR/cmdline-tools"
SDKM="$SDK_DIR/cmdline-tools/latest/bin/sdkmanager"
if [ ! -f "$SDKM" ]; then
    TMP_ZIP="$HOME_DIR/cmdline-tools.zip"
    curl -fL --retry 3 --connect-timeout 20 -o "$TMP_ZIP" "$ANDROID_CMDLINE_URL" \
        || { echo "cmdline-tools 下载失败，请设置 ANDROID_CMDLINE_URL 指向镜像后重跑"; exit 1; }
    rm -rf "$SDK_DIR/cmdline-tools"
    mkdir -p "$SDK_DIR/cmdline-tools"
    unzip -q -o "$TMP_ZIP" -d "$SDK_DIR/cmdline-tools"
    rm -f "$TMP_ZIP"
    if [ -d "$SDK_DIR/cmdline-tools/cmdline-tools" ]; then
        mv "$SDK_DIR/cmdline-tools/cmdline-tools" "$SDK_DIR/cmdline-tools/latest"
    fi
fi
chmod +x "$SDKM" 2>/dev/null || true

# sdkmanager 是 bash 脚本，Termux 里显式用 bash 开头执行
yes | bash "$SDKM" --sdk_root="$SDK_DIR" --licenses >/dev/null 2>&1 || true
bash "$SDKM" --sdk_root="$SDK_DIR" \
    "platform-tools" "platforms;$ANDROID_PLATFORM" "build-tools;$ANDROID_BUILD_TOOLS"

bash "$FLUTTER_DIR/bin/flutter" config --android-sdk "$SDK_DIR" --no-analytics

# ---- 4. Gradle 镜像站配置 --------------------------------------------------
log "4/6 配置 Gradle 国内镜像站"
mkdir -p "$GRADLE_USER_HOME"
cp -f "$PROJECT_DIR/termux/init.gradle" "$GRADLE_USER_HOME/init.gradle"
log "已安装全局 init.gradle（Maven 仓库走阿里云 / 华为云 / 腾讯云）"

WRAPPER="$PROJECT_DIR/android/gradle/wrapper/gradle-wrapper.properties"
if [ -f "$WRAPPER" ]; then
    python3 - "$WRAPPER" "$GRADLE_DIST_MIRROR" <<'PY'
import pathlib, re, sys
p = pathlib.Path(sys.argv[1])
mirror = sys.argv[2]
tail = mirror.split('://', 1)[-1].rstrip('/') + '/'
s = p.read_text(encoding='utf-8')
new = re.sub(r'https\\://services\.gradle\.org/distributions/',
             lambda m: 'https\\://' + tail, s)
if new != s:
    p.write_text(new, encoding='utf-8')
    print('[mirror] distributionUrl ->', tail)
else:
    print('[mirror] distributionUrl 已是镜像或无需修改')
PY
else
    warn "未找到 gradle-wrapper.properties，请先执行 flutter create 生成 android/ 骨架"
fi

# 往 flutter 生成的 Gradle 模板注入镜像仓库（幂等）
python3 "$PROJECT_DIR/termux/patch_gradle_mirrors.py" "$PROJECT_DIR"

# gradlew 在 Termux 下改用 bash 执行（呼应“部分指令需要 bash 开头”）
GRADLEW="$PROJECT_DIR/android/gradlew"
if [ -f "$GRADLEW" ]; then
    sed -i "1s|.*|#!$PREFIX/bin/bash|" "$GRADLEW"
    chmod +x "$GRADLEW"
    log "gradlew shebang 已设为 $PREFIX/bin/bash"
fi

# Termux 内存有限：关 daemon、限堆、限并行
GRADLE_PROPS="$PROJECT_DIR/android/gradle.properties"
if [ -f "$GRADLE_PROPS" ] && ! grep -q 'xinfan.termux' "$GRADLE_PROPS"; then
    cat >> "$GRADLE_PROPS" <<'EOF'

# xinfan.termux —— Termux 构建优化（设备内存大可调高 Xmx）
org.gradle.jvmargs=-Xmx1536m -Dfile.encoding=UTF-8
org.gradle.daemon=false
org.gradle.parallel=false
org.gradle.workers.max=2
EOF
    log "已写入 Termux 版 gradle.properties"
fi

# ---- 5. 拉取依赖并构建 -----------------------------------------------------
# 在 flutter create 的模板原版上打补丁（避免整文件覆盖 app/build.gradle.kts
# 触发 AGP 9 / KGP 2.2 的 Script compilation errors）
APP_GRADLE="$PROJECT_DIR/android/app/build.gradle.kts"
if [ -f "$APP_GRADLE" ] && [ -f "$PROJECT_DIR/.github/scripts/patch_app_gradle.py" ]; then
    python3 "$PROJECT_DIR/.github/scripts/patch_app_gradle.py" "$PROJECT_DIR"
fi
# 模板自带的计数器测试不属于本项目，且会刷一堆 analyze error
rm -rf "$PROJECT_DIR/test"

log "5/6 flutter pub get（走 PUB_HOSTED_URL 镜像）"
cd "$PROJECT_DIR"
bash "$FLUTTER_DIR/bin/flutter" pub get

# AGP 9 下 flutter_inappwebview_android 1.1.3 的 build.gradle 用了旧的
# proguard-android.txt（含 -dontoptimize），评估子项目就会报错。pub get 之后
# 立即修补 Pub 缓存里的插件配置，不 fork 插件、不改业务代码。
if [ -f "$PROJECT_DIR/.github/scripts/patch_pub_proguard.py" ]; then
    PUB_CACHE_PATH="$(bash "$FLUTTER_DIR/bin/flutter" pub cache path 2>/dev/null | tail -n 1)" || PUB_CACHE_PATH=""
    log "修补插件 ProGuard 配置（PUB_CACHE=${PUB_CACHE_PATH:-自动探测}）"
    python3 "$PROJECT_DIR/.github/scripts/patch_pub_proguard.py" "${PUB_CACHE_PATH:-}"
fi

log "6/6 构建 release APK"
bash "$FLUTTER_DIR/bin/flutter" build apk --release --split-per-abi

# ---- 6. 收集产物 -----------------------------------------------------------
mkdir -p "$OUT_DIR"
APK_DIR="$PROJECT_DIR/build/app/outputs/flutter-apk"
cp -v "$APK_DIR"/*.apk "$OUT_DIR"/ 2>/dev/null || \
    cp -v "$PROJECT_DIR"/build/app/outputs/apk/release/*.apk "$OUT_DIR"/ 2>/dev/null || true

printf '\n\033[1;32m==> 构建结束，产物目录：%s\033[0m\n' "$OUT_DIR"
ls -lh "$OUT_DIR" 2>/dev/null || true
printf '\n如构建失败，可进入 android/ 手动执行： bash ./gradlew assembleRelease --info\n'
