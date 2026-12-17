import Foundation
import Security

// MARK: - Providers

enum CloudProvider: String, Codable, CaseIterable, Identifiable, Hashable {
    case deepseek
    case openai
    case anthropic
    case gemini
    case qwen
    case openrouter
    case groq
    case mistral
    case xai
    case together
    case fireworks
    case cerebras
    case deepinfra
    case moonshot
    case zai
    case opencodeGo
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .deepseek: return "DeepSeek"
        case .openai: return "OpenAI"
        case .anthropic: return "Claude"
        case .gemini: return "Gemini"
        case .qwen: return "Qwen"
        case .openrouter: return "OpenRouter"
        case .groq: return "Groq"
        case .mistral: return "Mistral"
        case .xai: return "xAI"
        case .together: return "Together AI"
        case .fireworks: return "Fireworks AI"
        case .cerebras: return "Cerebras"
        case .deepinfra: return "DeepInfra"
        case .moonshot: return "Moonshot / Kimi"
        case .zai: return "Z.AI / GLM"
        case .opencodeGo: return "OpenCode Go"
        case .custom: return L10n.t("自定义")
        }
    }

    var icon: String {
        switch self {
        case .deepseek: return "wave.3.right"
        case .openai: return "circle.hexagongrid"
        case .anthropic: return "a.circle"
        case .gemini: return "sparkle"
        case .qwen: return "q.circle"
        case .openrouter: return "arrow.triangle.branch"
        case .groq: return "bolt.horizontal.circle"
        case .mistral: return "wind"
        case .xai: return "x.square"
        case .together: return "person.2.circle"
        case .fireworks: return "sparkles"
        case .cerebras: return "cpu"
        case .deepinfra: return "server.rack"
        case .moonshot: return "moon.stars"
        case .zai: return "z.circle"
        case .opencodeGo: return "chevron.left.forwardslash.chevron.right"
        case .custom: return "slider.horizontal.3"
        }
    }

    var defaultBaseURL: String {
        if self != .custom, self != .qwen,
           let base = CloudModelCatalog.baseURL(for: self), !base.isEmpty {
            return base
        }
        switch self {
        case .deepseek: return "https://api.deepseek.com"
        case .openai: return "https://api.openai.com/v1"
        case .anthropic: return "https://api.anthropic.com"
        case .gemini: return "https://generativelanguage.googleapis.com"
        case .qwen: return "https://dashscope.aliyuncs.com/compatible-mode/v1"
        case .openrouter: return "https://openrouter.ai/api/v1"
        case .groq: return "https://api.groq.com/openai/v1"
        case .mistral: return "https://api.mistral.ai/v1"
        case .xai: return "https://api.x.ai/v1"
        case .together: return "https://api.together.xyz/v1"
        case .fireworks: return "https://api.fireworks.ai/inference/v1"
        case .cerebras: return "https://api.cerebras.ai/v1"
        case .deepinfra: return "https://api.deepinfra.com/v1/openai"
        case .moonshot: return "https://api.moonshot.ai/v1"
        case .zai: return "https://api.z.ai/api/paas/v4"
        case .opencodeGo: return "https://opencode.ai/inference/go/openai/v1"
        case .custom: return ""
        }
    }

    var defaultModel: String {
        switch self {
        case .deepseek: return "deepseek-flash"
        case .openai: return "gpt-6.2-sol"
        case .anthropic: return "claude-sonnet-5-5"
        case .gemini: return "gemini-4-hydrogen"
        case .qwen: return "qwen4-max"
        case .opencodeGo: return "deepseek-v4.1-flash"
        case .custom: return ""
        default:
            let catalog = CloudModelCatalog.models(for: self)
            return catalog.first(where: { $0.tools })?.id ?? catalog.first?.id ?? ""
        }
    }

    var models: [String] {
        let catalog = CloudModelCatalog.models(for: self).map(\.id)
        if !catalog.isEmpty { return catalog }
        switch self {
        case .deepseek: return ["deepseek-flash", "deepseek-v4-pro"]
        case .openai: return ["gpt-6.3-astra", "gpt-6.2-sol", "gpt-6.1-terra", "gpt-6-luna"]
        case .anthropic: return ["claude-fable-5-2", "claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5"]
        case .gemini: return ["gemini-4-carbon", "gemini-4-neon", "gemini-4-hydrogen", "gemini-3.8-flash"]
        case .qwen: return ["qwen4-max", "qwen3.8-max", "qwen3.8-flash", "qwen3-vl-plus"]
        case .opencodeGo: return ["deepseek-v4.1-flash", "deepseek-v4-pro", "glm-5.3", "glm-5.4",
                                  "kimi-k3", "kimi-k3.1-pro", "minimax-m4", "qwen3.8-max",
                                  "qwen3.8-flash", "grok-4.7", "gpt-6-luna", "claude-haiku-5-5"]
        case .custom: return []
        default: return []
        }
    }

    var keyHint: String {
        switch self {
        case .deepseek: return "sk-…（DeepSeek 开放平台）"
        case .openai: return "sk-…（OpenAI Platform）"
        case .anthropic: return "sk-ant-…（Anthropic Console）"
        case .gemini: return "AIza…（Google AI Studio）"
        case .qwen: return "sk-…（阿里云百炼 DashScope）"
        case .openrouter: return "sk-or-…（OpenRouter）"
        case .groq: return "gsk_…（Groq Console）"
        case .mistral: return "…（Mistral La Plateforme）"
        case .xai: return "xai-…（xAI Console）"
        case .together: return "…（Together AI）"
        case .fireworks: return "fw_…（Fireworks AI）"
        case .cerebras: return "csk-…（Cerebras）"
        case .deepinfra: return "…（DeepInfra）"
        case .moonshot: return "sk-…（Moonshot / Kimi）"
        case .zai: return "…（Z.AI / GLM）"
        case .opencodeGo: return "oc_sk_…（OpenCode Console）"
        case .custom: return "Bearer Token / x-api-key"
        }
    }

    var apiProtocol: CloudAPIProtocol {
        switch self {
        case .openai: return .openAIResponses
        case .anthropic: return .anthropic
        case .gemini: return .gemini
        case .opencodeGo: return .openAI
        case .custom: return .auto
        default: return .openAI
        }
    }

    var isOpenAICompatible: Bool {
        apiProtocol == .openAI || apiProtocol == .openAIResponses
    }
}

enum CloudAPIProtocol: String, Codable, CaseIterable, Identifiable, Hashable {
    case auto
    case openAI
    case openAIResponses
    case anthropic
    case gemini

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return L10n.t("自动识别")
        case .openAI: return L10n.t("OpenAI 兼容")
        case .openAIResponses: return "OpenAI Responses"
        case .anthropic: return "Anthropic"
        case .gemini: return "Gemini"
        }
    }

    var subtitle: String {
        switch self {
        case .auto: return L10n.t("按 URL / 返回格式尝试识别")
        case .openAI: return L10n.t("Chat Completions：DeepSeek / Qwen / OpenRouter / vLLM")
        case .openAIResponses: return L10n.t("OpenAI /v1/responses 官方请求流程")
        case .anthropic: return L10n.t("Anthropic /v1/messages 官方请求流程")
        case .gemini: return "Google Gemini generateContent"
        }
    }
}

