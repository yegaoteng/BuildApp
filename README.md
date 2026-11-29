# 新帆应用商店 · Flutter 原生 App

纯 Flutter（Android）应用商店：拉取 `gj.json` 应用列表，标签分类、模糊搜索、断点续传下载、GitHub 加速镜像自动中继、落地页签名链接解析、已安装检测与系统安装器安装；附带 **Termux 一键构建脚本**（Gradle 全走国内镜像站）。

> 数据接口：`https://v4.gh-proxy.com/https://raw.githubusercontent.com/yegaoteng/chat2/refs/heads/main/gj.json`
> 该 gh-proxy 节点当前返回 403（策略拒绝），App 会自动回退到随包内置的 `assets/gj.json`，界面与全部功能仍可正常演示。

---

## 一、数据结构（已按你给的真实 JSON 适配）

顶层**直接就是数组**（也兼容带 `store` / `tags` / `apps` 的对象）：

```jsonc
[
  {
    "code": "freenote",                       // 唯一标识 = id，下载任务 key
    "name": "freenote",                      // 应用名称
    "desc": "旧版酷狗音乐歌曲下载解锁app",    // 简介（也参与搜索）
    "icon": "./ico/freenote.png",            // 图标，支持相对路径
    "url": "https://v4.gh-proxy.com/https://github.com/.../freenote.apk",
    "version": "1.2.0",                      // 版本
    "size": "4.10MB",                        // 字符串大小，自动换算成字节
    "updateDate": "2026-07-16"               // 更新日期
  }
]
```

**字段兼容表**（真实字段 ⇄ 扩展字段，解析器两边都认）：

| 真实字段 | 等价扩展字段 | 说明 |
|---|---|---|
| `code` | `id` / `package_name` | 唯一标识 |
| `desc` | `description` | 简介 |
| `icon` | — | 相对路径按数据源所在目录展开 |
| `url` | — | 相对路径同样展开；绝对地址原样 |
| `size` | — | `"12.6MB"`、`"111.8MB"` 或字节数 |
| `updateDate` | `update_date` | 更新日期 |
| — | `backup_url` | 备用下载链接 |
| — | `tags` | 标签数组 / 逗号分隔字符串；**缺省时按名称与简介自动推断** |
| — | `version_url` | `true`：url 是落地页，静默 WebView 解析临时签名链接后再下载 |
| — | `open_url` | `true`：卡片显示「在浏览器中打开」，完全不走下载 |
| — | `package_name` | Android 包名；缺省时从下载好的 APK 反查并缓存 |
| — | `version_code` / `resolve_hint` | 版本数值 / 落地页自定义正则 |

优先级：`open_url=true` > 下载任务状态 > 已安装状态 > 普通下载。

**相对路径展开**：数据源是
`https://v4.gh-proxy.com/https://raw.githubusercontent.com/yegaoteng/chat2/refs/heads/main/gj.json`，
则 `./ico/freenote.png` → `…/main/ico/freenote.png`，
`app/yetvplus.apk` → `…/main/app/yetvplus.apk`。这里用**纯字符串按目录拼接**而不是 `Uri.resolve`，因为 Uri 规范化会把 gh-proxy 路径里的内层 `https://` 压成 `https:/`，代理链接就废了。

内置示例 `gj.json` 就是你给的 5 条数据，只额外给 4 个 gh-proxy 链接补了 `backup_url` 镜像。

---

## 二、GitHub 加速链接解析失败的处理

你贴的 4 个 `v4.gh-proxy.com` 链接在文档解析时提示「资源解析服务请求失败」，而该代理节点本身也返回 403。下载器做了三层兜底：

1. **自动镜像中继**：对 `https://xxx/https://github.com/...` 剥出内层地址，依次尝试
   `ghfast.top` → `ghproxy.net` → `mirror.ghproxy.com` → `gh-proxy.com` → GitHub 直连 → `backup_url`。
