<div align="center">

<img src="assets/images/icon.png" alt="FlClash" width="88">

# FlClash

A multi-platform proxy client based on the official mihomo core. Simple to use, open source and ad-free.

**English** · [简体中文](README_zh_CN.md)

[![Release](https://img.shields.io/github/v/release/nicelic/FClash?style=flat-square&label=release)](https://github.com/nicelic/FClash/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/nicelic/FClash/total?style=flat-square&logo=github)](https://github.com/nicelic/FClash/releases)
[![License](https://img.shields.io/github/license/nicelic/FClash?style=flat-square)](LICENSE)

[Website](https://nicelic.github.io/FClash) · [Download](#download) · [Changelog](CHANGELOG.md) · [Build from source](#build-from-source)

</div>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="snapshots/preview-dark.png">
    <img alt="FlClash dashboard on a MacBook and a phone" src="snapshots/preview.png" width="92%">
  </picture>
</p>

## Features

- **One app for Android, Windows, macOS and Linux**, with x64 and ARM64 builds on the desktop.
- **Official mihomo core** with rule routing, proxy groups, latency tests, system proxy and TUN mode.
- **Profiles** from a subscription link or a file, with a built-in editor, override scripts, and custom rules,
  proxies and proxy groups.
- **Live views** of connections, requests and logs.
- **Material You design with Apple-style interaction**: dynamic color, light and dark themes, continuous corners,
  sheets that snap between heights, and layouts that adapt from phones to desktops.
- **Backup and restore** through WebDAV or a local file.
- **Platform touches**: a Quick Settings tile, per-app proxy and Android TV support on Android; a tray menu and
  global hotkeys on the desktop.
- **Open source and ad-free**, licensed under GPL-3.0.

## Download

Get the latest build from [GitHub Releases](https://github.com/nicelic/FClash/releases/latest), or open the
[website](https://nicelic.github.io/FClash#download), which picks the right file for your device.

| Platform | Packages | Notes |
| --- | --- | --- |
| Android | APK for `arm64-v8a` (`v8a`, `v8.1a`, `v8.2a`, `v8.5a`), `armeabi-v7a` and `x86_64` | Most phones use `arm64-v8a`; `v8.1a`/`v8.2a`/`v8.5a` enable LSE and Crypto for newer ARM64 CPUs. |
| Windows 10 and later | Installer (`.exe`) or portable `.zip`, for x64 (`GOAMD64=v3`) and ARM64 | Pick ARM64 on Snapdragon and other ARM laptops. |
| macOS 12 and later | DMG for Apple Silicon (`arm64`, `arm64-v8.5a`) and Intel (`amd64`, `GOAMD64=v3`) | `arm64-v8.5a` enables LSE and Crypto for Apple Silicon. |
| Linux | `.deb`, `.rpm` and AppImage, for x64 (`GOAMD64=v3`) and ARM64 | See the tray note below. |

<p>

  <a href="https://github.com/nicelic/FClash/releases/latest"><img alt="Get it on GitHub" src="snapshots/get-it-on-github.svg" height="56"></a>
</p>

**Linux tray icon**

The `.deb` package installs its own dependencies. With the AppImage or the `.rpm`, install the AyatanaAppIndicator
library so the tray icon can show:

```bash
sudo apt-get install libayatana-appindicator3-1   # Debian and Ubuntu
sudo dnf install libayatana-appindicator-gtk3     # Fedora
```

## Usage

**Import a profile from a link.** Opening a link in this form imports the subscription into FlClash. The `clashmeta://`
and `flclash://` schemes work the same way.

```text
clash://install-config?url=<URL-encoded subscription link>
```

**Automate on Android.** Tasker, MacroDroid and similar apps can start, stop or toggle the proxy by starting an
activity with one of these actions:

```text
com.follow.clash.action.START
com.follow.clash.action.STOP
com.follow.clash.action.TOGGLE
```

From a computer, the same works over adb:

```bash
adb shell am start -a com.follow.clash.action.TOGGLE
```

## Tech stack and CI build environment

FlClash is a client application with no standalone remote backend. The versions below reflect the GitHub Actions
release configuration in [`.github/workflows/release.yml`](.github/workflows/release.yml).

### Frontend / UI and build orchestration

| Component | Language / tool | Version | Notes |
| --- | --- | --- | --- |
| UI & app logic | Flutter / Dart | Flutter `3.50.4` (`stable`) | Dart `3.14.4` comes with Flutter `3.50.4`; root `pubspec.yaml` specifies `>=3.10.0 <4.0.0`, and `plugins/code_forge` requires at least Dart `3.13.2` (Flutter `3.47.2`). |
| Code generation | Dart dev tools | `build_runner ^2.16.1`, `intl_utils ^2.8.16`, `freezed ^4.0.1`, `json_serializable ^6.14.1`, `riverpod_generator ^4.0.9` | Run in the CI `sync-generated` job; `yq` temporarily skips native build hooks. |
| Packaging | `setup.dart` / `flutter_distributor` | `v0.6.11-flclash.3` | Orchestrates per-platform builds and installers. |

### Local backend / native core and services

| Module | Language | Version | Notes |
| --- | --- | --- | --- |
| Proxy core (`core/`) | Go | `1.27.5` (CI) / `go 1.27.0` (`core/go.mod`) | Built on official `mihomo` `v1.19.36`. Desktop uses `CGO_ENABLED=0` (`with_gvisor`); Android builds `libclash.so` via `-buildmode=c-shared` (`core/androidffi`) with the extra `cmfa` tag. |
| Unified Rust backend workspace (`rust/`) | Rust | `1.99.0` (Edition `2021`) | Pinned in `rust/rust-toolchain.toml` with shared `rust/Cargo.lock` and `flutter_rust_bridge = "=2.13.0"`. Covers `fc_types`, `fc_yaml`, `fc_config`, `fc_db` (`rusqlite` + `kv_settings` + `stats.redb`), `fc_net` (`reqwest` + `rustls` `aws_lc_rs`), `fc_core`, and `fc_ffi` (`panic = "unwind"` + `catch_unwind`). |
| Privileged helper (`rust/crates/helper`) | Rust | `1.99.0` (Edition `2021`) | Workspace member for Windows and Linux only (`panic = "abort"` via `helper-release`; `--features windows-service` on Windows). |

### Platform hosts and GitHub Actions runners

| Platform | Runner | Host language / toolchain | Packaging dependencies |
| --- | --- | --- | --- |
| Android | `ubuntu-latest` | Kotlin `2.5.0` (no Java sources), Temurin JDK `27` (bytecode target `17`), Gradle `9.9.4`, AGP `9.5.3`, `compileSdk`/`targetSdk` `37`, `minSdk` `24` (`app` uses `flutter.minSdkVersion`), NDK `r30` (`30.0.16248370`) | `rquickjs` bindgen uses NDK `libclang`. |
| Windows (`amd64`) | `windows-latest` | C++23, CMake `>=3.20`, MSVC (runner-preinstalled), `pwsh` | Inno Setup `6.6.1`. |
| Linux (`amd64`) | `ubuntu-latest` | C++23, CMake `>=3.20` | `ninja-build`, `libgtk-3-dev`, `libayatana-appindicator3-dev`, `libsecret-1-dev`, `plocate`, `rpm`, `patchelf`, `libfuse2t64`, `appimagetool`. |
| macOS (`arm64` / `amd64`) | `macos-15` / `macos-15-intel` | C++23 (`gnu++23`), Swift (`Package.swift` `swift-tools-version: 5.9`, min `.macOS(.v12)`), Xcode (runner-preinstalled) | Node.js / `npm`, `appdmg`. Intel release builds temporarily set `FLTEnableImpeller = NO`. |

Auxiliary CI scripts use runner-preinstalled Python 3, Bash, `yq`, and `sha256sum`. The separate GitHub Pages workflow
([`.github/workflows/pages.yaml`](.github/workflows/pages.yaml)) additionally uses Node.js and `gh` CLI.

## Build from source

You need [Flutter](https://docs.flutter.dev/get-started/install) 3.50 (release builds use 3.50.4),
[Go](https://go.dev/dl/) 1.27 (CI uses 1.27.5) and [Rust](https://rustup.rs/) installed through rustup
(`plugins/rust_api` pins 1.99.0). Each platform builds on its own host, except Android, which builds anywhere.

```bash
git clone --recursive https://github.com/nicelic/FClash.git
cd FlClash
flutter pub get
dart setup.dart android   # or windows, macos, linux
```

Packages land in `dist/`. The Go core and the Rust libraries are compiled as part of the Flutter build.

| Platform | Also needed |
| --- | --- |
| Android | Android SDK with the NDK. Add `--arch arm64` to build a single ABI. |
| Windows | GCC (MinGW-w64) for the core and [Inno Setup](https://jrsoftware.org/isinfo.php) 6 for the installer. |
| macOS | Xcode and Node.js. The script installs `appdmg` through npm. |
| Linux | Debian or Ubuntu. The script installs the build packages with apt and downloads `appimagetool`. |

Run `dart setup.dart --help` for the remaining options, such as `--targets` to build only some package formats.

## Support

Starring the repository is the easiest way to support the project. Bugs and feature requests go to
[GitHub Issues](https://github.com/nicelic/FClash/issues).

<a href="https://star-history.com/#nicelic/FClash&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=nicelic/FClash&type=Date&theme=dark">
    <img alt="Star history" src="https://api.star-history.com/svg?repos=nicelic/FClash&type=Date" width="640">
  </picture>
</a>

## License

FlClash is released under the [GPL-3.0 license](LICENSE).
