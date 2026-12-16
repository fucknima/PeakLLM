import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import PDFKit

struct ChatView: View {
    @Environment(AppState.self) private var app
    @State private var input = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var attachedImage: Data?
    @State private var attachedImageName: String?
    @State private var attachedFileText: String?
    @State private var attachedFileName: String?
    @State private var showFileImporter = false
    @State private var showSkills = ProcessInfo.processInfo.arguments.contains("--skills")
    @State private var showAgents = ProcessInfo.processInfo.arguments.contains("--agents")
    @State private var showContextInjection = ProcessInfo.processInfo.arguments.contains("--context-inject")
    @State private var showWorkspaceChoice =
        ProcessInfo.processInfo.arguments.contains("--workspace-choice")
    @State private var pendingTier: WorkspaceTier?
    @State private var showTierWarning = false
    @State private var permissionsExpanded =
        ProcessInfo.processInfo.arguments.contains("--permissions-open")
    @State private var reasoningExpanded =
        ProcessInfo.processInfo.arguments.contains("--reasoning-open")
    @State private var autoFollow = true
    @State private var atBottom = true
    @State private var followTask: Task<Void, Never>?
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            Theme.bgGradient.ignoresSafeArea()
            VStack(spacing: 0) {
                header
                Rectangle().fill(Theme.hairline).frame(height: 1)
                transcript
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            composer
        }
        .fileImporter(isPresented: $showFileImporter,
                      allowedContentTypes: Self.fileTypes,
                      allowsMultipleSelection: false) { result in
            handleFileResult(result)
        }
        .sheet(isPresented: Binding(
            get: { app.showHistory },
            set: { app.showHistory = $0 }
        )) {
            HistoryView().keyboardDismissOverlay()
        }
        .sheet(isPresented: $showSkills) {
            SkillsView().keyboardDismissOverlay()
        }
        .sheet(isPresented: $showAgents) {
            AgentsView().keyboardDismissOverlay()
        }
        .sheet(isPresented: $showContextInjection) {
            ContextInjectionView().keyboardDismissOverlay()
        }
        .sheet(isPresented: $showWorkspaceChoice) {
            WorkspaceChoiceView()
        }
        .alert("启用沙盒逃逸？", isPresented: $showTierWarning, presenting: pendingTier) { tier in
            Button("继续", role: .destructive) {
                app.workspace.setTier(tier)
                app.banner = "权限 → \(tier.title)"
            }
            Button("取消", role: .cancel) { pendingTier = nil }
        } message: { tier in
            Text(tier.warning)
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task { await loadPhoto(item) }
        }
        .onAppear {
            guard ProcessInfo.processInfo.arguments.contains("--focus-input") else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                focused = true
            }
        }
    }

    private static var fileTypes: [UTType] {
        var types: [UTType] = [.pdf, .plainText, .sourceCode, .json, .text]
        if let markdown = UTType(filenameExtension: "md") { types.append(markdown) }
        if let yaml = UTType(filenameExtension: "yml") { types.append(yaml) }
        return types
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            BrandMark(size: 38)
            VStack(alignment: .leading, spacing: 3) {
                Text("PeakLLM")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                HStack(spacing: 6) {
                    Circle().fill(statusColor).frame(width: 6, height: 6)
                    Text(L10n.t(app.activeModelName))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                    Text("·")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textTertiary)
                    Text(L10n.t(app.statusLine))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }
            }
            Spacer()
            Button {
                showContextInjection = true
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "text.badge.plus")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(app.injectedContext.isEmpty ? Theme.textSecondary : Theme.mint)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(Theme.dynamicWhite(0.05)))
                        .overlay(Circle().stroke(Theme.hairline, lineWidth: 1))
                    if !app.injectedContext.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Circle().fill(Theme.mint).frame(width: 7, height: 7)
                            .offset(x: -2, y: 2)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.t("上下文注入"))
            Button {
                app.showHistory = true
            } label: {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Theme.dynamicWhite(0.05)))
                    .overlay(Circle().stroke(Theme.hairline, lineWidth: 1))
            }
            .buttonStyle(.plain)
            Button {
                showWorkspaceChoice = true
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Theme.dynamicWhite(0.05)))
                    .overlay(Circle().stroke(Theme.hairline, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 18)
        .padding(.top, 4)
        .padding(.bottom, 12)
    }

    private var statusColor: Color {
        if app.settings.useSystemModel { return app.systemAvailable ? Theme.cyan : Theme.red }
        switch app.phase {
        case .ready: return Theme.mint
        case .loading: return Theme.amber
        case .failed: return Theme.red
        case .idle: return Theme.textTertiary
        }
    }

    // MARK: - Permission bar (bottom, expandable)

    private var permissionBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 7) {
                ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        permissionsExpanded.toggle()
                        if permissionsExpanded { reasoningExpanded = false }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: app.workspace.tier.icon)
                            .font(.system(size: 9, weight: .semibold))
                        Text(L10n.t("权限 · \(app.workspace.tier.chatTitle)"))
                            .font(.system(size: 10.5, weight: .semibold))
                            .lineLimit(1)
                        Image(systemName: permissionsExpanded ? "chevron.down" : "chevron.up")
                            .font(.system(size: 7, weight: .bold))
                    }
                    .foregroundStyle(app.workspace.tier.isEscape ? Theme.amber : Theme.mint)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill((app.workspace.tier.isEscape ? Theme.amber : Theme.mint).opacity(0.10)))
                    .overlay(Capsule().stroke(Theme.hairline, lineWidth: 1))
                }
                .buttonStyle(.plain)

                Button {
                    app.chatAgentMode.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 8, weight: .semibold))
                        Text(L10n.t(app.chatAgentMode ? "Agent 开" : "Agent 关"))
                            .font(.system(size: 9.5, weight: .medium))
                    }
                    .foregroundStyle(app.chatAgentMode ? Theme.cyan : Theme.textTertiary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(app.chatAgentMode ? Theme.cyan.opacity(0.12) : Theme.dynamicWhite(0.035)))
                    .overlay(Capsule().stroke(Theme.hairline, lineWidth: 1))
                }
                .buttonStyle(.plain)

                if app.cloud.enabled {
                    Button {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.9)) {
                            reasoningExpanded.toggle()
                            if reasoningExpanded { permissionsExpanded = false }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "brain.head.profile")
                                .font(.system(size: 8, weight: .semibold))
                            Text(L10n.t("推理 · \(app.cloud.activeReasoningLevel.title)"))
                                .font(.system(size: 9.5, weight: .medium))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                            Image(systemName: reasoningExpanded ? "chevron.down" : "chevron.up")
                                .font(.system(size: 7, weight: .bold))
                        }
                        .foregroundStyle(Theme.mint)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Theme.mint.opacity(0.10)))
                        .overlay(Capsule().stroke(Theme.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }

                Menu {
                    Button {
                        app.selectAgent(nil)
                    } label: {
                        Label("默认 Agent", systemImage: "sparkles")
                    }
                    ForEach(app.agentProfiles.profiles) { profile in
                        Button {
                            app.selectAgent(profile)
                        } label: {
                            Label(profile.name, systemImage: app.agentProfiles.activeID == profile.id ? "checkmark" : "person")
                        }
                    }
                    Divider()
                    Button {
                        showAgents = true
                    } label: {
                        Label("管理 / 导入 Agents", systemImage: "person.badge.plus")
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(app.agentProfiles.activeProfile?.name ?? L10n.t("默认 Agent"))
                            .font(.system(size: 9.5, weight: .medium))
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 7, weight: .bold))
                    }
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Theme.dynamicWhite(0.035)))
                    .overlay(Capsule().stroke(Theme.hairline, lineWidth: 1))
                }
                }
                }
                Text(L10n.t("\(app.workspace.roots.count) 根"))
                    .font(.system(size: 8, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
            }

            if permissionsExpanded {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(WorkspaceTier.allCases) { tier in
                            Button {
                                requestTier(tier)
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.9)) {
                                    permissionsExpanded = false
                                }
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: tier.icon)
                                        .font(.system(size: 8, weight: .semibold))
                                    Text(L10n.t(tier.chatTitle))
                                        .font(.system(size: 9.5, weight: .medium))
                                }
                                .foregroundStyle(app.workspace.tier == tier ? (tier.isEscape ? Theme.amber : Theme.mint) : Theme.textSecondary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(app.workspace.tier == tier ? (tier.isEscape ? Theme.amber.opacity(0.13) : Theme.mint.opacity(0.12)) : Theme.dynamicWhite(0.035)))
                                .overlay(Capsule().stroke(Theme.hairline, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 1)
                }
                .transition(.opacity.combined(with: .move(edge: .bottom)))
                Text("档位作用于文件工具与工作区 Agent；纯聊天不触盘。")
                    .font(.system(size: 8.5))
                    .foregroundStyle(Theme.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if reasoningExpanded && app.cloud.enabled {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(app.cloud.supportedReasoningLevels) { level in
                            Button {
                                app.setCloudReasoningLevel(level)
                            } label: {
                                VStack(spacing: 1) {
                                    Text(L10n.t(level.title))
                                        .font(.system(size: 10, weight: .semibold))
                                    Text(L10n.t(level.detail))
                                        .font(.system(size: 7.5))
                                        .foregroundStyle(Theme.textTertiary)
                                        .lineLimit(1)
                                }
                                .foregroundStyle(app.cloud.activeReasoningLevel == level ? Theme.mint : Theme.textSecondary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(app.cloud.activeReasoningLevel == level ? Theme.mint.opacity(0.12) : Theme.dynamicWhite(0.035)))
                                .overlay(Capsule().stroke(Theme.hairline, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 1)
                }
                .transition(.opacity.combined(with: .move(edge: .bottom)))
                Text(L10n.t("\(app.cloud.provider.title) · \(app.cloud.effectiveModelID) 支持 \(app.cloud.supportedReasoningLevels.count) 档；只影响云端请求的推理强度。"))
                    .font(.system(size: 8.5))
                    .foregroundStyle(Theme.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if !app.cloud.supportedServiceTiers.isEmpty {
                    HStack(spacing: 5) {
                        Text("速度")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(Theme.textTertiary)
                        serviceTierChip(title: "标准", tier: nil)
                        ForEach(app.cloud.supportedServiceTiers, id: \.self) { tier in
                            serviceTierChip(title: serviceTierTitle(tier), tier: tier)
                        }
                        Spacer()
                    }
                }
            }
        }
        .padding(.horizontal, 4)
    }

    private func serviceTierTitle(_ tier: String) -> String {
        switch tier {
        case "flex": return "省流"
        case "priority": return "优先"
        case "ultrafast": return "极速"
        case "fast": return "快速"
        case "standby": return "待机"
        default: return tier
        }
    }

    private func serviceTierChip(title: String, tier: String?) -> some View {
        Button {
            app.setCloudServiceTier(tier)
        } label: {
            Text(L10n.t(title))
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(app.cloud.activeServiceTier == tier ? Theme.mint : Theme.textSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(app.cloud.activeServiceTier == tier ? Theme.mint.opacity(0.12) : Theme.dynamicWhite(0.035)))
                .overlay(Capsule().stroke(Theme.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func requestTier(_ tier: WorkspaceTier) {
        if tier.isEscape {
            pendingTier = tier
            showTierWarning = true
        } else {
            app.workspace.setTier(tier)
        }
    }

    // MARK: - Transcript

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if app.messages.isEmpty {
                        EmptyChatView(input: $input, focused: $focused)
                            .padding(.top, 20)
                    } else {
                        ForEach(app.messages) { message in
                            MessageRow(message: message)
                                .equatable()
                                .id(message.id)
                        }
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            .onTapGesture {
                focused = false
                Keyboard.dismiss()
            }
            .onScrollGeometryChange(for: Bool.self) { geometry in
                let remaining = geometry.contentSize.height
                    - geometry.contentOffset.y
                    - geometry.containerSize.height
                return remaining < 120
            } action: { _, value in
                atBottom = value
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 10)
                    .onChanged { _ in
                        autoFollow = false
                    }
                    .onEnded { _ in
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            if atBottom { autoFollow = true }
                        }
                    }
            )
            .onChange(of: app.messages.count) { _, _ in
                autoFollow = true
                followBottom(proxy, force: true, animated: true)
            }
            .onChange(of: streamSignature) { _, _ in
                followBottom(proxy)
            }
            .onChange(of: app.isGenerating) { _, generating in
                if generating {
                    autoFollow = true
                    followBottom(proxy, force: true)
                }
            }
            .onChange(of: focused) { _, value in
                if value {
                    followBottom(proxy, force: true)
                }
            }
            .onAppear {
                followBottom(proxy, force: true)
            }
        }
    }

    /// 流式输出、思考内容和工具步骤的签名；任一增长都会触发跟随。
    private var streamSignature: String {
        let last = app.messages.last
        return [
            String(app.messages.count),
            String(last?.content.count ?? 0),
            String(last?.reasoning.count ?? 0),
            String(last?.toolSteps?.count ?? 0),
            String(last?.toolSteps?.last?.detail.count ?? 0),
            String(last?.isStreaming ?? false)
        ].joined(separator: "|")
    }

    /// 合并高频 token 更新，等 SwiftUI 完成布局后再滚动到底部。
    private func followBottom(_ proxy: ScrollViewProxy,
                              force: Bool = false,
                              animated: Bool = false) {
        guard force || autoFollow else { return }
        followTask?.cancel()
        followTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 25_000_000)
            guard !Task.isCancelled, force || autoFollow else { return }
            if animated {
                withAnimation(.easeOut(duration: 0.16)) {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            } else {
                proxy.scrollTo("bottom", anchor: .bottom)
            }
            // Markdown 排版可能让高度继续变化，再补一次贴底。
            try? await Task.sleep(nanoseconds: 110_000_000)
            guard !Task.isCancelled, autoFollow else { return }
            proxy.scrollTo("bottom", anchor: .bottom)
        }
    }

    // MARK: - Composer

    private var composer: some View {
        VStack(spacing: 8) {
            if case .loading(let modelID, let progress) = app.phase {
                loadingStrip(modelID: modelID, progress: progress)
            }
            if case .failed(let message) = app.phase {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.red)
                    Text(message)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                    Spacer()
                    Button("重试") { app.loadModel() }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.mint)
                }
                .padding(.horizontal, 4)
            }
            if app.webSearching {
                HStack(spacing: 7) {
                    ProgressView().controlSize(.mini).tint(Theme.mint)
                    Text("正在联网检索…")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textTertiary)
                    Spacer()
                }
                .padding(.horizontal, 6)
            }

            if let pending = app.pendingInterjectionText {
                HStack(spacing: 7) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.amber)
                    Text(L10n.pick(zh: "已排队插话：\(pending)", en: "Queued interjection: \(pending)"))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                    if app.pendingInterjectionCount > 1 {
                        Text("+\(app.pendingInterjectionCount - 1)")
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.amber)
                    }
                    Spacer()
                    Button(L10n.t("取消")) { app.clearPendingInterjections() }
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.textTertiary)
                        .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.amber.opacity(0.08)))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.amber.opacity(0.18), lineWidth: 1))
            }

            attachmentPreview

            permissionBar

            HStack(alignment: .bottom, spacing: 9) {
                TextField(L10n.t(inputPlaceholder), text: $input, axis: .vertical)
                    .focused($focused)
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.textPrimary)
                    .tint(Theme.mint)
                    .lineLimit(1...5)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(
                        RoundedRectangle(cornerRadius: 21, style: .continuous)
                            .fill(Theme.dynamicWhite(0.055))
                            .overlay(
                                RoundedRectangle(cornerRadius: 21, style: .continuous)
                                    .stroke(Theme.hairline, lineWidth: 1)
                            )
                    )
                    .submitLabel(.send)
                    .onSubmit { sendOrInterject() }

                if focused {
                    Button {
                        focused = false
                        Keyboard.dismiss()
                    } label: {
                        Image(systemName: "keyboard.chevron.compact.down")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(Theme.dynamicWhite(0.055)))
                            .overlay(Circle().stroke(Theme.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("收起键盘")
                }

                if app.chatBusy {
                    Button {
                        app.stop()
                        app.flushPendingInterjectionIfIdle()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Theme.red)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(Theme.dynamicWhite(0.07)))
                            .overlay(Circle().stroke(Theme.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.t("停止生成"))
                }

                Button {
                    sendOrInterject()
                } label: {
                    Image(systemName: app.chatBusy ? "text.append" : "arrow.up")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(canSendInput ? Color.black.opacity(0.9) : Theme.textTertiary)
                        .frame(width: 42, height: 42)
                        .background(
                            Circle().fill(canSendInput ? AnyShapeStyle(Theme.accentGradient) : AnyShapeStyle(Theme.dynamicWhite(0.055)))
                        )
                        .overlay(
                            Circle().stroke(canSendInput ? Color.clear : Theme.hairline, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!canSendInput)
                .opacity(canSendInput ? 1 : 0.65)
                .accessibilityLabel(L10n.t(app.chatBusy ? "排队插话" : "发送"))
            }

            attachmentButtons

            HStack(spacing: 8) {
                MetricChip(icon: "memorychip", text: "\(Hardware.formatGB(Hardware.availableGB())) 可用")
                MetricChip(icon: "thermometer.medium",
                           text: Hardware.thermalText,
                           color: Hardware.thermalState == .nominal ? Theme.textSecondary : Theme.amber)
                Spacer()
                Text(L10n.t(app.settings.useSystemModel ? "ANE · 系统调度" : "Metal · 本地"))
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(.horizontal, 4)
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(
            Theme.bg
                .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        )
    }

    private func loadingStrip(modelID: String, progress: Double) -> some View {
        VStack(spacing: 6) {
            HStack {
                let name = ModelCatalog.model(id: modelID)?.shortName ?? modelID
                Text(L10n.t("正在加载 \(name)"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Text("\(Int(progress * 100))%")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Theme.mint)
                Button("取消") { app.cancelLoad() }
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Theme.textTertiary)
                    .buttonStyle(.plain)
            }
            ProgressTrack(fraction: progress, height: 4)
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 2)
    }

    private var inputPlaceholder: String {
        if app.chatBusy {
            return L10n.pick(zh: "输入插话，本轮输出完成后自动发送…", en: "Type an interjection; it will be sent after this round finishes…")
        }
        return app.chatAgentMode ? "让 Agent 在工作区执行…" : "问点什么…"
    }

    private var canSendInput: Bool {
        !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || attachedImage != nil
            || attachedFileText != nil
    }

    private func sendOrInterject() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canSendInput else { return }
        let sent: Bool
        if app.chatBusy {
            sent = app.interject(text,
                                 imageJPEG: attachedImage,
                                 imageName: attachedImageName,
                                 fileText: attachedFileText,
                                 fileName: attachedFileName)
        } else {
            sent = app.send(text,
                            imageJPEG: attachedImage,
                            imageName: attachedImageName,
                            fileText: attachedFileText,
                            fileName: attachedFileName)
        }
        if sent {
            input = ""
            clearAttachments()
        }
    }

    private func clearAttachments() {
        attachedImage = nil
        attachedImageName = nil
        attachedFileText = nil
        attachedFileName = nil
        photoItem = nil
    }

    private func loadPhoto(_ item: PhotosPickerItem) async {
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else {
                await MainActor.run { app.errorMessage = "无法读取这张图片" }
                return
            }
            // 优先使用 Metal/CoreImage (CILanczosScaleTransform) 在 GPU 上缩放，降低 CPU 与大图内存占用。
            let jpeg = GPURender.downscaleJPEG(image, maxDimension: 1280, quality: 0.82) ?? data
            await MainActor.run {
                attachedImage = jpeg
                attachedImageName = "图片.jpg"
                attachedFileText = nil
                attachedFileName = nil
            }
        } catch {
            await MainActor.run { app.errorMessage = "读取图片失败：\(error.localizedDescription)" }
        }
    }

    private func handleFileResult(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let ext = url.pathExtension.lowercased()
            var text: String?
            if ext == "pdf" {
                text = PDFDocument(url: url)?.string
            } else {
                text = try? String(contentsOf: url, encoding: .utf8)
            }
            guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                app.errorMessage = "无法读取该文件。支持 PDF、TXT、Markdown、JSON 和代码文本。"
                return
            }
            attachedFileText = String(text.prefix(200_000))
            attachedFileName = url.lastPathComponent
            attachedImage = nil
            attachedImageName = nil
        case .failure(let error):
            app.errorMessage = "选择文件失败：\(error.localizedDescription)"
        }
    }

    @ViewBuilder
    private var attachmentPreview: some View {
        if attachedImage != nil || attachedFileName != nil {
            HStack(spacing: 8) {
                if let data = attachedImage, let ui = UIImage(data: data) {
                    ZStack(alignment: .topTrailing) {
                        Image(uiImage: ui)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 54, height: 54)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        Button {
                            attachedImage = nil
                            attachedImageName = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 15))
                                .foregroundStyle(Theme.textPrimary, Theme.bg)
                        }
                        .buttonStyle(.plain)
                        .offset(x: 6, y: -6)
                    }
                }
                if let name = attachedFileName {
                    HStack(spacing: 6) {
                        Image(systemName: "doc.text.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.mint)
                        Text(name)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                        Button {
                            attachedFileText = nil
                            attachedFileName = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(Theme.textTertiary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Theme.dynamicWhite(0.05)))
                    .overlay(Capsule().stroke(Theme.hairline, lineWidth: 1))
                }
                Spacer()
            }
            .padding(.horizontal, 4)
        }
    }

    private var attachmentButtons: some View {
        HStack(spacing: 8) {
            PhotosPicker(selection: $photoItem, matching: .images, photoLibrary: .shared()) {
                attachmentLabel("图片", icon: "photo.on.rectangle")
            }
            Button {
                showFileImporter = true
            } label: {
                attachmentLabel("文件", icon: "doc.badge.plus")
            }
            .buttonStyle(.plain)
            Button {
                app.settings.webAccessEnabled.toggle()
            } label: {
                attachmentLabel(app.settings.webAccessEnabled ? "联网开" : "联网",
                                icon: "globe")
            }
            .buttonStyle(.plain)
            Button {
                showSkills = true
            } label: {
                attachmentLabel("技能", icon: "sparkles")
            }
            .buttonStyle(.plain)
            Spacer()
            Text(L10n.t(app.cloud.enabled
                 ? (app.cloud.supportsVision ? "云端视觉已启用" : "当前云端模型不支持图片")
                 : "图片需视觉组件"))
                .font(.system(size: 8.5))
                .foregroundStyle(app.cloud.enabled && !app.cloud.supportsVision ? Theme.amber : Theme.textTertiary)
        }
        .padding(.horizontal, 4)
    }

    private func attachmentLabel(_ title: String, icon: String) -> some View {
        Label(L10n.t(title), systemImage: icon)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Theme.textSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(Theme.dynamicWhite(0.04)))
            .overlay(Capsule().stroke(Theme.hairline, lineWidth: 1))
    }
}