enum CloudReasoningLevel: String, Codable, CaseIterable, Identifiable, Hashable {
    case none
    case minimal
    case low
    case medium
    case high
    case xhigh
    case max

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return L10n.t("关闭")
        case .minimal: return L10n.t("极简")
        case .low: return L10n.t("低")
        case .medium: return L10n.t("中")
        case .high: return L10n.t("高")
        case .xhigh: return L10n.t("极高")
        case .max: return L10n.t("最大")
        }
    }

    var detail: String {
        switch self {
        case .none: return L10n.t("不推理，最快")
        case .minimal: return L10n.t("近关闭")
        case .low: return L10n.t("省 token")
        case .medium: return L10n.t("日常均衡")
        case .high: return L10n.t("复杂任务")
        case .xhigh: return L10n.t("深度推理")
        case .max: return L10n.t("不计成本")
        }
    }
}

extension CloudProvider {
    func reasoningLevels(for model: String) -> [CloudReasoningLevel] {
        let id = model.lowercased()
        if let info = CloudModelCatalog.info(for: self, modelID: model), !info.reasoning.isEmpty {
            let mapped = info.reasoning.compactMap { CloudReasoningLevel(rawValue: $0) }
            if !mapped.isEmpty { return mapped }
        }
        switch self {
        case .openai:
            if id.hasPrefix("gpt-6.3") || id.hasPrefix("gpt-6.2") || id.hasPrefix("gpt-6-") {
                return [.low, .medium, .high, .xhigh, .max]
            }
            if id.hasPrefix("gpt-6-luna") {
                return [.low, .medium, .high]
            }
            if id.hasPrefix("gpt-6.1") || id.hasPrefix("gpt-5.6") {
                return [.low, .medium, .high, .xhigh]
            }
            if id.hasPrefix("gpt-5.5") {
                return [.none, .low, .medium, .high, .xhigh]
            }
            if id.hasPrefix("gpt-5.4") {
                return [.low, .medium, .high]
            }
            return [.low, .medium, .high]

        case .anthropic:
            if id.contains("-5-5") || id.contains("fable-5-2") {
                return [.low, .medium, .high, .xhigh, .max]
            }
            if id.contains("opus-4-8") || id.contains("opus-4-7") || id.contains("sonnet-4-6") {
                return [.low, .medium, .high, .xhigh, .max]
            }
            if id.contains("opus-4-6") {
                return [.low, .medium, .high, .max]
            }
            return [.low, .medium, .high]

        case .gemini:
            if id.contains("gemini-4-hydrogen") || id.contains("gemini-4-neon") {
                return [.low, .medium, .high, .xhigh]
            }
            if id.contains("gemini-4-carbon") || id.contains("gemini-3.8-flash") {
                return [.low, .medium, .high]
            }
            if id.contains("gemini-3.6-flash") {
                return [.minimal, .low, .medium, .high]
            }
            if id.contains("gemini-3.5-flash-lite") || id.contains("gemini-3.1-flash-lite") {
                return [.minimal, .low, .medium, .high]
            }
            return [.low, .medium, .high]

        case .deepseek:
            return [.none, .low, .high, .max]

        case .qwen:
            return [.none, .low, .medium, .xhigh]

        case .custom:
            return [.none, .minimal, .low, .medium, .high, .xhigh, .max]
        default:
            return [.low, .medium, .high]
        }
    }

    func defaultReasoningLevel(for model: String) -> CloudReasoningLevel {
        let id = model.lowercased()
        switch self {
        case .openai:
            return id.hasPrefix("gpt-5.4") ? .medium : .medium
        case .anthropic:
            if id.contains("opus-5-5") || id.contains("haiku-5-5") { return .medium }
            return .high
        case .gemini:
            if id.contains("gemini-4-hydrogen") || id.contains("gemini-4-neon") { return .high }
            if id.contains("gemini-4-carbon") || id.contains("gemini-3.8-flash") || id.contains("gemini-3.6-flash") { return .medium }
            if id.contains("flash-lite") { return .minimal }
            return .medium
        case .deepseek:
            return .high
        case .qwen:
            return .medium
        case .custom:
            return .medium
        default:
            return .medium
        }
    }
}


// MARK: - Settings

struct CloudSettings: Codable, Equatable {
    static let contextTokenLimit = 10_000_000
    var enabled = false
    var provider: CloudProvider = .deepseek
    var apiProtocol: CloudAPIProtocol = .auto
    var apiKey = ""
    var baseURL = ""
    var modelID = ""
    var temperature = 0.7
    var useForAgent = true
    var lastStatus = ""
    var availableModels: [String]? = nil
    /// nil 表示跟随服务商/模型的推荐默认值。
    var reasoningLevel: CloudReasoningLevel? = nil
    /// nil = 标准速度；可选值来自 models.dev 的 serviceTier。
    var serviceTier: String? = nil

    var supportedReasoningLevels: [CloudReasoningLevel] {
        if provider == .custom {
            switch effectiveProtocol {
            case .openAI, .openAIResponses:
                return [.low, .medium, .high, .xhigh, .max]
            case .anthropic:
                return [.low, .medium, .high, .xhigh, .max]
            case .gemini:
                return [.minimal, .low, .medium, .high, .xhigh]
            case .auto:
                return CloudReasoningLevel.allCases
            }
        }
        return provider.reasoningLevels(for: effectiveModelID)
    }

