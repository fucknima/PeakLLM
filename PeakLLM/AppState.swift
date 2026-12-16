import Foundation
import SwiftUI
import UIKit
import PDFKit
import Observation

enum EnginePhase: Equatable {
    case idle
    case loading(modelID: String, progress: Double)
    case ready
    case failed(String)
}

struct PendingInterjection {
    let text: String
    let imageJPEG: Data?
    let imageName: String?
    let fileText: String?
    let fileName: String?
}

@MainActor
@Observable
final class AppState {
    var settings = AppSettings()
    var cloud = CloudSettings.load()
    var messages: [ChatMessage] = []
    var models: [LocalModel] = ModelCatalog.all
    var installedIDs: Set<String> = []

    var phase: EnginePhase = .idle
    var loadedModelID: String?
    var modelInfo: LlamaModelInfo?
    var isGenerating = false {
        didSet { if oldValue != isGenerating { syncBackgroundPiP() } }
    }
    var selectedTab: Int = 0
    var errorMessage: String?
    var banner: String?

    var systemAvailable = false
    var systemAvailability = "检测中"
    var showDiagnostics = false

    let workspace = WorkspaceManager()
    let skills = SkillStore()
    let terminalSession: TerminalSession
    let agentProfiles = AgentStore()
    let providerPlugins = ProviderPluginStore()
    let workspaceAgent = WorkspaceAgent()
    let chatAgent = WorkspaceAgent()
    var chatAgentMode = true
    var injectedContext: String = UserDefaults.standard.string(forKey: "peakllm.context.injection.v1") ?? ""
    private var chatAgentAnswerConsumed = true
    private var chatAgentConversationID: UUID?
    private var chatAgentLiveMessageID: UUID?
    private var chatAgentRunID: UUID?
    var webSearching = false {
        didSet { if oldValue != webSearching { syncBackgroundPiP() } }
    }
    private var webContext = ""

    var conversations: [Conversation] = []
    var currentConversationID = UUID()
    var currentTitle = "新对话"
    var showHistory = false
    /// 内置查看器弹窗请求（文件管理器 / 模型 viewer 工具 / 交付文件卡片共用）。
    var viewerRequest: ViewerRequest?
    private var currentConversationCreatedAt = Date()
    private let currentConversationKey = "peakllm.currentConversation.v1"

    /// 排队等待当前轮输出结束后自动发送的插话。
    private(set) var pendingInterjections: [PendingInterjection] = []
    var pendingInterjectionText: String? { pendingInterjections.first?.text }
    var pendingInterjectionCount: Int { pendingInterjections.count }

    private let engine = LlamaEngine()
    private let systemEngine = SystemModelEngine()
    private let cloudEngine = CloudEngine()
    private var systemTask: Task<Void, Never>?
    private var streamRaw = ""
    private var streamSplitDone = false
    private var streamStarted = Date()
    private var systemSessionDirty = true
    private var generationToken = UUID()

    private let settingsKey = "peakllm.settings.v1"
    private let messagesKey = "peakllm.messages.v1"
    private let loadingFlagKey = "peakllm.loadingFlag"