2. **断点续传不丢字节**：切线路时继续发 `Range: bytes=N-`，已下载部分全部保留（206 追加写；服务端返回 200 则重下，避免拼出坏 APK）。
3. **任务持久化**：杀掉 App 重启后任务恢复为「已暂停」，记住上次用到第几条线路，点「继续下载」从那条线路继续。

下载页会显示「镜像中继 N」，暂停后取消任务仍会先弹二次确认。

---

## 三、功能对照

| 需求 | 实现 |
|---|---|
| 底部 4 tab：首页 / 搜索 / 下载 / 关于 | `lib/pages/main_shell.dart` |
| 首页全部应用 + 顶部按标签分类 | `lib/pages/home_page.dart`（无 tags 时自动归类：影音/音乐/工具/网络/阅读） |
| 模糊搜索 | `lib/pages/search_page.dart`（包含 + 子序列匹配，命中名称/简介/标签/code/日期） |
| 关于页居中：图标、版本号、检查更新、技术栈、版权 | `lib/pages/about_page.dart` |
| 下载页：任务、速度、已下载时间、预计完成时间 + 完成时刻 | `lib/pages/download_page.dart` |
| 中继下载 / 主备切换 / 跨启动续传 | `lib/services/download_manager.dart` |
| 暂停后可取消，取消前提问 | `_CancelButton` / `AppCard._confirmCancel` |
| 下载完成调起系统安装器 | `MainActivity.kt` → FileProvider + `ACTION_VIEW` |
| 已安装显示徽标 + 「打开」按包名启动 | `PackageService.getLaunchIntentForPackage` |
| `version_url` 静默 WebView 解析签名链接 | `lib/services/landing_resolver.dart`（下载触发 / 跳转 / 页面内 a[href] 三重捕获） |
| `open_url` 浏览器打开 | `lib/utils/browser.dart` |
| 桌面图标与关于页图标同源 | `assets/icon.png` → 脚本生成 `res/mipmap-*` + adaptive icon |
| 关于页顶部设置 | `settings_page.dart`：FPS / 下载线程 / 缓存管理 |
| 多线程分片下载（1–32，默认 2） | `download_manager.dart`：按总大小切 N 片并发 Range，合并后安装 |
| 应用大小自动探测链接 | `app_size_service.dart`：HEAD → `Range: bytes=0-0` → 持久化缓存 |
| 应用图标落盘缓存 | `icon_cache.dart`：首次下载后写入私有目录，下次直接命中 |
| 顶部分类 / 底部导航多种动效 | 淡入淡出、弹性放大、侧向滑入，按分类 / tab 轮换 |

**已安装检测增强**：真实 JSON 没有 `package_name`。下载完成后原生侧用
`getPackageArchiveInfo` 从 APK 读出包名，缓存到 SharedPreferences；之后再打开商店就能显示「已安装 / 打开」。也会按 `code` 在已安装包名里做模糊兜底匹配。想一启动就准确显示，直接在 JSON 里补 `package_name` 即可。

---

## 四、快速开始（电脑）

```bash
mkdir xinfan_store && cd xinfan_store
flutter create --org com.xinfan --project-name xinfan_store --platforms android .
```

覆盖 / 新增：

- `pubspec.yaml`、`lib/`、`assets/`、`gj.json` → 覆盖
- `android/app/src/main/AndroidManifest.xml` → 覆盖
- `android/app/src/main/kotlin/com/xinfan/store/MainActivity.kt` → 新增（删掉模板旧 MainActivity）
- `android/app/src/main/res/xml/*.xml`、`res/mipmap-*/*.png`、`res/mipmap-anydpi-v26/*.xml`、`res/values/colors.xml` → 新增（**桌面图标**，与关于页 `assets/icon.png` 同源）
- `android/gradle/wrapper/gradle-wrapper.properties`、`android/gradle.properties` → 覆盖（已是镜像站配置）
- **`android/app/build.gradle.kts` 不要整文件覆盖** → 生成骨架后运行：

```bash
python3 .github/scripts/patch_app_gradle.py .
rm -rf test        # flutter create 生成的计数器模板测试，不属于本项目
```

