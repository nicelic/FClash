# mihomo 内核更新指南

本文档记录在本项目（Windows 10 本地零编译环境 + Git for Windows + GitHub Actions 云端同步与验证）中升级官方 `MetaCubeX/mihomo` 内核的标准步骤，供后续版本升级直接复用。

## 1. 基本原则

- **唯一版本事实源**：根目录 [`mihomo-version.txt`](../mihomo-version.txt) 保存目标标签（格式 `vMAJOR.MINOR.PATCH`）。
- **子模块只读**：`core/Clash.Meta` 固定指向官方 `https://github.com/MetaCubeX/mihomo.git` 的对应 tag commit（通过 gitlink 锁定，不设置 `branch`），严禁在子模块内直接改源码或打补丁。
- **本地零工具链**：依赖解析、锁文件更新（`go mod tidy`）、格式化校验、单测和兼容性检查全部由 GitHub Actions 标准免费托管机型完成。
- **节制算力与防循环**：
  - 所有本地改动（版本号、gitlink、源码适配、文档）先一次性完成并核对无误后再合并推送。
  - 在 `core/go.mod` 与 `core/go.sum` 尚未同步前，升级提交信息带 `[skip ci]`，避免先触发一轮注定失败的 CI。
  - 日常升级验证仅运行 `sync-mihomo-locks.yml`、`ci.yml`（默认轻量检查）与 `mihomo-compat.yml`；除非明确要发版或打 `v*` 标签，不触发 `release.yml` 全量打包。
- **全程 UTF-8**：所有文本文件使用 UTF-8（无 BOM）和 LF 换行符；Windows PowerShell 中执行命令前先设置 `[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; $OutputEncoding = [System.Text.Encoding]::UTF8`。

## 2. 相关文件与工作流速查

| 路径 | 作用 | 是否常需改动 |
| --- | --- | --- |
| `mihomo-version.txt` | 官方 mihomo 版本号（`vX.Y.Z`） | 每次必改 |
| `core/Clash.Meta` | Git 子模块 gitlink（mode `160000`） | 每次必改（通过 `git update-index --cacheinfo` 更新） |
| `core/go.mod` / `core/go.sum` | Go 包装层依赖锁文件 | 由云端 `sync-mihomo-locks.yml` 自动生成回写，勿手改 |
| `lib/models/clash_config.dart` | `customProxyTypes`、`CustomProxyExt.requiredKeys` / `fields` / `_offers` | 当上游增删出站类型或必填/凭据字段时必改 |
| `lib/features/editor/clash_schema.dart` | YAML 编辑器自动补全 schema（出站、入站、`IN-TYPE`） | 当上游增删协议或字段时按需同步 |
| `lib/common/constant.dart` | `shareLinkSchemes` | 当上游 `ConvertsV2Ray` 增删 URL scheme 时同步 |
| `README.md` / `README_zh_CN.md` | 技术栈说明中的 mihomo 版本号 | 每次同步 |
| `core/*.go` | FlClash 与官方 mihomo 的适配层 | 仅在上游导出 API 签名或行为破坏兼容时修改 |
| `.github/workflows/sync-mihomo-locks.yml` | 手动触发，运行 `go mod tidy` 并以 `[skip ci]` 自动提交锁文件 | 一般不用改 |
| `.github/workflows/mihomo-compat.yml` | 手动触发，校验远端 tag、锁文件无漂移、Go test/vet、Android arm64 vet 与桌面端/Windows Core + Helper | 一般不用改 |
| `.github/workflows/ci.yml` | Dart format/analyze/test、plugins、Go core（含 `tool/check_mihomo_migration.sh`）、Rust crates | 一般不用改 |
| `.github/actions/checkout-mihomo/action.yml` | 检出并校验子模块、URL、`replace` 行及可选 `verify-remote` | 一般不用改 |

## 3. 标准升级步骤

以下示例以 `v1.19.36` 为例，在 Windows 10 PowerShell（已安装 Git for Windows 与 `gh` CLI）中执行。

### 步骤 1：确认目标 tag 与 commit SHA

注意：若上游为附注标签（annotated tag），必须取剥离后的 commit SHA，不能写入 tag 对象 SHA。

```powershell
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8

$targetTag = 'v1.19.36'
$ref = gh api "repos/MetaCubeX/mihomo/git/ref/tags/$targetTag" | ConvertFrom-Json
if ($ref.object.type -eq 'tag') {
  $tagObj = gh api $ref.object.url | ConvertFrom-Json
  $targetSha = $tagObj.object.sha
} else {
  $targetSha = $ref.object.sha
}
Write-Output "$targetTag -> $targetSha"
```

### 步骤 2：对照上一版本差异检查本项目受影响文件

使用 `gh api repos/MetaCubeX/mihomo/compare/<旧tag>...<新tag>` 查看变更文件列表与补丁，重点逐项核对以下契约：

1. **代理类型与表单契约**（`test/providers/custom_state_test.dart` 会直接读取 `core/Clash.Meta` 源码强校验）：
   - `adapter/parser.go` 是否增删 `case "<type>":` 或调整顺序 → 同步 `lib/models/clash_config.dart` 的 `customProxyTypes`。
   - `adapter/outbound/*.go` 对应 `*Option` 结构体的 `proxy:"..."` 标签是否变更 → 同步 `requiredKeys`、`fields`（含 `username` / `password` / `uuid` 凭据）与 `_offers`。
2. **模型与配置基线测试**（`test/models/{dns,ntp,sniffer,tun}_override_test.dart`、`tun_test.dart`、`references_test.dart`）：
   - `config/config.go`、`constant/sniffer/sniffer.go` 是否变更。
