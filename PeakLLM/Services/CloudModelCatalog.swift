import Foundation

/// models.dev 的离线精简目录（由 OpenCode 使用的同一数据源生成）。
/// 只在本地读取，不联网；上游 `/models` 探测失败时作为回退。
struct CloudModelInfo: Identifiable, Hashable {
    let id: String
    let name: String
    let family: String
    let context: Int
    let output: Int
    let inputs: [String]
    let tools: Bool
    let reasoning: [String]
    let attachment: Bool
    let costInput: Double
    let costOutput: Double
    let release: String
    let serviceTiers: [String]

    var supportsVision: Bool { inputs.contains("image") }
    var supportsPDF: Bool { inputs.contains("pdf") }
    var supportsAudio: Bool { inputs.contains("audio") }
    var supportsVideo: Bool { inputs.contains("video") }

    var contextText: String {
        context >= 1_000_000 ? String(format: "%.1fM", Double(context) / 1_000_000)
            : "\(context / 1024)K"
    }

    var outputText: String {
        output >= 1000 ? "\(output / 1000)K" : "\(output)"
    }

    var costText: String {
        if costInput == 0 && costOutput == 0 { return "—" }
        return String(format: "$%.2f / $%.2f", costInput, costOutput)
    }
}

private struct CloudModelsFile: Codable {
    let providers: [String: RawProvider]
}

private struct RawProvider: Codable {
    let name: String
    let baseURL: String
    let models: [String: RawModel]
}

private struct RawModel: Codable {
    let name: String
    let family: String
    let context: Int
    let output: Int
    let inputs: [String]
    let tools: Bool
    let reasoning: [String]
    let attachment: Bool
    let costInput: Double
    let costOutput: Double
    let release: String
    let serviceTiers: [String]?
}

enum CloudModelCatalog {
    private static let providers: [String: CloudProviderCatalog] = load()

    struct CloudProviderCatalog {
        let name: String
        let baseURL: String
        let models: [CloudModelInfo]
    }

    static func key(for provider: CloudProvider) -> String? {
        switch provider {
        case .openai: return "openai"
        case .anthropic: return "anthropic"
        case .gemini: return "google"
        case .deepseek: return "deepseek"
        case .qwen: return "alibaba"
        case .openrouter: return "openrouter"
        case .groq: return "groq"
        case .mistral: return "mistral"
        case .xai: return "xai"
        case .together: return "together"
        case .fireworks: return "fireworks-ai"
        case .cerebras: return "cerebras"
        case .deepinfra: return "deepinfra"
        case .moonshot: return "moonshotai"
        case .zai: return "zai"
        case .opencodeGo: return "opencode-go"
        case .custom: return nil
        }
    }

    static func info(for provider: CloudProvider, modelID: String) -> CloudModelInfo? {
        guard let key = key(for: provider) else { return nil }
        return providers[key]?.models.first { $0.id == modelID }
    }

    static func models(for provider: CloudProvider) -> [CloudModelInfo] {
        guard let key = key(for: provider) else { return [] }
        return providers[key]?.models ?? []
    }

    static func baseURL(for provider: CloudProvider) -> String? {
        guard let key = key(for: provider) else { return nil }
        return providers[key]?.baseURL
    }

    private static func load() -> [String: CloudProviderCatalog] {
        guard let url = Bundle.main.url(forResource: "CloudModels", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(CloudModelsFile.self, from: data) else {
            return [:]
        }
        var result: [String: CloudProviderCatalog] = [:]
        for (key, raw) in file.providers {
            let models = raw.models.map { id, value in
                CloudModelInfo(id: id,
                               name: value.name,
                               family: value.family,
                               context: value.context,
                               output: value.output,
                               inputs: value.inputs,
                               tools: value.tools,
                               reasoning: value.reasoning,
                               attachment: value.attachment,
                               costInput: value.costInput,
                               costOutput: value.costOutput,
                               release: value.release,
                               serviceTiers: value.serviceTiers ?? [])
            }
            .sorted { lhs, rhs in
                if lhs.release != rhs.release { return lhs.release > rhs.release }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
            result[key] = CloudProviderCatalog(name: raw.name, baseURL: raw.baseURL, models: models)
        }
        return result
    }
}