补丁只改 4 处：`namespace`、`applicationId`（都必须是 `com.xinfan.store`，
决定 FileProvider authority）、release 用 debug 签名、加入 `androidx.core:core-ktx`。
**其余全部保留模板原版**——这是关键：整文件覆盖会和当前 Flutter 的 AGP/KGP
DSL 版本对不上（详见第七节）。

仓库里的 `android/app/build.gradle.kts` 仅作**参考**（已按 AGP 9 / KGP 2.2 写），
本地若整文件覆盖它，需 Flutter ≥ 3.35；跨版本请用上面的补丁脚本。

```bash
flutter pub get
flutter run
```

---

## 五、Termux 构建（Gradle 走镜像站）

```bash
bash termux/build_termux.sh      # ← 必须 bash 开头
```

脚本自动完成：装依赖 → Flutter SDK（**替换成 ARM64 dart-sdk**）→ Android SDK →
Gradle 镜像配置 → `flutter build apk --release --split-per-abi`，产物落在 `output/`。

镜像站配置：

- **Gradle 发行包**：`android/gradle/wrapper/gradle-wrapper.properties` 指向
  `https://repo.huaweicloud.com/gradle/`（可用 `GRADLE_DIST_MIRROR` 换腾讯云）
- **Maven 仓库**：`termux/init.gradle` 全局注入阿里云 google/public/gradle-plugin +
  华为云 + 腾讯云，脚本自动装到 `~/.gradle/`
- **Flutter / Pub**：`FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn`、
  `PUB_HOSTED_URL=https://pub.flutter-io.cn`
- **模板仓库注入**：`termux/patch_gradle_mirrors.py` 幂等往 `settings.gradle.kts` /
  `build.gradle.kts` 的 `repositories` 块加镜像

> **部分指令需要 bash 开头**：Termux 默认 shell 不一定是 bash，`flutter`、
> `gradlew`、`sdkmanager` 都是 bash 脚本。脚本里全部显式 `bash` 调用，并把
> `android/gradlew` 的 shebang 改成 Termux bash。手动构建用
> `bash ./gradlew assembleRelease --info`。

> 若脚本停在「1/6 安装 Termux 依赖」且没输出：旧版把 pkg 输出丢进了 `/dev/null`，
> 还重复刷了 7 次 apt 索引。已改为实时输出 + 一次装完 + 心跳提示；正在跑的旧脚本按
> [`termux/README.md` 第五章](termux/README.md) 换源后手动装一次即可继续。

详细步骤、可覆盖的镜像变量和排坑见 [`termux/README.md`](termux/README.md)。

---

## 六、GitHub Actions 云端构建

仓库已带 [`.github/workflows/build.yml`](.github/workflows/build.yml)，把项目 push 到 GitHub 就自动出包。

```bash
git init
git add .
git commit -m "init: 新帆应用商店"
git remote add origin https://github.com/<你的账号>/xinfan_store.git
git push -u origin main          # → 自动构建，产物在 Actions 的 Artifacts

git tag v1.0.0 && git push origin v1.0.0   # → 额外自动创建 Release 并附上 3 个 APK
```

触发方式：`push` 到 `main`/`master`、推 `v*` 标签、PR、Actions 页手动运行。

Workflow 关键点：