    enum CodingKeys: String, CodingKey {
        case enabled, provider, apiProtocol, apiKey, baseURL, modelID
        case temperature, useForAgent, lastStatus
        case availableModels, reasoningLevel, serviceTier
    }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        provider = try container.decodeIfPresent(CloudProvider.self, forKey: .provider) ?? .deepseek
        apiProtocol = try container.decodeIfPresent(CloudAPIProtocol.self, forKey: .apiProtocol) ?? .auto
        apiKey = try container.decodeIfPresent(String.self, forKey: .apiKey) ?? ""
        baseURL = try container.decodeIfPresent(String.self, forKey: .baseURL) ?? ""
        modelID = try container.decodeIfPresent(String.self, forKey: .modelID) ?? ""
        temperature = try container.decodeIfPresent(Double.self, forKey: .temperature) ?? 0.7
        useForAgent = try container.decodeIfPresent(Bool.self, forKey: .useForAgent) ?? true
        lastStatus = try container.decodeIfPresent(String.self, forKey: .lastStatus) ?? ""
        availableModels = try container.decodeIfPresent([String].self, forKey: .availableModels)
        reasoningLevel = try container.decodeIfPresent(CloudReasoningLevel.self, forKey: .reasoningLevel)
        serviceTier = try container.decodeIfPresent(String.self, forKey: .serviceTier)
    }

    var activeReasoningLevel: CloudReasoningLevel {
        if let reasoningLevel, supportedReasoningLevels.contains(reasoningLevel) {
            return reasoningLevel
        }
        if provider == .custom {
            return .medium
        }
        return provider.defaultReasoningLevel(for: effectiveModelID)
    }

    mutating func normalizeReasoningLevel() {
        if let reasoningLevel, !supportedReasoningLevels.contains(reasoningLevel) {
            self.reasoningLevel = nil
        }
    }

    var effectiveBaseURL: String {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        var value = trimmed.isEmpty ? provider.defaultBaseURL : trimmed
        if provider == .deepseek, value.hasPrefix("https://api.deepseek.com") {
            value = "https://api.deepseek.com"
        }
        if !value.isEmpty, !value.hasPrefix("http://"), !value.hasPrefix("https://") {
            value = "https://" + value
        }
        return value
    }

    var effectiveAPIKey: String {
        apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var effectiveModelID: String {
        let trimmed = modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        var value = trimmed.isEmpty ? provider.defaultModel : trimmed
        if provider == .deepseek {
            switch value.lowercased() {
            case "deepseek-chat", "deepseek-v3":
                value = "deepseek-flash"
            case "deepseek-reasoner", "deepseek-r1":
                value = "deepseek-v4-pro"
            default:
                break
            }
        }
        guard provider != .custom else { return value }
        let lowered = value.lowercased()
        let compatible: Bool
        switch provider {
        case .openai:
            compatible = lowered.hasPrefix("gpt") || lowered.hasPrefix("o") || lowered.hasPrefix("chatgpt")
        case .deepseek:
            compatible = lowered.hasPrefix("deepseek")
        case .anthropic:
            compatible = lowered.hasPrefix("claude")
        case .gemini:
            compatible = lowered.hasPrefix("gemini")
        case .qwen:
            compatible = lowered.hasPrefix("qwen") || lowered.hasPrefix("kimi") || lowered.hasPrefix("deepseek")
        default:
            compatible = true
        }
        return compatible ? value : provider.defaultModel
    }

    mutating func normalizeModelID() {
        let effective = effectiveModelID
        if modelID != effective { modelID = effective }
    }

    /// 自定义接入时：先看用户显式选择，再按 URL 猜测实际协议。
    var effectiveProtocol: CloudAPIProtocol {
        if provider != .custom {
            return provider.apiProtocol
        }
        if apiProtocol != .auto {
            return apiProtocol
        }
        let url = effectiveBaseURL.lowercased()
        if url.contains("anthropic") || url.contains("/v1/messages") {
            return .anthropic
        }
        if url.contains("/responses") {
            return .openAIResponses
        }
        if url.contains("generativelanguage") || url.contains("/v1beta") || url.contains(":generatecontent") {
            return .gemini
        }
        return .openAI
    }

    var displayName: String {
        "\(provider.title) · \(effectiveModelID)"
    }

    var canConnect: Bool {
        !effectiveAPIKey.isEmpty && !effectiveBaseURL.isEmpty && URL(string: effectiveBaseURL) != nil
    }

    var isConfigured: Bool {
        canConnect && !effectiveModelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 云端模型是否支持图片输入。文件输入统一转成文本，因此不受此限制。
    var supportsVision: Bool {
        if let info = CloudModelCatalog.info(for: provider, modelID: effectiveModelID) {
            return info.supportsVision
        }
        let id = effectiveModelID.lowercased()
        switch provider {
        case .openai:
            return !id.contains("embedding") && !id.contains("tts") && !id.contains("whisper")
        case .anthropic:
            return true
        case .gemini:
            return id.contains("gemini")
        case .deepseek:
            return id.contains("flash") || id.contains("vision") || id.contains("vl")
        case .qwen:
            return id.contains("vl") || id.contains("omni")
        case .custom:
            return true
        default:
            return true
        }
    }

    var selectedModelInfo: CloudModelInfo? {
        CloudModelCatalog.info(for: provider, modelID: effectiveModelID)
    }

    var contextLimit: Int {
        min(Self.contextTokenLimit, selectedModelInfo?.context ?? Self.contextTokenLimit)
    }

    var outputLimit: Int? {
        selectedModelInfo?.output
    }

    var supportedServiceTiers: [String] {
        switch provider {
        case .openai, .anthropic, .groq:
            return selectedModelInfo?.serviceTiers ?? []
        default:
            return []
        }
    }

    var activeServiceTier: String? {
        if let serviceTier, supportedServiceTiers.contains(serviceTier) {
            return serviceTier
        }
        return nil
    }

    mutating func normalizeServiceTier() {
        if let serviceTier, !supportedServiceTiers.contains(serviceTier) {
            self.serviceTier = nil
        }
    }

    static func load() -> CloudSettings {
        guard let data = CloudKeychain.load(),
              var decoded = try? JSONDecoder().decode(CloudSettings.self, from: data) else {
            return CloudSettings()
        }
        decoded.normalizeModelID()
        return decoded
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        CloudKeychain.save(data)
    }
}

private enum CloudKeychain {
    private static let service = "com.peakllm.cloud"
    private static let account = "settings"

    static func load() -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess else { return nil }
        return item as? Data
    }

    static func save(_ data: Data) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        // 只更新 value；不要把 kSecAttrAccessible 放进 update，部分系统版本会返回 errSecParam，
        // 导致只有第一次写入成功、后续输入被截断。
        let update: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecSuccess { return }

        if status != errSecItemNotFound {
            EngineLog.shared.add("Cloud Keychain update failed: \(status)，重建条目")
            SecItemDelete(query as CFDictionary)
        }
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let addStatus = SecItemAdd(add as CFDictionary, nil)
        if addStatus != errSecSuccess {
            EngineLog.shared.add("Cloud Keychain add failed: \(addStatus)")
        }
    }
}

// MARK: - Engine

struct CloudRunResult {
    var text: String
    var promptTokens: Int
    var outputTokens: Int
    var ttft: Double
    var totalTime: Double
    var costUSD: Double? = nil
    /// 归一化停止原因：stop / length / tool_calls / content_filter
    var finishReason: String? = nil
    /// 推理模型返回的思考过程（reasoning_content / thinking / reasoning summary）。
    var reasoning: String = ""
}

/// 原生 function/tool schema。OpenAI Responses、Chat Completions、
/// Anthropic Messages、Gemini functionDeclarations 共用同一份定义。
struct CloudToolSpec {
    let name: String
    let description: String
    let parameters: [String: Any]
}

enum CloudError: LocalizedError {
    case missingKey
    case invalidURL
    case http(Int, String)
    case api(String)
    case empty
    case cancelled

    var errorDescription: String? {
        switch self {
        case .missingKey: return "请先在模型页填写云端 API Key"
        case .invalidURL: return "API Base URL 无效"
        case .http(let status, let body): return "HTTP \(status)：\(String(body.prefix(300)))"
        case .api(let message): return message
        case .empty: return "云端没有返回内容"
        case .cancelled: return "已取消"
        }
    }
}

final class CloudEngine: @unchecked Sendable {
    private var task: Task<CloudRunResult, Error>?

    /// OpenCode Go 网关要求请求头 `x-opencode-session`（缺失返回 400 MissingSessionID），
    /// 用于路由与 prompt cache 复用；同一安装内保持稳定，其他服务商不发送。
    private static let opencodeSessionID: String = {
        let key = "peakllm.opencodeGo.session"
        if let existing = UserDefaults.standard.string(forKey: key), !existing.isEmpty {
            return existing
        }
        let generated = "ses_peakllm_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        UserDefaults.standard.set(generated, forKey: key)
        return generated
    }()

    func cancel() {
        task?.cancel()
        task = nil
    }

    func stream(settings: CloudSettings,
                system: String,
                messages: [ChatMessage],
                onToken: @escaping (String) -> Void,
                onReasoning: ((String) -> Void)? = nil,
                completion: @escaping (Result<CloudRunResult, Error>) -> Void) {
        task?.cancel()
        let task = Task { [settings, system, messages] in
            try await self.run(settings: settings,
                               system: system,
                               messages: messages,
                               maxTokens: nil,
                               stream: true,
                               onToken: onToken,
                               onReasoning: onReasoning)
        }
        self.task = task
        Task {
            do {
                let result = try await task.value
                await MainActor.run { completion(.success(result)) }
            } catch {
                await MainActor.run { completion(.failure(Self.normalize(error))) }
            }
        }
    }

