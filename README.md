<div align="center">

# CloudIsle (云屿)

**驻留在手机本地的私有云端岛屿 —— 基于 OpenList 引擎与 Google Material Design 3 的多网盘聚合管家**

[![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Material Design 3](https://img.shields.io/badge/Material%20Design%203-Material%20You-1B6EF3?logo=materialdesign&logoColor=white)](https://m3.material.io)
[![Engine](https://img.shields.io/badge/Core-OpenList%20%2F%20AList-00ADD8?logo=go&logoColor=white)](https://github.com/alist-org/alist)
[![Platform](https://img.shields.io/badge/Platform-Android%20ARM64-3DDC84?logo=android&logoColor=white)](#)
[![License](https://img.shields.io/badge/License-AGPL--3.0-blue.svg)](LICENSE)

</div>

---

> [!IMPORTANT]
> ### 📢 开源与维护状态须知（备战高考暂缓维护公告）
>
> 感谢你对 **CloudIsle (云屿)** 的关注！
>
> 1. **暂停维护说明**：由于作者即将参加今年的高考，现将本项目提前开源分享给有需要的朋友。**即日起至高考结束前，本项目进入暂停维护状态（Freeze）**，期间可能无法及时回复 Issue、审核 PR 或跟进新功能需求，敬请谅解！高考结束后将视情况恢复更新。
> 2. **欢迎 Fork 与二次开发**：本项目遵循 **AGPL-3.0** 协议开源，欢迎各位开发者自由 Fork、改进、提交 PR 或基于本项目进行合规的二次开发。
> 3. **使用与安全须知**：
>    - 本项目为本地聚合客户端，**不会收集、上传任何用户的网盘账号、Cookie、Token 或文件数据**，所有凭证均仅保存在用户手机本地沙盒中。
>    - 请勿将内置的 OpenList WebDAV (`:5244`) 或 MCP (`:5245`) 端口在未开启鉴权/强密码的情况下暴露于公网或不可信的公共 Wi-Fi 环境（MCP 端口默认关闭，且开启后默认启用随机 Bearer Token 鉴权）。
>    - 首次使用建议尽快修改默认管理员密码（`admin` / `admin`），并自行做好重要数据备份。
> 4. **免责声明**：本项目仅作为开源技术学习与个人数据管理工具，核心存储驱动能力来源于开源项目 OpenList / AList。请严格遵守各网盘服务商的使用条款与当地法律法规，因违规使用产生的一切后果由使用者自行承担。

---

## 项目简介

**CloudIsle（云屿）** 是一款专为 Android 打造的开源多网盘聚合管理与局域网媒体网关应用。

它将强大的 **OpenList (AList)** 原生核心引擎直接内嵌于手机本地运行，并采用纯正的 **Google Material Design 3 (Material You)** 视觉规范构建原生交互界面。无需额外部署远程服务器，即可在手机上一站式挂载管理 **夸克网盘、阿里云盘、百度网盘、115 网盘、天翼云盘、WebDAV 以及手机本机存储**，同时将手机秒变为支持局域网电视（Kodi / VidHub / Infuse）直连看片的随身 NAS。

---

## 核心特性

### 1. 纯正 Google Material Design 3 (Material You) 体验
- **动态色彩系统**：遵循 M3 表面色调分级（Surface Container Low / High / Highest），完美适配浅色与深色模式（Light / Dark Mode）。
- **直觉化交互设计**：悬浮胶囊搜索栏（M3 SearchBar）、横向药丸面包屑路径导航（ActionChip Breadcrumbs）、列表/双列网格视图无缝切换、SegmentedButton 分段传输控制。

### 2. 内置本地 OpenList 核心引擎与双向免密机制
- **开箱即用**：内置 Go 编译的高性能原生引擎（默认监听 `127.0.0.1:5244`），离线与局域网环境均可稳定运行。
- **双向 Token 无感同步**：支持客户端与内嵌管理后台双向自动同步并持久化长期访问令牌（Token），**一次登录、终身免登**，彻底杜绝后台静默重试触发登录风控封禁。
- **一键挂载向导**：
  - **本机存储挂载**：一键将手机内部存储（`/storage/emulated/0`）挂载为网盘目录，秒变局域网无线文件服务器与随身 NAS。
  - **WebDAV 快捷挂载**：原生表单快速接入坚果云、群晖 NAS 等标准 WebDAV 存储源。
  - **40+ 主流网盘支持**：无缝衔接网页管理后台，挂载夸克、阿里、百度、OneDrive、Google Drive 等全部驱动。

### 3. 全能文件操作、跨盘互传与原生预览
- **完备文件管理**：支持新建文件夹、重命名、批量选择、批量删除、多任务队列下载以及手机本地文件流式上传（带实时进度条）。
- **跨网盘直接互传**：内置跨盘剪贴板，支持在不同挂载网盘之间（如从夸克网盘到阿里云盘或本机存储）直接复制与移动文件。
- **多媒体与智能文档预览**：
  - **图片画廊**：支持目录内左右滑动切换、双指无级缩放。
  - **音视频串流**：内置在线流媒体播放器，并支持**一键唤醒外部专业播放器（VLC / MX Player / MPV）** 进行原画直链串流与字幕挂载。
  - **智能编码文本阅读器**：内置 ICU 字符集智能探测引擎，自动识别 `UTF-8`、`GBK / GB18030`（解决中文 TXT 小说/字幕乱码）、`Big5`、`UTF-16LE/BE`、`Shift_JIS`，并支持顶栏零延迟手动切换编码。

### 4. 三级防杀保活与数据双重灾备
- **三级后台保活架构**：
  1. **基础层**：Android `ForegroundService`（`dataSync` 类型）+ `Partial WakeLock` + `WifiLock High Perf`，防止熄屏断流。
  2. **系统层**：一键申请加入系统原生「忽略电池优化」白名单。
  3. **特权层（Shizuku / Root）**：支持通过 Shizuku 或 Root 权限将应用写入 `Doze DeviceIdle` 免休眠白名单、开启 `RUN_ANY_IN_BACKGROUND` 并锁定 `active` 待机桶。
- **覆盖安装数据 100% 不丢失**：
  - 启用 SQLite `WAL (Write-Ahead Logging)` 实时落盘与原生 `forceDBSync()`，并在外部私有目录自动维护热备镜像，确保任意版本覆盖升级或异常退出时网盘挂载与账号数据万无一失。

### 5. 内置 AI Agent & MCP (Model Context Protocol) 开放端口
- **标准协议支持**：内置原生 MCP Server（默认端口 `5245`，遵循 `2024-11-05` 协议，支持 SSE 与 Direct JSON-RPC），提供 15 项网盘管理、搜索、文本读取及系统健康诊断工具。
- **默认安全隔离**：默认关闭，需在「引擎与控制台 -> AI Agent & MCP 开放中心」手动开启，且局域网访问默认启用随机 Bearer Token 鉴权；支持一键导出 Claude Desktop / Cursor 配置 JSON。

---

## 技术栈与架构

| 模块 | 技术选型 | 说明 |
| :--- | :--- | :--- |
| **UI 框架** | Flutter 3.x (`useMaterial3: true`) | 跨平台响应式视图层与 Material You 主题引擎 |
| **状态管理** | `flutter_riverpod` (`StateNotifier`) | 解耦网盘状态、目录树栈、剪贴板与传输队列 |
| **本地内核** | `OpenList / AList` (`Gomobile` JNI) | Go 语言编写的多存储聚合与 WebDAV 服务内核 |
| **网络与传输** | `dio` | 支持大文件流式上传、Range 分片拉取与断点续传下载管理 |
| **特权保活** | `Shizuku API` / Android Platform Channel | Kotlin 原生层与系统服务交互 |

---

## 快速上手与构建指南

### 环境要求
- **Flutter SDK**: `>= 3.0.0 < 4.0.0`
- **JDK**: `Java 17`
- **Android SDK**: `compileSdk 36` / `targetSdk 34` / `NDK 26.1.10909125`

### 1. 克隆仓库
```bash
git clone https://github.com/Sibyl-cat/CloudIsle.git
cd CloudIsle
```

### 2. 准备原生核心库 (`libgojni.so`)
由于编译后的 Go 原生动态库体积较大（未压缩约 138MB，已被 `.gitignore` 忽略），在首次从源码编译前，请从本项目的 [GitHub Releases](../../releases) 下载 `openlist-native-arm64-v8a.zip` 并解压放置于以下路径：
```text
android/app/src/main/jniLibs/arm64-v8a/libgojni.so
```

### 3. 安装依赖并构建 Release APK
```bash
# 获取 Flutter 依赖
flutter pub get

# 代码静态检查
flutter analyze

# 构建针对 ARM64 设备的 Release 安装包（已配置原生 SO 压缩，包体约 58MB）
flutter build apk --release --target-platform android-arm64
```
构建完成后，APK 位于：`build/app/outputs/flutter-apk/app-release.apk`。

---

## 常见问题 (FAQ)

<details>
<summary><b>Q1: 首次打开软件的默认管理员账号和密码是什么？</b></summary>

首次初始化时，内置 OpenList 引擎的默认管理员账号为 `admin`，默认密码为 `admin`。你可以在「引擎与控制台 -> 进入后台」中自由修改密码，客户端会自动捕获并持久化新的登录令牌。
</details>

<details>
<summary><b>Q2: 如果忘记了后台密码，或者提示“验证失败次数过多”怎么办？</b></summary>

打开底栏或顶栏进入 **「引擎与控制台」** 页面，在顶部状态卡点击 **「重置密码并解封」**，即可通过底层原生接口直接将管理员密码重置回 `admin` 并立即解除登录锁定。
</details>

<details>
<summary><b>Q3: 如何在电脑或电视（Kodi / VidHub / Infuse）上访问手机挂载的网盘？</b></summary>

确保手机与电脑/电视处于同一局域网（或连接手机热点），在「引擎与控制台」页面复制 **WebDAV 挂载点地址**（格式为 `http://手机局域网IP:5244/dav`），在播放器中填入该地址及账号密码（默认 `admin` / `admin`）即可直接串流播放。建议同时在控制台开启「电池优化白名单」或「Shizuku 保活」以防手机熄屏断流。
</details>

---

## 开源鸣谢 (Acknowledgments)

**CloudIsle (云屿)** 的诞生离不开以下优秀的开源项目与社区贡献：

- [**OpenList / AList**](https://github.com/alist-org/alist) — 强大而优雅的多存储文件列表与 WebDAV 聚合程序。
- [**Shizuku (RikkaApps)**](https://github.com/RikkaApps/Shizuku) — 让普通应用以极低损耗安全调用 Android 系统级 API 的创新框架。
- [**Flutter**](https://github.com/flutter/flutter) & [**Material Design 3**](https://m3.material.io/) — 提供丝滑的跨平台渲染与现代化设计语言。
- 以及 [`flutter_riverpod`](https://pub.dev/packages/flutter_riverpod)、[`dio`](https://pub.dev/packages/dio)、[`webview_flutter`](https://pub.dev/packages/webview_flutter)、[`open_filex`](https://pub.dev/packages/open_filex)、[`url_launcher`](https://pub.dev/packages/url_launcher)、[`shared_preferences`](https://pub.dev/packages/shared_preferences) 等开源包的维护者。

---

## 开源协议 (License)

本项目遵循 [**GNU Affero General Public License v3.0 (AGPL-3.0)**](LICENSE) 开源协议发布。
