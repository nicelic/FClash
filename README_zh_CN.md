<div align="center">

<img src="assets/images/icon.png" alt="FlClash" width="88">

# FlClash

基于官方 mihomo 内核的多平台代理客户端，简单易用，开源无广告。

[English](README.md) · **简体中文**

[![Release](https://img.shields.io/github/v/release/nicelic/FClash?style=flat-square&label=release)](https://github.com/nicelic/FClash/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/nicelic/FClash/total?style=flat-square&logo=github)](https://github.com/nicelic/FClash/releases)
[![License](https://img.shields.io/github/license/nicelic/FClash?style=flat-square)](LICENSE)

[官网](https://nicelic.github.io/FClash/zh) · [下载](#下载) · [更新日志](CHANGELOG.md) · [从源码构建](#从源码构建)

</div>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="snapshots/preview-dark.png">
    <img alt="FlClash 在 MacBook 与手机上的仪表盘" src="snapshots/preview.png" width="92%">
  </picture>
</p>

## 功能

- **一个应用覆盖 Android、Windows、macOS 和 Linux**，桌面端同时提供 x64 与 ARM64 版本。
- **官方 mihomo 内核**：规则分流、代理组、延迟测试、系统代理与 TUN 模式。
- **配置管理**：通过订阅链接或文件导入配置，内置编辑器，支持覆写脚本以及自定义规则、代理和代理组。
- **实时查看**连接、请求和日志。
- **Material You 设计，融合 Apple 式交互**：支持动态取色、浅色与深色主题，连续曲率圆角，弹出面板可在几档高度间吸附，布局随屏幕从手机到桌面自适应。
- **备份与恢复**：通过 WebDAV 或本地文件。
- **平台细节**：Android 上有快捷设置磁贴、分应用代理和 Android TV 支持；桌面端有托盘菜单和全局快捷键。
- **开源无广告**，以 GPL-3.0 协议发布。

## 下载

从 [GitHub Releases](https://github.com/nicelic/FClash/releases/latest) 获取最新版本，或打开
[官网](https://nicelic.github.io/FClash/zh#download)，它会自动为你的设备选好安装包。

| 平台 | 安装包 | 说明 |
| --- | --- | --- |
| Android | `arm64-v8a`（`v8a`、`v8.1a`、`v8.2a`、`v8.5a`）、`armeabi-v7a`、`x86_64` 共 6 种 APK | 绝大多数手机选 `arm64-v8a`；`v8.1a`/`v8.2a`/`v8.5a` 为较新 ARM64 处理器显式开启 LSE 与 Crypto。 |
| Windows 10 及以上 | 安装版（`.exe`）或便携版（`.zip`），分 x64（`GOAMD64=v3`）与 ARM64 | 骁龙等 ARM 架构笔记本选 ARM64。 |
| macOS 12 及以上 | Apple Silicon（`arm64`、`arm64-v8.5a`）与 Intel（`amd64`，`GOAMD64=v3`）三种 DMG | Apple Silicon 可选开启 LSE 与 Crypto 的 `arm64-v8.5a`。 |
| Linux | `.deb`、`.rpm` 和 AppImage，分 x64（`GOAMD64=v3`）与 ARM64 | 托盘依赖见下方说明。 |

<p>

  <a href="https://github.com/nicelic/FClash/releases/latest"><img alt="Get it on GitHub" src="snapshots/get-it-on-github.svg" height="56"></a>
</p>

**Linux 托盘图标**

`.deb` 安装包会自动安装所需依赖。使用 AppImage 或 `.rpm` 时，需要先安装 AyatanaAppIndicator 库，托盘图标才能显示：

```bash
sudo apt-get install libayatana-appindicator3-1   # Debian 与 Ubuntu
sudo dnf install libayatana-appindicator-gtk3     # Fedora
```

## 使用

**通过链接导入配置。** 打开下面格式的链接，即可把订阅导入 FlClash。`clashmeta://` 和 `flclash://` 开头的链接同样可用。

```text
clash://install-config?url=<经过 URL 编码的订阅链接>
```

**Android 自动化。** Tasker、MacroDroid 等应用可以用下面的 Action 启动 Activity，从而启动、停止或切换代理：

```text
com.follow.clash.action.START
com.follow.clash.action.STOP
com.follow.clash.action.TOGGLE
```

在电脑上也可以通过 adb 触发：

```bash
adb shell am start -a com.follow.clash.action.TOGGLE
```

## 技术栈与 CI 打包环境

FlClash 是纯客户端应用，无独立远程后端。以下版本以 GitHub Actions 正式打包配置
[`.github/workflows/release.yml`](.github/workflows/release.yml) 为准。

### 前端 / UI 与打包编排

| 模块 | 语言 / 工具 | 版本 | 说明 |
| --- | --- | --- | --- |
| UI 与应用逻辑 | Flutter / Dart | Flutter `3.50.4`（`stable`） | Dart `3.14.4` 随 Flutter `3.50.4` 内置；根 `pubspec.yaml` 约束 `>=3.10.0 <4.0.0`，`plugins/code_forge` 最低需要 Dart `3.13.2`（Flutter `3.47.2`）。 |
| 代码生成 | Dart 开发工具 | `build_runner ^2.16.1`、`intl_utils ^2.8.16`、`freezed ^4.0.1`、`json_serializable ^6.14.1`、`riverpod_generator ^4.0.9` | 在 CI 的 `sync-generated` 任务中运行，期间通过 `yq` 临时跳过原生构建 hook。 |
| 打包编排 | `setup.dart` / `flutter_distributor` | `v0.6.11-flclash.3` | 负责调度各平台编译与安装包制作。 |

### 本地后端 / 原生核心与服务

| 模块 | 语言 | 版本 | 说明 |
| --- | --- | --- | --- |
| 代理核心（`core/`） | Go | `1.27.5`（CI）/ `go 1.27.0`（`core/go.mod`） | 基于官方 `mihomo` `v1.19.36`。桌面端使用 `CGO_ENABLED=0`（tag `with_gvisor`）；Android 通过 `-buildmode=c-shared`（`core/androidffi`）额外加 `cmfa` tag 编译 `libclash.so`。 |
| 统一 Rust 后端工作区（`rust/`） | Rust | `1.99.0`（Edition `2021`） | 在 `rust/rust-toolchain.toml` 中固定，共享 `rust/Cargo.lock` 与 `flutter_rust_bridge = "=2.13.0"`。包含 `fc_types`、`fc_yaml`、`fc_config`、`fc_db`（`rusqlite` + `kv_settings` + `stats.redb`）、`fc_net`（`reqwest` + `rustls` `aws_lc_rs`）、`fc_core` 与 `fc_ffi`（`panic = "unwind"` + `catch_unwind`）。 |
| 提权服务（`rust/crates/helper`） | Rust | `1.99.0`（Edition `2021`） | 工作区成员，仅 Windows / Linux 使用（`helper-release` 保持 `panic = "abort"`；Windows 启用 `--features windows-service`）。 |

### 各平台宿主与 GitHub Actions Runner

| 平台 | Runner | 宿主语言 / 工具链 | 打包依赖 |
| --- | --- | --- | --- |
| Android | `ubuntu-latest` | Kotlin `2.5.0`（无 Java 源码）、Temurin JDK `27`（字节码目标 `17`）、Gradle `9.9.4`、AGP `9.5.3`、`compileSdk`/`targetSdk` `37`、`minSdk` `24`（`app` 使用 `flutter.minSdkVersion`）、NDK `r30`（`30.0.16248370`） | `rquickjs` 的 bindgen 使用 NDK `libclang`。 |
| Windows（`amd64`） | `windows-latest` | C++23、CMake `>=3.20`、MSVC（runner 预装）、`pwsh` | Inno Setup `6.6.1`。 |
| Linux（`amd64`） | `ubuntu-latest` | C++23、CMake `>=3.20` | `ninja-build`、`libgtk-3-dev`、`libayatana-appindicator3-dev`、`libsecret-1-dev`、`plocate`、`rpm`、`patchelf`、`libfuse2t64`、`appimagetool`。 |
| macOS（`arm64` / `amd64`） | `macos-15` / `macos-15-intel` | C++23（`gnu++23`）、Swift（本地插件 `Package.swift` 为 `swift-tools-version: 5.9`，最低 `.macOS(.v12)`）、Xcode（runner 预装） | Node.js / `npm`、`appdmg`。Intel 正式包临时设置 `FLTEnableImpeller = NO`。 |

CI 辅助脚本使用 runner 预装的 Python 3、Bash、`yq` 与 `sha256sum`；独立的站点部署工作流
（[`.github/workflows/pages.yaml`](.github/workflows/pages.yaml)）另需 Node.js 与 `gh` CLI。

## 从源码构建

需要 [Flutter](https://docs.flutter.dev/get-started/install) 3.50（正式版构建使用 3.50.4）、[Go](https://go.dev/dl/) 1.27
（CI 使用 1.27.5），以及通过 rustup 安装的 [Rust](https://rustup.rs/)（`plugins/rust_api` 固定为 1.99.0）。
桌面端需要在对应系统上构建，Android 在任意系统上都能构建。

```bash
git clone --recursive https://github.com/nicelic/FClash.git
cd FlClash
flutter pub get
dart setup.dart android   # 或 windows、macos、linux
```

安装包输出到 `dist/`。Go 内核和 Rust 库会在 Flutter 构建过程中一并编译。

| 平台 | 额外依赖 |
| --- | --- |
| Android | 带 NDK 的 Android SDK。加上 `--arch arm64` 可以只构建单个 ABI。 |
| Windows | 编译内核用的 GCC（MinGW-w64），以及打包安装程序用的 [Inno Setup](https://jrsoftware.org/isinfo.php) 6。 |
| macOS | Xcode 与 Node.js。脚本会通过 npm 安装 `appdmg`。 |
| Linux | Debian 或 Ubuntu。脚本会用 apt 安装构建所需的软件包，并下载 `appimagetool`。 |

其余选项可以运行 `dart setup.dart --help` 查看，例如用 `--targets` 只构建部分安装包格式。

## 支持

给仓库点一个 Star 是支持项目最简单的方式。
Bug 与功能建议请提交到 [GitHub Issues](https://github.com/nicelic/FClash/issues)。

<a href="https://star-history.com/#nicelic/FClash&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=nicelic/FClash&type=Date&theme=dark">
    <img alt="Star history" src="https://api.star-history.com/svg?repos=nicelic/FClash&type=Date" width="640">
  </picture>
</a>

## 许可证

FlClash 以 [GPL-3.0 协议](LICENSE)发布。