    init() {
        terminalSession = TerminalSession(workspace: workspace, skills: skills)
        ModelStore.prepare()
        loadSettings()
        if !cloud.effectiveAPIKey.isEmpty {
            EngineLog.shared.add("CLOUD Keychain loaded key length=\(cloud.effectiveAPIKey.count) provider=\(cloud.provider.rawValue) model=\(cloud.effectiveModelID)")
        }
        if cloud.enabled { settings.useSystemModel = false }
        refreshModels()
        loadConversationState()
        systemAvailable = systemEngine.isAvailable
        systemAvailability = systemEngine.availabilityText
        if let crashedLoad = UserDefaults.standard.string(forKey: loadingFlagKey) {
            UserDefaults.standard.removeObject(forKey: loadingFlagKey)
            let name = ModelCatalog.model(id: crashedLoad)?.shortName ?? crashedLoad
            banner = "上次加载 \(name) 被系统中断，可能内存不足；试试 Q3_K_M 或 4K 上下文"
        }
        if settings.selectedModelID == nil {
            settings.selectedModelID = ModelCatalog.recommendedID
        }
        if messages.contains(where: { $0.isStreaming }) {
            for index in messages.indices { messages[index].isStreaming = false }
        }
        if settings.useSystemModel {
            systemEngine.reset(systemPrompt: effectiveSystemPromptWithContext)
            systemSessionDirty = false
            if !systemEngine.isAvailable {
                settings.useSystemModel = false
                systemAvailable = false
                systemAvailability = systemEngine.availabilityText
            }
        }
        loadModelDownloaderNotifications()
        EngineLog.shared.add("PeakLLM 启动 · \(Hardware.deviceIdentifier) · iOS \(Hardware.osVersion) · 物理内存 \(Hardware.formatGB(Hardware.physicalGB)) · 可用 \(Hardware.formatGB(Hardware.availableGB()))")

        let options = LaunchOptions()
        if let tab = options.tab { selectedTab = tab }
        if options.promptAuto {
            settings.systemPromptMode = SystemPromptMode.auto.rawValue
            saveSettings()
        }
        if options.cloudOff {
            cloud.enabled = false
        }
        if options.clearContext {
            setInjectedContext("")
        }
        #if PEAKLLM_DEVELOPER
        // 首屏显示后再在后台预热 a-Shell 运行时并启动 SSH，避免 dlopen 大框架阻塞主线程与启动动画。
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            DispatchQueue.global(qos: .utility).async {
                _ = AShellBridge.shared.isAvailable
                let ok = PeakSSHServerStart()
                let url = PeakSSHServerURL()
                let err = PeakSSHServerLastError() ?? ""
                DispatchQueue.main.async {
                    EngineLog.shared.add("SSHD \(ok ? "started" : "failed") · \(url)\(ok ? "" : " · \(err)")")
                }
            }
        }
        #endif
        if options.pkgTest {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self else { return }
                let db = (self.workspace.appWorkspacePath as NSString).appendingPathComponent("pkg-test.sqlite")
                try? self.workspace.remove(db)
                let commands = [
                    "pkg list",
                    "pkg install sqlite",
                    "pkg show sqlite",
                    "apt update",
                    "dpkg -l sqlite",
                    "sqlite3 \(db) CREATE TABLE t(a TEXT, b INT)",
                    "sqlite3 \(db) INSERT INTO t VALUES('hello', 42)",
                    "sqlite3 \(db) SELECT * FROM t",
                    "mount",
                    "neofetch",
                    "nmap -p 80,443 1.1.1.1",
                    "nc 1.1.1.1 443",
                    "speedtest-cli",
                    "git --version",
                    "ashell"
                ]
                for command in commands {
                    let out = await self.terminalSession.run(command)
                    EngineLog.shared.add("PKGTEST $ \(command)\n\(String(out.prefix(900)))")
                    NSLog("PKGTEST $ %@\n%@", command, String(out.prefix(900)))
                }
                try? self.workspace.remove(db)
            }
        }
        if options.ashellTest {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard let self else { return }
                let fm = FileManager.default
                let base = self.workspace.appWorkspacePath
                let dir = (base as NSString).appendingPathComponent("ashell-selftest")
                try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
                let logPath = (dir as NSString).appendingPathComponent("result.log")
                fm.createFile(atPath: logPath, contents: Data())
                func log(_ text: String) {
                    if let handle = FileHandle(forWritingAtPath: logPath) {
                        handle.seekToEndOfFile()
                        handle.write(Data(text.utf8))
                        handle.closeFile()
                    }
                }
                log("PeakLLM a-Shell self-test\nbase=\(base)\ndir=\(dir)\n")
                try? "hello wasm\n".write(toFile: (dir as NSString).appendingPathComponent("hello.txt"), atomically: true, encoding: .utf8)
                let cSource = #"""
                #include <stdio.h>
                int main(void) { printf("CLANG_WASM_OK\n"); return 0; }
                """#
                try? cSource.write(toFile: (dir as NSString).appendingPathComponent("hello.c"), atomically: true, encoding: .utf8)
                let original = self.terminalSession.cwd
                let commands: [String] = [
                    "ashell",
                    "cd \(dir)",
                    "pwd",
                    "sh -c 'echo SH_OK; echo hello | tr a-z A-Z'",
                    "dash -c 'echo DASH_OK'",
                    "bash --version",
                    "zsh -c 'echo ZSH_COMPAT_OK'",
                    "python3 --version",
                    "python3 -c 'import sys, zipfile; print(\"PY_OK\", sys.version_info[:3])'",
                    "python3 -m pip --version",
                    "pip3 --version",
                    "perl -e 'print \"PERL_OK\\n\"'",
                    "vim --version | head -3",
                    "clang --version | head -2",
                    "clang hello.c -o hello.wasm",
                    "ls -l hello.c hello.wasm",
                    "wasmkit hello.wasm",
                    "./hello.wasm",
                    "ffmpeg -version | head -2",
                    "ffprobe -version | head -1",
                    "curl --version | head -2",
                    "ssh -V",
                    "git --version",
                    "gix --version",
                    "lg2 --version",
                    "gawk 'BEGIN{print \"GAWK_OK\", 6*7}'",
                    "awk 'BEGIN{print \"AWK_OK\"}'",
                    "gzip --version",
                    "tar --version",
                    "make --version | head -1",
                    "node --version",
                    "lua -v",
                    "jq --version",
                    "zip -r test.zip hello.txt",
                    "unzip -l test.zip",
                    "7z l test.zip",
                    "unzip -o test.zip -d out",
                    "ls out",
                    "rar --version",
                    "sshd -V",
                    "nginx -v",
                    "sqlite3 test.sqlite 'CREATE TABLE t(a); INSERT INTO t VALUES(7); SELECT a FROM t;'",
                    "echo rar_payload_1 > rar-a.txt",
                    "echo rar_payload_2 > rar-b.txt",
                    "rar a test.rar rar-a.txt rar-b.txt",
                    "rar l test.rar",
                    "rar t test.rar",
                    "sshd status",
                    "which clang",
                    "which gawk",
                    "which pkg",
                    "uname -a; echo \"---\"; which python3",
                    "ls -la hello.c hello.wasm",
                    "touch f1.txt",
                    "chmod 600 f1.txt",
                    "chmod u+x hello.c",
                    "chown mobile:mobile f1.txt",
                    "chgrp mobile f1.txt",
                    "chflags hidden f1.txt",
                    "chflags nohidden f1.txt",
                    "mkdir -p testdir/a/b",
                    "echo nested > testdir/a/b/c.txt",
                    "cp -R testdir testdir2",
                    "mv testdir2 testdir3",
                    "rm -rf testdir3 testdir",
                    "truncate -s 5 f1.txt",
                    "install -m 600 hello.txt installed.txt",
                    "ln -s hello.txt link.txt",
                    "readlink link.txt",
                    "umask",
                    "xattr -w user.test hello f1.txt",
                    "xattr f1.txt",
                    "xattr -p user.test f1.txt",
                    "xattr -d user.test f1.txt",
                    "mktemp",
                    "mktemp -d",
                    "which unknown_xyz",
                    "pkg list",
                    "ashell"
                ]
                for command in commands {
                    let out = await self.terminalSession.run(command)
                    let entry = "ASHELLTEST $ \(command)\n\(String(out.prefix(1800)))\n---\n"
                    EngineLog.shared.add(entry)
                    log(entry)
                }
                _ = await self.terminalSession.run("cd \(original)")
                log("ASHELLTEST_DONE\n")
                EngineLog.shared.add("ASHELLTEST_DONE")
            }
        }
        if options.interjectTest {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                guard let self else { return }
                EngineLog.shared.add("INTERJECT start busy=\(self.chatBusy) messages=\(self.messages.count)")
                _ = self.send("请写一段 600 字左右的科幻短篇，必须以 SLOW_START 开头。")
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                EngineLog.shared.add("INTERJECT injecting busy=\(self.chatBusy) messages=\(self.messages.count)")
                _ = self.interject("现在立刻停止长文，只回复 INTERJECT_OK。")
                try? await Task.sleep(nanoseconds: 300_000_000)
                EngineLog.shared.add("INTERJECT done busy=\(self.chatBusy) messages=\(self.messages.count) last=\(self.messages.last?.content.prefix(80) ?? "nil")")
            }
        }
        if options.showDiagnostics {
            selectedTab = 3
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 700_000_000)
                self?.showDiagnostics = true
            }
        }
        if options.showHistory {
            selectedTab = 0
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 700_000_000)
                self?.showHistory = true
            }
        }
        if let openTitle = options.openTitle {
            let conversation = conversations.first(where: { $0.title.localizedCaseInsensitiveContains(openTitle) })
                ?? conversations.first(where: { $0.preview.localizedCaseInsensitiveContains(openTitle) })
            if let conversation {
                openConversation(conversation)
            }
        }
        if let downloadID = options.downloadID, let model = ModelCatalog.model(id: downloadID) {
            if let customURL = options.downloadURL {
                DownloadOverrides.urls[model.id] = customURL
                ModelDownloader.shared.cancel(model)
                EngineLog.shared.add("SELFTEST 使用局域网 URL：\(customURL)")
            }
            EngineLog.shared.add("SELFTEST 启动下载 \(model.filename)")
            if options.foregroundDownload {
                startForegroundDownload(model)
            } else {
                startDownload(model)
            }
        }
        if options.selftest {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                self?.runSelfTest(options)
            }
        }

        workspaceAgent.allowDelete = settings.agentAllowDelete
        workspaceAgent.terminal = terminalSession
        workspaceAgent.contextInjector = { [weak self] text in self?.appendInjectedContext(text) }
        workspaceAgent.injectedContext = injectedContext
        workspaceAgent.onStateChange = { [weak self] running in
            guard let self else { return }
            UIApplication.shared.isIdleTimerDisabled = running || self.isGenerating
            self.syncBackgroundPiP()
            if !running {
                EngineLog.shared.add("AGENT done steps=\(self.workspaceAgent.steps.count) answer=\(String(self.workspaceAgent.answer.prefix(300)))")
                self.flushPendingInterjectionIfIdle()
            }
        }
        let resolveProfile: (String) -> AgentProfile? = { [weak self] name in
            guard let self else { return nil }
            let needle = name.lowercased()
            return self.agentProfiles.profiles.first {
                $0.name.lowercased() == needle
                    || $0.id.lowercased() == needle
                    || $0.name.lowercased().contains(needle)
            }
        }
        workspaceAgent.profileResolver = resolveProfile
        workspaceAgent.onOpenViewer = { [weak self] request in
            self?.viewerRequest = request
        }
        workspaceAgent.attach(
            workspace: workspace,
            skills: skills,
            webEnabled: { [weak self] in self?.settings.webAccessEnabled ?? false },
            generator: { [weak self] system, messages, maxTokens, tools in
                guard let self else { throw LlamaError.notLoaded }
                return try await self.generateForAgent(system: system, messages: messages, maxTokens: maxTokens, tools: tools)
            }
        )

        chatAgent.profileResolver = resolveProfile
        chatAgent.onOpenViewer = { [weak self] request in
            self?.viewerRequest = request
        }
        chatAgent.allowDelete = settings.agentAllowDelete
        chatAgent.terminal = terminalSession
        chatAgent.contextInjector = { [weak self] text in self?.appendInjectedContext(text) }
        chatAgent.injectedContext = injectedContext
        chatAgent.attach(
            workspace: workspace,
            skills: skills,
            webEnabled: { [weak self] in self?.settings.webAccessEnabled ?? false },
            generator: { [weak self] system, messages, maxTokens, tools in
                guard let self else { throw LlamaError.notLoaded }
                return try await self.generateForAgent(system: system, messages: messages, maxTokens: maxTokens, tools: tools)
            }
        )
        chatAgent.onStep = { [weak self] step in
            self?.appendChatAgentStep(step)
        }
        chatAgent.onReasoning = { [weak self] piece in
            guard let self,
                  let liveID = self.chatAgentLiveMessageID,
                  let index = self.messages.firstIndex(where: { $0.id == liveID }) else { return }
            if !self.messages[index].reasoning.isEmpty { self.messages[index].reasoning += "\n\n" }
            self.messages[index].reasoning += piece
        }
        chatAgent.onStateChange = { [weak self] running in
            guard let self else { return }
            UIApplication.shared.isIdleTimerDisabled = running || self.isGenerating || self.workspaceAgent.running
            self.syncBackgroundPiP()
        }
        chatAgent.onRunFinished = { [weak self] runID in
            self?.finishChatAgentRun(runID)
        }

        if let raw = options.workspaceTier, let tier = WorkspaceTier(rawValue: raw) {
            workspace.setTier(tier)
        }
        if let path = options.workspacePathTest {
            workspace.configureForNewChat(url: URL(fileURLWithPath: path))
            terminalSession.syncWorkingDirectory()
            EngineLog.shared.add("WORKSPACE TEST path=\(path) tier=\(workspace.tier.title) root=\(workspace.selectedRoot?.path ?? "nil") terminal=\(terminalSession.cwd) roots=\(workspace.roots.map(\.name))")
            workspace.configureForNewChat(url: nil)
            terminalSession.syncWorkingDirectory()
            EngineLog.shared.add("WORKSPACE TEST reset root=\(workspace.selectedRoot?.path ?? "nil") terminal=\(terminalSession.cwd)")
        }
        if let code = options.pipPairTestCode {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard let self else { return }
                EngineLog.shared.add("PIP PAIR TEST code=\(code)")
                self.settings.backgroundPiPEnabled = true
                PeakPiPController.shared.startForPairing(detail: "本机配对中 · 请前往 设置 › 开发者模式")
                PeakPiPController.shared.updatePairingCode(code, state: "code")
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                PeakPiPController.shared.stop()
                self.settings.backgroundPiPEnabled = false
                EngineLog.shared.add("PIP PAIR TEST stop")
            }
        }
        if let pipSeconds = options.pipTestSeconds {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard let self else { return }
                EngineLog.shared.add("PIP TEST start seconds=\(pipSeconds)")
                PeakPiPController.shared.startOrUpdate(detail: "PiP 测试 · 模型运行中")
                try? await Task.sleep(nanoseconds: UInt64(pipSeconds) * 1_000_000_000)
                PeakPiPController.shared.stop()
                EngineLog.shared.add("PIP TEST stop")
            }
        }
        if let viewerPath = options.viewerTest {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                guard let self else { return }
                let showPicker = options.viewerKind?.lowercased() == "picker"
                let ok = self.openViewerForPath(viewerPath,
                                                preferred: BuiltInViewer.from(options.viewerKind),
                                                showPicker: showPicker)
                EngineLog.shared.add("VIEWER TEST path=\(viewerPath) kind=\(options.viewerKind ?? "auto") -> \(ok)")
            }
        }
        if options.workspaceProbe {
            selectedTab = 2
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 900_000_000)
                self?.runWorkspaceProbe()
            }
        }
        if options.toolTest {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 900_000_000)
                guard let self else { return }
                self.workspace.setTier(.appReadWrite)
                let report = await self.workspaceAgent.runToolSelfTest()
                EngineLog.shared.add("TOOLTEST\n\(report)")
                NSLog("TOOLTEST\n%@", report)
                self.banner = "TOOLTEST done"
            }
        }
        if let query = options.webTest {
            Task { @MainActor [weak self] in
                let context = await WebTools.context(for: query)
                EngineLog.shared.add("WEBTEST \(query) → \(context.count) 字")
                EngineLog.shared.add("WEBTEST 预览：\(String(context.prefix(900)))")
                self?.banner = "联网测试完成"
            }
        }
        if let task = options.agentTest {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                guard let self else { return }
                if let id = options.modelID,
                   let model = self.models.first(where: { $0.id == id }),
                   ModelStore.isInstalled(model) {
                    self.settings.selectedModelID = id
                } else if let installed = self.models.first(where: { ModelStore.isInstalled($0) && $0.paramsB < 8 }) {
                    self.settings.selectedModelID = installed.id
                }
                self.workspace.setTier(.appReadWrite)
                self.workspaceAgent.task = task
                self.startWorkspaceAgent()
            }
        }
        if let task = options.chatTest {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                guard let self else { return }
                self.chatAgentMode = false
                self.send(task)
            }
        }
        if let task = options.chatAgentTest {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                guard let self else { return }
                if let id = options.modelID,
                   let model = self.models.first(where: { $0.id == id }),
                   ModelStore.isInstalled(model) {
                    self.settings.selectedModelID = id
                    self.refreshModels()
                }
                self.workspace.setTier(.appReadWrite)
                self.chatAgentMode = true
                self.send(task)
            }
        }
        if options.cloudReset {
            cloud = CloudSettings()
            cloud.save()
        }
        if let provider = options.cloudProvider,
           let parsed = CloudProvider(rawValue: provider) {
            cloud.provider = parsed
        }
        if let proto = options.cloudProtocol,
           let parsed = CloudAPIProtocol(rawValue: proto) {
            cloud.apiProtocol = parsed
        }
        if let key = options.cloudKey { cloud.apiKey = key }
        if let base = options.cloudBase { cloud.baseURL = base }
        if let model = options.cloudModel { cloud.modelID = model }
        if let reasoning = options.cloudReasoning,
           let level = CloudReasoningLevel(rawValue: reasoning) {
            cloud.reasoningLevel = level
        }
        if let tier = options.cloudTier {
            cloud.serviceTier = tier
        }
        if options.cloudProvider != nil || options.cloudKey != nil {
            cloud.enabled = true
            settings.useSystemModel = false
        }
        cloud.normalizeModelID()
        cloud.normalizeReasoningLevel()
        if options.cloudTest {
            cloud.enabled = true
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                self?.testCloudConnection()
            }
        }
        if options.cloudProbe {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                self?.refreshCloudModels()
            }
        }
        if let name = options.agentName {
            let profile = agentProfiles.profiles.first {
                $0.name.localizedCaseInsensitiveContains(name) ||
                $0.id.localizedCaseInsensitiveContains(name)
            }
            if let profile { selectAgent(profile) }
        }
        if let appendModel = options.appendModel,
           let appendFile = options.appendFile,
           let model = ModelCatalog.model(id: appendModel) {
            do {
                let size = try ModelStore.appendChunk(model, chunkPath: appendFile)
                settings.selectedModelID = model.id
                refreshModels()
                saveSettings()
                banner = "已恢复 \(model.shortName) · \(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))"
                EngineLog.shared.add("APPEND \(model.filename) → \(size) bytes")
            } catch {
                errorMessage = "恢复模型失败：\(error.localizedDescription)"
                EngineLog.shared.add("APPEND FAIL：\(error.localizedDescription)")
            }
        }
        if let resumeModel = options.resumeModel,
           let resumeURL = options.resumeURL,
           let model = ModelCatalog.model(id: resumeModel),
           let url = URL(string: resumeURL) {
            selectedTab = 1
            banner = "正在续传 \(model.shortName) 的剩余分片…"
            ResumeDownloader.shared.resume(model: model, url: url, progress: { [weak self] received, total in
                DispatchQueue.main.async {
                    self?.banner = "续传 \(ByteCountFormatter.string(fromByteCount: received, countStyle: .file)) / \(ByteCountFormatter.string(fromByteCount: total, countStyle: .file))"
                }
            }) { [weak self] result in
                DispatchQueue.main.async {
                    guard let self else { return }
                    switch result {
                    case .success(let size):
                        self.settings.selectedModelID = model.id
                        self.refreshModels()
                        self.saveSettings()
                        self.banner = "续传完成 \(model.shortName) · \(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))"
                        EngineLog.shared.add("RESUME \(model.filename) → \(size) bytes")
                    case .failure(let error):
                        self.errorMessage = "续传失败：\(error.localizedDescription)"
                        EngineLog.shared.add("RESUME FAIL：\(error.localizedDescription)")
                    }
                }
            }
        }
        terminalSession.webEnabled = { [weak self] in self?.settings.webAccessEnabled ?? false }
    }

    private struct LaunchOptions {
        var selftest = false
        var tab: Int?
        var prompt = "用一句话介绍你自己，并说明你运行在什么设备上。"
        var modelID: String?
        var maxTokens = 96
        var downloadID: String?
        var contextSize: Int?
        var kvType: String?
        var flashAttention: Bool?
        var showDiagnostics = false
        var imagePath: String?
        var filePath: String?
        var showHistory = false
        var openTitle: String?
        var downloadURL: String?
        var foregroundDownload = false
        var workspaceProbe = false
        var toolTest = false
        var promptAuto = false
        var cloudOff = false
        var interjectTest = false
        var clearContext = false
        var pkgTest = false
        var ashellTest = false
        var workspaceTier: Int?
        var workspacePathTest: String?
        var viewerTest: String?
        var viewerKind: String?
        var pipTestSeconds: Int?
        var pipPairTestCode: String?
        var webTest: String?
        var agentTest: String?
        var chatAgentTest: String?
        var chatTest: String?
        var agentName: String?
        var appendModel: String?
        var appendFile: String?
        var resumeModel: String?
        var resumeURL: String?
        var cloudProvider: String?
        var cloudProtocol: String?
        var cloudKey: String?
        var cloudBase: String?
        var cloudModel: String?
        var cloudReasoning: String?
        var cloudTier: String?
        var cloudTest = false
        var cloudProbe = false
        var cloudReset = false

        init() {
            let args = ProcessInfo.processInfo.arguments
            var index = 1
            while index < args.count {
                let arg = args[index]
                switch arg {
                case "--selftest":
                    selftest = true
                case "--tab":
                    if index + 1 < args.count { tab = Int(args[index + 1]); index += 1 }
                case "--prompt":
                    if index + 1 < args.count { prompt = args[index + 1]; index += 1 }
                case "--model":
                    if index + 1 < args.count { modelID = args[index + 1]; index += 1 }
                case "--download":
                    if index + 1 < args.count { downloadID = args[index + 1]; index += 1 }
                case "--ctx":
                    if index + 1 < args.count { contextSize = Int(args[index + 1]); index += 1 }
                case "--kv":
                    if index + 1 < args.count { kvType = args[index + 1]; index += 1 }
                case "--fa":
                    if index + 1 < args.count { flashAttention = args[index + 1] == "1"; index += 1 }
                case "--diag":
                    showDiagnostics = true
                case "--history":
                    showHistory = true
                case "--open":
                    if index + 1 < args.count { openTitle = args[index + 1]; index += 1 }
                case "--download-url":
                    if index + 1 < args.count { downloadURL = args[index + 1]; index += 1 }
                case "--foreground-download":
                    foregroundDownload = true
                case "--workspace-probe":
                    workspaceProbe = true
                case "--tool-test":
                    toolTest = true
                case "--prompt-auto":
                    promptAuto = true
                case "--cloud-off":
                    cloudOff = true
                case "--interject-test":
                    interjectTest = true
                case "--clear-context":
                    clearContext = true
                case "--pkg-test":
                    pkgTest = true
                case "--ashell-test":
                    ashellTest = true
                case "--tier":
                    if index + 1 < args.count { workspaceTier = Int(args[index + 1]); index += 1 }
                case "--workspace-path-test":
                    if index + 1 < args.count { workspacePathTest = args[index + 1]; index += 1 }
                case "--viewer-test":
                    if index + 1 < args.count { viewerTest = args[index + 1]; index += 1 }
                case "--viewer-kind":
                    if index + 1 < args.count { viewerKind = args[index + 1]; index += 1 }
                case "--pip-test":
                    if index + 1 < args.count, let seconds = Int(args[index + 1]) {
                        pipTestSeconds = max(3, min(seconds, 120)); index += 1
                    } else {
                        pipTestSeconds = 15
                    }
                case "--pip-pair-test":
                    if index + 1 < args.count {
                        pipPairTestCode = args[index + 1]; index += 1
                    } else {
                        pipPairTestCode = "123456"
                    }
                case "--web-test":
                    if index + 1 < args.count { webTest = args[index + 1]; index += 1 }
                case "--agent-test":
                    if index + 1 < args.count { agentTest = args[index + 1]; index += 1 }
                case "--chat-agent-test":
                    if index + 1 < args.count { chatAgentTest = args[index + 1]; index += 1 }
                case "--chat-test":
                    if index + 1 < args.count { chatTest = args[index + 1]; index += 1 }
                case "--agent":
                    if index + 1 < args.count { agentName = args[index + 1]; index += 1 }
                case "--append-model":
                    if index + 1 < args.count { appendModel = args[index + 1]; index += 1 }
                case "--append-file":
                    if index + 1 < args.count { appendFile = args[index + 1]; index += 1 }
                case "--resume-model":
                    if index + 1 < args.count { resumeModel = args[index + 1]; index += 1 }
                case "--resume-url":
                    if index + 1 < args.count { resumeURL = args[index + 1]; index += 1 }
                case "--cloud-provider":
                    if index + 1 < args.count { cloudProvider = args[index + 1]; index += 1 }
                case "--cloud-protocol":
                    if index + 1 < args.count { cloudProtocol = args[index + 1]; index += 1 }
                case "--cloud-key":
                    if index + 1 < args.count { cloudKey = args[index + 1]; index += 1 }
                case "--cloud-base":
                    if index + 1 < args.count { cloudBase = args[index + 1]; index += 1 }
                case "--cloud-model":
                    if index + 1 < args.count { cloudModel = args[index + 1]; index += 1 }
                case "--cloud-reasoning":
                    if index + 1 < args.count { cloudReasoning = args[index + 1]; index += 1 }
                case "--cloud-tier":
                    if index + 1 < args.count { cloudTier = args[index + 1]; index += 1 }
                case "--cloud-test":
                    cloudTest = true
                case "--cloud-probe":
                    cloudProbe = true
                case "--cloud-reset":
                    cloudReset = true
                case "--image":
                    if index + 1 < args.count { imagePath = args[index + 1]; index += 1 }
                case "--file":
                    if index + 1 < args.count { filePath = args[index + 1]; index += 1 }
                case "--max-tokens":
                    if index + 1 < args.count { maxTokens = Int(args[index + 1]) ?? maxTokens; index += 1 }
                default:
                    break
                }
                index += 1
            }
        }
    }

    private func runSelfTest(_ options: LaunchOptions) {
        refreshModels()
        if options.openTitle == nil {
            newChat()
        }
        let installed = models.filter { ModelStore.isInstalled($0) }
        let model = options.modelID.flatMap { id in models.first(where: { $0.id == id }) }
            ?? installed.first(where: { $0.id == ModelCatalog.recommendedID })
            ?? installed.first
        guard let model else {
            EngineLog.shared.add("SELFTEST 未找到已安装模型，跳过")
            NSLog("SELFTEST no installed model")
            return
        }
        settings.useSystemModel = false
        settings.maxTokens = options.maxTokens
        settings.thinking = false
        if let ctx = options.contextSize { settings.contextSize = ctx }
        if let kv = options.kvType { settings.kvType = kv }
        if let fa = options.flashAttention { settings.flashAttention = fa }
        settings.selectedModelID = model.id
        EngineLog.shared.add("SELFTEST 开始 · \(model.filename) · ctx=\(settings.contextSize) · kv=\(settings.kvType) · FA=\(settings.flashAttention)")
        NSLog("SELFTEST start model=%@ ctx=%d kv=%@ fa=%d", model.filename, settings.contextSize, settings.kvType, settings.flashAttention ? 1 : 0)
        loadModel(id: model.id, then: { [weak self] in
            guard let self else { return }
            EngineLog.shared.add("SELFTEST 模型加载完成，发送测试提示")
            NSLog("SELFTEST loaded, sending prompt")
            let imageData = options.imagePath.flatMap { Self.readTestFile($0) }
            let fileText = options.filePath.flatMap { Self.readTestText($0) }
            if imageData != nil { EngineLog.shared.add("SELFTEST 附带图片 \(imageData?.count ?? 0) bytes") }
            if fileText != nil { EngineLog.shared.add("SELFTEST 附带文件 \(fileText?.count ?? 0) 字") }
            self.send(options.prompt,
                      imageJPEG: imageData,
                      imageName: options.imagePath.map { ($0 as NSString).lastPathComponent },
                      fileText: fileText,
                      fileName: options.filePath.map { ($0 as NSString).lastPathComponent },
                      allowAgent: false)
        })
    }

    private static func readTestFile(_ path: String) -> Data? {
        let url: URL
        if path.hasPrefix("/") {
            url = URL(fileURLWithPath: path)
        } else {
            url = ModelStore.documentsDirectory.appendingPathComponent(path)
        }
        return try? Data(contentsOf: url)
    }

    private static func readTestText(_ path: String) -> String? {
        let url: URL
        if path.hasPrefix("/") {
            url = URL(fileURLWithPath: path)
        } else {
            url = ModelStore.documentsDirectory.appendingPathComponent(path)
        }
        if url.pathExtension.lowercased() == "pdf" {
            return PDFDocument(url: url)?.string
        }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    private func runWorkspaceProbe() {
        selectedTab = 2
        workspace.setTier(.escapeFull)
        workspace.connectHotd0gIfNeeded()
        workspace.testWorseQuery()
        workspace.prepareRoots()
        EngineLog.shared.add("PROBE tier=\(workspace.tier.title) hotd0g=\(workspace.hotd0gStatus) wq=\(workspace.worseQueryStatus)")
        for root in workspace.roots {
            EngineLog.shared.add("PROBE root \(root.name) [\(root.engine.label)] \(root.path) ro=\(root.readOnly)")
            do {
                let entries = try workspace.list(root.path)
                EngineLog.shared.add("PROBE list \(root.name) → \(entries.count) 项")
            } catch {
                EngineLog.shared.add("PROBE list \(root.name) FAIL：\(error.localizedDescription)")
            }
        }

        let appProbe = (workspace.appWorkspacePath as NSString).appendingPathComponent("probe.txt")
        do {
            try workspace.write(appProbe, data: Data("peakllm workspace probe".utf8))
            let back = try workspace.read(appProbe, maxBytes: 4096)
            try workspace.remove(appProbe)
            EngineLog.shared.add("PROBE app write/read/remove OK：\(String(decoding: back, as: UTF8.self))")
        } catch {
            EngineLog.shared.add("PROBE app write FAIL：\(error.localizedDescription)")
        }

        if let media = workspace.roots.first(where: { $0.path.contains("/Media") && $0.engine == .hotd0g }) {
            let probe = (media.path as NSString).appendingPathComponent("peakllm-probe.txt")
            do {
                try workspace.write(probe, data: Data("hotd0g write probe".utf8))
                let back = try workspace.read(probe, maxBytes: 4096)
                try workspace.remove(probe)
                EngineLog.shared.add("PROBE hotd0g write/read/remove OK：\(String(decoding: back, as: UTF8.self))")
            } catch {
                EngineLog.shared.add("PROBE hotd0g write FAIL：\(error.localizedDescription)")
            }
        }

        banner = "工作区探针完成：\(workspace.roots.count) 个根"
    }

    // MARK: - Derived

    var selectedModel: LocalModel? {
        if let id = settings.selectedModelID {
            if let model = models.first(where: { $0.id == id }) { return model }
            if let model = ModelCatalog.model(id: id) { return model }
        }
        return nil
    }

    var loadedModel: LocalModel? {
        if let id = loadedModelID {
            return models.first(where: { $0.id == id }) ?? ModelCatalog.model(id: id)
        }
        return nil
    }

    /// 自动模式：本地/系统模型用本地预设，云端 API 用云端预设；自定义模式完全使用用户文本。
    var effectiveSystemPrompt: String {
        if settings.resolvedPromptMode == .custom {
            let trimmed = settings.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return settings.systemPrompt }
        }
        return SystemPromptPresets.chat(cloudEnabled: cloud.enabled)
    }

    var effectiveSystemPromptWithContext: String {
        let context = injectedContext.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !context.isEmpty else { return effectiveSystemPrompt }
        return effectiveSystemPrompt + "\n\n[用户注入的上下文]\n" + String(context.prefix(20_000))
    }

    func setInjectedContext(_ text: String) {
        injectedContext = String(text.prefix(40_000))
        UserDefaults.standard.set(injectedContext, forKey: "peakllm.context.injection.v1")
        if settings.useSystemModel {
            systemEngine.reset(systemPrompt: effectiveSystemPromptWithContext)
            systemSessionDirty = false
        }
    }

    func appendInjectedContext(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let existing = injectedContext.trimmingCharacters(in: .whitespacesAndNewlines)
        let combined = existing.isEmpty ? trimmed : existing + "\n\n" + trimmed
        setInjectedContext(combined)
    }

    func clearInjectedContext() {
        setInjectedContext("")
    }

    @discardableResult
    func interject(_ text: String,
                   imageJPEG: Data? = nil,
                   imageName: String? = nil,
                   fileText: String? = nil,
                   fileName: String? = nil) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || imageJPEG != nil || fileText != nil else { return false }
        guard chatBusy else {
            return send(trimmed, imageJPEG: imageJPEG, imageName: imageName,
                        fileText: fileText, fileName: fileName)
        }
        // 不打断当前输出：把插话放入队列，等本轮（生成 / Agent / 联网检索）结束后自动发送。
        pendingInterjections.append(PendingInterjection(text: trimmed,
                                                        imageJPEG: imageJPEG,
                                                        imageName: imageName,
                                                        fileText: fileText,
                                                        fileName: fileName))
        banner = "已排队插话，将在本轮输出完成后发送"
        EngineLog.shared.add("INTERJECT queued count=\(pendingInterjections.count) text=\(String(trimmed.prefix(80)))")
        return true
    }

    func clearPendingInterjections() {
        guard !pendingInterjections.isEmpty else { return }
        pendingInterjections.removeAll()
        EngineLog.shared.add("INTERJECT cleared")
    }

    /// 当前轮输出结束且应用空闲时，把最早排队的插话作为新的用户消息发送。
    func flushPendingInterjectionIfIdle() {
        guard !chatBusy, let next = pendingInterjections.first else { return }
        pendingInterjections.removeFirst()
        let sent = send(next.text,
                        imageJPEG: next.imageJPEG,
                        imageName: next.imageName,
                        fileText: next.fileText,
                        fileName: next.fileName)
        if sent {
            banner = "插话已在本轮结束后发送"
            EngineLog.shared.add("INTERJECT sent after round finished remaining=\(pendingInterjections.count)")
        } else {
            pendingInterjections.insert(next, at: 0)
        }
    }

    var activeModelName: String {
        if cloud.enabled { return cloud.displayName }
        if settings.useSystemModel { return L10n.t("Apple 系统模型") }
        return loadedModel?.shortName ?? selectedModel?.shortName ?? L10n.t("未选择模型")
    }

    var statusLine: String {
        if cloud.enabled {
            if !cloud.isConfigured { return "未配置 API" }
            return "API · \(cloud.provider.title)"
        }
        if settings.useSystemModel {
            return systemAvailable ? L10n.t("ANE · 系统模型") : L10n.t("系统模型不可用")
        }
        switch phase {
        case .idle: return "未加载模型"
        case .loading(_, let progress): return "加载中 \(Int(progress * 100))%"
        case .ready:
            if let info = modelInfo {
                return "\(info.kvType.uppercased()) · \(info.contextSize / 1024)K · \(info.flashAttention ? "FA" : "no FA")"
            }
            return "已加载"
        case .failed: return "加载失败"
        }
    }

    var canSend: Bool {
        guard !isGenerating else { return false }
        guard let lastUser = messages.last(where: { $0.role == .user }) else { return false }
        return !lastUser.content.isEmptyOrWhitespace
    }

    var chatBusy: Bool {
        isGenerating || webSearching || workspaceAgent.running || chatAgent.running
    }

    // MARK: - Model lifecycle

    func refreshModels() {
        models = ModelStore.allLocalModels()
        installedIDs = Set(models.filter { ModelStore.isInstalled($0) }.map(\.id))
        if let selected = settings.selectedModelID,
           !models.contains(where: { $0.id == selected }) {
            settings.selectedModelID = ModelCatalog.recommendedID
        }
    }

    func selectModel(_ model: LocalModel) {
        if isGenerating { stop() }
        if cloud.enabled {
            cloud.enabled = false
            cloud.save()
        }
        settings.selectedModelID = model.id
        saveSettings()
        loadedModelID = nil
        modelInfo = nil
        phase = .idle
        engine.unload()
        if ModelStore.isInstalled(model) {
            loadModel(id: model.id)
        }
    }

    func loadModel(id: String? = nil, then action: (() -> Void)? = nil, onFailure: (() -> Void)? = nil) {
        guard let model = (id.flatMap { requested in
            models.first(where: { $0.id == requested }) ?? ModelCatalog.model(id: requested)
        }) ?? selectedModel else {
            errorMessage = "请先在模型库选择一个模型"
            selectedTab = 1
            onFailure?()
            return
        }
        guard ModelStore.isInstalled(model) else {
            errorMessage = "\(model.shortName) 还没有下载"
            selectedTab = 1
            onFailure?()
            return
        }
        if loadedModelID == model.id, phase == .ready {
            action?()
            return
        }
        if isGenerating { stop() }

        loadedModelID = nil
        modelInfo = nil
        phase = .loading(modelID: model.id, progress: 0)
        settings.selectedModelID = model.id
        saveSettings()

        let config = LlamaLoadConfig(
            contextSize: Self.effectiveContext(for: model, requested: settings.contextSize),
            kvType: settings.kvType,
            flashAttention: settings.flashAttention,
            gpuLayers: settings.gpuLayers,
            threads: settings.threads
        )
        let path = ModelStore.url(for: model).path
        UserDefaults.standard.set(model.id, forKey: loadingFlagKey)
        engine.load(path: path, config: config) { [weak self] progress in
            guard let self else { return }
            self.phase = .loading(modelID: model.id, progress: progress)
        } completion: { [weak self] result in
            guard let self else { return }
            UserDefaults.standard.removeObject(forKey: self.loadingFlagKey)
            switch result {
            case .success(let info):
                self.loadedModelID = model.id
                self.modelInfo = info
                self.phase = .ready
                self.saveSettings()
                self.banner = "\(model.shortName) 就绪 · \(String(format: "%.1f", info.loadSeconds))s"
                action?()
            case .failure(let error):
                if let llamaError = error as? LlamaError, llamaError == .cancelled {
                    self.phase = .idle
                    self.banner = "已取消加载"
                } else {
                    self.phase = .failed(error.localizedDescription)
                    self.errorMessage = error.localizedDescription
                }
                EngineLog.shared.add("加载失败：\(error.localizedDescription)")
                onFailure?()
            }
        }
    }

    func cancelLoad() {
        engine.cancelLoad()
        phase = .idle
        banner = "正在取消加载…"
    }

    func unloadModel() {
        if isGenerating { stop() }
        engine.unload { [weak self] in
            self?.loadedModelID = nil
            self?.modelInfo = nil
            self?.phase = .idle
        }
    }

    // MARK: - Chat

    @discardableResult
    func send(_ text: String,
              imageJPEG: Data? = nil,
              imageName: String? = nil,
              fileText: String? = nil,
              fileName: String? = nil,
              allowAgent: Bool = true) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !chatBusy else {
            if workspaceAgent.running {
                banner = "工作区 Agent 正在运行，请等它完成或停止"
            }
            return false
        }
        guard !trimmed.isEmpty || imageJPEG != nil || fileText != nil else { return false }

        if !cloud.enabled && settings.useSystemModel {
            if imageJPEG != nil || fileText != nil {
                errorMessage = "Apple 系统模型模式暂不支持图片/文件附件，请切换到本地 Qwen 或云端 API。"
                return false
            }
            messages.append(.user(trimmed))
            saveMessages()
            generateSystem()
            return true
        }

        if cloud.enabled && imageJPEG != nil && !cloud.supportsVision {
            errorMessage = "云端模型 \(cloud.effectiveModelID) 不支持图片输入。请换用支持视觉的模型（如 deepseek-flash、GPT-6.x、Claude 5.5、Gemini 4、Qwen3-VL）。"
            return false
        }

        let displayText = trimmed.isEmpty
            ? (imageJPEG != nil ? "请描述这张图片。" : "请阅读并总结这个文件。")
            : trimmed
        var message = ChatMessage.user(displayText)
        message.imageJPEG = imageJPEG
        message.imageName = imageName
        message.fileText = fileText
        message.fileName = fileName
        messages.append(message)
        if currentTitle == "新对话" || currentTitle.isEmpty {
            currentTitle = Self.makeConversationTitle(text: displayText, image: imageJPEG != nil, fileName: fileName)
        }
        saveMessages()

        if allowAgent && !settings.useSystemModel && imageJPEG == nil && fileText == nil {
            if cloud.enabled && !cloud.isConfigured {
                errorMessage = "请先在模型页配置云端 API Key 和模型"
                selectedTab = 1
                return false
            }
            let profile = chatAgentMode ? agentProfiles.activeProfile : nil
            chatAgent.injectedContext = injectedContext
            chatAgent.profileInstructions = chatAgentMode
                ? (profile?.instructions ?? "")
                : effectiveSystemPrompt
            // 工具调用始终开启；开关只决定是否套用 Agent 角色及其工具白名单。
            chatAgent.allowedTools = chatAgentMode ? profile?.tools : nil
            chatAgent.highContext = cloud.enabled
            chatAgent.conversationHistory = agentHistory(Array(messages.dropLast()))
            chatAgent.task = displayText
            chatAgent.needsToolsHint = WorkspaceAgent.taskNeedsTools(displayText)
            chatAgentAnswerConsumed = false
            chatAgentConversationID = currentConversationID
            var live = ChatMessage(role: .assistant)
            live.isStreaming = true
            live.toolSteps = []
            messages.append(live)
            chatAgentLiveMessageID = live.id
            saveMessages()
            chatAgent.run()
            chatAgentRunID = chatAgent.runID
            if chatAgentMode {
                banner = cloud.enabled ? "云端 Agent 正在调用工具…" : "Agent 正在调用工具…"
            } else {
                banner = cloud.enabled ? "云端模型正在调用工具…" : "正在调用工具…"
            }
            return true
        }

        if cloud.enabled {
            guard cloud.isConfigured else {
                errorMessage = "请先在模型页填写云端 API Key 和模型"
                selectedTab = 1
                return false
            }
            generateCloud()
            return true
        }

        guard let model = selectedModel else {
            errorMessage = "请先在模型库选择一个模型"
            selectedTab = 1
            return false
        }
        if imageJPEG != nil && !ModelStore.hasProjector(model) {
            errorMessage = "这笔消息需要视觉组件。正在准备下载 \(model.projectorSizeText) 的 mmproj 文件，完成后重新发送即可。"
            startProjectorDownload(model)
            selectedTab = 1
            return false
        }

        if settings.webAccessEnabled && imageJPEG == nil && fileText == nil {
            webSearching = true
            banner = "正在联网检索…"
            Task { @MainActor [weak self] in
                let context = await WebTools.context(for: displayText)
                guard let self, self.webSearching else { return }
                self.webContext = context
                self.webSearching = false
                EngineLog.shared.add("联网上下文 \(context.count) 字：\(String(context.prefix(100)))")
                self.generateLocal()
            }
            return true
        }

        if loadedModelID != model.id || phase != .ready {
            loadModel(id: model.id, then: { [weak self] in
                self?.generateLocal()
            })
        } else {
            generateLocal()
        }
        return true
    }

    /// 按路径打开内置查看器（供启动测试参数与外部调用使用）。
    @discardableResult
    func openViewerForPath(_ rawPath: String, preferred: BuiltInViewer? = nil, showPicker: Bool = false) -> Bool {
        var path = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { return false }
        if !path.hasPrefix("/") && !path.hasPrefix("http://") && !path.hasPrefix("https://") {
            path = (workspace.appWorkspacePath as NSString).appendingPathComponent(path)
        }
        let normalized = workspace.normalizeAppPath(path)
        if let entries = try? workspace.list(normalized) {
            EngineLog.shared.add("VIEWER 无法打开目录 \(normalized)（\(entries.count) 项）")
            return false
        }
        let name = (normalized as NSString).lastPathComponent
        let parent = (normalized as NSString).deletingLastPathComponent
        var entry: WorkspaceEntry? = (try? workspace.list(parent))?.first(where: { $0.path == normalized || $0.name == name })
        if entry == nil, let stat = workspace.stat(normalized) {
            let size = (stat["NSFileSize"] as? NSNumber)?.int64Value ?? 0
            let modified = stat["NSFileModificationDate"] as? Date
            entry = WorkspaceEntry(name: name, path: normalized, isDirectory: false, size: size, modified: modified)
        }
        guard let entry else {
            EngineLog.shared.add("VIEWER 找不到文件 \(normalized)")
            return false
        }
        if showPicker {
            viewerRequest = ViewerRequest(entry: entry, viewer: nil)
            EngineLog.shared.add("VIEWER 选择器 \(entry.name)")
            return true
        }
        var viewer = preferred
        if viewer == nil {
            let header = try? workspace.read(entry.path, maxBytes: 512)
            viewer = BuiltInViewer.recommended(name: entry.name, header: header)
        }
        guard let selected = viewer else { return false }
        viewerRequest = ViewerRequest(entry: entry, viewer: selected)
        EngineLog.shared.add("VIEWER 打开 \(entry.name) · \(selected.rawValue)")
        return true
    }

    /// 由设置解析出的 SwiftUI 颜色模式：nil 表示跟随系统。
    var preferredColorScheme: ColorScheme? {
        switch (settings.colorSchemeMode ?? "auto").lowercased() {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    // MARK: - 后台画中画运行（PiP）

    private var pipDetailText: String {
        if workspaceAgent.running || chatAgent.running {
            if cloud.enabled { return "云端 Agent · \(cloud.effectiveModelID)" }
            return "本地 Agent · \(selectedModel?.shortName ?? "模型")"
        }
        if webSearching { return "联网检索中…" }
        if cloud.enabled { return "云端生成 · \(cloud.effectiveModelID)" }
        return "本地模型 · \(selectedModel?.shortName ?? "模型")"
    }

    private var isBusyForPiP: Bool {
        isGenerating || webSearching || workspaceAgent.running || chatAgent.running
    }

    /// 设置开关变化或任务状态变化时同步 PiP 悬浮窗。
    func syncBackgroundPiP() {
        let enabled = settings.backgroundPiPEnabled ?? false
        if enabled && isBusyForPiP {
            PeakPiPController.shared.startOrUpdate(detail: pipDetailText)
        } else if PeakPiPController.shared.isActive {
            PeakPiPController.shared.stop()
        }
    }

    func setBackgroundPiPEnabled(_ enabled: Bool) {
        if enabled && !PeakPiPController.isSupported {
            errorMessage = "当前设备或系统不支持画中画（PiP）"
            settings.backgroundPiPEnabled = false
            saveSettings()
            return
        }
        settings.backgroundPiPEnabled = enabled
        saveSettings()
        if !enabled { PeakPiPController.shared.stop() }
        syncBackgroundPiP()
    }

    /// RootView 在 scenePhase 变化时调用：进入后台前确保 PiP 持续运行并申请后台任务兜底。
    func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .background:
            if (settings.backgroundPiPEnabled ?? false) && isBusyForPiP {
                PeakPiPController.shared.startOrUpdate(detail: pipDetailText)
                PeakPiPController.shared.ensureBackgroundRunning()
            } else {
                PeakPiPController.shared.endBackgroundFallback()
            }
        case .active:
            PeakPiPController.shared.endBackgroundFallback()
            syncBackgroundPiP()
        case .inactive:
            break
        @unknown default:
            break
        }
    }

    func startWorkspaceAgent() {
        guard !chatBusy, !workspaceAgent.task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let profile = agentProfiles.activeProfile
        workspaceAgent.injectedContext = injectedContext
        workspaceAgent.profileInstructions = profile?.instructions ?? ""
        workspaceAgent.allowedTools = profile?.tools
        workspaceAgent.highContext = cloud.enabled
        workspaceAgent.run()
    }

    func selectAgent(_ profile: AgentProfile?) {
        agentProfiles.activeID = profile?.id
        guard let profile else { return }
        if let permission = profile.permission {
            workspace.setTier(permission)
            if permission.isEscape { workspace.prepareEscape() }
            banner = "Agent \(profile.name) · \(permission.title)"
        } else {
            banner = "Agent \(profile.name)"
        }
    }

    /// 将历史消息转为可发送给模型的上下文副本：保留附件内容、工具调用摘要与完整正文。
    private func historyMessage(_ message: ChatMessage, fileLimit: Int) -> ChatMessage {
        var copy = message
        copy.isStreaming = false
        var content = message.content
        if let fileText = message.fileText, !fileText.isEmpty {
            let trimmed = String(fileText.prefix(fileLimit))
            let note = trimmed.count < fileText.count ? "\n（附件内容已截断，仅保留前 \(fileLimit) 字）" : ""
            content = "[附件: \(message.fileName ?? "文件")]\n<<<\n\(trimmed)\n>>>\(note)\n\n" + content
        }
        if message.role == .assistant, let steps = message.toolSteps, !steps.isEmpty {
            let records = steps.suffix(12).map { step -> String in
                let detail = step.detail.replacingOccurrences(of: "\n", with: " ")
                return "- \(step.kind)/\(step.title): \(String(detail.prefix(300)))"
            }.joined(separator: "\n")
            if !records.isEmpty {
                content += (content.isEmpty ? "" : "\n\n") + "[本轮工具记录]\n" + records
            }
        }
        copy.content = content
        return copy
    }

    /// 构建当前会话的完整历史上下文（受模型上下文预算保护）：云端保留全部；本地按 contextSize 预算保留最近消息。
    private func agentHistory(_ prior: [ChatMessage]) -> [ChatMessage] {
        let isCloud = cloud.enabled
        let budget: Int = isCloud
            ? max(60_000, min(400_000, cloud.contextLimit))
            : max(512, settings.contextSize - min(settings.maxTokens, max(512, settings.contextSize / 2)) - 256)
        let fileLimit = isCloud ? 24_000 : 6_000
        var prepared: [ChatMessage] = []
        for message in prior where message.role != .system {
            if message.role == .assistant && message.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               message.toolSteps?.isEmpty ?? true {
                continue
            }
            if message.role == .user && message.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               message.imageJPEG == nil, message.fileText == nil {
                continue
            }
            prepared.append(historyMessage(message, fileLimit: fileLimit))
        }
        var used = 0
        var kept: [ChatMessage] = []
        var dropped = 0
        for message in prepared.reversed() {
            let attachmentCost = (message.imageJPEG?.count ?? 0) / 4096
            let cost = max(1, message.content.utf8.count / 2) + attachmentCost
            if used + cost > budget, !kept.isEmpty {
                dropped += 1
                continue
            }
            used += cost
            kept.insert(message, at: 0)
        }
        if dropped > 0 {
            let note = ChatMessage(role: .assistant,
                                   content: "（系统提示：本会话更早的 \(dropped) 条消息因上下文长度限制已省略。）")
            kept.insert(note, at: 0)
        }
        return kept
    }

    private func finishChatAgentRun(_ runID: UUID) {
        guard runID == chatAgentRunID else { return }
        chatAgentRunID = nil
        guard !chatAgentAnswerConsumed else {
            flushPendingInterjectionIfIdle()
            return
        }
        chatAgentAnswerConsumed = true
        let answer = WorkspaceAgent.cleanAnswer(chatAgent.answer)
        let error = chatAgent.errorMessage
        guard let liveID = chatAgentLiveMessageID,
              let index = messages.firstIndex(where: { $0.id == liveID }) else {
            chatAgentLiveMessageID = nil
            flushPendingInterjectionIfIdle()
            return
        }
        var message = messages[index]
        message.isStreaming = false
        message.toolSteps = Self.toolSteps(from: chatAgent.steps)
        if !chatAgent.reasoning.isEmpty {
            message.reasoning = chatAgent.reasoning
        }
        if !answer.isEmpty {
            message.content = answer
        } else if let error, !error.isEmpty {
            message.content = error
            message.isError = true
        } else {
            message.content = "（Agent 已停止）"
        }
        let deliverables = DeliverableBuilder.build(artifacts: chatAgent.artifacts,
                                                    steps: chatAgent.steps,
                                                    answer: answer,
                                                    workspace: workspace)
        message.deliverables = deliverables.isEmpty ? nil : deliverables
        messages[index] = message
        chatAgentLiveMessageID = nil
        saveMessages()
        banner = "Agent 完成"
        EngineLog.shared.add("CHATAGENT done steps=\(chatAgent.steps.count) answer=\(String(answer.prefix(300)))")
        if settings.haptics, !message.isError {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        flushPendingInterjectionIfIdle()
    }

    private func appendChatAgentStep(_ step: AgentStep) {
        guard step.runID == chatAgent.runID else { return }
        guard let liveID = chatAgentLiveMessageID,
              let index = messages.firstIndex(where: { $0.id == liveID }),
              let mapped = Self.toolStep(from: step) else { return }
        var steps = messages[index].toolSteps ?? []
        steps.append(mapped)
        if steps.count > 500 { steps.removeFirst(steps.count - 500) }
        messages[index].toolSteps = steps
    }

    private static func toolSteps(from steps: [AgentStep]) -> [ChatToolStep] {
        steps.compactMap { toolStep(from: $0) }
    }

    private static func toolStep(from step: AgentStep) -> ChatToolStep? {
        let kind: String
        switch step.kind {
        case .thought: return nil
        case .tool: kind = "tool"
        case .result: kind = "result"
        case .error: kind = "error"
        case .user, .final: return nil
        }
        return ChatToolStep(kind: kind,
                            title: step.title,
                            detail: String(step.detail.prefix(900)))
    }

    func generateForAgent(system: String,
                           messages: [ChatMessage],
                           maxTokens: Int,
                           tools: [CloudToolSpec] = []) async throws -> (text: String, finishReason: String?, reasoning: String) {
        if cloud.enabled {
            guard cloud.isConfigured else {
                throw CloudError.missingKey
            }
            let run = try await cloudEngine.completeResult(settings: cloud,
                                                           system: system,
                                                           messages: messages,
                                                           maxTokens: max(768, maxTokens),
                                                           tools: tools)
            return (run.text, run.finishReason, run.reasoning)
        }

        guard let model = selectedModel, ModelStore.isInstalled(model) else {
            throw LlamaError.loadFailed("没有可用的本地模型，请先在模型库下载")
        }
        if loadedModelID != model.id || phase != .ready {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                self.loadModel(id: model.id,
                               then: { continuation.resume() },
                               onFailure: { continuation.resume() })
            }
        }
        guard phase == .ready else {
            throw LlamaError.loadFailed(errorMessage ?? "模型未就绪")
        }
        let prompt = localPrompt(for: model, messages: messages, system: system, thinking: false, imageCount: 0)
        // 本地 Agent 使用设置中的最大输出（默认 4096，可在设置中调至最高 10M）；
        // 云端仍不设固定上限。实际生成长度由模型上下文窗口约束。
        let config = LlamaGenerationConfig(maxTokens: max(4096, settings.maxTokens),
                                           temperature: 0.2,
                                           topP: 0.8,
                                           topK: 20,
                                           minP: 0,
                                           repeatPenalty: 1.05)
        let buffer = AgentTextBuffer()
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<(text: String, finishReason: String?, reasoning: String), Error>) in
            engine.generate(prompt: prompt, config: config) { piece in
                buffer.append(piece)
            } completion: { result in
                switch result {
                case .success(let run):
                    let reason: String? = (run.stopReason == .maxTokens || run.stopReason == .contextFull) ? "length" : "stop"
                    continuation.resume(returning: (buffer.text, reason, ""))
                case .failure(let error):
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func stop() {
        engine.cancel()
        cloudEngine.cancel()
        workspaceAgent.stop()
        chatAgent.stop()
        chatAgentRunID = nil
        chatAgentLiveMessageID = nil
        systemTask?.cancel()
        systemTask = nil
        webSearching = false
        isGenerating = false
        generationToken = UUID()
        UIApplication.shared.isIdleTimerDisabled = false
        if let index = messages.indices.last, messages[index].isStreaming {
            messages[index].isStreaming = false
        }
        saveMessages()
    }

    func regenerate() {
        guard !isGenerating else { return }
        if let last = messages.last, last.role == .assistant {
            messages.removeLast()
        }
        guard messages.contains(where: { $0.role == .user }) else { return }
        if cloud.enabled {
            generateCloud()
        } else if settings.useSystemModel {
            if systemSessionDirty == false {
                systemEngine.reset(systemPrompt: effectiveSystemPromptWithContext)
                systemSessionDirty = false
            }
            generateSystem()
        } else {
            generateLocal()
        }
    }

    func newChat(workspaceURL: URL? = nil) {
        pendingInterjections.removeAll()
        stop()
        persistCurrentConversation()
        engine.clearContext()
        systemEngine.reset(systemPrompt: effectiveSystemPromptWithContext)
        systemSessionDirty = false
        workspace.configureForNewChat(url: workspaceURL)
        terminalSession.syncWorkingDirectory()
        messages.removeAll()
        currentConversationID = UUID()
        currentTitle = "新对话"
        currentConversationCreatedAt = Date()
        streamRaw = ""
        UserDefaults.standard.set(currentConversationID.uuidString, forKey: currentConversationKey)
        refreshConversations()
        showHistory = false
        banner = workspaceURL == nil ? "已开始新对话 · 默认工作区" : "已开始新对话 · 自定义工作区"
    }

    func openConversation(_ conversation: Conversation) {
        if conversation.id == currentConversationID {
            showHistory = false
            selectedTab = 0
            return
        }
        pendingInterjections.removeAll()
        stop()
        persistCurrentConversation()
        engine.clearContext()
        systemEngine.reset(systemPrompt: effectiveSystemPromptWithContext)
        systemSessionDirty = false
        applyConversation(conversation)
        showHistory = false
        selectedTab = 0
        banner = "已打开「\(currentTitle)」"
    }

    func deleteConversation(_ id: UUID) {
        ConversationStore.shared.delete(id)
        conversations.removeAll { $0.id == id }
        guard id == currentConversationID else { return }
        engine.cancel()
        systemTask?.cancel()
        systemTask = nil
        isGenerating = false
        UIApplication.shared.isIdleTimerDisabled = false
        engine.clearContext()
        messages.removeAll()
        currentConversationID = UUID()
        currentTitle = "新对话"
        currentConversationCreatedAt = Date()
        UserDefaults.standard.set(currentConversationID.uuidString, forKey: currentConversationKey)
    }

    func renameConversation(_ id: UUID, title: String) {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        if id == currentConversationID {
            currentTitle = clean
            persistCurrentConversation()
        } else {
            ConversationStore.shared.rename(id, title: clean)
            refreshConversations()
        }
    }

    func refreshConversations() {
        conversations = ConversationStore.shared.all()
    }

    func copyLastReply() {
        guard let text = messages.last(where: { $0.role == .assistant })?.content else { return }
        UIPasteboard.general.string = text
        banner = "已复制"
    }

    /// 按模型家族选择提示词模板：Qwen 使用已验证的 ChatML/<think> 构造；其他家族优先
    /// 使用 GGUF 内置 chat_template（llama_chat_apply_template），失败时使用家族回退模板。
    private func localPrompt(for model: LocalModel,
                             messages: [ChatMessage],
                             system: String,
                             thinking: Bool,
                             imageCount: Int) -> String {
        if model.family == "Qwen" {
            return ChatTemplate.qwen(messages: messages, system: system,
                                     thinking: thinking, imageCount: imageCount)
        }
        if let formatted = engine.formatChat(messages: messages, system: system, imageCount: imageCount) {
            return formatted
        }
        return ChatTemplate.fallback(family: model.family, messages: messages, system: system,
                                     thinking: thinking, imageCount: imageCount)
    }

    private func generateLocal() {
        guard !isGenerating else { return }
        guard let model = loadedModel, loadedModelID == model.id, phase == .ready else {
            if let id = selectedModel?.id {
                loadModel(id: id, then: { [weak self] in self?.generateLocal() })
            }
            return
        }

        if let lastUser = messages.last(where: { $0.role == .user }),
           lastUser.imageJPEG != nil,
           !(modelInfo?.visionEnabled ?? false) {
            let path = ModelStore.projectorURL(for: model).path
            if FileManager.default.fileExists(atPath: path) {
                banner = "正在加载视觉投影…"
                engine.loadProjector(path: path) { [weak self] ok in
                    guard let self else { return }
                    if ok {
                        self.modelInfo?.visionEnabled = true
                        self.banner = "视觉投影就绪"
                        self.generateLocal()
                    } else {
                        self.errorMessage = "视觉投影加载失败，可能内存不足；视觉场景建议改用 Qwen3.5 4B。"
                    }
                }
            } else {
                errorMessage = "视觉组件缺失，请先下载 \(model.projectorSizeText) 的 mmproj 文件。"
                startProjectorDownload(model)
                selectedTab = 1
            }
            return
        }

        let history = trimmedHistory()
        let image = history.last(where: { $0.role == .user })?.imageJPEG
        var system = runtimeSystemPrompt()
        if !webContext.isEmpty {
            system += "\n\n[联网资料]\n" + webContext
            webContext = ""
        }
        if settings.skillsInChat {
            system += skills.systemPromptFragment()
        }
        let prompt = localPrompt(for: model,
                                 messages: history,
                                 system: system,
                                 thinking: settings.thinking,
                                 imageCount: image == nil ? 0 : 1)
        messages.append(.assistantStreaming())
        let index = messages.count - 1
        streamRaw = ""
        streamSplitDone = false
        streamStarted = Date()
        isGenerating = true
        UIApplication.shared.isIdleTimerDisabled = settings.keepScreenAwake

        let config = LlamaGenerationConfig(
            maxTokens: settings.maxTokens,
            temperature: settings.temperature,
            topP: settings.topP,
            topK: settings.topK,
            minP: settings.minP,
            repeatPenalty: settings.repeatPenalty
        )
        let token = generationToken
        let onToken: (String) -> Void = { [weak self] piece in
            DispatchQueue.main.async {
                guard let self, self.generationToken == token else { return }
                self.applyPiece(piece, at: index)
            }
        }
        let onComplete: (Result<LlamaRunResult, Error>) -> Void = { [weak self] result in
            guard let self, self.generationToken == token else { return }
            self.finishGeneration(result, index: index)
        }

        if let image {
            engine.generateVision(prompt: prompt, imageData: image, config: config, onToken: onToken, completion: onComplete)
        } else {
            engine.generate(prompt: prompt, config: config, onToken: onToken, completion: onComplete)
        }
    }

    private func generateCloud() {
        guard !isGenerating else { return }
        guard cloud.isConfigured else {
            errorMessage = "请先在模型页填写云端 API Key 和模型"
            selectedTab = 1
            return
        }

        let history = cloudHistory()

        var system = runtimeSystemPrompt()
        if !webContext.isEmpty {
            system += "\n\n[联网资料]\n" + webContext
            webContext = ""
        }
        if settings.skillsInChat {
            system += skills.systemPromptFragment()
        }

        messages.append(.assistantStreaming())
        let index = messages.count - 1
        streamRaw = ""
        streamSplitDone = true
        streamStarted = Date()
        isGenerating = true
        UIApplication.shared.isIdleTimerDisabled = settings.keepScreenAwake

        let started = Date()
        let token = generationToken
        EngineLog.shared.add("云端请求 \(cloud.displayName) · \(cloud.effectiveProtocol.title)")
        cloudEngine.stream(settings: cloud,
                           system: system,
                           messages: history,
                           onToken: { [weak self] piece in
                               DispatchQueue.main.async {
                                   guard let self,
                                         self.generationToken == token,
                                         index < self.messages.count else { return }
                                   self.messages[index].content += piece
                               }
                           },
                           onReasoning: { [weak self] piece in
                               DispatchQueue.main.async {
                                   guard let self,
                                         self.generationToken == token,
                                         index < self.messages.count else { return }
                                   self.messages[index].reasoning += piece
                               }
                           },
                           completion: { [weak self] result in
                               DispatchQueue.main.async {
                                   guard let self, self.generationToken == token else { return }
                                   self.finishCloudGeneration(result, index: index, started: started)
                               }
                           })
    }

    private func finishCloudGeneration(_ result: Result<CloudRunResult, Error>, index: Int, started: Date) {
        isGenerating = false
        UIApplication.shared.isIdleTimerDisabled = false
        guard index < messages.count else { return }
        messages[index].isStreaming = false
        switch result {
        case .success(let run):
            if messages[index].content.isEmpty { messages[index].content = run.text }
            messages[index].content = WorkspaceAgent.cleanAnswer(messages[index].content)
            if messages[index].content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                messages[index].content = "（没有生成内容）"
            }
            let elapsed = max(0.001, run.totalTime > 0 ? run.totalTime : Date().timeIntervalSince(started))
            let tokens = run.outputTokens > 0 ? run.outputTokens : max(1, messages[index].content.count / 3)
            messages[index].stats = GenerationStats(
                promptTokens: run.promptTokens,
                outputTokens: tokens,
                promptTPS: 0,
                decodeTPS: Double(tokens) / max(0.001, elapsed - run.ttft),
                ttft: run.ttft,
                totalTime: elapsed,
                costUSD: run.costUSD
            )
            let preview = messages[index].content
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            EngineLog.shared.add("云端回复：\(String(preview.prefix(120)))")
        case .failure(let error):
            let cancelled: Bool = {
                if let cloudError = error as? CloudError, case .cancelled = cloudError { return true }
                if let urlError = error as? URLError, urlError.code == .cancelled { return true }
                return error is CancellationError
            }()
            if cancelled {
                if messages[index].content.isEmpty { messages[index].content = "（已停止）" }
                EngineLog.shared.add("云端生成被用户停止")
            } else {
                messages[index].isError = true
                if messages[index].content.isEmpty {
                    messages[index].content = error.localizedDescription
                }
                errorMessage = error.localizedDescription
                EngineLog.shared.add("云端失败：\(error.localizedDescription)")
            }
        }
        saveMessages()
        if settings.haptics, !messages[index].isError {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        flushPendingInterjectionIfIdle()
    }

    private func finishGeneration(_ result: Result<LlamaRunResult, Error>, index: Int) {
        isGenerating = false
        UIApplication.shared.isIdleTimerDisabled = false
        guard index < messages.count else { return }
        messages[index].isStreaming = false
        switch result {
        case .success(let run):
            messages[index].stats = run.stats
            messages[index].content = WorkspaceAgent.cleanAnswer(messages[index].content)
            if messages[index].content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               messages[index].reasoning.isEmpty {
                messages[index].content = "（没有生成内容）"
            }
            let preview = messages[index].content
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            EngineLog.shared.add("回复预览：\(String(preview.prefix(120)))")
            if run.stopReason == .contextFull {
                banner = "上下文已满，建议新建对话或调低历史长度"
            }
            EngineLog.shared.add("本轮：\(run.stats.outputTokens) tokens，\(String(format: "%.1f", run.stats.decodeTPS)) t/s")
        case .failure(let error):
            if (error as? LlamaError) == .cancelled {
                EngineLog.shared.add("生成被用户停止")
            } else {
                messages[index].isError = true
                if messages[index].content.isEmpty {
                    messages[index].content = error.localizedDescription
                }
                errorMessage = error.localizedDescription
            }
        }
        saveMessages()
        if settings.haptics, !messages[index].isError {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        flushPendingInterjectionIfIdle()
    }

    private func runtimeSystemPrompt() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        let now = formatter.string(from: Date())
        let vision = (modelInfo?.visionEnabled ?? false) ? "已加载（可看图）" : "未加载"
        let contextText = cloud.enabled ? "\(cloud.contextLimit) tokens（云端模型上限）" : "\(settings.contextSize) tokens"
        let kvText = cloud.enabled ? "由云端决定" : settings.kvType
        let facts = """
        运行环境（由 App 注入，可信）：设备 \(Hardware.marketingName)（\(Hardware.deviceIdentifier)）；系统 iOS \(Hardware.osVersion)；\(String(format: "%.1f", Hardware.physicalGB))GB 统一内存；GPU \(Hardware.metalName)；Metal 推荐工作集 \(Hardware.formatGB(Double(Hardware.metalWorkingSet) / 1_000_000_000.0))；当前可用内存 \(Hardware.formatGB(Hardware.availableGB()))；模型 \(cloud.enabled ? cloud.displayName : (modelInfo?.name ?? selectedModel?.displayName ?? "未选择"))；上下文 \(contextText)；KV \(kvText)；视觉 \(vision)；当前时间 \(now)。
        """
        var extra = ""
        if let profile = agentProfiles.activeProfile, !profile.instructions.isEmpty {
            extra = "\n\n[Agent 角色：\(profile.name)]\n" + String(profile.instructions.prefix(4_000))
        }
        return effectiveSystemPromptWithContext + "\n\n" + facts + extra
    }

    private func generateSystem() {
        guard systemAvailable else {
            errorMessage = systemAvailability
            return
        }
        guard let lastUser = messages.last(where: { $0.role == .user })?.content else { return }
        if systemSessionDirty {
            systemEngine.reset(systemPrompt: effectiveSystemPromptWithContext)
            systemSessionDirty = false
        }
        messages.append(.assistantStreaming())
        let index = messages.count - 1
        streamRaw = ""
        streamSplitDone = true
        streamStarted = Date()
        isGenerating = true
        UIApplication.shared.isIdleTimerDisabled = settings.keepScreenAwake

        systemTask = Task { [weak self] in
            guard let self else { return }
            do {
                let text = try await self.systemEngine.respond(prompt: lastUser) { piece in
                    Task { @MainActor in
                        guard index < self.messages.count else { return }
                        self.messages[index].content += piece
                    }
                }
                await MainActor.run {
                    guard index < self.messages.count else { return }
                    let elapsed = max(0.001, Date().timeIntervalSince(self.streamStarted))
                    let approxTokens = max(1, text.count / 2)
                    self.messages[index].content = WorkspaceAgent.cleanAnswer(text)
                    self.messages[index].isStreaming = false
                    self.messages[index].stats = GenerationStats(
                        promptTokens: max(1, lastUser.count / 2),
                        outputTokens: approxTokens,
                        promptTPS: 0,
                        decodeTPS: Double(approxTokens) / elapsed,
                        ttft: 0,
                        totalTime: elapsed
                    )
                    self.isGenerating = false
                    UIApplication.shared.isIdleTimerDisabled = false
                    self.saveMessages()
                    if self.settings.haptics {
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                    }
                    self.flushPendingInterjectionIfIdle()
                }
            } catch {
                await MainActor.run {
                    self.isGenerating = false
                    UIApplication.shared.isIdleTimerDisabled = false
                    if index < self.messages.count {
                        self.messages[index].isStreaming = false
                        if self.messages[index].content.isEmpty {
                            self.messages[index].content = "系统模型没有返回内容。"
                            self.messages[index].isError = true
                        }
                    }
                    if !(error is CancellationError) {
                        self.errorMessage = error.localizedDescription
                    }
                    self.saveMessages()
                    self.flushPendingInterjectionIfIdle()
                }
            }
        }
    }

    private func applyPiece(_ piece: String, at index: Int) {
        guard index < messages.count else { return }
        if !settings.thinking {
            messages[index].content += piece
            if messages[index].content.hasPrefix("\n</think>") {
                messages[index].content.removeFirst("\n</think>".count)
            }
            return
        }
        streamRaw += piece
        if let range = streamRaw.range(of: "</think>") {
            var reasoning = String(streamRaw[..<range.lowerBound])
            if reasoning.hasPrefix("<think>") { reasoning.removeFirst("<think>".count) }
            reasoning = reasoning.trimmingCharacters(in: .newlines)
            var content = String(streamRaw[range.upperBound...])
            if content.hasPrefix("\n") { content.removeFirst() }
            messages[index].reasoning = reasoning
            messages[index].content = content
            streamSplitDone = true
        } else {
            var reasoning = streamRaw
            if reasoning.hasPrefix("<think>") { reasoning.removeFirst("<think>".count) }
            messages[index].reasoning = reasoning.trimmingCharacters(in: .newlines)
        }
    }

    /// 云端模型不套用本地 4K/8K 限制；按 10M token 上下文预算保留历史。
    private func cloudHistory() -> [ChatMessage] {
        let budgetChars = max(60_000, min(800_000, cloud.contextLimit * 2))
        var used = 0
        var kept: [ChatMessage] = []
        for message in messages.reversed() where message.role != .system {
            let copy = historyMessage(message, fileLimit: 24_000)
            if copy.role == .assistant && copy.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            let cost = max(1, copy.content.utf8.count)
            if used + cost > budgetChars, !kept.isEmpty { continue }
            used += cost
            kept.insert(copy, at: 0)
        }
        if kept.isEmpty, let lastUser = messages.last(where: { $0.role == .user }) {
            kept = [historyMessage(lastUser, fileLimit: 24_000)]
        }
        return kept
    }

    private func trimmedHistory() -> [ChatMessage] {
        let budget = max(512, settings.contextSize - min(settings.maxTokens, max(512, settings.contextSize / 2)) - 128)
        var used = 0
        var kept: [ChatMessage] = []
        for message in messages.reversed() where message.role != .system {
            let copy = historyMessage(message, fileLimit: 12_000)
            if copy.role == .assistant && copy.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            let cost = max(1, copy.content.utf8.count / 2)
            if used + cost > budget, !kept.isEmpty { continue }
            used += cost
            kept.insert(copy, at: 0)
        }
        if kept.isEmpty, let lastUser = messages.last(where: { $0.role == .user }) {
            kept = [historyMessage(lastUser, fileLimit: 12_000)]
        }
        return kept
    }

    // MARK: - System model

    func setSystemMode(_ enabled: Bool) {
        if enabled && !systemAvailable {
            systemAvailable = systemEngine.isAvailable
            systemAvailability = systemEngine.availabilityText
            if !systemAvailable {
                errorMessage = "系统模型不可用：\(systemAvailability)"
                return
            }
        }
        if isGenerating { stop() }
        settings.useSystemModel = enabled
        if enabled {
            cloud.enabled = false
            cloud.save()
        }
        saveSettings()
        if enabled {
            if !systemAvailable {
                systemAvailable = systemEngine.isAvailable
                systemAvailability = systemEngine.availabilityText
            }
            systemEngine.reset(systemPrompt: effectiveSystemPromptWithContext)
            systemSessionDirty = false
            banner = "已切换到系统模型（ANE），对话历史已重置"
            messages.removeAll()
            saveMessages()
            engine.clearContext()
        } else {
            systemTask?.cancel()
            systemSessionDirty = true
            banner = "已切换到本地 GGUF（Metal GPU）"
            messages.removeAll()
            saveMessages()
        }
    }

    // MARK: - Cloud API

    func saveCloud() {
        cloud.normalizeModelID()
        cloud.normalizeReasoningLevel()
        cloud.normalizeServiceTier()
        cloud.save()
    }

    func updateCloud(_ body: (inout CloudSettings) -> Void) {
        body(&cloud)
        cloud.save()
    }

    func setCloudEnabled(_ enabled: Bool) {
        if isGenerating { stop() }
        cloud.enabled = enabled
        if enabled {
            settings.useSystemModel = false
            saveSettings()
            if !cloud.isConfigured {
                banner = "云端 API 已启用：请填写 API Key 和模型"
            } else {
                banner = "已切换到 \(cloud.displayName)"
            }
        } else {
            banner = "已切回本地模型"
        }
        cloud.save()
    }

    func selectCloudProvider(_ provider: CloudProvider) {
        cloud.provider = provider
        cloud.baseURL = ""
        cloud.modelID = ""
        cloud.apiProtocol = provider == .custom ? .auto : provider.apiProtocol
        cloud.reasoningLevel = nil
        cloud.lastStatus = ""
        cloud.save()
    }

    func setCloudReasoningLevel(_ level: CloudReasoningLevel) {
        guard cloud.supportedReasoningLevels.contains(level) else { return }
        cloud.reasoningLevel = level
        cloud.save()
        banner = "推理等级 → \(level.title) · \(cloud.provider.title)"
    }

    func setCloudServiceTier(_ tier: String?) {
        cloud.serviceTier = tier
        cloud.save()
        banner = tier == nil ? "速度 → 标准 · \(cloud.provider.title)" : "速度 → \(tier!) · \(cloud.provider.title)"
    }

    func applyProviderPlugin(_ plugin: ProviderPlugin) {
        cloud.provider = .custom
        cloud.baseURL = plugin.baseURL
        cloud.apiProtocol = plugin.protocolValue
        cloud.modelID = plugin.models.first ?? ""
        cloud.availableModels = plugin.models
        cloud.enabled = true
        cloud.lastStatus = "已加载 Provider 插件：\(plugin.name)"
        cloud.save()
        banner = "Provider 插件 → \(plugin.name)"
    }

    func testCloudConnection() {
        guard cloud.isConfigured else {
            if cloud.canConnect {
                errorMessage = "请先点“探测模型”，从上游列表选择模型 ID"
            } else {
                errorMessage = "请先填写合法的 Base URL 和 API Key"
            }
            selectedTab = 1
            return
        }
        var settingsSnapshot = cloud
        if settingsSnapshot.supportedReasoningLevels.contains(.none) {
            settingsSnapshot.reasoningLevel = CloudReasoningLevel.none
        } else if settingsSnapshot.supportedReasoningLevels.contains(.low) {
            settingsSnapshot.reasoningLevel = CloudReasoningLevel.low
        }
        EngineLog.shared.add("CLOUD test levels=\(settingsSnapshot.supportedReasoningLevels.map(\.rawValue)) selected=\(settingsSnapshot.activeReasoningLevel.rawValue)")
        banner = "正在测试 \(cloud.provider.title)…"
        Task { @MainActor [weak self] in
            let tester = CloudEngine()
            do {
                let reply = try await tester.complete(
                    settings: settingsSnapshot,
                    system: "只回复 OK 两个字母。",
                    messages: [.user("连接测试")],
                    maxTokens: 128
                )
                guard let self else { return }
                self.cloud.lastStatus = "连接成功：\(String(reply.prefix(40)))"
                self.cloud.enabled = true
                self.cloud.save()
                self.banner = "云端连接成功，已启用 · \(settingsSnapshot.provider.title)"
                self.errorMessage = nil
            } catch {
                guard let self else { return }
                self.cloud.lastStatus = "失败：\(error.localizedDescription)"
                self.cloud.save()
                self.errorMessage = "云端测试失败：\(error.localizedDescription)"
                self.banner = "云端测试失败"
            }
        }
    }

    private static func chatModels(from ids: [String]) -> [String] {
        let blocked = ["embedding", "tts", "whisper", "transcribe", "moderation",
                       "dall-e", "image", "audio", "realtime", "live", "robotics",
                       "veo", "imagen", "lyria", "nano-banana", "genie"]
        return ids.filter { id in
            let lower = id.lowercased()
            return !blocked.contains { lower.contains($0) }
        }
    }

    func refreshCloudModels() {
        guard cloud.canConnect else {
            errorMessage = "请先填写合法的 Base URL 和 API Key"
            selectedTab = 1
            return
        }
        let snapshot = cloud
        banner = "正在获取 \(cloud.provider.title) 模型列表…"
        Task { @MainActor [weak self] in
            let catalog = CloudModelCatalog.models(for: snapshot.provider).map(\.id)
            do {
                let rawModels = try await CloudEngine().listModels(settings: snapshot)
                guard let self else { return }
                var models = Self.chatModels(from: rawModels)
                var source = "上游 /models"
                if models.isEmpty, !catalog.isEmpty {
                    models = catalog
                    source = "内置 models.dev 目录"
                }
                self.cloud.availableModels = models
                self.cloud.normalizeModelID()
                if !models.contains(self.cloud.effectiveModelID), let first = models.first {
                    self.cloud.modelID = first
                }
                self.cloud.lastStatus = models.isEmpty ? "未发现可用对话模型" : "已发现 \(models.count) 个模型（\(source)）"
                self.cloud.save()
                self.banner = models.isEmpty ? "服务商没有返回模型列表" : "已获取 \(models.count) 个模型，点模型菜单选择"
            } catch {
                guard let self else { return }
                if !catalog.isEmpty {
                    self.cloud.availableModels = catalog
                    self.cloud.normalizeModelID()
                    if !catalog.contains(self.cloud.effectiveModelID), let first = catalog.first {
                        self.cloud.modelID = first
                    }
                    self.cloud.lastStatus = "上游探测失败，使用内置 models.dev 目录（\(catalog.count) 个）"
                    self.cloud.save()
                    self.banner = "已载入内置模型目录 \(catalog.count) 个"
                    self.errorMessage = nil
                } else {
                    self.errorMessage = "获取模型列表失败：\(error.localizedDescription)"
                    self.banner = "获取模型列表失败"
                }
            }
        }
    }

    func refreshSystemAvailability() {
        systemAvailable = systemEngine.isAvailable
        systemAvailability = systemEngine.availabilityText
    }

    // MARK: - Downloads

    func startDownload(_ model: LocalModel) {
        let free = ModelStore.freeDiskBytes()
        let need = model.expectedSizeBytes + 1_500_000_000
        guard free > need else {
            errorMessage = "存储空间不足：还需要 \(ByteCountFormatter.string(fromByteCount: need - free, countStyle: .file))"
            return
        }
        ModelDownloader.shared.start(model)
    }

    func pauseDownload(_ model: LocalModel) { ModelDownloader.shared.pause(model) }
    func resumeDownload(_ model: LocalModel) { ModelDownloader.shared.resume(model) }
    func cancelDownload(_ model: LocalModel) { ModelDownloader.shared.cancel(model) }

    func startForegroundDownload(_ model: LocalModel) {
        let free = ModelStore.freeDiskBytes()
        let need = model.expectedSizeBytes + 1_500_000_000
        guard free > need else {
            errorMessage = "存储空间不足：还需要 \(ByteCountFormatter.string(fromByteCount: need - free, countStyle: .file))"
            return
        }
        ModelDownloader.shared.startForeground(model)
    }

    func startProjectorDownload(_ model: LocalModel) {
        guard let spec = model.projectorSpec else { return }
        let free = ModelStore.freeDiskBytes()
        guard free > spec.expectedBytes + 1_000_000_000 else {
            errorMessage = "存储空间不足，无法下载视觉组件"
            return
        }
        ModelDownloader.shared.startProjector(model)
    }

    func pauseProjectorDownload(_ model: LocalModel) { ModelDownloader.shared.pauseProjector(model) }
    func resumeProjectorDownload(_ model: LocalModel) { ModelDownloader.shared.resumeProjector(model) }
    func cancelProjectorDownload(_ model: LocalModel) { ModelDownloader.shared.cancelProjector(model) }

    func deleteProjector(_ model: LocalModel) {
        guard model.hasProjector else { return }
        try? FileManager.default.removeItem(at: ModelStore.projectorURL(for: model))
        if loadedModelID == model.id {
            banner = "视觉组件已删除；重新加载模型后恢复纯文本"
        }
    }

    func deleteModel(_ model: LocalModel) {
        if loadedModelID == model.id { unloadModel() }
        do {
            try ModelStore.delete(model)
            refreshModels()
            banner = "已删除 \(model.shortName)"
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func importModel(from url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let destination = ModelStore.modelsDirectory.appendingPathComponent(url.lastPathComponent)
        do {
            ModelStore.prepare()
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: url, to: destination)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var dest = destination
            try? dest.setResourceValues(values)
            refreshModels()
            banner = "已导入 \(url.lastPathComponent)"
        } catch {
            errorMessage = "导入失败：\(error.localizedDescription)"
        }
    }

    // MARK: - Persistence

    func saveSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: settingsKey)
        }
    }

    private func loadSettings() {
        if let data = UserDefaults.standard.data(forKey: settingsKey),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = decoded
            // 旧版本默认 1024 过小，会导致 Agent 工具调用 JSON 被截断（输出超长）；自动提升到 4096。
            if settings.maxTokens == 1024 { settings.maxTokens = 4096 }
        }
    }

    func saveMessages() {
        persistCurrentConversation()
    }

    private func persistCurrentConversation() {
        guard !messages.isEmpty else { return }
        var conversation = conversations.first(where: { $0.id == currentConversationID })
            ?? Conversation(id: currentConversationID,
                            title: currentTitle,
                            messages: [],
                            createdAt: currentConversationCreatedAt)
        conversation.messages = messages
        conversation.title = currentTitle
        conversation.updatedAt = Date()
        conversation.modelID = settings.selectedModelID
        conversation.modelName = settings.useSystemModel ? "Apple 系统模型" : selectedModel?.shortName
        ConversationStore.shared.save(conversation)
        if let index = conversations.firstIndex(where: { $0.id == conversation.id }) {
            conversations[index] = conversation
        } else {
            conversations.append(conversation)
        }
        conversations.sort { $0.updatedAt > $1.updatedAt }
        UserDefaults.standard.set(currentConversationID.uuidString, forKey: currentConversationKey)
    }

    private func loadConversationState() {
        conversations = ConversationStore.shared.all()
        if let stored = UserDefaults.standard.string(forKey: currentConversationKey),
           let id = UUID(uuidString: stored),
           let conversation = conversations.first(where: { $0.id == id }) {
            applyConversation(conversation)
            return
        }
        if let conversation = conversations.first {
            applyConversation(conversation)
            return
        }
        let legacy = legacyMessages()
        if !legacy.isEmpty {
            var conversation = Conversation(title: Self.makeConversationTitle(from: legacy),
                                            messages: legacy,
                                            createdAt: legacy.first?.createdAt ?? Date())
            conversation.modelID = settings.selectedModelID
            conversation.modelName = ModelCatalog.model(id: settings.selectedModelID ?? "")?.shortName
            ConversationStore.shared.save(conversation)
            conversations = [conversation]
            applyConversation(conversation)
            UserDefaults.standard.removeObject(forKey: messagesKey)
        } else {
            currentConversationID = UUID()
            currentTitle = "新对话"
            currentConversationCreatedAt = Date()
            messages = []
        }
    }

    private func applyConversation(_ conversation: Conversation) {
        currentConversationID = conversation.id
        currentTitle = conversation.title
        currentConversationCreatedAt = conversation.createdAt
        messages = conversation.messages.map { message in
            var copy = message
            copy.isStreaming = false
            return copy
        }
        if let id = conversation.modelID,
           models.contains(where: { $0.id == id }) {
            settings.selectedModelID = id
            saveSettings()
        }
        UserDefaults.standard.set(conversation.id.uuidString, forKey: currentConversationKey)
    }

    private func legacyMessages() -> [ChatMessage] {
        guard let data = UserDefaults.standard.data(forKey: messagesKey),
              let decoded = try? JSONDecoder().decode([ChatMessage].self, from: data) else { return [] }
        return decoded
    }

    private static func makeConversationTitle(from messages: [ChatMessage]) -> String {
        if let first = messages.first(where: { $0.role == .user }) {
            return makeConversationTitle(text: first.content,
                                         image: first.imageJPEG != nil,
                                         fileName: first.fileName)
        }
        return "历史对话"
    }

    private static func makeConversationTitle(text: String, image: Bool, fileName: String?) -> String {
        let clean = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty { return String(clean.prefix(22)) }
        if let fileName { return String("文件 · \(fileName)".prefix(22)) }
        if image { return "图片对话" }
        return "新对话"
    }

    /// 9B 在 12GB 机型上把上下文限制在 8K，给 KV、视觉投影和计算缓冲留余量。
    private static func effectiveContext(for model: LocalModel, requested: Int) -> Int {
        ModelCatalog.context(for: model, requested: requested)
    }

    // MARK: - Notifications

    private func loadModelDownloaderNotifications() {
        NotificationCenter.default.addObserver(forName: .modelDidFinishDownload, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.refreshModels()
                if let id = self?.settings.selectedModelID,
                   let model = ModelCatalog.model(id: id),
                   !(self?.loadedModelID == id) {
                    self?.banner = "\(model.shortName) 下载完成，点“使用”加载"
                }
            }
        }
        NotificationCenter.default.addObserver(forName: .projectorDidFinishDownload, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.refreshModels()
                self.banner = "视觉组件下载完成"
                guard let id = self.loadedModelID,
                      let model = ModelCatalog.model(id: id),
                      ModelStore.hasProjector(model) else { return }
                if self.modelInfo?.visionEnabled != true {
                    self.engine.loadProjector(path: ModelStore.projectorURL(for: model).path) { ok in
                        if ok {
                            self.modelInfo?.visionEnabled = true
                            self.banner = "视觉组件就绪，可以重新发送图片"
                        }
                    }
                }
            }
        }
    }

    func handleMemoryWarning() {
        EngineLog.shared.add("收到系统内存警告 · 可用 \(Hardware.formatGB(Hardware.availableGB()))")
        if isGenerating {
            stop()
            banner = "内存告警：已停止生成"
        }
    }

    func dismissBannerSoon() {
        let current = banner
        Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if banner == current { banner = nil }
        }
    }
}

private extension String {
    var isEmptyOrWhitespace: Bool {
        trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

private final class AgentTextBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var value = ""

    func append(_ piece: String) {
        lock.lock()
        value += piece
        lock.unlock()
    }

    var text: String {
        lock.lock()
        let result = value
        lock.unlock()
        return result
    }
}
