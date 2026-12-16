import SwiftUI
import UniformTypeIdentifiers

struct ModelLibraryView: View {
    @Environment(AppState.self) private var app
    @State private var showImporter = false
    @State private var showPluginImporter = false
    @State private var showSystemHelp = false
    @State private var cloudExpanded = true
    @State private var showKey = false
    @State private var filter = "全部"
    @State private var familyFilter = "全部"
    @State private var showAllModels = false
    @FocusState private var cloudKeyFocused: Bool

    private var recommended: LocalModel {
        ModelCatalog.recommended(forRAMGB: Hardware.physicalGB)
    }

    private var cloudModels: [String] {
        var list = app.cloud.provider.models
        for model in app.cloud.availableModels ?? [] where !list.contains(model) {
            list.append(model)
        }
        return Array(list.prefix(120))
    }

    var body: some View {
        ZStack {
            Theme.bgGradient.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    storageCard
                    cloudCard
                    recommendationCard
                    systemModelCard
                    modelSections
                    memoryNote
                    footer
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 110)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [.data],
                      allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first { app.importModel(from: url) }
            case .failure(let error):
                app.errorMessage = "选择文件失败：\(error.localizedDescription)"
            }
        }
        .fileImporter(isPresented: $showPluginImporter,
                      allowedContentTypes: [.json],
                      allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    do {
                        try app.providerPlugins.importPlugin(from: url)
                        app.banner = "已导入 Provider 插件"
                    } catch {
                        app.errorMessage = "导入 Provider 插件失败：\(error.localizedDescription)"
                    }
                }
            case .failure(let error):
                app.errorMessage = "选择插件失败：\(error.localizedDescription)"
            }
        }
        .sheet(isPresented: $showSystemHelp) {
            SystemModelHelpView()
        }
        .onChange(of: app.cloud) { _, _ in
            app.saveCloud()
        }
        .onChange(of: app.cloud.apiKey) { oldValue, newValue in
            let wasShort = oldValue.trimmingCharacters(in: .whitespacesAndNewlines).count < 16
            let isLongEnough = newValue.trimmingCharacters(in: .whitespacesAndNewlines).count >= 16
            if wasShort && isLongEnough && app.cloud.isConfigured && !app.cloud.enabled {
                app.setCloudEnabled(true)
            }
        }
        .onAppear {
            guard ProcessInfo.processInfo.arguments.contains("--focus-cloud") else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                cloudKeyFocused = true
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("模型库")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                Text(L10n.t("本机识别 \(String(format: "%.1f", Hardware.physicalGB))GB RAM · 按实际内存推荐"))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
            }
            Spacer()
            Button {
                showImporter = true
            } label: {
                Label("导入", systemImage: "doc.badge.plus")
            }
            .buttonStyle(GhostButtonStyle())
        }
    }

    private var storageCard: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 3) {
                Text("可用存储")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textTertiary)
                Text(ByteCountFormatter.string(fromByteCount: ModelStore.freeDiskBytes(), countStyle: .file))
                    .font(.system(size: 19, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
            }
            Divider().overlay(Theme.hairline).frame(height: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text("模型占用")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textTertiary)
                Text(ByteCountFormatter.string(fromByteCount: ModelStore.diskUsageOfModels(), countStyle: .file))
                    .font(.system(size: 19, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
            }
            Divider().overlay(Theme.hairline).frame(height: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text("内存预算")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textTertiary)
                Text(Hardware.formatGB(Hardware.budgetGB))
                    .font(.system(size: 19, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.mint)
            }
            Spacer(minLength: 0)
        }
        .card(radius: 16, padding: 14)
    }

    private var cloudCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Theme.cyan.opacity(0.12))
                        .frame(width: 38, height: 38)
                    Image(systemName: "cloud.fill")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Theme.cyan)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("云端 API")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(L10n.t(app.cloud.enabled ? app.cloud.displayName : "DeepSeek / OpenAI / Claude / Gemini / Qwen / 自定义"))
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { app.cloud.enabled },
                    set: { app.setCloudEnabled($0) }
                ))
                .labelsHidden()
                .tint(Theme.cyan)
                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.9)) {
                        cloudExpanded.toggle()
                    }
                } label: {
                    Image(systemName: cloudExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.textTertiary)
                }
                .buttonStyle(.plain)
            }

            if cloudExpanded {
                Divider().overlay(Theme.hairline)

                Picker("服务商", selection: Binding(
                    get: { app.cloud.provider },
                    set: { app.selectCloudProvider($0) }
                )) {
                    ForEach(CloudProvider.allCases) { provider in
                        Label(provider.title, systemImage: provider.icon).tag(provider)
                    }
                }
                .pickerStyle(.menu)
                .tint(Theme.cyan)

                HStack(spacing: 7) {
                    if !app.providerPlugins.plugins.isEmpty {
                        Menu {
                            ForEach(app.providerPlugins.plugins) { plugin in
                                Button(plugin.name) {
                                    app.applyProviderPlugin(plugin)
                                }
                            }
                            Divider()
                            Button("重新扫描 Documents/Providers") {
                                app.providerPlugins.load()
                                app.banner = "Provider 插件：\(app.providerPlugins.plugins.count) 个"
                            }
                        } label: {
                            Label("Provider 插件", systemImage: "puzzlepiece.extension")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(Theme.cyan)
                        }
                    }
                    Button {
                        showPluginImporter = true
                    } label: {
                        Label("导入插件", systemImage: "square.and.arrow.down")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }

                if app.cloud.provider == .custom {
                    Picker("接口类别", selection: Binding(
                        get: { app.cloud.apiProtocol },
                        set: { app.cloud.apiProtocol = $0; app.saveCloud() }
                    )) {
                        ForEach(CloudAPIProtocol.allCases) { proto in
                            Text(L10n.t(proto.title)).tag(proto)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(Theme.cyan)
                    Text(L10n.t(app.cloud.apiProtocol.subtitle))
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.textTertiary)
                } else {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.seal")
                        Text(L10n.t("接口：") + app.cloud.provider.apiProtocol.title)
                    }
                    .font(.system(size: 9.5))
                    .foregroundStyle(Theme.textTertiary)
                }

                HStack(spacing: 8) {
                    Group {
                        if showKey {
                            TextField(app.cloud.provider.keyHint, text: Binding(
                                get: { app.cloud.apiKey },
                                set: { app.cloud.apiKey = $0 }
                            ))
                            .focused($cloudKeyFocused)
                        } else {
                            SecureField(app.cloud.provider.keyHint, text: Binding(
                                get: { app.cloud.apiKey },
                                set: { app.cloud.apiKey = $0 }
                            ))
                            .focused($cloudKeyFocused)
                        }
                    }
                    .font(.system(size: 11, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(9)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Theme.dynamicBlack(0.22)))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.hairline, lineWidth: 1))

                    Button {
                        showKey.toggle()
                    } label: {
                        Image(systemName: showKey ? "eye.slash" : "eye")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.textTertiary)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(Theme.dynamicWhite(0.04)))
                    }
                    .buttonStyle(.plain)
                }

                TextField(app.cloud.provider.defaultBaseURL.isEmpty ? "https://your-api.example.com/v1" : app.cloud.provider.defaultBaseURL, text: Binding(
                    get: { app.cloud.baseURL },
                    set: { app.cloud.baseURL = $0 }
                ))
                .font(.system(size: 10.5, design: .monospaced))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .padding(9)
                .background(RoundedRectangle(cornerRadius: 9).fill(Theme.dynamicBlack(0.22)))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.hairline, lineWidth: 1))

                HStack(spacing: 8) {
                    TextField(app.cloud.provider.defaultModel.isEmpty ? L10n.t("模型 ID") : app.cloud.provider.defaultModel, text: Binding(
                        get: { app.cloud.modelID },
                        set: { app.cloud.modelID = $0 }
                    ))
                    .font(.system(size: 10.5, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(9)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Theme.dynamicBlack(0.22)))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.hairline, lineWidth: 1))

                    if app.cloud.canConnect {
                        Button {
                            app.refreshCloudModels()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.cyan)
                                .frame(width: 30, height: 30)
                                .background(Circle().fill(Theme.dynamicWhite(0.04)))
                        }
                        .buttonStyle(.plain)
                    }

                    if !cloudModels.isEmpty {
                        Menu {
                            ForEach(cloudModels, id: \.self) { model in
                                Button(model) {
                                    app.cloud.modelID = model
                                    app.saveCloud()
                                }
                            }
                        } label: {
                            Image(systemName: "list.bullet")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.cyan)
                                .frame(width: 30, height: 30)
                                .background(Circle().fill(Theme.dynamicWhite(0.04)))
                        }
                    }
                }

                if app.cloud.canConnect && app.cloud.modelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("先填写合法 Base URL 和 Key，再点“探测模型”拉取上游模型列表，最后从菜单选择模型 ID。")
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.textTertiary)
                        .lineSpacing(2)
                }

                if let info = app.cloud.selectedModelInfo {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            MetricChip(icon: "text.alignleft", text: "\(info.contextText) ctx")
                            MetricChip(icon: "arrow.up.right", text: "\(info.outputText) out")
                            if info.supportsVision { MetricChip(icon: "eye", text: "视觉") }
                            if info.supportsPDF { MetricChip(icon: "doc.richtext", text: "PDF") }
                            if info.tools { MetricChip(icon: "wrench.and.screwdriver", text: "工具") }
                            if !info.reasoning.isEmpty { MetricChip(icon: "brain", text: "推理") }
                            if info.costInput > 0 || info.costOutput > 0 {
                                MetricChip(icon: "dollarsign.circle", text: info.costText)
                            }
                        }
                    }
                }

                HStack(spacing: 9) {
                    Button {
                        app.refreshCloudModels()
                    } label: {
                        Label("探测模型", systemImage: "antenna.radiowaves.left.and.right")
                    }
                    .buttonStyle(GhostButtonStyle())
                    .disabled(!app.cloud.canConnect)

                    Button {
                        app.testCloudConnection()
                    } label: {
                        Label("测试连接", systemImage: "bolt.horizontal.circle")
                    }
                    .buttonStyle(GhostButtonStyle())
                    .disabled(!app.cloud.isConfigured)

                    if !app.cloud.lastStatus.isEmpty {
                        Text(L10n.t(app.cloud.lastStatus))
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(app.cloud.lastStatus.hasPrefix("连接成功") ? Theme.mint : Theme.amber)
                            .lineLimit(2)
                    }
                    Spacer()
                }

                Text(L10n.t("API Key 保存在 Keychain。启用后聊天内容会发送给所选服务商；云端上下文按当前模型上限处理（最高 ") + "\(CloudSettings.contextTokenLimit / 1_000_000)M" + L10n.t(" tokens），本地上下文/KV 参数不参与云端请求。"))
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.textTertiary)
                    .lineSpacing(2)
            }
        }
        .card(radius: 18, padding: 14)
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(app.cloud.enabled ? Theme.cyan.opacity(0.28) : Theme.hairline, lineWidth: 1)
        )
    }

    private var recommendationCard: some View {
        let installed = app.installedIDs.contains(recommended.id)
        let loaded = app.loadedModelID == recommended.id && app.phase == .ready
        return VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("按本机内存推荐")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.mint)
                    Text(recommended.displayName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(L10n.t("\(String(format: "%.1f", Hardware.physicalGB))GB RAM · 预算约 \(String(format: "%.1f", ModelCatalog.currentBudgetGB))GB · \(L10n.t(recommended.capabilityText))"))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                }
                Spacer()
                FitBadge(model: recommended)
            }
            Text(recommended.localizedSummary)
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(2)
            HStack(spacing: 9) {
                if loaded {
                    Button {
                        app.selectedTab = 0
                    } label: {
                        Label("正在使用", systemImage: "checkmark.circle.fill")
                    }
                    .buttonStyle(GradientButtonStyle())
                } else if installed {
                    Button {
                        app.selectModel(recommended)
                        app.selectedTab = 0
                    } label: {
                        Label("使用推荐模型", systemImage: "bolt.fill")
                    }
                    .buttonStyle(GradientButtonStyle())
                } else {
                    Button {
                        app.startDownload(recommended)
                    } label: {
                        Label(L10n.t("下载推荐 · \(recommended.sizeText)"), systemImage: "arrow.down.circle.fill")
                    }
                    .buttonStyle(GradientButtonStyle())
                }
                Button("查看全部") {
                    showAllModels = true
                    filter = "全部"
                }
                .buttonStyle(GhostButtonStyle())
                Spacer()
            }
            Text("6GB（iPhone 12 Pro）起可跑 3B/4B Q4；8GB（M1 iPad / iPhone 15 Pro）推荐 7B-8B Q4；12GB+ 才推荐 9B 级。")
                .font(.system(size: 8.8))
                .foregroundStyle(Theme.textTertiary)
                .lineSpacing(2)
        }
        .card(radius: 18, padding: 14)
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Theme.mint.opacity(0.22), lineWidth: 1)
        )
    }

    private var modelSections: some View {
        let all = app.models.filter { !$0.id.hasPrefix("import-") }
        let capabilityFiltered: [LocalModel] = {
            switch filter {
            case "轻量": return all.filter { $0.estimatedLoadedGB <= 4.2 || $0.paramsB <= 4 }
            case "视觉": return all.filter { $0.capabilities.contains("视觉") }
            case "代码": return all.filter { $0.capabilities.contains("代码") }
            case "推理": return all.filter { $0.capabilities.contains("推理") }
            case "中文": return all.filter { $0.capabilities.contains("中文") }
            default: return all
            }
        }()
        let preferred = ["GLM", "Qwen", "Gemma", "Llama", "DeepSeek", "Mistral", "Phi", "MiniCPM", "SmolLM", "LFM", "OLMo", "Falcon", "TinyLlama"]
        let present = Array(Set(all.map(\.family)))
        let families = preferred.filter { present.contains($0) } + present.filter { !preferred.contains($0) }.sorted()
        let familyCounts = Dictionary(grouping: capabilityFiltered, by: \.family).mapValues(\.count)
        let filtered = familyFilter == "全部" ? capabilityFiltered : capabilityFiltered.filter { $0.family == familyFilter }
        let grouped = Dictionary(grouping: filtered, by: \.family)
        let activeFamilies = families.filter { grouped[$0] != nil }
        let perFamily = (familyFilter == "全部" && !showAllModels) ? 2 : Int.max
        let visibleCount = activeFamilies.reduce(0) { $0 + min(grouped[$1]?.count ?? 0, perFamily) }
        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "本地模型", subtitle: L10n.pick(zh: "\(all.count) 个 · 按 RAM 标注适配度", en: "\(all.count) models · RAM fit labeled"))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(["全部", "轻量", "视觉", "代码", "推理", "中文"], id: \.self) { item in
                        Button {
                            filter = item
                        } label: {
                            Text(L10n.t(item))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(filter == item ? Theme.mint : Theme.textSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(filter == item ? Theme.mint.opacity(0.12) : Theme.dynamicWhite(0.035)))
                                .overlay(Capsule().stroke(Theme.hairline, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            HStack(spacing: 6) {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
                Text(L10n.pick(zh: "模型分类", en: "Model family"))
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Theme.textTertiary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Button {
                        familyFilter = "全部"
                    } label: {
                        Text(L10n.t("全部") + " \(all.count)")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(familyFilter == "全部" ? Theme.cyan : Theme.textSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(familyFilter == "全部" ? Theme.cyan.opacity(0.14) : Theme.dynamicWhite(0.035)))
                            .overlay(Capsule().stroke(Theme.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    ForEach(families, id: \.self) { family in
                        Button {
                            familyFilter = family
                        } label: {
                            Text("\(family) \(familyCounts[family] ?? 0)")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(familyFilter == family ? Theme.cyan : Theme.textSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(familyFilter == family ? Theme.cyan.opacity(0.14) : Theme.dynamicWhite(0.035)))
                                .overlay(Capsule().stroke(Theme.hairline, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if filtered.isEmpty {
                Text(L10n.pick(zh: "当前筛选条件下没有可用模型", en: "No models match the current filters"))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity)
            }
            ForEach(activeFamilies, id: \.self) { family in
                let models = grouped[family] ?? []
                let shownModels = perFamily == Int.max ? models : Array(models.prefix(perFamily))
                HStack(spacing: 6) {
                    Text(family)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.cyan)
                    Text(L10n.pick(zh: "\(models.count) 个模型", en: "\(models.count) models"))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                    Spacer()
                }
                .padding(.top, 4)
                ForEach(shownModels) { model in
                    ModelRow(model: model)
                }
            }
            if visibleCount < filtered.count {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { showAllModels = true }
                } label: {
                    Text(L10n.pick(zh: "显示全部 \(filtered.count) 个模型", en: "Show all \(filtered.count) models"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.mint)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.dynamicWhite(0.035)))
                }
                .buttonStyle(.plain)
            } else if showAllModels && filtered.count > 4 {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { showAllModels = false }
                } label: {
                    Text(L10n.t("收起"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.mint)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.dynamicWhite(0.035)))
                }
                .buttonStyle(.plain)
            }

            let imported = app.models.filter { $0.id.hasPrefix("import-") }
            if !imported.isEmpty {
                SectionHeader(title: "已导入", subtitle: L10n.pick(zh: "\(imported.count) 个", en: "\(imported.count)"))
                ForEach(imported) { model in
                    ModelRow(model: model)
                }
            }
        }
    }

    private var systemModelCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Theme.cyan.opacity(0.12))
                        .frame(width: 38, height: 38)
                    Image(systemName: "apple.logo")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Theme.cyan)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Apple 系统模型")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(L10n.t(app.systemAvailability))
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.textTertiary)
                }
                Spacer()
                if !app.systemAvailable {
                    Button {
                        app.refreshSystemAvailability()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.textTertiary)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Theme.dynamicWhite(0.04)))
                    }
                    .buttonStyle(.plain)
                }
                Toggle("", isOn: Binding(
                    get: { app.settings.useSystemModel },
                    set: { app.setSystemMode($0) }
                ))
                .labelsHidden()
                .tint(Theme.cyan)
                .disabled(!app.systemAvailable && !app.settings.useSystemModel)
            }
            Text("由 iOS 调度 ANE/GPU，不占用 App 的 6.9GB 上限；适合轻量问答。切换会重置当前对话。")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(2)
            Button {
                showSystemHelp = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "questionmark.circle")
                    Text("如何使用 / 为什么不可用")
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Theme.cyan)
            }
            .buttonStyle(.plain)
            HStack(spacing: 6) {
                MetricChip(icon: "bolt.horizontal.circle", text: "ANE")
                MetricChip(icon: "internaldrive", text: "0 GB 下载")
                MetricChip(icon: "lock.shield", text: "系统沙盒")
            }
        }
        .card(radius: 18, padding: 14)
    }

    private var memoryNote: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("按实际 RAM 推荐", systemImage: "info.circle")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
            Text(L10n.t("App 识别到本机物理内存 \(String(format: "%.1f", Hardware.physicalGB))GB，扣除系统与进程开销后预算约 \(String(format: "%.1f", ModelCatalog.currentBudgetGB))GB。当前推荐 \(recommended.displayName)。6GB（iPhone 12 Pro）建议 3B/4B Q4；8GB（M1 iPad 8GB / iPhone 15 Pro）建议 7B-8B Q4；12GB+ 才建议 9B IQ4_XS；16GB iPad 可尝试 14B Q4。"))
                .font(.system(size: 11))
                .foregroundStyle(Theme.textTertiary)
                .lineSpacing(3)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Theme.dynamicWhite(0.028))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.hairline, lineWidth: 1))
        )
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("本地模型来自 ModelScope · 支持后台下载与断点续传")
            Text("社区模型的仓库/文件名可能随上游变化；下载失败可在“文件”App 导入任意 GGUF")
            Text("云端 API 支持 DeepSeek、OpenAI、Claude、Gemini、Qwen 和自定义 OpenAI/Anthropic/Gemini 兼容端点")
        }
        .font(.system(size: 9.5))
        .foregroundStyle(Theme.textTertiary)
        .padding(.horizontal, 4)
    }
}