// MARK: - Empty state

private struct EmptyChatView: View {
    @Environment(AppState.self) private var app
    @Binding var input: String
    var focused: FocusState<Bool>.Binding

    private let prompts = [
        "用三句话解释 Metal 统一内存",
        "写一个带重试和并发的 Swift 下载器",
        "把这段话润色成更专业的邮件",
        "给我一个 7 天入门力量训练计划"
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 10) {
                ZStack {
                    Circle()
                        .fill(Theme.mint.opacity(0.12))
                        .frame(width: 70, height: 70)
                        .blur(radius: 18)
                    Image(systemName: "cpu.fill")
                        .font(.system(size: 30, weight: .medium))
                        .foregroundStyle(Theme.accentGradient)
                }
                Text("把大模型装进口袋")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                Text(L10n.t(app.cloud.enabled ? "云端 API 已启用，数据会发送给所选服务商。" : "完全离线，权重在 Metal 上跑，数据不离开这台设备。"))
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textSecondary)
                    .lineSpacing(3)
                HStack(spacing: 6) {
                    MetricChip(icon: "memorychip", text: String(format: "%.1fGB RAM", Hardware.physicalGB))
                    MetricChip(icon: "cpu", text: app.cloud.enabled ? app.cloud.provider.title : ModelCatalog.recommended(forRAMGB: Hardware.physicalGB).shortName)
                    MetricChip(icon: app.cloud.enabled ? "cloud.fill" : "lock.shield", text: app.cloud.enabled ? "API" : "0 云端")
                }
                .padding(.top, 2)
            }

            engineCard

            VStack(alignment: .leading, spacing: 9) {
                Text("试试")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
                ForEach(prompts, id: \.self) { prompt in
                    Button {
                        input = prompt
                        focused.wrappedValue = true
                    } label: {
                        HStack {
                            Text(L10n.t(prompt))
                                .font(.system(size: 13.5))
                                .foregroundStyle(Theme.textSecondary)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Theme.textTertiary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Theme.dynamicWhite(0.032))
                                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.hairline, lineWidth: 1))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private var engineCard: some View {
        let recommended = ModelCatalog.model(id: ModelCatalog.recommendedID)!
        let installed = app.installedIDs.contains(ModelCatalog.recommendedID)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(recommended.displayName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text("\(recommended.sizeText) · \(recommended.citation)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                }
                Spacer()
                FitBadge(model: recommended)
            }

            switch app.phase {
            case .loading(_, let progress):
                VStack(alignment: .leading, spacing: 6) {
                    ProgressTrack(fraction: progress)
                    Text(L10n.t("正在映射权重到 Metal · \(Int(progress * 100))%"))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                }
            case .ready:
                if app.loadedModelID == ModelCatalog.recommendedID {
                    Button {
                        focused.wrappedValue = true
                    } label: {
                        Label("开始提问", systemImage: "arrow.up.right")
                    }
                    .buttonStyle(GradientButtonStyle())
                } else {
                    Button {
                        app.loadModel(id: ModelCatalog.recommendedID)
                    } label: {
                        Label("加载模型", systemImage: "bolt.fill")
                    }
                    .buttonStyle(GradientButtonStyle())
                }
            default:
                if installed {
                    Button {
                        app.loadModel(id: ModelCatalog.recommendedID)
                    } label: {
                        Label(L10n.t("加载 \(recommended.shortName) 到内存"), systemImage: "bolt.fill")
                    }
                    .buttonStyle(GradientButtonStyle())
                } else {
                    Button {
                        app.startDownload(recommended)
                    } label: {
                        Label(L10n.t("下载 \(recommended.shortName) · \(recommended.sizeText)"), systemImage: "arrow.down.circle.fill")
                    }
                    .buttonStyle(GradientButtonStyle())
                }
            }

            HStack(spacing: 10) {
                Button("模型库") { app.selectedTab = 1 }
                    .buttonStyle(GhostButtonStyle())
                if app.systemAvailable {
                    Button {
                        app.setSystemMode(true)
                    } label: {
                        Label("系统模型 ANE", systemImage: "sparkles")
                    }
                    .buttonStyle(GhostButtonStyle())
                }
                Spacer()
                if !installed {
                    Text("可断点续传")
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
        }
        .card(radius: 18, padding: 16)
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Theme.mint.opacity(0.16), lineWidth: 1)
        )
    }
}

