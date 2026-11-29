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
- `android/app/src/main/res/xml/*.xml` → 新增
- `android/app/build.gradle.kts` → 覆盖
- `android/gradle/wrapper/gradle-wrapper.properties`、`android/gradle.properties` → 覆盖（已是镜像站配置）

`app/build.gradle.kts` 三处关键：

```kotlin
namespace = "com.xinfan.store"
applicationId = "com.xinfan.store"   // 必须！决定 FileProvider authority
minSdk = 21                           // flutter_inappwebview 6.x 要求
dependencies { implementation("androidx.core:core-ktx:1.13.1") }
```

> `applicationId` 必须是 `com.xinfan.store`：Manifest 里 authority 写死为
> `com.xinfan.store.fileprovider`，Kotlin 侧用 `packageName + ".fileprovider"` 取。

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
| 备份 → 生成骨架 → 覆盖恢复 | 保证 `lib/`、`assets/`、`pubspec.yaml`、定制 Manifest / MainActivity 不被模板冲掉 |
| 强制用本次生成的 `gradle-wrapper.properties` | 版本号与同版本 Flutter 的 AGP 一定配套，避免仓库里预置的 8.9 与模板不匹配 |
| 删掉模板默认 MainActivity | `flutter create` 按 `org.project_name` 生成 `com.xinfan.xinfan_store.MainActivity`，我们用的是 `com.xinfan.store` 包下那份 |
| `flutter analyze`（`continue-on-error`） | 只提示不阻断 |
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

## 七、上线前注意

1. **示例数据**：`assets/gj.json` 里 4 个 gh-proxy 链接可能仍不可用，靠镜像中继兜底；把 `gj.json` 传到你的仓库后改 `lib/services/api_service.dart` 的 `dataUrl`（也可用 `ApiService().setCustomUrl(...)` 在 App 内切换）。
2. **图标**：`./ico/*.png` 会按接口目录展开；加载失败自动退回首字母占位图。
3. **权限合规**：`QUERY_ALL_PACKAGES`、`REQUEST_INSTALL_PACKAGES` 上架 Google Play 需提交用途声明，国内分发 / 自有渠道无此限制。
4. **仅 Android**：iOS 不支持侧载 APK，安装与包名检测会安全降级。
5. **Flutter 版本**：建议 3.19+（Material 3 `NavigationBar` / `FilledButton` / `Badge`）。若插件要求更高 minSdk，把 `minSdk` 调到 23。
6. **签名**：release 当前用 debug 签名便于直装，正式发布请配置自己的 signingConfig。

---

©️ 2026 by 新帆 lnc