3. **分享链接 scheme**：
   - `common/convert/converter.go` 的 `ConvertsV2Ray` 是否新增 scheme → 同步 `lib/common/constant.dart` 的 `shareLinkSchemes`。
4. **YAML 编辑器 schema**：
   - `constant/metadata.go`（`IN-TYPE`）、`adapter/outbound/*.go`、`listener/config/*.go`、`listener/parse.go` 增删字段 → 同步 `lib/features/editor/clash_schema.dart`。
5. **Go 版本与 CGO 约束**：
   - `go.mod` 的 `go` 版本要求及新增依赖是否引入 CGO（本项目 `core/` 与 `GOOS=android CGO_ENABLED=0 go vet` 要求纯 Go）。
   - 检查 `core/go.mod` 中现有 `replace` 与 `godebug` 指令是否仍兼容。
6. **核心适配层 `core/*.go`**：
   - 仅当 `core/` 直接导入的上游包/符号签名发生变化时才做最小适配。

### 步骤 3：本地一次性修改并更新 gitlink

本地未初始化 `core/Clash.Meta` 子模块时，无需克隆整仓，可直接更新 gitlink 索引：

```powershell
# 更新 gitlink（必须传 commit SHA）
git update-index --cacheinfo 160000,$targetSha,core/Clash.Meta

# 确认变更
git -c core.quotepath=false ls-tree HEAD core/Clash.Meta
git -c core.quotepath=false diff --cached --stat
```

同步修改 `mihomo-version.txt`、`README.md`、`README_zh_CN.md` 以及步骤 2 排查出的 Dart 源码文件。

> **Dart 格式提醒**：本地无 Dart SDK，但云端 `ci.yml` 会严格执行 `dart format --output=none --set-exit-if-changed`。修改 `.dart` 文件时务必保持 2 空格缩进、单引号、尾逗号和 80 列断行（单行 ≤ 80 字符时不要人为拆行）。

完成后执行本地备份提交（提交信息附 `[skip ci]`）：

```powershell
git add -A
git commit -m "chore(core): 升级官方 mihomo 内核至 $targetTag [skip ci]"
```

### 步骤 4：推送并由云端同步 Go 锁文件

```powershell
git push origin main
gh workflow run sync-mihomo-locks.yml -R nicelic/FClash --ref main
```

等待 `sync-mihomo-locks.yml` 成功后，拉取机器人回写的 `core/go.mod` 与 `core/go.sum` 提交：

```powershell
# 先查看并等待 sync-mihomo-locks.yml 完成（conclusion == success）
gh run list -R nicelic/FClash --workflow sync-mihomo-locks.yml --limit 5
gh run watch <run-id> -R nicelic/FClash
git pull --ff-only origin main
```

确认锁文件同步正确（`core/go.mod` 仍保留 `replace github.com/metacubex/mihomo => ./Clash.Meta`、`replace google.golang.org/protobuf => ...` 与 `godebug` 段）。

### 步骤 5：触发云端验证并拉取结果

1. 触发轻量 CI（不开启 `run_heavy_tests`）：

   ```powershell
   gh workflow run ci.yml -R nicelic/FClash --ref main -f run_heavy_tests=false
   ```

2. 触发官方源兼容性门禁（仓库 `.agents/rules.md` 要求升级子模块必须通过）：

   ```powershell
   gh workflow run mihomo-compat.yml -R nicelic/FClash --ref main -f MIHOMO_REF=$targetTag
   ```

3. 监控与拉取验证结果：

   ```powershell
   gh run list -R nicelic/FClash --limit 10
   gh run watch <run-id> -R nicelic/FClash
   # 若失败，仅拉取失败步骤日志
   gh run view <run-id> -R nicelic/FClash --log-failed
   ```

全部通过后即可完成本次升级；除非明确准备发版，不要触发 `release.yml`。如遇失败，先在本地一次排查修复所有报错点再合并提交推送。

## 4. 回滚方案

若云端验证发现上游版本存在阻断性问题且暂不适合跟进：

1. 将本次升级提交通过 `git revert`（或新建回退提交）还原 `mihomo-version.txt`、`core/Clash.Meta` gitlink 及配套 Dart/文档改动（带 `[skip ci]`）。
2. 推送后重新手动触发 `sync-mihomo-locks.yml` 并 `git pull --ff-only origin main`，还原 `core/go.mod` 与 `core/go.sum`。
3. 再触发一次 `ci.yml`（默认轻量检查）确认回到绿灯。

## 5. 升级记录

| 日期 | 版本变化 | 目标 Commit SHA | 本项目代码/文档改动 | 备注 |
| --- | --- | --- | --- | --- |
| 2026-12-26 | `v1.19.35` → `v1.19.36` | `d3dadabf36a8bc9b957f3b023e2b41d47cc17cd0` | `mihomo-version.txt`、`core/Clash.Meta` gitlink、`core/go.mod`、`core/go.sum`（云端同步）、`lib/models/clash_config.dart`、`lib/features/editor/clash_schema.dart`、`README.md`、`README_zh_CN.md`、`.agents/mihomo-upgrade.md`、`AGENTS.md` | 新增 `naive` 协议（`naiveproxy-go` 纯 Go 零外部依赖，886 个 Go 文件会增加编译体积/耗时；上游支持 `no_naive` tag）；`sudoku` 移除 `padding-min`/`padding-max` 并新增 v2 字段；`tailscale` 新增 `advertise-tags`；`dns/doh.go` 改为复用 `httputils.CloseTransport`（其内部已调用 `io.Closer.Close()` 关闭 `*http3.Transport`，仅忽略返回 error）；已通过 `sync-mihomo-locks`（51846452569）、`mihomo-compat`（51846581333）与轻量 `ci`（51846576493）。 |