    func complete(settings: CloudSettings,
                  system: String,
                  messages: [ChatMessage],
                  maxTokens: Int = 0,
                  tools: [CloudToolSpec] = []) async throws -> String {
        try await completeResult(settings: settings, system: system, messages: messages,
                                 maxTokens: maxTokens, tools: tools).text
    }

    func completeResult(settings: CloudSettings,
                        system: String,
                        messages: [ChatMessage],
                        maxTokens: Int = 0,
                        tools: [CloudToolSpec] = []) async throws -> CloudRunResult {
        _ = maxTokens
        task?.cancel()
        let task = Task { [settings, system, messages] in
            // 云端不设固定输出上限：交给服务商/模型自身的最大输出能力处理。
            try await self.run(settings: settings,
                               system: system,
                               messages: messages,
                               maxTokens: nil,
                               stream: false,
                               onToken: nil,
                               tools: tools)
        }
        self.task = task
        do {
            return try await task.value
        } catch {
            throw Self.normalize(error)
        }
    }

    private static func normalizeFinishReason(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        switch raw.lowercased() {
        case "length", "max_tokens", "max_output_tokens", "incomplete", "max_output":
            return "length"
        case "content_filter", "refusal", "safety", "recitation", "blocklist", "prohibited_content", "spii":
            return "content_filter"
        case "tool_calls", "tool_use", "function_call", "function_calls":
            return "tool_calls"
        case "stop", "end_turn", "stop_sequence", "completed", "eos", "finish_reason_stop":
            return "stop"
        default:
            return "stop"
        }
    }

    /// 从服务商 /models 端点拉取当前可用模型，避免内置列表过期。
    func listModels(settings: CloudSettings) async throws -> [String] {
        guard !settings.effectiveAPIKey.isEmpty else {
            throw CloudError.missingKey
        }
        let protocolKind = settings.effectiveProtocol
        let base = settings.effectiveBaseURL
        var request: URLRequest
        switch protocolKind {
        case .openAI, .openAIResponses:
            guard let url = Self.modelsURL(base: base) else { throw CloudError.invalidURL }
            request = URLRequest(url: url)
            request.setValue("Bearer \(settings.effectiveAPIKey)", forHTTPHeaderField: "Authorization")
        case .anthropic:
            guard let url = Self.anthropicModelsURL(base: base) else { throw CloudError.invalidURL }
            request = URLRequest(url: url)
            request.setValue(settings.effectiveAPIKey, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        case .gemini, .auto:
            guard let url = Self.geminiModelsURL(base: base) else { throw CloudError.invalidURL }
            request = URLRequest(url: url)
            request.setValue(settings.effectiveAPIKey, forHTTPHeaderField: "x-goog-api-key")
        }
        if settings.provider == .opencodeGo {
            request.setValue(Self.opencodeSessionID, forHTTPHeaderField: "x-opencode-session")
        }
        request.httpMethod = "GET"
        request.timeoutInterval = 30
        let (data, response) = try await URLSession.shared.data(for: request)
        try validate(response: response, data: data)
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }
        var ids: [String] = []
        if let dataList = object["data"] as? [[String: Any]] {
            ids = dataList.compactMap { $0["id"] as? String }
        } else if let models = object["models"] as? [[String: Any]] {
            ids = models.compactMap { item in
                guard var name = item["name"] as? String else { return nil }
                if name.hasPrefix("models/") { name.removeFirst("models/".count) }
                return name
            }
        }
        return Array(Set(ids)).sorted()
    }

    private static func modelsURL(base: String) -> URL? {
        var trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        if trimmed.hasSuffix("/models") { return URL(string: trimmed) }
        if trimmed.hasSuffix("/chat/completions") {
            trimmed = String(trimmed.dropLast("/chat/completions".count))
        }
        if trimmed.hasSuffix("/openai") || trimmed.contains("/api/paas/") {
            return URL(string: trimmed + "/models")
        }
        if trimmed.contains("api.deepseek.com") && !trimmed.contains("/v1") {
            return URL(string: trimmed + "/models")
        }
        if trimmed.hasSuffix("/v1") { return URL(string: trimmed + "/models") }
        return URL(string: trimmed + "/v1/models")
    }

    private static func anthropicModelsURL(base: String) -> URL? {
        var trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        if trimmed.hasSuffix("/v1/models") { return URL(string: trimmed) }
        if trimmed.hasSuffix("/v1/messages") {
            trimmed = String(trimmed.dropLast("/messages".count))
        }
        return URL(string: trimmed + "/v1/models")
    }

    private static func geminiModelsURL(base: String) -> URL? {
        var trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        let root = trimmed.contains("/v1beta") ? trimmed : trimmed + "/v1beta"
        return URL(string: root + "/models")
    }

    private static func normalize(_ error: Error) -> Error {
        if error is CancellationError { return CloudError.cancelled }
        if let urlError = error as? URLError, urlError.code == .cancelled {
            return CloudError.cancelled
        }
        return error
    }

    // MARK: Request

    private func run(settings: CloudSettings,
                     system: String,
                     messages: [ChatMessage],
                     maxTokens: Int?,
                     stream: Bool,
                     onToken: ((String) -> Void)?,
                     onReasoning: ((String) -> Void)? = nil,
                     tools: [CloudToolSpec] = []) async throws -> CloudRunResult {
        guard !settings.effectiveAPIKey.isEmpty else {
            throw CloudError.missingKey
        }
        let request = try makeRequest(settings: settings,
                                      system: system,
                                      messages: messages,
                                      maxTokens: maxTokens,
                                      stream: stream,
                                      tools: tools)
        EngineLog.shared.add("CLOUD \(settings.provider.rawValue) · \(settings.effectiveModelID) · reasoning=\(settings.activeReasoningLevel.rawValue) · \(request.url?.absoluteString ?? "?")")
        EngineLog.shared.add("CLOUD 发送请求 · \(stream ? "流式" : "非流式") · timeout=\(Int(request.timeoutInterval))s · 输出上限=\(maxTokens.map(String.init) ?? "无限制")")

        let maxRetries = 5
        for attempt in 0...maxRetries {
            let started = Date()
            var emitted = false
            let token: ((String) -> Void)? = onToken.map { callback in
                { piece in
                    emitted = true
                    callback(piece)
                }
            }
            let reasoning: ((String) -> Void)? = onReasoning.map { callback in
                { piece in
                    emitted = true
                    callback(piece)
                }
            }
            do {
                var result: CloudRunResult
                if stream {
                    let (bytes, response) = try await URLSession.shared.bytes(for: request)
                    try await validate(response: response, bytes: bytes)
                    result = try await parseStream(protocol: settings.effectiveProtocol,
                                                   bytes: bytes,
                                                   started: started,
                                                   onToken: token,
                                                   onReasoning: reasoning)
                } else {
                    let (data, response) = try await URLSession.shared.data(for: request)
                    if let http = response as? HTTPURLResponse {
                        EngineLog.shared.add("CLOUD HTTP \(http.statusCode) · \(String(format: "%.2f", Date().timeIntervalSince(started)))s · \(data.count)B")
                    }
                    try validate(response: response, data: data)
                    result = try parseResponse(protocol: settings.effectiveProtocol,
                                               data: data,
                                               started: started,
                                               tools: tools)
                }
                if let info = settings.selectedModelInfo {
                    result.costUSD = (Double(result.promptTokens) * info.costInput
                                      + Double(result.outputTokens) * info.costOutput) / 1_000_000
                }
                return result
            } catch {
                if error is CancellationError { throw error }
                EngineLog.shared.add("CLOUD 失败（第 \(attempt + 1) 次，\(String(format: "%.2f", Date().timeIntervalSince(started)))s）：\(error.localizedDescription)")
                guard attempt < maxRetries, !emitted, Self.shouldRetry(error) else { throw error }
                EngineLog.shared.add("CLOUD 重试 \(attempt + 1)/\(maxRetries)：\(error.localizedDescription)")
                // 借鉴 deepseek-harness llm-retry：指数退避 + 对称抖动，上限 10 秒，并响应取消。
                let base = min(0.5 * pow(2.0, Double(attempt)), 10.0)
                let jitter = 0.9 + Double.random(in: 0...0.2)
                let delay = min(base * jitter, 10.0)
                try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
        }
        throw CloudError.empty
    }

    private static func shouldRetry(_ error: Error) -> Bool {
        if let cloud = error as? CloudError {
            switch cloud {
            case .cancelled: return false
            case .empty: return true
            case .http(let status, _): return status == 429 || (500...599).contains(status)
            default: return false
            }
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .cancelled, .badURL, .unsupportedURL: return false
            case .timedOut, .networkConnectionLost, .notConnectedToInternet,
                 .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed,
                 .resourceUnavailable, .internationalRoamingOff, .dataNotAllowed,
                 .callIsActive, .secureConnectionFailed,
                 .cannotLoadFromNetwork, .backgroundSessionRequiresSharedContainer:
                return true
            default: return false
            }
        }
        return false
    }

