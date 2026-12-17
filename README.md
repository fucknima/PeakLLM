# PeakLLM — On-Device LLM & Developer Workspace for iPhone

**English** · [中文](#中文说明)

PeakLLM is a fully offline, privacy-first LLM application and developer workspace for **iOS 27 / arm64 iPhones**, tuned for the iPhone 18 Pro Max (12 GB unified memory). It combines a Metal-accelerated local GGUF inference engine (`llama.cpp` XCFramework with multimodal `mtmd` support), a multi-provider cloud API client, a tool-calling agent workspace, a 9-viewer file manager, and — in the **Developer** edition — an embedded a-Shell runtime, native package manager, SSH/SFTP server, on-device Swift/C/Clang toolchain, and an Xcode-style build/debug surface.

> **Release assets**
> - `PeakLLM-public.ipa` — Public edition (unsigned, sanitized)
> - `PeakLLM-developer.ipa.part1` + `PeakLLM-developer.ipa.part2` — Developer edition (unsigned, sanitized; split because GitHub release assets are limited to 2 GB each)
>
> Reassemble the Developer IPA before installing:
> ```bash
> cat PeakLLM-developer.ipa.part1 PeakLLM-developer.ipa.part2 > PeakLLM-developer.ipa
> ```
> Or use the helper scripts attached to the Release: `merge-developer-ipa.sh` (macOS/Linux) and `merge-developer-ipa.bat` (Windows). Place them in the same folder as the two parts (or pass the folder to the `.sh` script); they verify the SHA-256 checksums before merging.
> Both IPAs have **no embedded provisioning profiles, personal certificates, private keys, or personal code signatures** (the main app, vendor binaries, and bundle metadata are unsigned; some third-party runtime frameworks may retain their upstream signatures). Re-sign with your own Apple ID / development certificate (Xcode, AltStore/SideStore, Sideloadly, Feather, or iOS App Signer) before installing on a non-jailbroken device.

---

## Table of Contents

1. [Highlights](#highlights)
2. [Architecture](#architecture)
3. [Feature Overview](#feature-overview)
4. [Building from Source](#building-from-source)
5. [Developer Runtime Setup](#developer-runtime-setup)
6. [Signing & Packaging](#signing--packaging)
7. [Usage Notes](#usage-notes)
8. [Sanitization & Security](#sanitization--security)
9. [Known Limitations](#known-limitations)
10. [Third-Party Components & Licenses](#third-party-components--licenses)
11. [中文说明](#中文说明)

---

## Highlights

- **Local inference**: 60+ deployable GGUF models grouped by model family (Qwen3.5 / Qwen3 / Qwen2.5, GLM-4 / GLM-Z1 / GLM-4.6V, Gemma 4 / Gemma 3, Llama 3.x, DeepSeek R1 distills, Mistral, Phi-4, MiniCPM, SmolLM, LFM2.5, OLMo 2, Falcon3, TinyLlama and more), with streaming generation, thinking-block folding, vision (`mmproj`) and file Q&A, GGUF downloads with resumable background transfers.
- **Cloud models**: DeepSeek, OpenAI, Anthropic Claude, Gemini, Qwen/DashScope, OpenRouter, OpenCode Go, Groq, Mistral, xAI, Together, Fireworks, Cerebras, DeepInfra, Moonshot/Kimi, Z.AI and custom OpenAI-compatible/Anthropic/Gemini endpoints. API keys live only in the iOS Keychain.
- **Agent workspace**: permission-aware file tools, terminal, web search/fetch, sub-agents, skills, context injection, persistent TODO lists, and detailed tool-step reporting.
- **Four workspace tiers**: App read-only, App read-write, sandbox-escape read-only, sandbox-escape read-write (using public iOS sandbox-escape research: Hotd0g and worse_query).
- **Built-in viewers**: text, Quick Look, media player, hex editor, plist editor (XML/binary), image viewer, SQLite3 editor, WebKit viewer, ZIP browser.
- **Developer edition**: embedded a-Shell 2.4.0 runtime (32-lane concurrent `dash`, Python 3.13, Perl, Vim, Clang/LLVM 22 WASM sysroot, FFmpeg, OpenSSH client, curl, Node, Lua, and more), `pkg` with 81 pre-seeded native packages, SSH/SFTP server, in-process Swift 6.4.2 compiler + `ld64.lld`, embedded iPhoneOS 27.0 SDK, `xcodebuild`/`xcrun`/`codesign`/`ldid`/`zsign` compatibility tools, and local RemotePairing/devicectl-style debugging.
- **Bilingual & themeable**: full Simplified Chinese / English UI following the system or per-app language, plus Auto / Light / Dark appearance modes with a pure-black dark theme and a minimal glowing `PeakLLM` launch animation.

## Architecture

```text
PeakLLM/
├── App.swift, AppState.swift          # SwiftUI app lifecycle & global state
├── Models.swift, Conversation.swift   # Model catalog, settings, messages
├── Engine/                            # llama.cpp bridge, ChatML template, system model, UTF-8 stream
├── Services/                          # Cloud client, L10n, hardware, downloads, PiP, pairing, plugins
├── Views/                             # Chat, model library, workspace, settings, debug, viewers
├── Workspace/                         # WorkspaceManager, agent loop, terminal bridge, AShell/PeakSSH
│                                      # bridge, Swift/C toolchain, signers, device debug
├── Exploits/                          # Hotd0g / worse_query integration (GPL-3.0 upstream)
├── SystemMetrics/                     # Non-jailbroken process metrics (MetricMeasurement-based)
├── Resources/                         # Cloud model catalog, Pairing Python module, bundled media
├── en.lproj / zh-Hans.lproj / zh-Hant.lproj
├── scripts/                           # Runtime preparation, variant builds, LAN/Range model servers
├── vendor/                            # Prebuilt libssh + OpenSSL frameworks for Developer SSH
├── Frameworks/build-apple/            # llama.xcframework (trimmed to iOS arm64 slice)
└── Licenses/                          # Appwright (AGPL-3.0) license/notice bundle
```

**Data flow:** SwiftUI → `AppState` → either `LlamaEngine` (local GGUF, Metal/mtmd) or `CloudEngine` (URLSession streaming / non-streaming) → `WorkspaceAgent` (tool loop) → `WorkspaceManager` (permission check & file operation) → in-app or Developer terminal execution. `PeakSSHServer` reuses the same runtime lock and command bridge as the in-app terminal so concurrent SSH/terminal commands cannot corrupt the shared `ios_system` process state.

## Feature Overview

### Local & Cloud Models
- Local: 60+ verified ModelScope GGUF models across 13 model families — Qwen, GLM, Gemma, Llama, DeepSeek, Mistral, Phi, MiniCPM, SmolLM, LFM, OLMo, Falcon, TinyLlama — filterable by capability and grouped by model family; dynamic RAM-aware recommendations; 9B capped to 8K context for safe memory headroom. Native GGUF chat templates are applied per model family (with family-specific fallbacks).
- Sampling: temperature, Top-P/K, Min-P, repeat penalty, and local **max output tokens up to 10,000,000** (effective generation is still bounded by the model context window). Agent tool calls and chat both honor the configured output limit (default 4096, migrated from the old 1024 default). Cloud requests do not impose a fixed output cap and follow each provider's protocol.
- **Non-interrupting interjections**: while a local/cloud response or agent round is running, sending another message queues it instead of stopping the current output; queued interjections are sent automatically once the current round finishes (a pending chip shows the queue and allows cancellation).
- Cloud: streaming + non-streaming, provider-specific reasoning levels, vision inputs, cost estimation from the bundled models.dev catalog, retries with exponential backoff + jitter.
- Inputs: PhotosPicker images (resized JPEG → mtmd), PDF text extraction, text/code/JSON/Markdown files.

### Agent, Terminal & Workspace
- 4 permission tiers, audit log, escape-root browser, custom workspace selection with in-app file picker.
- Tool set includes file read/write/edit/apply_patch/glob/grep, terminal/shell, web search/fetch, diff/hash/json/plist/pdf utilities, image/vision tools, clipboard, notifications, TTS, contacts/calendar/reminders, location, camera/photos/media, BT, motion, Face ID auth, process/system metrics, and a `viewer` tool.
- Developer terminal: 32-lane a-Shell `dash` pool, bash/zsh compatibility layer, native file commands, network tools, ADB/ipsw/plist/radare2 subsets, `peakdebug`/`xcrun devicectl` compatibility, package manager, and an on-device build chain.
- **English help everywhere**: all built-in terminal commands provide complete English `--help`/`help`/usage output in English UI mode (and Chinese in Chinese UI mode).
- **Command discovery**: native `env` / `printenv` commands work in the terminal and SSH (`env` prints environment variables including `PEAKLLM_BIN_DIRS` / `PEAKLLM_BUNDLE_BIN_DIRS` / `PEAKLLM_DATA_BIN_DIRS`; `env --dirs` lists every command directory and entry count). The file manager has read-only **App Bundle** and **Command links** shortcuts. On launch the app creates `Workspace/AppBundle/{bin,Library/bin,PkgSeed/Documents/bin,npm/bin,node_modules/.bin}` symlinks to the current app bundle (auto-refreshed after updates), plus an `AppBundle/README.txt` guide, so the agent can inspect available commands directly.

### Pip, Remote Debugging & System Capabilities
- Picture-in-Picture background keep-alive with live rendered status frames, including pairing-code display.
- On-device Apple Developer Mode pairing (SRP-3072, ChaCha20-Poly1305, TLV8, OPACK), loopback VPN detection (LocalDevVPN or Clash Mi `loopback.yaml`), and RSD/AFC-based `peakdebug` commands.
- Bilingual UI (`en`, `zh-Hans`, `zh-Hant` resources), Auto/Light/Dark appearance, Markdown rendering with syntax highlighting, selectable answer text, deliverables cards.

## Building from Source

### Requirements
- macOS with **Xcode 27** and the **iOS 27.0 SDK**.
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).
- `zip`, `rsync`, `codesign` (optional signing) and a physical arm64 iOS 27 device for on-device testing.
- Target deployment: iOS 27.0, arm64.

### 1. Generate the Xcode project
```bash
xcodegen generate
```

### 2. Build Public (Release)
```bash
xcodebuild -project PeakLLM.xcodeproj -scheme PeakLLM \
  -configuration Release -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
```
Public app output: `build/Build/Products/Release-iphoneos/PeakLLM.app`.

### 3. Build Developer (ReleaseDev)
The Developer variant (`PEAKLLM_DEVELOPER=1`) expects an `AShellRuntime/` directory next to the project root (prepared from an a-Shell 2.4.0 IPA and optionally extended with LLVM wasm sysroot, Swift 6.4.2 in-process toolchain resources, iPhoneOS 27.0 SDK zip, and the 81-package seed). The runtime is several gigabytes of third-party binaries/assets, so it is **not committed** to this repository. The released Developer IPA already contains it.

Basic runtime preparation:
```bash
./scripts/prepare_ashell_runtime.sh /path/to/a-Shell_2.4.0.ipa
```
Then build and package both variants:
```bash
./scripts/build_variants.sh
```
By default this produces **unsigned, sanitized** IPAs in `dist/`:
- `dist/PeakLLM-public.ipa`
- `dist/PeakLLM-developer.ipa`

## Signing & Packaging

The repository intentionally contains **no real signing credentials**. `project.yml` and `scripts/entitlements*.plist` use placeholders:
- Team ID: `YOURTEAMID`
- Bundle ID: `com.peakllm.app` (change to your own registered identifier)
- App Groups: `group.com.peakllm.app.01` … `.05`

To sign your own build, update `project.yml` (or pass your team via Xcode), replace `YOURTEAMID` / bundle ID / App Group IDs in `scripts/entitlements.plist`, and export:

```bash
export SIGN_IDENTITY="Apple Development: Your Name (XXXXXXXXXX)"
export SIGN_KEYCHAIN="/path/to/signing.keychain-db"
export PROVISIONING_PROFILE="/path/to/your.mobileprovision"
export SIGN_ENTITLEMENTS="$PWD/scripts/entitlements.plist"
# Optional install/launch:
export DEVICE="<your-device-udid>"
export BUNDLE_ID="com.yourcompany.peakllm"
./scripts/build_variants.sh
```

For **Public** only:
```bash
export SIGN_IDENTITY=... SIGN_KEYCHAIN=... PROVISIONING_PROFILE=...
./scripts/build_sign.sh
```

`scripts/build_variants.sh` also supports `ASHELL_RUNTIME=/path/to/AShellRuntime` and `DIST=/path/to/output`. It strips provisioning profiles and code signatures when signing variables are not set, producing unsigned IPAs suitable for re-signing.

## Developer Runtime Setup

The Developer edition merges the following components at build time:
- `AShellRuntime/Frameworks/`: a-Shell 2.4.0 frameworks (`ios_system`, Python 3.13, Perl, Vim, Clang/LLVM 22, FFmpeg, curl, OpenSSH client, awk, tar, gzip, unrar, gitoxide/libgit2, Node, Lua, etc.).
- `AShellRuntime/root/`: command dictionaries, Python site-packages, LLVM 22 `wasm32-wasip1` sysroot, Perl, Vim, man pages, terminfo, CA bundle, WASM command binaries, and `PkgSeed/`.
- `PkgSeed/`: 81 pre-seeded a-Shell native packages (`bat`, `fq`, `glow`, `yq`, `sqlite3`, `jq`, `age`, `rg`, `shellcheck`, `swift-format`, TeX Live 2025/2026, Jupyter, LLVM 18/22, etc.). On first launch, `AShellBridge.materializeBundledPackages` links them into the container using directory-level symlinks for fast startup and a writable `~/Library/usr` layout.
- Optional toolchain assets: `PeakSwiftToolchain.dylib` (in-process Swift 6.4.2 `swift-frontend` + `ld64.lld`, derived from Appwright's AGPL-3.0 ToolchainKit), `ResourceDir/`, Swift runtime dylibs/static compatibility libraries, `libSwiftInProcPluginServer.dylib`, macro plugins, `ios27-sdk.zip` (iPhoneOS 27.0 SDK with arm64 TBD targets), and `vmlinux`-style command dictionaries/scripts. Place these under `AShellRuntime/root/` before building Developer.
- `vendor/`: `libssh.4.dylib` and `openssl.framework` (OpenSSL 1.1.1w) used only by the Developer SSH/SFTP server.

Developer terminal/package highlights:
```sh
pkg list                       # 81 pre-seeded packages
pkg install <name>             # native a-Shell package scripts (network)
pkg remove <name>
sshd [status|start|stop|restart|port <n>|url]
swift --version                # Swift 6.4.2 on-device compiler
xcodebuild -version | build    # in-process iOS 27 SDK + clang 22 + ld64.lld + ad-hoc signer
xcrun --help                   # full English help in English UI mode
```

## Usage Notes

- **Models**: place GGUF files in `Documents/Models` or download from the in-app library. The iPhone 18 Pro Max process memory limit is about 6.9–7.0 GB; Qwen3.5-9B IQ4_XS is the recommended large model for 12 GB devices.
- **Cloud keys**: entered in the model page and stored in Keychain; never committed or bundled.
- **OpenCode Go**: pick the OpenCode Go provider, paste an `oc_sk_…` Console API key from a workspace with an active [Go subscription](https://opencode.ai/docs/console/go/) (the app posts to `https://opencode.ai/inference/go/openai/v1` and attaches the required `x-opencode-session` header automatically).
- **SSH/SFTP**: Developer edition starts `sshd` on port 2222 (or the next free port); users `mobile`, `root`, `peakllm`; default password `alpine` (change it for your own environment; run only on trusted LANs). SFTP root is the app's `Documents` directory.
- **Workspace escape tiers**: these rely on public iOS sandbox-escape research and are intended only for your own device. Use at your own risk.
- **Launch helpers**: the source retains launch arguments used for automation/testing (e.g. `--selftest`, `--tool-test`, `--workspace-probe`, `--ashell-test`, `--pkg-test`, `--cloud-test`, `--lang en`); they are optional and safe to ignore for normal use.

## Sanitization & Security

This public snapshot has been sanitized:
- Removed all private keys, `.p12`/`.pfx`/keychain files, provisioning profiles, Apple Team IDs, personal bundle identifiers, device UDIDs, local absolute paths, and personal accounts/certificate names from source and scripts.
- `scripts/build_variants.sh`, `build_sign.sh`, `lan_server.sh`, `prepare_ashell_runtime.sh`, and `range_server.py` contain only environment-variable/placeholder configuration.
- The attached release IPAs were built from this sanitized source and had `embedded.mobileprovision`, `_CodeSignature` directories, and Mach-O code signatures stripped. They are **unsigned**; re-sign with your own credentials.
- No cloud API keys, GitHub tokens, or test credentials are included. Never commit `certs/`, `localCertificate*`, `*.mobileprovision`, `*.p12`, or private keys.

## Known Limitations

- Non-jailbroken iOS sandbox: no fork/exec subprocesses, no ptrace/task_for_pid for other processes, no simulator slices, no interactive full-screen terminal programs in SSH/line-mode terminal.
- Developer Swift/C toolchain targets physical `arm64-apple-ios` only; Storyboard/actool/ibtool/Asset Catalog compilers are not embedded. Some Appwright/lld state may require restarting the app after a fatal link error.
- a-Shell 2.4.0 uses POSIX `dash` (bash/zsh are compatibility wrappers); 7-Zip `.7z` codec is not embedded (`zip`/`unrar` work); `pandoc`/`dot` WASM hit an unsupported exception opcode in a-Shell's WasmKit; `f2c` fails on `mkdtemp` in the WASI sandbox; `rar a` writes stored-mode RAR4 only.
- System model (Apple FoundationModels) availability depends on device/region/account eligibility and is not bypassed.
- `.deb` native binaries from Procursus/Havoc cannot execute in the non-jailbroken sandbox.

## Third-Party Components & Licenses

- **llama.cpp** — MIT License (XCFramework built from upstream `b13171`; source: https://github.com/ggml-org/llama.cpp).
- **a-Shell** — see upstream project and license notices; embedded runtime resources come from the a-Shell 2.4.0 IPA.
- **Appwright** — AGPL-3.0; license, notice, and third-party license texts are included under `Licenses/Appwright/`. The Developer IPA embeds Appwright's in-process Swift toolchain code; comply with AGPL-3.0 when redistributing it.
- **Hotd0g / worse_query** — GPL-3.0 upstream PoCs; license texts in `PeakLLM/Exploits/LICENSE-hotd0g` and `LICENSE-worse_query`.
- **BariStore** — MIT License; Python pairing/RSD module under `PeakLLM/Resources/bari_py/` (`BARISTORE_LICENSE.txt`).
- **libssh** (LGPL-2.1) and **OpenSSL 1.1.1w** — used by the Developer SSH/SFTP server; prebuilt binaries under `vendor/` and bundled in the Developer IPA.
- **MetricMeasurement** (CocoaTop-style non-jailbroken process metrics) — see `PeakLLM/SystemMetrics/README.md`.

---

# 中文说明

**PeakLLM** 是一款面向 **iOS 27 / arm64 iPhone** 的完全离线、隐私优先的本地大模型应用与开发者工作区，并针对 **iPhone 18 Pro Max（12GB 统一内存）** 做了专项调优。它集成了基于 `llama.cpp` XCFramework 的 Metal 本地 GGUF 推理引擎（支持 `mtmd` 多模态）、多服务商云端 API 客户端、可调用工具的 Agent 工作区、9 个内置文件查看器；**Developer 版** 还内嵌 a-Shell 2.4.0 运行时、原生 `pkg` 包管理器（81 个预装包）、SSH/SFTP 服务、端侧 Swift 6.4.2 / Clang 22 / iPhoneOS 27.0 SDK 工具链，以及 Xcode 风格的端侧构建与调试能力。

> **Release 下载**
> - `PeakLLM-public.ipa` — Public 版（未签名、已脱敏）
> - `PeakLLM-developer.ipa.part1` + `PeakLLM-developer.ipa.part2` — Developer 版（未签名、已脱敏；因 GitHub 单文件 Release 附件上限 2GB，拆分为两个分卷）
>
> 安装前请合并 Developer IPA：
> ```bash
> cat PeakLLM-developer.ipa.part1 PeakLLM-developer.ipa.part2 > PeakLLM-developer.ipa
> ```
> 也可使用 Release 附件中的辅助脚本：`merge-developer-ipa.sh`（macOS/Linux）与 `merge-developer-ipa.bat`（Windows）。将脚本与两个分卷放在同一目录（或给 `.sh` 传入目录路径），脚本会先校验分卷 SHA-256 再合并。
> 两个 IPA 均**不包含**描述文件、个人证书、私钥或个人代码签名（主程序、vendor 二进制与包元数据均为未签名状态；部分第三方运行时框架可能保留其上游签名）。非越狱设备安装前请使用自己的 Apple ID / 开发证书重签（Xcode、AltStore/SideStore、Sideloadly、Feather 或 iOS App Signer）。

## 核心特性

- **本地推理**：60+ 个已验证可部署的 ModelScope GGUF 模型，按模型家族分类（Qwen、GLM、Gemma、Llama、DeepSeek、Mistral、Phi、MiniCPM、SmolLM、LFM、OLMo、Falcon、TinyLlama 等 13 个家族），支持按能力筛选与家族分组；流式输出、思考块折叠、视觉 `mmproj` 输入、文件问答；GGUF 断点续传、暂停/继续/取消与大小校验；按模型家族自动应用 GGUF 内置 chat template（带家族回退模板）。
- **云端模型**：支持 DeepSeek、OpenAI、Claude、Gemini、Qwen/DashScope、OpenRouter、OpenCode Go、Groq、Mistral、xAI、Together、Fireworks、Cerebras、DeepInfra、Moonshot/Kimi、Z.AI 以及自定义 OpenAI 兼容/Anthropic/Gemini 端点；API Key 仅保存在系统 Keychain 中。云端请求不设固定输出上限。
- **本地采样设置**：温度、Top-P/K、Min-P、重复惩罚；本地最大输出滑块上限为 **10,000,000 tokens**（实际生成长度仍受模型上下文窗口约束）；Agent 工具调用与普通对话共用该输出上限（默认 4096，旧版 1024 默认值自动迁移）。
- **不打断输出的排队插话**：本地/云端回复或 Agent 运行期间再次发送消息不会停止当前输出，而是进入待发送队列，当前轮结束后自动作为新用户消息发送；输入框上方显示排队插话卡片并支持取消。
- **Agent 工作区**：权限感知的文件工具、终端、联网搜索/抓取、子智能体、Skills、长期上下文注入、持久化 TODO、工具调用步骤展示；工具循环不设硬轮数上限，可随时停止。
- **四档权限**：App 只读、App 读写、沙盒逃逸只读、沙盒逃逸完整（基于公开的 Hotd0g / worse_query iOS 沙盒研究，仅限自有设备使用）。
- **内置查看器**：文本、Quick Look、媒体播放器、十六进制编辑器、属性表编辑器（XML/Binary）、图片浏览器、SQLite3 编辑器、WebKit 查看器、ZIP 浏览器。
- **Developer 版**：a-Shell 2.4.0（32 并发 `dash` 池、Python 3.13、Perl、Vim、Clang/LLVM 22 WASM sysroot、FFmpeg、OpenSSH 客户端、curl、Node、Lua 等）、原生 `pkg` 与 81 个预装软件包、SSH/SFTP 服务、端侧 Swift 6.4.2 进程内编译器（`swift-frontend` + `ld64.lld`）、内嵌 iPhoneOS 27.0 SDK、`xcodebuild`/`xcrun`/`codesign`/`ldid`/`zsign` 兼容工具，以及本机配对/回环 VPN/devicectl 风格调试命令。
- **中英双语与外观**：所有界面、终端命令 `help`/usage、PiP 悬浮窗与查看器均支持中英文（跟随系统或 App 语言）；支持自动/白底/黑底外观模式和仅显示发光 `PeakLLM` 字母的启动动画。

## 架构概览

- `PeakLLM/Engine/`：`LlamaEngine` 封装 llama.cpp（Metal + mtmd），含 ChatML 模板、系统模型扩展、UTF-8 流解码。
- `PeakLLM/Services/`：云端协议客户端（OpenAI Responses/Chat Completions、Anthropic Messages、Gemini）、L10n、硬件信息、模型下载、PiP 画中画、配对、Provider 插件。
- `PeakLLM/Workspace/`：工作区权限与文件操作、Agent 循环、内置终端、AShellBridge、PeakSSHServer、端侧 Swift/C 构建链、`xcodebuild` 模拟器、端侧签名器、`peakdebug` 本机调试。
- `PeakLLM/Views/`：对话、模型库、工作区、设置、调试、历史记录、9 个查看器与交付文件卡片。
- `PeakLLM/Exploits/`：Hotd0g / worse_query 集成（上游 GPL-3.0，许可证随源码附带）。
- `PeakLLM/SystemMetrics/`：基于 MetricMeasurement 的非越狱进程/系统指标采样。
- `PeakLLM/Resources/`：CloudModels.json、BariStore 配对 Python 模块、PiP 媒体资源等。
- `scripts/`：运行时准备、双版本构建、局域网/Range 模型服务器。
- `vendor/`：Developer SSH 所需的预编译 libssh / OpenSSL。
- `Frameworks/build-apple/llama.xcframework`：精简后的 iOS arm64 llama.cpp XCFramework。
- `Licenses/Appwright/`：AGPL-3.0 许可与第三方许可文本。

## 从源码构建

### 环境要求
- macOS + **Xcode 27** + **iOS 27.0 SDK**；
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)；
- `zip`、`rsync`、`codesign`（可选签名）；真机测试需要 arm64 iOS 27 设备。
- 部署目标：iOS 27.0，仅 arm64。

### 构建 Public 版
```bash
xcodegen generate
xcodebuild -project PeakLLM.xcodeproj -scheme PeakLLM \
  -configuration Release -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
```
产物：`build/Build/Products/Release-iphoneos/PeakLLM.app`。

### 构建 Developer 版
Developer 版（`PEAKLLM_DEVELOPER=1`）需要在项目上一级目录准备 `AShellRuntime/`，其中包含从 `a-Shell_2.4.0.ipa` 提取的运行时，以及可选的 LLVM wasm sysroot、Swift 6.4.2 端侧工具链资源（`PeakSwiftToolchain.dylib`、`ResourceDir/`、Swift 运行时、宏插件、`ios27-sdk.zip`）与 81 个预装包种子。该目录体积达数 GB 且包含第三方二进制资源，因此**不随源码仓库提交**；Release 中的 Developer IPA 已完整内置这些资源。

基础准备：
```bash
./scripts/prepare_ashell_runtime.sh /path/to/a-Shell_2.4.0.ipa
```
然后一键构建并打包双版本：
```bash
./scripts/build_variants.sh
```
默认输出**未签名、已脱敏**的 IPA：
- `dist/PeakLLM-public.ipa`
- `dist/PeakLLM-developer.ipa`

## 签名与打包

仓库中不包含任何真实签名凭据；`project.yml` 与 `scripts/entitlements*.plist` 使用占位符：
- Team ID：`YOURTEAMID`
- Bundle ID：`com.peakllm.app`（请替换为你自己的标识符）
- App Groups：`group.com.peakllm.app.01` … `.05`

使用自己的证书签名时，修改 `project.yml` 与 `scripts/entitlements.plist` 中的占位符，并设置环境变量：

```bash
export SIGN_IDENTITY="Apple Development: Your Name (XXXXXXXXXX)"
export SIGN_KEYCHAIN="/path/to/signing.keychain-db"
export PROVISIONING_PROFILE="/path/to/your.mobileprovision"
export SIGN_ENTITLEMENTS="$PWD/scripts/entitlements.plist"
# 可选：安装并启动到真机
export DEVICE="<your-device-udid>"
export BUNDLE_ID="com.yourcompany.peakllm"
./scripts/build_variants.sh
```

仅签名 Public 版可使用 `./scripts/build_sign.sh`（同样通过上述环境变量配置）。未提供签名变量时脚本会移除 `embedded.mobileprovision`、`_CodeSignature` 与所有 Mach-O 签名，生成可用于自行重签的未签名 IPA。

## Developer 运行时与终端说明

- 首次启动通过 `AShellBridge.materializeBundledPackages` 把 81 个预装包接入容器：大体积只读目录使用目录级符号链接（避免首次启动创建上万个叶子链接），`~/Library/usr` 保持可写目录布局，并将 `lib/clang/22` 动态指向当前安装 App 内的 LLVM 22 sysroot。
- `clang` 的 WASM 编译支持 `wasm32-wasip1` 离线编译与运行；`wasm32-unknown-wasip1` 等资源目录已补齐 `libclang_rt.builtins.a`。
- Developer SSH/SFTP 服务默认端口 `2222`（占用自动顺延），用户 `mobile` / `root` / `peakllm`，默认密码 `alpine`；SFTP 根目录为 App `Documents`。请在可信局域网使用并自行评估默认密码风险。
- 内置终端与 SSH 共享 a-Shell 运行时读写锁；普通命令并发、`cd`/SSH 独占，输出采用 `poll` 非阻塞读取。
- **全屏交互式终端**：工作区终端卡片置顶放大并实时流式显示输出；全屏终端为连续会话窗口（直接键入、内联提示符与光标、退格/光标移动/↑↓ 历史/Tab/Esc、硬件键盘方向键与 Ctrl+C），新增 **⌃C 中断** 与 **强制终止当前进程** 按钮（卡片与全屏终端均可操作）。
- 终端、SSH 与 Agent `terminal` 工具默认不设置 timeout；提供 `timeout [选项] <秒数> <命令> [参数...]` 命令（支持小数与 `s/m/h/d` 后缀，秒数不设上限，`0` 表示不超时）；`terminal` 工具的 `timeout` 参数按模型输入原样设置，不再限制为 5–300 秒；仅显式指定时才终止命令。
- 终端命令 `help`、`--help`、usage 与错误提示在英文界面下提供完整英文版本（中文界面下显示中文）；覆盖 `help`、`bash/zsh`、`pkg`、`sshd`、`swift/swiftc`、`xcodebuild/xcrun/xcode-select`、`codesign/ldid/zsign`、`peakdebug`、`adb`、`ipsw`、`plistutil`、`r2/rabin2`、文件与逆向命令等。
- 新增原生 `env` / `printenv` 命令（终端与 SSH 均可用）：`env` 输出环境变量与 `PEAKLLM_BIN_DIRS` 等命令目录变量，`env --dirs` 列出全部命令目录与条目数；文件管理器新增只读「App 本体」与「命令快捷」跳转；启动时在数据工作区自动建立 `Workspace/AppBundle/{bin,Library/bin,PkgSeed/Documents/bin,npm/bin,node_modules/.bin}` 指向当前 App 本体的快捷链接（App 更新后自动刷新）并生成 `README.txt` 说明，Agent 系统提示同步注入命令目录摘要。
- 端侧 Swift 6.4.2 工具链、签名工具（`codesign`/`ldid`/`zsign`）、`xcodebuild` 端侧构建链与 `peakdebug` 调试命令的完整说明见源码各模块注释与 `--help` 输出。

## 使用说明与启动参数

- **本地模型**：放入 `Documents/Models` 或通过模型库下载；内置 60+ 个 GGUF 模型（含 GLM-4-9B-0414、GLM-Z1-9B、GLM-4.6V Flash、Gemma 4 E2B/E4B/12B、Qwen3.5 2B/4B/9B、MiniCPM4.1-8B、MiniCPM-V 4.7 1B、LFM2.5、SmolLM、OLMo 2、Falcon3 等），按模型家族分类展示。iPhone 18 Pro Max 进程内存上限约 6.9–7.0GB，12GB 设备推荐最大使用 Qwen3.5-9B / GLM-4-9B IQ4_XS。
- **云端 API**：在模型页填写服务商 API Key（保存在 Keychain），不会写入源码或随安装包分发。
- **OpenCode Go 订阅**：服务商选择 OpenCode Go，填入已开通 [Go 订阅](https://opencode.ai/docs/console/go/) 工作区的 `oc_sk_…` Console API Key；请求发往 `https://opencode.ai/inference/go/openai/v1`，`x-opencode-session` 请求头由 App 自动附带。
- **外观与语言**：设置中可切换自动/白底/黑底；语言跟随系统或 App 语言设置。可使用 `--lang en` 启动参数在中文系统上强制英文界面（调试/测试用）。
- **启动参数**：保留若干自动化/自测入口（`--selftest`、`--tool-test`、`--workspace-probe`、`--ashell-test`、`--pkg-test`、`--cloud-test`、`--pip-pair-test` 等），普通使用无需关心。
- **沙盒逃逸档位**：基于公开 PoC，仅可在你自己的设备上使用；可读取/修改其他 App 数据并真实落盘，请谨慎操作。

## 脱敏与安全说明

- 源码与脚本已移除所有私钥、证书、钥匙串、描述文件、Apple Team ID、个人 Bundle ID、设备 UDID、个人绝对路径与账号信息；`project.yml`、`scripts/entitlements*.plist` 仅保留 `YOURTEAMID` / `com.peakllm.app` 等占位符。
- 构建脚本只使用环境变量/占位符，不包含任何签名凭据或令牌。
- Release 中的两个 IPA 由脱敏源码构建，并移除了 `embedded.mobileprovision`、`_CodeSignature` 目录与所有 Mach-O 代码签名；不含 API Key、GitHub Token、测试令牌，也不包含 `localCertificate*` 等本地证书文件。
- 请勿向仓库提交 `certs/`、`*.mobileprovision`、`*.p12`、`*.pfx`、`*.key`、钥匙串或 `localCertificate*`；`.gitignore` 已包含这些规则。

## 已知限制

- 非越狱沙盒限制：不能 fork/exec 子进程、不能 ptrace/task_for_pid 其他进程、不支持模拟器切片，SSH/行式终端不支持交互式全屏程序（如 vim 编辑、top）。
- 端侧 Swift/C 工具链仅支持物理设备 `arm64-apple-ios`；未内置 Storyboard/actool/ibtool/Asset Catalog 编译器；lld 遇到致命错误后可能需要重启 App 才能再次链接。
- a-Shell 2.4.0 仅内置 POSIX `dash`（bash/zsh 为兼容层）；未内置 7-Zip `.7z` 编解码（`.zip`/`.rar` 可用）；`pandoc`/`dot` 的 WASM 使用当前 WasmKit 不支持的异常操作码；`f2c` 在 WASI 沙盒中 `mkdtemp` 失败；`rar a` 仅生成未压缩（stored）RAR4 归档。
- Apple 系统模型（FoundationModels）取决于设备/地区/账号资格，App 不会绕过系统限制。
- 非越狱沙盒无法直接执行外部 Procursus/Havoc `.deb` 原生二进制。

## 第三方组件与许可

- **llama.cpp** — MIT License（由上游 `b13171` 构建的 XCFramework；源码：https://github.com/ggml-org/llama.cpp）。
- **a-Shell** — 见上游项目及许可说明；Developer 运行时资源来自 a-Shell 2.4.0 IPA。
- **Appwright** — AGPL-3.0；许可、NOTICE 与第三方许可文本位于 `Licenses/Appwright/`。Developer IPA 内嵌了 Appwright 的进程内 Swift 工具链代码，再分发时请遵守 AGPL-3.0 并履行对应源码提供义务。
- **Hotd0g / worse_query** — 上游 GPL-3.0 PoC；许可文本见 `PeakLLM/Exploits/LICENSE-hotd0g` 与 `LICENSE-worse_query`。
- **BariStore** — MIT License；配对/RSD Python 模块位于 `PeakLLM/Resources/bari_py/`（`BARISTORE_LICENSE.txt`）。
- **libssh**（LGPL-2.1）与 **OpenSSL 1.1.1w** — 仅用于 Developer SSH/SFTP 服务，预编译二进制位于 `vendor/` 并内嵌于 Developer IPA。
- **MetricMeasurement**（CocoaTop 风格非越狱进程监控）— 见 `PeakLLM/SystemMetrics/README.md`。

---

**Legal / ethical notice:** Sandbox-escape features are provided for security research on devices you own. Respect local laws and do not use them to access data without authorization. Third-party components remain under their respective licenses.