// MARK: - Message row

private struct MessageRow: View, Equatable {
    let message: ChatMessage
    @Environment(AppState.self) private var app

    /// 轻量比较：长上下文含数百条工具步骤时，避免每次流式更新都深比较/重排所有历史消息行。
    static func == (lhs: MessageRow, rhs: MessageRow) -> Bool {
        guard lhs.message.id == rhs.message.id,
              lhs.message.content == rhs.message.content,
              lhs.message.reasoning == rhs.message.reasoning,
              lhs.message.isStreaming == rhs.message.isStreaming,
              lhs.message.isError == rhs.message.isError,
              lhs.message.deliverables == rhs.message.deliverables,
              lhs.message.imageJPEG == rhs.message.imageJPEG,
              lhs.message.fileName == rhs.message.fileName else { return false }
        let lSteps = lhs.message.toolSteps
        let rSteps = rhs.message.toolSteps
        return lSteps?.count == rSteps?.count && lSteps?.last == rSteps?.last
    }
    @State private var reasoningExpanded = false
    @State private var toolsExpanded = false
    @State private var selectingText = false

    /// 旧的思考/原始模型输出步骤不再放进工具调用卡片；仅保留真实工具调用、结果与错误。
    private var visibleSteps: [ChatToolStep] {
        (message.toolSteps ?? []).filter { $0.kind != "thought" }
    }