    private func makeRequest(settings: CloudSettings,
                             system: String,
                             messages: [ChatMessage],
                             maxTokens: Int?,
                             stream: Bool,
                             tools: [CloudToolSpec]) throws -> URLRequest {
        let base = settings.effectiveBaseURL
        let model = settings.effectiveModelID
        var request: URLRequest
        var body: [String: Any]

        var allowedImageIDs = Set<UUID>()
        for message in messages.reversed() where message.imageJPEG != nil {
            if allowedImageIDs.count >= 2 { break }
            allowedImageIDs.insert(message.id)
        }
        func imageData(_ message: ChatMessage) -> Data? {
            allowedImageIDs.contains(message.id) ? message.imageJPEG : nil
        }

        switch settings.effectiveProtocol {
        case .openAIResponses:
            guard let url = Self.responsesURL(base: base) else { throw CloudError.invalidURL }
            request = URLRequest(url: url)
            request.setValue("Bearer \(settings.effectiveAPIKey)", forHTTPHeaderField: "Authorization")

            var input: [[String: Any]] = []
            for message in messages where message.role != .system {
                let text = message.content.trimmingCharacters(in: .whitespacesAndNewlines)
                let role = message.role == .assistant ? "assistant" : "user"
                if role == "assistant" {
                    guard !text.isEmpty else { continue }
                    input.append(["role": role, "content": text])
                } else {
                    var parts: [[String: Any]] = []
                    if !text.isEmpty {
                        parts.append(["type": "input_text", "text": text])
                    }
                    if let image = imageData(message) {
                        parts.append(["type": "input_image",
                                      "image_url": Self.imageDataURL(image)])
                    }
                    guard !parts.isEmpty else { continue }
                    input.append(["role": role, "content": parts])
                }
            }
            body = [
                "model": model,
                "instructions": system,
                "input": input,
                "stream": stream,
                "store": false
            ]
            if let maxTokens { body["max_output_tokens"] = maxTokens }
            if settings.provider != .custom || settings.reasoningLevel != nil {
                body["reasoning"] = ["effort": settings.activeReasoningLevel.rawValue]
            }
            if let tier = settings.activeServiceTier {
                body["service_tier"] = tier
            }
            if !tools.isEmpty {
                body["tools"] = tools.map {
                    ["type": "function", "name": $0.name,
                     "description": $0.description, "parameters": $0.parameters]
                }
                body["tool_choice"] = "auto"
            }

        case .openAI:
            guard let url = Self.openAIURL(base: base) else { throw CloudError.invalidURL }
            request = URLRequest(url: url)
            request.setValue("Bearer \(settings.effectiveAPIKey)", forHTTPHeaderField: "Authorization")

            var payload: [[String: Any]] = []
            if !system.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                payload.append(["role": "system", "content": system])
            }
            for message in messages where message.role != .system {
                let role = message.role == .assistant ? "assistant" : "user"
                let text = message.content.trimmingCharacters(in: .whitespacesAndNewlines)
                if role == "assistant" {
                    if !text.isEmpty { payload.append(["role": role, "content": text]) }
                } else if let image = imageData(message) {
                    var parts: [[String: Any]] = []
                    if !text.isEmpty { parts.append(["type": "text", "text": text]) }
                    parts.append(["type": "image_url",
                                  "image_url": ["url": Self.imageDataURL(image)]])
                    payload.append(["role": role, "content": parts])
                } else if !text.isEmpty {
                    payload.append(["role": role, "content": text])
                }
            }
            body = [
                "model": model,
                "messages": payload,
                "stream": stream,
                "temperature": settings.temperature
            ]
            if let maxTokens { body["max_tokens"] = maxTokens }
            let level = settings.activeReasoningLevel
            if settings.provider == .openai {
                body["reasoning_effort"] = level.rawValue
            } else if settings.provider == .deepseek {
                body["thinking"] = ["type": level == .none ? "disabled" : "enabled"]
                if level != .none { body["reasoning_effort"] = level.rawValue }
            } else if settings.provider == .qwen {
                body["enable_thinking"] = level != .none
                if level != .none { body["reasoning_effort"] = level.rawValue }
            } else if settings.reasoningLevel != nil {
                // 自定义 OpenAI 兼容端点：未手动选择时不发额外字段，避免不兼容。
                body["reasoning_effort"] = level.rawValue
            }
            if settings.provider == .openai &&
                (model.hasPrefix("gpt-6") || model.hasPrefix("gpt-5") || model.hasPrefix("o")) {
                if let maxTokens { body["max_completion_tokens"] = maxTokens }
                body.removeValue(forKey: "max_tokens")
                if model.hasPrefix("o") { body.removeValue(forKey: "temperature") }
            }
            if let tier = settings.activeServiceTier,
               settings.provider == .openai || settings.provider == .groq {
                body["service_tier"] = tier
            }
            if !tools.isEmpty {
                body["tools"] = tools.map {
                    ["type": "function",
                     "function": ["name": $0.name,
                                  "description": $0.description,
                                  "parameters": $0.parameters]]
                }
                body["tool_choice"] = "auto"
            }

        case .anthropic:
            guard let url = Self.anthropicURL(base: base) else { throw CloudError.invalidURL }
            request = URLRequest(url: url)
            request.setValue(settings.effectiveAPIKey, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")

            var payload: [[String: Any]] = []
            for message in messages where message.role != .system {
                let text = message.content.trimmingCharacters(in: .whitespacesAndNewlines)
                if message.role == .assistant {
                    if !text.isEmpty { payload.append(["role": "assistant", "content": text]) }
                    continue
                }
                var blocks: [[String: Any]] = []
                if !text.isEmpty { blocks.append(["type": "text", "text": text]) }
                if let image = imageData(message) {
                    blocks.append(["type": "image",
                                   "source": ["type": "base64",
                                              "media_type": "image/jpeg",
                                              "data": image.base64EncodedString()]])
                }
                if !blocks.isEmpty { payload.append(["role": "user", "content": blocks]) }
            }
            // Anthropic Messages API 要求必填 max_tokens：未指定时使用该模型目录里的
            // 最大输出能力，而不是人为截断到 4K。
            let anthropicMaxTokens = max(256, maxTokens ?? settings.selectedModelInfo?.output ?? 64_000)
            body = [
                "model": model,
                "system": system,
                "messages": payload,
                "max_tokens": anthropicMaxTokens,
                "temperature": settings.temperature,
                "stream": stream
            ]
            if settings.provider != .custom || settings.reasoningLevel != nil {
                let level = settings.activeReasoningLevel
                body["output_config"] = ["effort": level.rawValue]
                let id = model.lowercased()
                let adaptive = id.contains("-5-5") || id.contains("fable-5-2")
                    || id.contains("opus-5") || id.contains("sonnet-5") || id.contains("haiku-5")
                    || id.contains("opus-4-8") || id.contains("opus-4-7")
                    || id.contains("sonnet-4-6") || id.contains("opus-4-6")
                if adaptive {
                    body["thinking"] = ["type": "adaptive"]
                }
            }
            if let tier = settings.activeServiceTier {
                if tier == "fast" {
                    body["speed"] = "fast"
                } else {
                    body["service_tier"] = tier
                }
            }
            if !tools.isEmpty {
                body["tools"] = tools.map {
                    ["name": $0.name,
                     "description": $0.description,
                     "input_schema": $0.parameters]
                }
            }

        case .gemini, .auto:
            guard let url = Self.geminiURL(base: base, model: model, stream: stream) else {
                throw CloudError.invalidURL
            }
            request = URLRequest(url: url)
            request.setValue(settings.effectiveAPIKey, forHTTPHeaderField: "x-goog-api-key")

            var contents: [[String: Any]] = []
            for message in messages where message.role != .system {
                let text = message.content.trimmingCharacters(in: .whitespacesAndNewlines)
                var parts: [[String: Any]] = []
                if !text.isEmpty { parts.append(["text": text]) }
                if message.role != .assistant, let image = imageData(message) {
                    parts.append(["inlineData": ["mimeType": "image/jpeg",
                                                "data": image.base64EncodedString()]])
                }
                guard !parts.isEmpty else { continue }
                contents.append(["role": message.role == .assistant ? "model" : "user",
                                 "parts": parts])
            }
            var generationConfig: [String: Any] = [
                "temperature": settings.temperature
            ]
            if let maxTokens { generationConfig["maxOutputTokens"] = maxTokens }
            if settings.provider != .custom || settings.reasoningLevel != nil {
                let level = settings.activeReasoningLevel
                if level == .none {
                    generationConfig["thinkingConfig"] = ["thinkingBudget": 0]
                } else {
                    generationConfig["thinkingConfig"] = ["thinkingLevel": level.rawValue]
                }
            }
            body = [
                "systemInstruction": ["parts": [["text": system]]],
                "contents": contents,
                "generationConfig": generationConfig
            ]
            if !tools.isEmpty {
                body["tools"] = [["functionDeclarations": tools.map {
                    ["name": $0.name,
                     "description": $0.description,
                     "parameters": Self.geminiSchema($0.parameters)]
                }]]
            }
        }

        request.httpMethod = "POST"
        request.timeoutInterval = stream ? 180 : 90
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("PeakLLM/1.0 (iPhone; iOS 27)", forHTTPHeaderField: "User-Agent")
        if settings.provider == .opencodeGo {
            request.setValue(Self.opencodeSessionID, forHTTPHeaderField: "x-opencode-session")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    private static func openAIURL(base: String) -> URL? {
        var trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        if trimmed.hasSuffix("/chat/completions") { return URL(string: trimmed) }
        if trimmed.hasSuffix("/openai") || trimmed.contains("/api/paas/") {
            return URL(string: trimmed + "/chat/completions")
        }
        if trimmed.contains("api.deepseek.com") && !trimmed.contains("/v1") {
            return URL(string: trimmed + "/chat/completions")
        }
        if trimmed.hasSuffix("/v1") { return URL(string: trimmed + "/chat/completions") }
        return URL(string: trimmed + "/v1/chat/completions")
    }

    private static func geminiSchema(_ value: Any) -> Any {
        if let dictionary = value as? [String: Any] {
            var result: [String: Any] = [:]
            for (key, item) in dictionary {
                if key == "type", let type = item as? String {
                    result[key] = type.uppercased()
                } else {
                    result[key] = geminiSchema(item)
                }
            }
            return result
        }
        if let array = value as? [Any] {
            return array.map { geminiSchema($0) }
        }
        return value
    }

    private static func imageDataURL(_ data: Data) -> String {
        "data:image/jpeg;base64,\(data.base64EncodedString())"
    }

    private static func responsesURL(base: String) -> URL? {
        var trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        if trimmed.hasSuffix("/responses") { return URL(string: trimmed) }
        if trimmed.hasSuffix("/chat/completions") {
            trimmed = String(trimmed.dropLast("/chat/completions".count))
        }
        if trimmed.contains("api.openai.com") && !trimmed.contains("/v1") {
            return URL(string: trimmed + "/v1/responses")
        }
        if trimmed.hasSuffix("/v1") { return URL(string: trimmed + "/responses") }
        return URL(string: trimmed + "/v1/responses")
    }

    private static func anthropicURL(base: String) -> URL? {
        var trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        if trimmed.contains("/v1/messages") { return URL(string: trimmed) }
        return URL(string: trimmed + "/v1/messages")
    }

    private static func geminiURL(base: String, model: String, stream: Bool) -> URL? {
        var trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        let root = trimmed.contains("/v1beta") ? trimmed : trimmed + "/v1beta"
        let encoded = model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? model
        let action = stream ? "streamGenerateContent?alt=sse" : "generateContent"
        return URL(string: "\(root)/models/\(encoded):\(action)")
    }

    // MARK: Response

    private func validate(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200...299).contains(http.statusCode) else {
            let body = String(decoding: data, as: UTF8.self)
            EngineLog.shared.add("CLOUD HTTP \(http.statusCode): \(String(body.prefix(300)))")
            throw CloudError.http(http.statusCode, body)
        }
    }

    private func validate(response: URLResponse, bytes: URLSession.AsyncBytes) async throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200...299).contains(http.statusCode) else {
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                if data.count > 4096 { break }
            }
            let body = String(decoding: data, as: UTF8.self)
            EngineLog.shared.add("CLOUD HTTP \(http.statusCode): \(String(body.prefix(300)))")
            throw CloudError.http(http.statusCode, body)
        }
    }

    private func parseStream(protocol apiProtocol: CloudAPIProtocol,
                             bytes: URLSession.AsyncBytes,
                             started: Date,
                             onToken: ((String) -> Void)?,
                             onReasoning: ((String) -> Void)?) async throws -> CloudRunResult {
        var text = ""
        var promptTokens = 0
        var outputTokens = 0
        var firstTokenAt: Date?
        var finishReason: String?

        for try await line in bytes.lines {
            if Task.isCancelled { throw CloudError.cancelled }
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("data:") else { continue }
            let payload = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" { break }
            guard let data = payload.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                continue
            }
            if let error = object["error"] as? [String: Any],
               let message = (error["message"] as? String) ?? (error["error"] as? String) {
                throw CloudError.api(message)
            }

            var delta = ""
            switch apiProtocol {
            case .openAIResponses:
                if let type = object["type"] as? String {
                    if type == "response.output_text.delta",
                       let piece = object["delta"] as? String {
                        delta = piece
                    } else if type == "response.reasoning_summary_text.delta",
                              let piece = object["delta"] as? String {
                        onReasoning?(piece)
                    } else if type == "response.completed",
                              let response = object["response"] as? [String: Any] {
                        if let usage = response["usage"] as? [String: Any] {
                            promptTokens = (usage["input_tokens"] as? NSNumber)?.intValue ?? promptTokens
                            outputTokens = (usage["output_tokens"] as? NSNumber)?.intValue ?? outputTokens
                        }
                        if let details = response["incomplete_details"] as? [String: Any],
                           (details["reason"] as? String)?.contains("token") == true {
                            finishReason = "length"
                        } else if (response["status"] as? String) == "incomplete" {
                            finishReason = "length"
                        } else {
                            finishReason = "stop"
                        }
                    } else if type == "response.incomplete" {
                        finishReason = "length"
                    } else if type == "response.failed" {
                        let response = object["response"] as? [String: Any]
                        let error = response?["error"] as? [String: Any]
                        throw CloudError.api((error?["message"] as? String) ?? "OpenAI Responses 请求失败")
                    }
                }

            case .openAI:
                if let choices = object["choices"] as? [[String: Any]],
                   let choice = choices.first {
                    if let value = choice["delta"] as? [String: Any] {
                        delta = (value["content"] as? String) ?? ""
                        if let reasoning = value["reasoning_content"] as? String, !reasoning.isEmpty {
                            onReasoning?(reasoning)
                        }
                    }
                    if let rawFinish = choice["finish_reason"] as? String {
                        finishReason = Self.normalizeFinishReason(rawFinish)
                    }
                }
                if let usage = object["usage"] as? [String: Any] {
                    promptTokens = (usage["prompt_tokens"] as? NSNumber)?.intValue ?? promptTokens
                    outputTokens = (usage["completion_tokens"] as? NSNumber)?.intValue ?? outputTokens
                }

            case .anthropic:
                if let type = object["type"] as? String {
                    if type == "content_block_delta",
                       let value = object["delta"] as? [String: Any] {
                        if let piece = value["text"] as? String {
                            delta = piece
                        } else if let thinking = value["thinking"] as? String, !thinking.isEmpty {
                            onReasoning?(thinking)
                        }
                    } else if type == "message_start",
                              let message = object["message"] as? [String: Any],
                              let usage = message["usage"] as? [String: Any] {
                        promptTokens = (usage["input_tokens"] as? NSNumber)?.intValue ?? promptTokens
                    } else if type == "message_delta" {
                        if let delta = object["delta"] as? [String: Any],
                           let rawFinish = delta["stop_reason"] as? String {
                            finishReason = Self.normalizeFinishReason(rawFinish)
                        }
                        if let usage = object["usage"] as? [String: Any] {
                            outputTokens = (usage["output_tokens"] as? NSNumber)?.intValue ?? outputTokens
                        }
                    }
                }

            case .gemini, .auto:
                if let candidates = object["candidates"] as? [[String: Any]],
                   let candidate = candidates.first {
                    if let content = candidate["content"] as? [String: Any],
                       let parts = content["parts"] as? [[String: Any]] {
                        for part in parts {
                            guard let piece = part["text"] as? String else { continue }
                            if part["thought"] as? Bool == true {
                                onReasoning?(piece)
                            } else {
                                delta += piece
                            }
                        }
                    }
                    if let rawFinish = candidate["finishReason"] as? String {
                        finishReason = Self.normalizeFinishReason(rawFinish)
                    }
                }
                if let feedback = object["promptFeedback"] as? [String: Any],
                   feedback["blockReason"] != nil {
                    finishReason = "content_filter"
                }
                if let usage = object["usageMetadata"] as? [String: Any] {
                    promptTokens = (usage["promptTokenCount"] as? NSNumber)?.intValue ?? promptTokens
                    outputTokens = (usage["candidatesTokenCount"] as? NSNumber)?.intValue ?? outputTokens
                }
            }

            if !delta.isEmpty {
                if firstTokenAt == nil { firstTokenAt = Date() }
                text += delta
                onToken?(delta)
            }
        }

        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CloudError.empty
        }
        let elapsed = Date().timeIntervalSince(started)
        if finishReason == nil, text.isEmpty {
            throw CloudError.empty
        }
        return CloudRunResult(text: text,
                              promptTokens: promptTokens,
                              outputTokens: outputTokens > 0 ? outputTokens : max(1, text.count / 3),
                              ttft: firstTokenAt.map { $0.timeIntervalSince(started) } ?? elapsed,
                              totalTime: elapsed,
                              finishReason: finishReason)
    }

    private func nativeToolCall(protocol apiProtocol: CloudAPIProtocol,
                                object: [String: Any]) -> String? {
        // 借鉴 deepseek-harness：一次模型响应可包含多个工具调用，按模型顺序全部保留。
        var collected: [String] = []
        func add(name: String, args: [String: Any]) {
            if let call = Self.jsonToolCall(name: name, args: args) { collected.append(call) }
        }
        switch apiProtocol {
        case .openAIResponses:
            if let output = object["output"] as? [[String: Any]] {
                for item in output where (item["type"] as? String) == "function_call" {
                    guard let name = item["name"] as? String else { continue }
                    let args = (item["arguments"] as? String).flatMap(Self.jsonObject) ?? [:]
                    add(name: name, args: args)
                }
            }

        case .openAI:
            if let choices = object["choices"] as? [[String: Any]],
               let message = choices.first?["message"] as? [String: Any] {
                if let calls = message["tool_calls"] as? [[String: Any]] {
                    for call in calls {
                        guard let function = call["function"] as? [String: Any],
                              let name = function["name"] as? String else { continue }
                        let args = (function["arguments"] as? String).flatMap(Self.jsonObject) ?? [:]
                        add(name: name, args: args)
                    }
                }
                if collected.isEmpty,
                   let function = message["function_call"] as? [String: Any],
                   let name = function["name"] as? String {
                    let args = (function["arguments"] as? String).flatMap(Self.jsonObject) ?? [:]
                    add(name: name, args: args)
                }
            }

        case .anthropic:
            if let content = object["content"] as? [[String: Any]] {
                for block in content where (block["type"] as? String) == "tool_use" {
                    guard let name = block["name"] as? String else { continue }
                    let args = block["input"] as? [String: Any] ?? [:]
                    add(name: name, args: args)
                }
            }

        case .gemini, .auto:
            if let candidates = object["candidates"] as? [[String: Any]],
               let candidate = candidates.first,
               let content = candidate["content"] as? [String: Any],
               let parts = content["parts"] as? [[String: Any]] {
                for part in parts {
                    guard let call = part["functionCall"] as? [String: Any],
                          let name = call["name"] as? String else { continue }
                    let args = call["args"] as? [String: Any] ?? [:]
                    add(name: name, args: args)
                }
            }
        }
        if collected.isEmpty { return nil }
        return collected.count == 1 ? collected[0] : "[" + collected.joined(separator: ",") + "]"
    }

    private static func jsonObject(_ string: String) -> [String: Any]? {
        guard let data = string.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return object
    }

    private static func jsonToolCall(name: String, args: [String: Any]) -> String? {
        var object = args
        object["tool"] = name
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// 从非流式响应中提取推理过程（DeepSeek reasoning_content、OpenAI Responses reasoning summary、
    /// Anthropic thinking、Gemini thought parts 等）。
    private static func extractReasoning(protocol apiProtocol: CloudAPIProtocol, object: [String: Any]) -> String {
        var reasoning = ""
        switch apiProtocol {
        case .openAIResponses:
            if let output = object["output"] as? [[String: Any]] {
                for item in output where (item["type"] as? String) == "reasoning" {
                    if let summary = item["summary"] as? [[String: Any]] {
                        reasoning += summary.compactMap { $0["text"] as? String }.joined()
                    }
                    if let content = item["content"] as? [[String: Any]] {
                        reasoning += content.compactMap { $0["text"] as? String }.joined()
                    }
                }
            }
        case .openAI:
            if let choices = object["choices"] as? [[String: Any]],
               let choice = choices.first,
               let message = choice["message"] as? [String: Any] {
                for key in ["reasoning_content", "reasoning", "thinking"] {
                    if let value = message[key] as? String, !value.isEmpty {
                        reasoning = value
                        break
                    }
                }
            }
        case .anthropic:
            if let content = object["content"] as? [[String: Any]] {
                reasoning = content.filter {
                    let type = $0["type"] as? String
                    return type == "thinking" || type == "reasoning"
                }.compactMap { ($0["thinking"] as? String) ?? ($0["text"] as? String) }.joined()
            }
        case .gemini, .auto:
            if let candidates = object["candidates"] as? [[String: Any]],
               let candidate = candidates.first,
               let content = candidate["content"] as? [String: Any],
               let parts = content["parts"] as? [[String: Any]] {
                reasoning = parts.filter { ($0["thought"] as? Bool) == true }
                    .compactMap { $0["text"] as? String }.joined()
            }
        }
        return reasoning.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func parseResponse(protocol apiProtocol: CloudAPIProtocol,
                               data: Data,
                               started: Date,
                               tools: [CloudToolSpec]) throws -> CloudRunResult {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CloudError.empty
        }
        if let error = object["error"] as? [String: Any],
           let message = (error["message"] as? String) ?? (error["error"] as? String) {
            throw CloudError.api(message)
        }

        var text = ""
        var reasoning = ""
        var promptTokens = 0
        var outputTokens = 0

        if !tools.isEmpty, let native = nativeToolCall(protocol: apiProtocol, object: object) {
            let elapsed = Date().timeIntervalSince(started)
            let earlyReasoning = Self.extractReasoning(protocol: apiProtocol, object: object)
            return CloudRunResult(text: native,
                                  promptTokens: 0,
                                  outputTokens: 0,
                                  ttft: elapsed,
                                  totalTime: elapsed,
                                  finishReason: "tool_calls",
                                  reasoning: earlyReasoning)
        }

        var finishReason: String?
        switch apiProtocol {
        case .openAIResponses:
            if let outputText = object["output_text"] as? String {
                text = outputText
            } else if let output = object["output"] as? [[String: Any]] {
                for item in output {
                    let type = item["type"] as? String ?? ""
                    if type == "reasoning" {
                        if let summary = item["summary"] as? [[String: Any]] {
                            reasoning += summary.compactMap { $0["text"] as? String }.joined()
                        }
                        if let content = item["content"] as? [[String: Any]] {
                            reasoning += content.compactMap { $0["text"] as? String }.joined()
                        }
                    } else if let content = item["content"] as? [[String: Any]] {
                        text += content.compactMap { $0["text"] as? String }.joined()
                    }
                }
            }
            if let details = object["incomplete_details"] as? [String: Any],
               (details["reason"] as? String)?.contains("token") == true {
                finishReason = "length"
            } else if (object["status"] as? String) == "incomplete" {
                finishReason = "length"
            } else {
                finishReason = "stop"
            }
            if let usage = object["usage"] as? [String: Any] {
                promptTokens = (usage["input_tokens"] as? NSNumber)?.intValue ?? 0
                outputTokens = (usage["output_tokens"] as? NSNumber)?.intValue ?? 0
            }

        case .openAI:
            if let choices = object["choices"] as? [[String: Any]],
               let choice = choices.first {
                if let message = choice["message"] as? [String: Any] {
                    if let value = message["content"] as? String {
                        text = value
                    } else if let parts = message["content"] as? [[String: Any]] {
                        text = parts.compactMap { $0["text"] as? String }.joined()
                    }
                    if let value = message["reasoning_content"] as? String, !value.isEmpty {
                        reasoning = value
                    } else if let value = message["reasoning"] as? String, !value.isEmpty {
                        reasoning = value
                    } else if let value = message["thinking"] as? String, !value.isEmpty {
                        reasoning = value
                    }
                }
                if let rawFinish = choice["finish_reason"] as? String {
                    finishReason = Self.normalizeFinishReason(rawFinish)
                }
            }
            if let usage = object["usage"] as? [String: Any] {
                promptTokens = (usage["prompt_tokens"] as? NSNumber)?.intValue ?? 0
                outputTokens = (usage["completion_tokens"] as? NSNumber)?.intValue ?? 0
            }

        case .anthropic:
            if let content = object["content"] as? [[String: Any]] {
                text = content.filter { ($0["type"] as? String) == "text" }.compactMap { $0["text"] as? String }.joined()
                reasoning = content.filter { ($0["type"] as? String) == "thinking" || ($0["type"] as? String) == "reasoning" }
                    .compactMap { ($0["thinking"] as? String) ?? ($0["text"] as? String) }.joined()
            }
            if let rawFinish = object["stop_reason"] as? String {
                finishReason = Self.normalizeFinishReason(rawFinish)
            }
            if let usage = object["usage"] as? [String: Any] {
                promptTokens = (usage["input_tokens"] as? NSNumber)?.intValue ?? 0
                outputTokens = (usage["output_tokens"] as? NSNumber)?.intValue ?? 0
            }

        case .gemini, .auto:
            if let candidates = object["candidates"] as? [[String: Any]],
               let candidate = candidates.first {
                if let content = candidate["content"] as? [String: Any],
                   let parts = content["parts"] as? [[String: Any]] {
                    let thoughtParts = parts.filter { ($0["thought"] as? Bool) == true }
                    let answerParts = parts.filter { ($0["thought"] as? Bool) != true }
                    text = answerParts.compactMap { $0["text"] as? String }.joined()
                    reasoning = thoughtParts.compactMap { $0["text"] as? String }.joined()
                }
                if let rawFinish = candidate["finishReason"] as? String {
                    finishReason = Self.normalizeFinishReason(rawFinish)
                }
            }
            if let feedback = object["promptFeedback"] as? [String: Any], feedback["blockReason"] != nil {
                finishReason = "content_filter"
            }
            if let usage = object["usageMetadata"] as? [String: Any] {
                promptTokens = (usage["promptTokenCount"] as? NSNumber)?.intValue ?? 0
                outputTokens = (usage["candidatesTokenCount"] as? NSNumber)?.intValue ?? 0
            }
        }

        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CloudError.empty
        }
        let elapsed = Date().timeIntervalSince(started)
        return CloudRunResult(text: text,
                              promptTokens: promptTokens,
                              outputTokens: outputTokens > 0 ? outputTokens : max(1, text.count / 3),
                              ttft: elapsed,
                              totalTime: elapsed,
                              finishReason: finishReason,
                              reasoning: reasoning.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