| 步骤 | 说明 |
|---|---|
| `flutter create --org com.xinfan --project-name xinfan_store --platforms android --overwrite .` | 仓库只带业务源码和 Android 补丁，`settings.gradle.kts`、`gradlew`、`gradle-wrapper.jar`、`LaunchTheme` 等骨架文件由它生成 |
| 备份 → 生成骨架 → 覆盖恢复 | 保证 `lib/`、`assets/`、`pubspec.yaml`、定制 Manifest / MainActivity 不被模板冲掉；**备份时排除 `app/build.gradle.kts`** |
| `patch_app_gradle.py` 打最小补丁 | 在模板原版 `app/build.gradle.kts` 上只改 namespace / applicationId / 签名 / core-ktx，不碰 AGP/KGP DSL |
| 强制用本次生成的 `gradle-wrapper.properties` | 版本号与同版本 Flutter 的 AGP 一定配套，避免仓库里预置的 8.9 与模板不匹配 |
| `rm -rf test` | 删掉 `flutter create` 的计数器模板测试（引用 `material_ui`、缺 `flutter_test`，会刷 40+ error） |
| 删掉模板默认 MainActivity | `flutter create` 按 `org.project_name` 生成 `com.xinfan.xinfan_store.MainActivity`，我们用的是 `com.xinfan.store` 包下那份 |
| `flutter pub get` 后执行 `patch_pub_proguard.py` | 修补 `flutter_inappwebview_android 1.1.3` 在 AGP 9 下的 `proguard-android.txt` 报错 |
| `flutter analyze lib`（`continue-on-error`） | 只分析业务代码，忽略 `withOpacity` 等弃用 info |
| `flutter build apk --release --split-per-abi` | 产出 arm64-v8a / armeabi-v7a / x86_64 三个 APK |
| `upload-artifact@v4` | 保留 30 天；打 `v*` 标签时再用 `action-gh-release` 发 Release |

**镜像开关**：GitHub 托管 runner 在境外，默认走官方源更快。手动触发时勾选 `use_mirror`，
会复用 `termux/patch_gradle_mirrors.py` 把阿里云 / 华为云 / 腾讯云仓库注入
`settings.gradle.kts`，并把 Gradle 发行包域名换成华为云（**只换域名，保留版本号**）。
CI 里不复制 `termux/init.gradle`，避免与 Flutter 模板的 `repositoriesMode` 冲突。

> 构建过程**完全不访问** `gj.json` 里那几个 gh-proxy / GitHub 链接，也不需要任何 Secret：
> 数据源已随包内置在 `assets/gj.json`，接口不通时 App 自动回退。因此那几个链接解析失败
> 不会让 CI 变红。release 当前用 debug 签名，无需上传 keystore；正式发布再在
> `android/app/build.gradle.kts` 配自己的 signingConfig。

---

## 七、构建日志排坑（对应 Actions 报错截图）

日志里前后出现过**四批**报错，别混在一起看：

**① `44 issues found` + `Process completed with exit code 1`（analyze 步骤）**
不是致命错误。全是 `flutter create` 生成的 `test/widget_test.dart`：它 import
`package:material_ui/material_ui.dart`，而 `pubspec.yaml` 里没有这个包，于是
`testWidgets` / `expect` / `find` / `Widget` / `Icons` 一连串 undefined；另有 3 条
`withOpacity is deprecated` 的 info。这一步设了 `continue-on-error`，所以流程没停。

→ 已修：CI 里 `rm -rf test`，并把 analyze 收窄成
`flutter analyze lib --no-fatal-infos --no-fatal-warnings`。

**② `FAILURE: Build failed with an exception` → `assembleRelease failed with exit code 1`（真正致命）**
NDK 下载解压到 100% 之后才失败，位置是
`android/app/build.gradle.kts: 7`，`Script compilation errors` → `3 errors`：

```
Line 07:  android {            → Project.android(Action<BaseAppModuleExtension>) deprecated
                                  (AGP 9.0.0 不再用该类，AGP 10.0 会移除)
Line 18:  kotlinOptions {      → 弃用，请迁移到 compilerOptions DSL
Line 19:  jvmTarget = ...      → jvmTarget:String 弃用
```

根因：**整文件覆盖了 `app/build.gradle.kts`**。仓库里那份是按旧 AGP/KGP 写的，
而 CI 用的是 Flutter 3.35.1 + AGP 9 + KGP 2.2，Gradle Kotlin DSL 脚本编译会把
这些 deprecated 直接判为 error，配置阶段就挂了，跟 NDK、依赖、网络都没关系。

→ 已修：CI 备份时排除 `app/build.gradle.kts`，保留 `flutter create` 的模板原版，
改用 `.github/scripts/patch_app_gradle.py` 只注入 4 处必要配置，模板自己的
`plugins` / `android` / `kotlinOptions` / `compilerOptions` 一律不动。本地构建同理，
见第四节。

