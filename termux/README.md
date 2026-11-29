# Termux 构建说明

在 Android 手机上的 Termux 里直接打出 release APK，不需要电脑。

> ⚠️ **所有脚本都用 `bash` 开头执行**。Termux 默认 shell 不一定是 bash，
> `flutter` / `gradlew` / `sdkmanager` 都是 bash 脚本，用 `sh` 调用会出现
> `syntax error: unexpected '('` 之类的怪问题。

## 一、准备

```bash
termux-change-repo            # 强烈建议先做：选清华 / 北外镜像，默认源在国内很慢
pkg update -y
termux-setup-storage          # 可选，只是方便把 APK 拷到 Download
bash termux/build_termux.sh   # ← 注意 bash 开头
```

脚本会自动装：`git curl wget unzip zip tar openjdk-17 python3`。
依赖安装的 pkg/apt 输出是**实时显示**的，另有每 20 秒一次的心跳提示。

设备建议：

- aarch64（arm64）架构，绝大多数新机都是
- 可用内存 ≥ 3 GB、剩余存储 ≥ 8 GB（Flutter SDK + Android SDK + Gradle 缓存）
- 保持亮屏 / 关掉 Termux 的省电限制，首次构建约 15–40 分钟

## 二、脚本做了什么

| 步骤 | 内容 |
|---|---|
| 1 | `pkg update -y` 刷一次索引 → 一次性 `pkg install` 全部依赖（实时输出 + 心跳 + 防交互挂起），自动定位 `JAVA_HOME` |
| 2 | clone Flutter SDK（stable），**把 `bin/cache/dart-sdk` 换成 Linux ARM64 版 Dart SDK**（官方自带的是 x64，Termux 跑不了） |
| 3 | 下载 Android cmdline-tools，装 `platform-tools` / `platforms;android-35` / `build-tools;35.0.0` |
| 4 | 写 `~/.gradle/init.gradle`、改 `distributionUrl`、给 Gradle 模板注入镜像、改 `gradlew` shebang 为 Termux bash |
| 5 | `flutter pub get`（走 Pub 镜像）→ `patch_pub_proguard.py` 修补 `flutter_inappwebview_android` 的 AGP 9 ProGuard 配置 |
| 6 | `flutter build apk --release --split-per-abi`，产物复制到 `output/` |

## 三、镜像站（全部可用环境变量覆盖）

| 用途 | 默认值 | 变量 |
|---|---|---|
| Gradle 发行包 | `https://repo.huaweicloud.com/gradle/` | `GRADLE_DIST_MIRROR` |
| Maven 仓库 | 阿里云 google/public/gradle-plugin + 华为云 + 腾讯云 | `termux/init.gradle` |
| Flutter engine 产物 | `https://storage.flutter-io.cn` | `FLUTTER_STORAGE_BASE_URL` |
| Pub 包 | `https://pub.flutter-io.cn` | `PUB_HOSTED_URL` |
| Dart ARM64 SDK | Google dart-archive `latest` | `DART_SDK_URL` |
| Android cmdline-tools | `dl.google.com` | `ANDROID_CMDLINE_URL` |

示例（换成腾讯云 Gradle 镜像）：

```bash
GRADLE_DIST_MIRROR="https://mirrors.cloud.tencent.com/gradle/" \
FLUTTER_STORAGE_BASE_URL="https://mirrors.tuna.tsinghua.edu.cn/flutter" \
bash termux/build_termux.sh
```

> 如果某个默认地址在你网络下不通，只改对应变量即可，不用动脚本。
> `init.gradle` 里同时配了三家镜像，单个站点挂了会自动落到下一家。

## 四、关于「部分指令需要 bash 开头」

Termux 里这些命令本质都是 bash 脚本，脚本内部已经全部显式用 `bash` 调用：

```bash
bash "$HOME/flutter/bin/flutter" --version
bash "$HOME/android-sdk/cmdline-tools/latest/bin/sdkmanager" --sdk_root=... "platforms;android-35"
bash ./gradlew assembleRelease --info
```

另外脚本会把 `android/gradlew` 第一行改成
`#!/data/data/com.termux/files/usr/bin/bash` 并 `chmod +x`，这样 Flutter
内部调用 `./gradlew` 时也不会被 `/bin/sh` 接走。

## 五、卡在「1/6 安装 Termux 依赖」