private struct ModelRow: View {
    let model: LocalModel
    @Environment(AppState.self) private var app
    @State private var confirmDelete = false

    private var downloader: ModelDownloader { ModelDownloader.shared }

    var body: some View {
        let installed = app.installedIDs.contains(model.id)
        let loaded = app.loadedModelID == model.id && app.phase == .ready
        let state = downloader.state(for: model)

        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) {
                        Text(model.displayName)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                        if !model.badge.isEmpty {
                            Text(model.localizedBadge)
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(model.badge == "推荐" ? Color.black.opacity(0.85) : Theme.mint)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(model.badge == "推荐" ? Theme.mint : Theme.mint.opacity(0.12)))
                        }
                        if loaded {
                            Text("使用中")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(Theme.mint)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Theme.mint.opacity(0.12)))
                        }
                    }
                    Text(L10n.t("\(model.family) · \(model.paramsB > 0 ? String(format: "%.1fB", model.paramsB) : "GGUF") · \(model.quant) · \(model.isApproximateSize ? L10n.t("约 ") : "")\(model.sizeText) · \(L10n.t(model.capabilityText))"))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(2)
                }
                Spacer()
                FitBadge(model: model)
            }

            Text(model.localizedSummary)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(2.5)
                .fixedSize(horizontal: false, vertical: true)

            if installed {
                HStack(spacing: 9) {
                    Button {
                        app.selectModel(model)
                        app.selectedTab = 0
                    } label: {
                        Label(L10n.t(loaded ? "正在使用" : "使用"), systemImage: loaded ? "checkmark.circle.fill" : "bolt.fill")
                    }
                    .buttonStyle(GradientButtonStyle())
                    .disabled(loaded)

                    Button {
                        confirmDelete = true
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.textTertiary)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(Theme.dynamicWhite(0.04)))
                    }
                    .buttonStyle(.plain)

                    Spacer()
                    Text(L10n.t("约 \(String(format: "%.1f", model.estimatedLoadedGB))GB 加载"))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                }
            } else {
                downloadControls(state: state, model: model)
            }

            if model.hasProjector {
                projectorRow(model: model)
            }
        }
        .card(radius: 18, padding: 14)
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(model.badge == "推荐" ? Theme.mint.opacity(0.22) : Theme.hairline, lineWidth: 1)
        )
        .confirmationDialog(L10n.t("删除 \(model.shortName)？"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("删除模型", role: .destructive) { app.deleteModel(model) }
            Button("取消", role: .cancel) {}
        } message: {
            Text("文件会从本机删除，可重新下载。")
        }
    }

    @ViewBuilder
    private func projectorRow(model: LocalModel) -> some View {
        let hasProjector = ModelStore.hasProjector(model)
        let state = downloader.projectorState(for: model)
        VStack(spacing: 6) {
            Divider().overlay(Theme.hairline)
            HStack(spacing: 7) {
                Image(systemName: "eye.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(hasProjector ? Theme.mint : Theme.textTertiary)
                Text(L10n.t("视觉组件 F16 · \(model.projectorSizeText)"))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textSecondary)
                if hasProjector {
                    Text("已就绪")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Theme.mint)
                }
                Spacer()
                switch state.status {
                case .downloading:
                    Text("\(Int(state.fraction * 100))%")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Theme.mint)
                    Button("暂停") { app.pauseProjectorDownload(model) }
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.amber)
                        .buttonStyle(.plain)
                case .paused:
                    Button("继续") { app.resumeProjectorDownload(model) }
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(Theme.mint)
                        .buttonStyle(.plain)
                    Button("取消") { app.cancelProjectorDownload(model) }
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.textTertiary)
                        .buttonStyle(.plain)
                case .failed:
                    Button("重试") { app.startProjectorDownload(model) }
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(Theme.red)
                        .buttonStyle(.plain)
                default:
                    if !hasProjector {
                        Button("下载") { app.startProjectorDownload(model) }
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Theme.mint)
                            .buttonStyle(.plain)
                    }
                }
            }
            if state.status == .downloading {
                ProgressTrack(fraction: state.fraction, height: 3)
            }
            Text("下载后支持图片输入；9B 建议 4K 上下文以留出视觉内存。")
                .font(.system(size: 8.5))
                .foregroundStyle(Theme.textTertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func downloadControls(state: DownloadState, model: LocalModel) -> some View {
        switch state.status {
        case .downloading:
            VStack(alignment: .leading, spacing: 7) {
                ProgressTrack(fraction: state.fraction)
                HStack {
                    Text("\(ByteCountFormatter.string(fromByteCount: state.received, countStyle: .file)) / \(ByteCountFormatter.string(fromByteCount: max(state.total, model.expectedSizeBytes), countStyle: .file))")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                    Spacer()
                    Button("暂停") { app.pauseDownload(model) }
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.amber)
                        .buttonStyle(.plain)
                }
            }
        case .paused:
            HStack(spacing: 10) {
                Button("继续下载") { app.resumeDownload(model) }
                    .buttonStyle(GradientButtonStyle())
                Button("取消") { app.cancelDownload(model) }
                    .buttonStyle(GhostButtonStyle())
                Spacer()
            }
        case .failed:
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.t(state.message.isEmpty ? "下载失败" : state.message))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.red)
                    .lineLimit(2)
                HStack(spacing: 10) {
                    Button("重试") { app.startDownload(model) }
                        .buttonStyle(GradientButtonStyle())
                    Button("取消") { app.cancelDownload(model) }
                        .buttonStyle(GhostButtonStyle())
                }
            }
        default:
            HStack(spacing: 10) {
                Button {
                    app.startDownload(model)
                } label: {
                    Label(L10n.t("下载 · \(model.sizeText)"), systemImage: "arrow.down.circle.fill")
                }
                .buttonStyle(GradientButtonStyle())
                Spacer()
                Text(L10n.t("约 \(String(format: "%.1f", model.estimatedLoadedGB))GB 加载"))
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
    }
}