**③ `A problem occurred evaluating project ':flutter_inappwebview_android'`（第二轮构建失败）**
修完模板问题后，构建走到「构建 release APK（按 ABI 分包）」才挂，位置在
**Pub 缓存里第三方插件**的 build.gradle，不是我们自己的文件：

```
/home/runner/.pub-cache/hosted/pub.dev/
  flutter_inappwebview_android-1.1.3/android/build.gradle  line: 44
> `getDefaultProguardFile('proguard-android.txt')` is no longer supported
  since it includes `-dontoptimize`, which prevents R8 from performing many
  optimizations. Instead use `getDefaultProguardFile('proguard-android-optimize.txt')`
```

根因：`flutter_inappwebview: ^6.1.5` 解析到的 android 子插件 1.1.3 太老，
Gradle 配置阶段评估这个子项目时 AGP 9 直接判错（AGP 8 只是警告）。跟业务代码、
`app/build.gradle.kts`、NDK 都无关。

→ 已修：`flutter pub get` **之后**、`flutter build apk` **之前**新增一步，执行
`.github/scripts/patch_pub_proguard.py`。脚本扫描 Pub 缓存里所有插件的
`android/build.gradle(.kts)`，把精确的 `proguard-android.txt` 替换成
`proguard-android-optimize.txt`：

- 不 fork 插件、不改 `pubspec.yaml`、不动业务代码
- 幂等：新文件名不含旧文件名这个子串，重复跑不会二次替换
- 通用：别的插件再犯同样错也一并修；插件升级修好后会自动跳过
- CI 里用 `flutter pub cache path` 拿准确路径，Termux 脚本同样会调用

> 想从根源上解掉，也可以把 `flutter_inappwebview` 升到已修复该行的新版本，
> 补丁脚本会自动检测不到旧配置并跳过，两者不冲突。

**④ `compileFlutterBuildRelease` 失败 / `Member not found: 'CancelToken.isCancelled'`**
AGP 与插件都过了，Gradle 跑到 `kernel_snapshot_program` 编译时挂，唯一 Error：

```
lib/services/download_manager.dart:360:2:
  Error: Member not found: 'CancelToken.isCancelled'.
  if (CancelToken.isCancelled(e) || ...
```

根因：Dio 5.x 的 `CancelToken` 只有实例 getter `isCancelled`，**没有**
「传异常对象进去判取消」的静态方法；这行是当初按老写法随手写的，前面几轮
构建都卡在 Gradle 配置阶段，没走到 Dart 编译，所以到这轮才暴露。

→ 已修：改用 `e.type == DioExceptionType.cancel` 判断暂停/取消，
通用 `catch` 分支也把 `canceled` 状态一并 return，避免取消任务时误切备用线路。

> 日志里的 `Checking the license for package CMake 3.22.1`、
> `Target kernel_snapshot_program failed`、`Install CMake ... finished` 都是同一
> 次 Flutter 编译过程的前置输出，**不是**失败原因；`Note: ... deprecated / unchecked`
> 是 Kotlin 编译警告，也不阻断。真正致命的只有那一行 Dart Error。

**其余一行都不用管**：`pyncode module is deprecated`、`actions/checkout@v4`
Node.js 20 弃用警告、`git config --local ... extraheader` 的清理输出、
`withOpacity` info、`--no-fatal-warnings` 提示——都是 runner 与工具的正常噪声。

---

## 八、图标一致性 · 设置 · 动效 · 缓存

**① 桌面图标 vs 关于页图标**
之前不一样是因为：桌面用的是 `flutter create` 生成的默认机器人
`@mipmap/ic_launcher`，关于页用的是 `assets/icon.png`（帆船）。现在以
`assets/icon.png` 为**唯一源图**，用 PIL 生成
`res/mipmap-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}/ic_launcher.png`、
`ic_launcher_round.png`、`ic_launcher_foreground.png`（adaptive icon 前景），
并补 `mipmap-anydpi-v26/ic_launcher.xml` + `values/colors.xml` 背景色。
Android 8+ 的自适应图标也指向同一张图，桌面上不会再出现默认机器人。
Manifest 里 `android:icon` / `android:roundIcon` 均已就位。