旧版脚本把 `pkg install` 的输出全丢进 `/dev/null`，还把 7 个包拆成 7 次
`pkg install`（每次都会重刷 apt 索引），`openjdk-17` 又比较大，看起来就像死机。
现在已改成：**实时输出 + 一次装完 + 每 20 秒心跳 + 关闭 stdin 防交互挂起**。

如果手上正在跑的是旧脚本，直接这样救：

```bash
# 1) 先别关原会话。左侧抽屉左滑 → New Session，另开一个看进程
ps aux | grep -E 'apt|dpkg|pkg' | grep -v grep
ls -l $PREFIX/var/lib/dpkg/lock* 2>/dev/null

# 2) 九成是默认源慢：新会话里换国内镜像（空格选中、回车确认）
termux-change-repo
pkg update -y

# 3) 回原会话 Ctrl+C 中断，手动装一次（能看到完整进度）
pkg install -y git curl wget unzip zip tar openjdk-17 python3

# 4) 再重跑脚本，依赖已装好会秒过
bash termux/build_termux.sh
```

其他可能：

- **另一个会话占着 apt 锁**：`pkg` 会静默等锁。关掉那个会话，或
  `kill` 掉卡住的 apt/dpkg 进程再重试。
- **弹了交互但 stdin 还开着**（如 dpkg 配置文件冲突）：脚本现在用
  `</dev/null` + `DEBIAN_FRONTEND=noninteractive`，会直接报错退出而不是无限等。
- **找不到 openjdk-17**：不同 Termux 源包名可能不同，用
  `pkg search openjdk` 查实际包名，再改脚本里的包名（或先手动装好，脚本会跳过）。
- **空间不足**：`df -h $HOME`，至少留 8 GB。

## 六、常见坑

**1. `flutter --version` 报 Exec format error**
说明 dart-sdk 还是 x64 版。删掉 `$HOME/flutter/bin/cache/dart-sdk` 后重跑脚本，
或手动把 `dartsdk-linux-arm64-release.zip` 解压到这个目录。

**2. Flutter 又把 dart-sdk 覆盖回 x64**
脚本会把 `bin/internal/engine.version` 同步到 `bin/cache/engine-dart-sdk.version`
并删掉 `flutter_tools.snapshot`，避免 flutter 工具误判版本后重下。若你的
Flutter 版本用了别的版本文件，手动 `touch $HOME/flutter/bin/cache/engine-dart-sdk.version`
并重新放入 ARM64 dart-sdk 即可。

**3. Gradle 下载发行包超时**
确认 `android/gradle/wrapper/gradle-wrapper.properties` 里 `distributionUrl`
是 `https\://repo.huaweicloud.com/gradle/gradle-<版本>-all.zip`。版本号要与
`flutter create` 生成的模板一致（脚本用 python 只替换域名，不改版本号）。

**4. AGP / Kotlin 版本不匹配（`Script compilation errors` / 3 errors）**
`android/settings.gradle.kts` 里的 `com.android.application`、`org.jetbrains.kotlin.android`
版本由 `flutter create` 生成，**不要手改**。同理 **`app/build.gradle.kts` 也不要整文件
覆盖**：新版 Flutter（3.35+ / AGP 9 / KGP 2.2）会把 `kotlinOptions`、`jvmTarget:String`
等旧 DSL 判为 error。正确做法是在模板原版上打补丁：

```bash
python3 .github/scripts/patch_app_gradle.py .
rm -rf test
```

脚本只注入 namespace / applicationId / debug 签名 / core-ktx，其余保留模板原版。
详见主 README 第七节。

**5. OOM / 构建被杀**
`android/gradle.properties` 末尾脚本会追加 `org.gradle.jvmargs=-Xmx1536m`、
`org.gradle.daemon=false`、`org.gradle.workers.max=2`。内存够大就调高 Xmx，
内存小就降到 `-Xmx1024m`。

**6. 安装 APK 提示「应用未安装」**
release 构建当前用的是 debug 签名（`app/build.gradle.kts` 里配的），可正常安装；
正式发布前请换成自己的 release signingConfig。

## 七、产物

```
output/
├── app-armeabi-v7a-release.apk
├── app-arm64-v8a-release.apk     ← 大多数手机装这个
└── app-x86_64-release.apk
```

把 arm64 那个拷出来直接点安装，或在 Termux 里：

```bash
termux-open output/app-arm64-v8a-release.apk
```