    private var visibleToolCallCount: Int {
        let calls = visibleSteps.filter { $0.kind == "tool" }.count
        if calls > 0 { return calls }
        return visibleSteps.filter { $0.kind == "result" }.count
    }

    var body: some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 40)
                VStack(alignment: .trailing, spacing: 7) {
                    if let data = message.imageJPEG, let image = UIImage(data: data) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 240, maxHeight: 240)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    if let name = message.fileName {
                        HStack(spacing: 5) {
                            Image(systemName: "doc.text.fill")
                                .font(.system(size: 9))
                            Text(name)
                                .font(.system(size: 10, weight: .medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(Color.black.opacity(0.68))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Theme.dynamicBlack(0.08)))
                    }
                    if !message.content.isEmpty {
                        Text(message.content)
                            .font(.system(size: 15))
                            .foregroundStyle(Color.black.opacity(0.9))
                            .textSelection(.enabled)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Theme.accentGradient)
                )
                .frame(maxWidth: 320, alignment: .trailing)
            }
        } else {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 7) {
                    BrandMark(size: 20)
                    Text("PeakLLM")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                    if message.isStreaming && message.content.isEmpty && message.reasoning.isEmpty {
                        ThinkingDots()
                    }
                    Spacer()
                }

                if !message.reasoning.isEmpty {
                    DisclosureGroup(isExpanded: $reasoningExpanded) {
                        Text(message.reasoning)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                            .lineSpacing(3)
                            .padding(.top, 6)
                            .textSelection(.enabled)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 9, weight: .semibold))
                            Text(L10n.t(message.isStreaming && message.content.isEmpty ? "思考中…" : "思考过程"))
                                .font(.system(size: 11, weight: .medium))
                            Text(L10n.t("\(message.reasoning.count) 字"))
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(Theme.textTertiary)
                        }
                        .foregroundStyle(Theme.textTertiary)
                    }
                    .tint(Theme.textTertiary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(Theme.dynamicWhite(0.028))
                    )
                }

                if !visibleSteps.isEmpty {
                    DisclosureGroup(isExpanded: $toolsExpanded) {
                        VStack(alignment: .leading, spacing: 5) {
                            if visibleSteps.count > 300 {
                                Text(L10n.t("仅显示最近 300 步（共 \(visibleSteps.count) 步）"))
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(Theme.textTertiary)
                            }
                            ForEach(Array(visibleSteps.suffix(300).enumerated()), id: \.offset) { _, step in
                                HStack(alignment: .top, spacing: 6) {
                                    Image(systemName: toolIcon(step.kind))
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundStyle(toolColor(step.kind))
                                        .padding(.top, 2)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(L10n.t(step.title))
                                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(toolColor(step.kind))
                                        if !step.detail.isEmpty {
                                            Text(L10n.t(step.detail))
                                                .font(.system(size: 9, design: .monospaced))
                                                .foregroundStyle(Theme.textTertiary)
                                                .lineLimit(3)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                }
                            }
                        }
                        .padding(.top, 6)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "wrench.and.screwdriver")
                                .font(.system(size: 9, weight: .semibold))
                            Text(L10n.t(message.isStreaming ? "工具调用中…" : "使用了 \(visibleToolCallCount) 个工具"))
                                .font(.system(size: 11, weight: .medium))
                            if message.isStreaming { ThinkingDots() }
                        }
                        .foregroundStyle(Theme.amber)
                    }
                    .tint(Theme.amber)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(Theme.amber.opacity(0.045))
                            .overlay(RoundedRectangle(cornerRadius: 11).stroke(Theme.amber.opacity(0.12), lineWidth: 1))
                    )
                }

                if selectingText && !message.isStreaming && !message.isError && !message.content.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Image(systemName: "text.cursor")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Theme.mint)
                            Text("选择模式：长按或双击文字，拖动选择片段后点按「拷贝」")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Theme.textSecondary)
                            Spacer(minLength: 4)
                            Button("完成") {
                                selectingText = false
                                Keyboard.dismiss()
                            }
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.mint)
                        }
                        SelectableAnswerTextView(text: MarkdownText.plainText(message.content))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Theme.dynamicBlack(0.28))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(Theme.mint.opacity(0.35), lineWidth: 1)
                            )
                    }
                } else if message.isError {
                    Text(message.content.isEmpty ? L10n.t("生成失败") : message.content)
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.red)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Theme.red.opacity(0.08))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.red.opacity(0.25), lineWidth: 1))
                        )
                } else if !message.content.isEmpty || message.isStreaming {
                    MarkdownText(text: message.content + (message.isStreaming && !message.content.isEmpty ? " ▍" : ""))
                }

                if !message.isStreaming, let deliverables = message.deliverables, !deliverables.isEmpty {
                    DeliverableSectionView(deliverables: deliverables, messageText: message.content)
                }

                if !message.isStreaming && !message.isError && !message.content.isEmpty {
                    HStack(spacing: 8) {
                        Button {
                            selectingText.toggle()
                            Keyboard.dismiss()
                        } label: {
                            Label(L10n.t(selectingText ? "退出选择" : "选择复制"),
                                  systemImage: selectingText ? "checkmark.circle.fill" : "text.cursor")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(selectingText ? Theme.mint : Theme.textSecondary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(selectingText ? Theme.mint.opacity(0.14) : Theme.dynamicWhite(0.055))
                                )
                        }
                        .buttonStyle(.plain)
                        Button {
                            UIPasteboard.general.string = message.content
                            app.banner = "已复制全文"
                        } label: {
                            Label("复制全文", systemImage: "doc.on.doc")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Theme.textSecondary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Theme.dynamicWhite(0.035))
                                )
                        }
                        .buttonStyle(.plain)
                        Spacer(minLength: 0)
                    }
                    .padding(.top, 2)
                }

                if let stats = message.stats {
                    HStack(spacing: 6) {
                        if stats.outputTokens > 0 {
                            MetricChip(icon: "speedometer", text: String(format: "%.1f t/s", stats.decodeTPS))
                            MetricChip(icon: "text.word.spacing", text: "\(stats.outputTokens) tok")
                        }
                        if stats.ttft > 0 {
                            MetricChip(icon: "timer", text: String(format: L10n.t("首字 %.1fs"), stats.ttft))
                        }
                        if let cost = stats.costUSD, cost > 0 {
                            MetricChip(icon: "dollarsign.circle", text: String(format: "$%.4f", cost))
                        }
                        Spacer()
                    }
                    .padding(.top, 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func toolIcon(_ kind: String) -> String {
        switch kind {
        case "tool": return "wrench.and.screwdriver.fill"
        case "result": return "checkmark.circle"
        case "thought": return "sparkles"
        case "error": return "exclamationmark.triangle"
        default: return "circle"
        }
    }

    private func toolColor(_ kind: String) -> Color {
        switch kind {
        case "tool": return Theme.amber
        case "result": return Theme.textSecondary
        case "thought": return Theme.textTertiary
        case "error": return Theme.red
        default: return Theme.textSecondary
        }
    }
}