> CI 的「备份 → flutter create → 覆盖恢复」会把这些 res 文件一起恢复，
> 所以云端打出来的 APK 同样是帆船图标。

**② 关于页**
去掉了底部「数据来源」说明；右上角新增设置入口（淡入 + 弹性缩放转场）。

**③ 设置页**（`lib/pages/settings_page.dart`）

| 项 | 范围 | 默认 | 说明 |
|---|---|---|---|
| 目标 FPS | 30 / 45 / 60 / 90 / 120 | 60 | `MethodChannel` → `Window.attributes.preferredRefreshRate`；不支持的设备静默降级为应用内节流 |
| 下载线程 | 1–32 | 2 | 按文件总大小切 N 片并发 Range，完成后合并 |

- 线程数只对**之后新建**的任务生效；进行中/已暂停的任务沿用自己持久化的
  `thread_count` 与 `chunk_count`，避免改设置后分片边界错位。
- 每片至少 512 KB，小文件自动降为 1 片；服务端不返回 `206` 时整体退化为单线程。
- 设置页还能看/清空图标缓存与大小探测缓存。

**④ 动效**
- 顶部分类：Chip 选中项弹性放大 + 淡入；切换列表用 `AnimatedSwitcher`，
  按分类名哈希轮换「淡入上滑 / 弹性放大 / 侧向滑入 + 淡出」三种效果。
- 底部导航：保留 `IndexedStack`（不丢滚动位置与搜索输入），每个页面外层叠加
  `AnimatedOpacity` + `AnimatedScale(elasticOut)` / `AnimatedSlide`，按 tab 序号
  轮换；tab 图标也做弹性缩放。所有时长经 `SettingsService.animate()` 按 FPS 缩放。

**⑤ 缓存**
- **图标**：`IconCache` 把网络图片写到 `<doc>/icon_cache/<hash>.img`（临时文件
  + 原子改名），`AppIcon` 优先 `Image.file`，未命中才 `Image.network` 并在后台落盘。
- **大小**：`AppSizeService` 对链接发 HEAD，失败退 `Range: bytes=0-0` 读
  `Content-Range` 的 `/总大小`；**用 `ResponseType.stream` 并立即 cancel**，
  服务端若忽略 Range 返回 200 也不会把整个 APK 读进内存。结果写入
  SharedPreferences，卡片显示真实值，JSON 里的 `size` 只作为探测中/失败的 `≈` 兜底。
  下载管理器拿到真实总大小后会回写，卡片自动刷新。落地页（`version_url`）不探测，
  避免把网页大小当成 APK。

---

## 九、上线前注意

1. **示例数据**：`assets/gj.json` 里 4 个 gh-proxy 链接可能仍不可用，靠镜像中继兜底；把 `gj.json` 传到你的仓库后改 `lib/services/api_service.dart` 的 `dataUrl`（也可用 `ApiService().setCustomUrl(...)` 在 App 内切换）。
2. **图标**：`./ico/*.png` 会按接口目录展开；加载失败自动退回首字母占位图。
3. **权限合规**：`QUERY_ALL_PACKAGES`、`REQUEST_INSTALL_PACKAGES` 上架 Google Play 需提交用途声明，国内分发 / 自有渠道无此限制。
4. **仅 Android**：iOS 不支持侧载 APK，安装与包名检测会安全降级。
5. **Flutter 版本**：建议 3.19+（Material 3 `NavigationBar` / `FilledButton` / `Badge`）。若插件要求更高 minSdk，把 `minSdk` 调到 23。
6. **签名**：release 当前用 debug 签名便于直装，正式发布请配置自己的 signingConfig。

---

©️ 2026 by 新帆 lnc
