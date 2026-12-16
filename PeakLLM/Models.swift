import Foundation

enum ChatRole: String, Codable {
    case system
    case user
    case assistant
}

struct GenerationStats: Codable, Equatable {
    var promptTokens: Int = 0
    var outputTokens: Int = 0
    var promptTPS: Double = 0
    var decodeTPS: Double = 0
    var ttft: Double = 0
    var totalTime: Double = 0
    var costUSD: Double? = nil
}

struct ChatToolStep: Codable, Hashable {
    var kind: String
    var title: String
    var detail: String
}

/// 最终交付文件（用于在回答下方渲染带打开方式菜单的文件卡片）。
struct DeliverableFile: Codable, Hashable, Identifiable {
    var path: String
    var name: String
    var note: String? = nil
    var id: String { path }
}

struct ChatMessage: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var role: ChatRole
    var content: String = ""
    var reasoning: String = ""
    var stats: GenerationStats?
    var createdAt: Date = Date()
    var isError: Bool = false
    var isStreaming: Bool = false
    var imageJPEG: Data? = nil
    var imageName: String? = nil
    var fileText: String? = nil
    var fileName: String? = nil
    var toolSteps: [ChatToolStep]? = nil
    var deliverables: [DeliverableFile]? = nil

    var hasImage: Bool { imageJPEG != nil }

    static func user(_ text: String) -> ChatMessage {
        ChatMessage(role: .user, content: text)
    }

    static func assistantStreaming() -> ChatMessage {
        ChatMessage(role: .assistant, isStreaming: true)
    }
}

struct LocalModel: Identifiable, Hashable {
    let id: String
    let displayName: String
    let shortName: String
    let repository: String
    let filename: String
    let bytes: Int64
    let paramsB: Double
    let quant: String
    let estimatedLoadedGB: Double
    let badge: String
    let summary: String
    let citation: String
    var family: String = "Qwen"
    var capabilities: [String] = ["文本"]
    var sizeHintBytes: Int64 = 0
    var downloadURLString: String? = nil
    var summaryEn: String = ""
    var badgeEn: String = ""

    var remoteURL: URL {
        if let downloadURLString, let url = URL(string: downloadURLString) {
            return url
        }
        return URL(string: "https://modelscope.cn/models/\(repository)/resolve/master/\(filename)")!
    }

    var expectedSizeBytes: Int64 {
        bytes > 0 ? bytes : sizeHintBytes
    }

    var isApproximateSize: Bool {
        bytes == 0 && sizeHintBytes > 0
    }

    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: expectedSizeBytes, countStyle: .file)
    }

    var capabilityText: String {
        capabilities.joined(separator: " · ")
    }

    var localizedSummary: String {
        summaryEn.isEmpty ? L10n.t(summary) : L10n.pick(zh: summary, en: summaryEn)
    }

    var localizedBadge: String {
        badgeEn.isEmpty ? L10n.t(badge) : L10n.pick(zh: badge, en: badgeEn)
    }
}

enum ModelFitLabel {
    case perfect
    case tight
    case over

    var text: String {
        switch self {
        case .perfect: return "完美适配"
        case .tight: return "内存紧张"
        case .over: return "超出上限"
        }
    }
}

enum ModelCatalog {
    static var recommendedID: String {
        recommended(forRAMGB: Hardware.physicalGB).id
    }

    static let core: [LocalModel] = [
        LocalModel(
            id: "qwen35-9b-iq4xs",
            displayName: "Qwen3.5 9B · IQ4_XS",
            shortName: "Qwen3.5 9B",
            repository: "unsloth/Qwen3.5-9B-GGUF",
            filename: "Qwen3.5-9B-IQ4_XS.gguf",
            bytes: 5_168_653_536,
            paramsB: 9.0,
            quant: "IQ4_XS",
            estimatedLoadedGB: 6.1,
            badge: "推荐",
            summary: "9B 旗舰密度，量化后约 5.2GB；保留 8K 上下文的余量，是这台 12GB 机器上质量与稳定性的最佳平衡。",
            citation: "Unsloth Dynamic 2.0 · Qwen3.5"
        ),
        LocalModel(
            id: "qwen35-9b-q4km",
            displayName: "Qwen3.5 9B · Q4_K_M",
            shortName: "Qwen3.5 9B 高画质",
            repository: "unsloth/Qwen3.5-9B-GGUF",
            filename: "Qwen3.5-9B-Q4_K_M.gguf",
            bytes: 5_680_522_464,
            paramsB: 9.0,
            quant: "Q4_K_M",
            estimatedLoadedGB: 6.6,
            badge: "画质",
            summary: "标准 Q4_K_M，比 IQ4_XS 略精细，但加载后接近 6.7GB；建议 4K 上下文，8K 有被系统回收的风险。",
            citation: "Unsloth · Qwen3.5"
        ),
        LocalModel(
            id: "qwen35-9b-q3km",
            displayName: "Qwen3.5 9B · Q3_K_M",
            shortName: "Qwen3.5 9B 长上下文",
            repository: "unsloth/Qwen3.5-9B-GGUF",
            filename: "Qwen3.5-9B-Q3_K_M.gguf",
            bytes: 4_673_643_744,
            paramsB: 9.0,
            quant: "Q3_K_M",
            estimatedLoadedGB: 5.6,
            badge: "长文",
            summary: "省出约 1GB 内存，可把上下文拉到 16K；适合长文档对话，代价是高密度推理略有损失。",
            citation: "Unsloth · Qwen3.5"
        ),
        LocalModel(
            id: "qwen35-4b-q5km",
            displayName: "Qwen3.5 4B · Q5_K_M",
            shortName: "Qwen3.5 4B",
            repository: "unsloth/Qwen3.5-4B-GGUF",
            filename: "Qwen3.5-4B-Q5_K_M.gguf",
            bytes: 3_143_656_608,
            paramsB: 4.0,
            quant: "Q5_K_M",
            estimatedLoadedGB: 4.0,
            badge: "轻快",
            summary: "4B 但量化更精细，响应明显更快；适合日常问答、改写和翻译，长链推理交给 9B。",
            citation: "Unsloth · Qwen3.5"
        ),
        LocalModel(
            id: "qwen35-08b-q4km",
            displayName: "Qwen3.5 0.8B · Q4_K_M",
            shortName: "Qwen3.5 0.8B",
            repository: "unsloth/Qwen3.5-0.8B-GGUF",
            filename: "Qwen3.5-0.8B-Q4_K_M.gguf",
            bytes: 532_517_120,
            paramsB: 0.8,
            quant: "Q4_K_M",
            estimatedLoadedGB: 1.1,
            badge: "极速",
            summary: "半 GB 的即开即用模型，用来验证链路、做草稿或离线小工具；让它写长文会力不从心。",
            citation: "Unsloth · Qwen3.5"
        )
    ]

    /// 社区常见 GGUF 模型。部分仓库/文件名为社区约定，若上游改名可在
    /// “文件”App 中直接导入 GGUF；大小是估算值，用于按 RAM 推荐和进度显示。
    static let extended: [LocalModel] = [
        approx("qwen35-4b-q4km", "Qwen3.5 4B · Q4_K_M", "Qwen3.5 4B 轻量",
               repo: "unsloth/Qwen3.5-4B-GGUF", file: "Qwen3.5-4B-Q4_K_M.gguf",
               sizeGB: 2.5, params: 4, quant: "Q4_K_M", loadGB: 3.1,
               badge: "6GB 推荐", family: "Qwen", caps: ["文本", "视觉"],
               summary: "4B Q4 是 6GB 机型（iPhone 12 Pro / M1 iPad 8GB 也可）最稳的起点，速度和质量平衡，支持视觉投影。",
               citation: "Unsloth · Qwen3.5"),
        approx("qwen3-8b-q4km", "Qwen3 8B · Q4_K_M", "Qwen3 8B",
               repo: "Qwen/Qwen3-8B-GGUF", file: "Qwen3-8B-Q4_K_M.gguf",
               sizeGB: 5.03, params: 8, quant: "Q4_K_M", loadGB: 5.6,
               badge: "8GB 推荐", family: "Qwen", caps: ["文本", "推理"],
               summary: "8B 通用模型，8GB RAM 设备（iPhone 15 Pro / M1 iPad 8GB）的主力选择；12GB 设备可跑但不如 9B 密度高。",
               citation: "Qwen 官方 · ModelScope"),
        approx("qwen3-4b-q4km", "Qwen3 4B · Q4_K_M", "Qwen3 4B",
               repo: "Qwen/Qwen3-4B-GGUF", file: "Qwen3-4B-Q4_K_M.gguf",
               sizeGB: 2.5, params: 4, quant: "Q4_K_M", loadGB: 3.1,
               badge: "轻量", family: "Qwen", caps: ["文本", "推理"],
               summary: "通用 4B 推理模型，适合 6GB 设备和中低内存 iPad；响应快，适合日常问答和工具调用。",
               citation: "Qwen 官方 · ModelScope"),
        approx("qwen3-1.7b-q4km", "Qwen3 1.7B · Q4_K_M", "Qwen3 1.7B",
               repo: "unsloth/Qwen3-1.7B-GGUF", file: "Qwen3-1.7B-Q4_K_M.gguf",
               sizeGB: 1.107, params: 1.7, quant: "Q4_K_M", loadGB: 1.5,
               badge: "低内存", family: "Qwen", caps: ["文本", "推理"],
               summary: "4GB RAM 设备也能运行的轻量模型，适合草稿、摘要和离线小工具。",
               citation: "Qwen 官方 · ModelScope"),
        approx("qwen3-0.6b-q4km", "Qwen3 0.6B · Q4_K_M", "Qwen3 0.6B",
               repo: "unsloth/Qwen3-0.6B-GGUF", file: "Qwen3-0.6B-Q4_K_M.gguf",
               sizeGB: 0.397, params: 0.6, quant: "Q4_K_M", loadGB: 0.8,
               badge: "极速", family: "Qwen", caps: ["文本"],
               summary: "最低门槛的文本模型，用于验证链路和极速草稿；不适合复杂推理。",
               citation: "Qwen 官方 · ModelScope"),
        approx("qwen25-14b-q4km", "Qwen2.5 14B · Q4_K_M", "Qwen2.5 14B",
               repo: "bartowski/Qwen2.5-14B-Instruct-GGUF", file: "Qwen2.5-14B-Instruct-Q4_K_M.gguf",
               sizeGB: 8.988, params: 14, quant: "Q4_K_M", loadGB: 9.6,
               badge: "16GB 推荐", family: "Qwen", caps: ["文本", "长文"],
               summary: "14B 需要 16GB RAM 的 iPad / Mac 级设备；质量明显高于 9B，但 iPhone 12GB 不建议尝试。",
               citation: "Qwen 官方 · ModelScope"),
        approx("qwen25-7b-q4km", "Qwen2.5 7B · Q4_K_M", "Qwen2.5 7B",
               repo: "bartowski/Qwen2.5-7B-Instruct-GGUF", file: "Qwen2.5-7B-Instruct-Q4_K_M.gguf",
               sizeGB: 4.683, params: 7, quant: "Q4_K_M", loadGB: 5.3,
               badge: "通用", family: "Qwen", caps: ["文本", "中文"],
               summary: "成熟稳定的 7B 中文模型，8GB 设备可尝试 4K 上下文；适合写作、总结和翻译。",
               citation: "Qwen 官方 · ModelScope"),
        approx("qwen25-3b-q4km", "Qwen2.5 3B · Q4_K_M", "Qwen2.5 3B",
               repo: "bartowski/Qwen2.5-3B-Instruct-GGUF", file: "Qwen2.5-3B-Instruct-Q4_K_M.gguf",
               sizeGB: 1.930, params: 3, quant: "Q4_K_M", loadGB: 2.5,
               badge: "6GB 入门", family: "Qwen", caps: ["文本", "中文"],
               summary: "3B 中文模型，6GB 设备上比 4B 更宽裕；适合作为 iPhone 12 Pro 的保守选择。",
               citation: "Qwen 官方 · ModelScope"),
        approx("qwen25-coder-7b-q4km", "Qwen2.5 Coder 7B · Q4_K_M", "Qwen2.5 Coder 7B",
               repo: "Qwen/Qwen2.5-Coder-7B-Instruct-GGUF", file: "qwen2.5-coder-7b-instruct-q4_k_m.gguf",
               sizeGB: 4.7, params: 7, quant: "Q4_K_M", loadGB: 5.3,
               badge: "代码", family: "Qwen", caps: ["代码", "文本"],
               summary: "代码补全、重构和解释的社区常用模型；8GB 以上设备可用，搭配工作区工具效果更好。",
               citation: "Qwen 官方 · ModelScope"),
        approx("qwen25-coder-3b-q4km", "Qwen2.5 Coder 3B · Q4_K_M", "Qwen2.5 Coder 3B",
               repo: "Qwen/Qwen2.5-Coder-3B-Instruct-GGUF", file: "qwen2.5-coder-3b-instruct-q4_k_m.gguf",
               sizeGB: 2.0, params: 3, quant: "Q4_K_M", loadGB: 2.6,
               badge: "代码轻量", family: "Qwen", caps: ["代码", "文本"],
               summary: "6GB 设备可用的代码模型，适合小脚本、正则和单文件修改。",
               citation: "Qwen 官方 · ModelScope"),
        approx("llama31-8b-q4km", "Llama 3.1 8B · Q4_K_M", "Llama 3.1 8B",
               repo: "unsloth/Llama-3.1-8B-Instruct-GGUF", file: "Llama-3.1-8B-Instruct-Q4_K_M.gguf",
               sizeGB: 4.9, params: 8, quant: "Q4_K_M", loadGB: 5.5,
               badge: "英文", family: "Llama", caps: ["文本", "英文"],
               summary: "Meta 8B 通用模型，英文和多语言表现稳定；中文能力弱于 Qwen，适合英文对话。",
               citation: "Unsloth · Llama 3.1"),
        approx("llama32-3b-q4km", "Llama 3.2 3B · Q4_K_M", "Llama 3.2 3B",
               repo: "unsloth/Llama-3.2-3B-Instruct-GGUF", file: "Llama-3.2-3B-Instruct-Q4_K_M.gguf",
               sizeGB: 2.0, params: 3, quant: "Q4_K_M", loadGB: 2.6,
               badge: "英文轻量", family: "Llama", caps: ["文本", "英文"],
               summary: "轻量英文 3B，适合低内存设备和快速英文问答。",
               citation: "Unsloth · Llama 3.2"),
        approx("llama32-1b-q4km", "Llama 3.2 1B · Q4_K_M", "Llama 3.2 1B",
               repo: "unsloth/Llama-3.2-1B-Instruct-GGUF", file: "Llama-3.2-1B-Instruct-Q4_K_M.gguf",
               sizeGB: 0.8, params: 1, quant: "Q4_K_M", loadGB: 1.2,
               badge: "极速英文", family: "Llama", caps: ["文本", "英文"],
               summary: "1B 级英文模型，启动快，适合离线分类、改写和极低内存设备。",
               citation: "Unsloth · Llama 3.2"),
        approx("gemma3-12b-q4km", "Gemma 3 12B · Q4_K_M", "Gemma 3 12B",
               repo: "unsloth/gemma-3-12b-it-GGUF", file: "gemma-3-12b-it-Q4_K_M.gguf",
               sizeGB: 7.3, params: 12, quant: "Q4_K_M", loadGB: 8.0,
               badge: "16GB", family: "Gemma", caps: ["文本", "多语言", "视觉"],
               summary: "Google Gemma 3 12B，多语言和长文能力强；需要 16GB RAM 设备，12GB iPhone 不推荐。",
               citation: "Unsloth · Gemma 3"),
        approx("gemma3-4b-q4km", "Gemma 3 4B · Q4_K_M", "Gemma 3 4B",
               repo: "unsloth/gemma-3-4b-it-GGUF", file: "gemma-3-4b-it-Q4_K_M.gguf",
               sizeGB: 2.5, params: 4, quant: "Q4_K_M", loadGB: 3.1,
               badge: "多语言", family: "Gemma", caps: ["文本", "多语言", "视觉"],
               summary: "4B 多语言模型，适合 6-8GB 设备；中文表现取决于提示词，工具调用不如 Qwen 稳定。",
               citation: "Unsloth · Gemma 3"),
        approx("gemma3-1b-q4km", "Gemma 3 1B · Q4_K_M", "Gemma 3 1B",
               repo: "unsloth/gemma-3-1b-it-GGUF", file: "gemma-3-1b-it-Q4_K_M.gguf",
               sizeGB: 0.8, params: 1, quant: "Q4_K_M", loadGB: 1.2,
               badge: "极速", family: "Gemma", caps: ["文本", "多语言"],
               summary: "1B 级多语言模型，适合低内存设备和快速草稿。",
               citation: "Unsloth · Gemma 3"),
        approx("phi4-mini-q4km", "Phi-4 mini 3.8B · Q4_K_M", "Phi-4 mini",
               repo: "unsloth/Phi-4-mini-instruct-GGUF", file: "Phi-4-mini-instruct-Q4_K_M.gguf",
               sizeGB: 2.5, params: 3.8, quant: "Q4_K_M", loadGB: 3.1,
               badge: "推理轻量", family: "Phi", caps: ["文本", "推理"],
               summary: "微软 Phi-4 mini，数学和逻辑推理在 4B 级别较强；适合 6GB 设备做推理题。",
               citation: "Unsloth · Phi-4"),
        approx("deepseek-r1-7b-q4km", "DeepSeek R1 Distill 7B · Q4_K_M", "DeepSeek R1 7B",
               repo: "unsloth/DeepSeek-R1-Distill-Qwen-7B-GGUF", file: "DeepSeek-R1-Distill-Qwen-7B-Q4_K_M.gguf",
               sizeGB: 4.7, params: 7, quant: "Q4_K_M", loadGB: 5.3,
               badge: "推理", family: "DeepSeek", caps: ["推理", "文本"],
               summary: "R1 蒸馏 7B，擅长数学、代码和长链推理；8GB 以上设备可用，输出可能较长。",
               citation: "Unsloth · DeepSeek R1"),
        approx("deepseek-r1-1.5b-q4km", "DeepSeek R1 Distill 1.5B · Q4_K_M", "DeepSeek R1 1.5B",
               repo: "unsloth/DeepSeek-R1-Distill-Qwen-1.5B-GGUF", file: "DeepSeek-R1-Distill-Qwen-1.5B-Q4_K_M.gguf",
               sizeGB: 1.1, params: 1.5, quant: "Q4_K_M", loadGB: 1.5,
               badge: "推理轻量", family: "DeepSeek", caps: ["推理", "文本"],
               summary: "1.5B 推理模型，适合低内存设备做简单数学和逻辑题。",
               citation: "Unsloth · DeepSeek R1"),
        approx("mistral-7b-q4km", "Mistral 7B v0.3 · Q4_K_M", "Mistral 7B",
               repo: "bartowski/Mistral-7B-Instruct-v0.3-GGUF", file: "Mistral-7B-Instruct-v0.3-Q4_K_M.gguf",
               sizeGB: 4.373, params: 7, quant: "Q4_K_M", loadGB: 5.0,
               badge: "英文", family: "Mistral", caps: ["文本", "英文"],
               summary: "经典 7B 英文模型，风格简洁；中文和工具调用不如 Qwen。",
               citation: "Unsloth · Mistral"),
        approx("smollm3-3b-q4km", "SmolLM3 3B · Q4_K_M", "SmolLM3 3B",
               repo: "unsloth/SmolLM3-3B-GGUF", file: "SmolLM3-3B-Q4_K_M.gguf",
               sizeGB: 1.9, params: 3, quant: "Q4_K_M", loadGB: 2.5,
               badge: "低内存", family: "SmolLM", caps: ["文本", "推理"],
               summary: "Hugging Face 小型 3B 模型，低内存设备可用，适合英文和轻量推理。",
               citation: "Unsloth · SmolLM3")
    ]


    /// 更多社区可部署开源模型（GLM、Gemma 4、Qwen3.5 2B、MiniCPM、LFM2.5 等），按模型家族分组展示。
    static let expanded: [LocalModel] = [
        // MARK: GLM (ZhipuAI)
        approx("glm4-9b-0414-iq4xs", "GLM-4 9B 0414 · IQ4_XS", "GLM-4 9B",
               repo: "unsloth/GLM-4-9B-0414-GGUF", file: "GLM-4-9B-0414-IQ4_XS.gguf",
               sizeGB: 5.282, params: 9, quant: "IQ4_XS", loadGB: 6.1,
               badge: "推荐", family: "GLM", caps: ["文本", "中文", "推理"],
               summary: "智谱 GLM-4-9B-0414 的 IQ4_XS 量化：中文、知识与推理均衡，5.3GB 体积在 12GB 机型上游刃有余。",
               citation: "Unsloth · ZhipuAI GLM-4",
               summaryEn: "Zhipu AI GLM-4-9B-0414 in IQ4_XS: balanced Chinese, knowledge and reasoning at 5.3 GB — comfortable on 12 GB iPhones.",
               badgeEn: "Recommended"),
        approx("glm4-9b-0414-q4km", "GLM-4 9B 0414 · Q4_K_M", "GLM-4 9B 画质",
               repo: "unsloth/GLM-4-9B-0414-GGUF", file: "GLM-4-9B-0414-Q4_K_M.gguf",
               sizeGB: 6.167, params: 9, quant: "Q4_K_M", loadGB: 6.9,
               badge: "画质", family: "GLM", caps: ["文本", "中文", "推理"],
               summary: "标准 Q4_K_M 量化，精度更高但加载接近 6.9GB；建议 4K 上下文或 16GB 设备使用。",
               citation: "Unsloth · ZhipuAI GLM-4",
               summaryEn: "Standard Q4_K_M quantization with higher fidelity but ~6.9 GB loaded; use 4K context or a 16 GB device.",
               badgeEn: "Quality"),
        approx("glm-z1-9b-0414-iq4xs", "GLM-Z1 9B 0414 · IQ4_XS", "GLM-Z1 9B",
               repo: "unsloth/GLM-Z1-9B-0414-GGUF", file: "GLM-Z1-9B-0414-IQ4_XS.gguf",
               sizeGB: 5.282, params: 9, quant: "IQ4_XS", loadGB: 6.1,
               badge: "推理", family: "GLM", caps: ["文本", "推理", "中文"],
               summary: "GLM-Z1 9B 0414 深度推理版本，适合数学、逻辑与代码分析；会先生成较长的思考内容。",
               citation: "Unsloth · ZhipuAI GLM-Z1",
               summaryEn: "GLM-Z1 9B 0414 deep-reasoning variant for math, logic and code analysis; produces longer thinking traces.",
               badgeEn: "Reasoning"),
        approx("glm46v-flash-iq4xs", "GLM-4.6V Flash · IQ4_XS", "GLM-4.6V Flash",
               repo: "unsloth/GLM-4.6V-Flash-GGUF", file: "GLM-4.6V-Flash-IQ4_XS.gguf",
               sizeGB: 5.282, params: 9, quant: "IQ4_XS", loadGB: 6.2,
               badge: "视觉推理", family: "GLM", caps: ["文本", "视觉", "推理"],
               summary: "智谱 GLM-4.6V Flash 视觉语言模型：支持图片理解和推理，需额外下载约 1.8GB 视觉投影。",
               citation: "Unsloth · ZhipuAI GLM-4.6V Flash",
               summaryEn: "Zhipu AI GLM-4.6V Flash vision-language model with image understanding and reasoning; requires the ~1.8 GB vision projector.",
               badgeEn: "Vision+Reasoning"),
        // MARK: Qwen
        approx("qwen35-2b-q4km", "Qwen3.5 2B · Q4_K_M", "Qwen3.5 2B",
               repo: "unsloth/Qwen3.5-2B-GGUF", file: "Qwen3.5-2B-Q4_K_M.gguf",
               sizeGB: 1.281, params: 2, quant: "Q4_K_M", loadGB: 1.8,
               badge: "轻量视觉", family: "Qwen", caps: ["文本", "视觉", "中文"],
               summary: "Qwen3.5 2B 端侧小钢炮：1.3GB 体积保留视觉能力，适合 6GB 设备和快速多模态问答。",
               citation: "Unsloth · Qwen3.5",
               summaryEn: "Qwen3.5 2B on-device all-rounder: vision-capable at just 1.3 GB, ideal for 6 GB devices and quick multimodal Q&A.",
               badgeEn: "Compact Vision"),
        approx("qwen3-4b-instruct-2507-iq4xs", "Qwen3 4B Instruct 2507 · IQ4_XS", "Qwen3 4B 2507",
               repo: "unsloth/Qwen3-4B-Instruct-2507-GGUF", file: "Qwen3-4B-Instruct-2507-IQ4_XS.gguf",
               sizeGB: 2.271, params: 4, quant: "IQ4_XS", loadGB: 2.9,
               badge: "均衡", family: "Qwen", caps: ["文本", "中文"],
               summary: "Qwen3 4B Instruct 2507 更新版：非思考直答更快、工具调用更稳，适合日常对话和轻量 Agent。",
               citation: "Unsloth · Qwen3 2507",
               summaryEn: "Refreshed Qwen3 4B Instruct 2507: faster direct answers without thinking mode and steadier tool use for everyday chat and light agents.",
               badgeEn: "Balanced"),
        approx("qwen3-4b-thinking-2507-iq4xs", "Qwen3 4B Thinking 2507 · IQ4_XS", "Qwen3 4B Thinking",
               repo: "unsloth/Qwen3-4B-Thinking-2507-GGUF", file: "Qwen3-4B-Thinking-2507-IQ4_XS.gguf",
               sizeGB: 2.271, params: 4, quant: "IQ4_XS", loadGB: 2.9,
               badge: "推理", family: "Qwen", caps: ["文本", "推理", "中文"],
               summary: "Qwen3 4B Thinking 2507：专注推理与数学，体积小、思考链路清晰，适合 6GB+ 设备。",
               citation: "Unsloth · Qwen3 2507",
               summaryEn: "Qwen3 4B Thinking 2507 focused on reasoning and math in a small footprint with clear thinking traces for 6 GB+ devices.",
               badgeEn: "Reasoning"),
        approx("qwen3-14b-q4km", "Qwen3 14B · Q4_K_M", "Qwen3 14B",
               repo: "Qwen/Qwen3-14B-GGUF", file: "Qwen3-14B-Q4_K_M.gguf",
               sizeGB: 9.002, params: 14, quant: "Q4_K_M", loadGB: 9.8,
               badge: "16GB 推荐", family: "Qwen", caps: ["文本", "推理", "中文"],
               summary: "Qwen3 14B 通用推理模型，质量显著高于 8B；需要 16GB 内存设备，12GB iPhone 不建议加载。",
               citation: "Qwen 官方 · ModelScope",
               summaryEn: "Qwen3 14B general reasoning model, clearly stronger than 8B; needs a 16 GB device and is not recommended on 12 GB iPhones.",
               badgeEn: "16GB+"),
        approx("qwen25-1.5b-q4km", "Qwen2.5 1.5B · Q4_K_M", "Qwen2.5 1.5B",
               repo: "bartowski/Qwen2.5-1.5B-Instruct-GGUF", file: "Qwen2.5-1.5B-Instruct-Q4_K_M.gguf",
               sizeGB: 0.986, params: 1.5, quant: "Q4_K_M", loadGB: 1.5,
               badge: "极速", family: "Qwen", caps: ["文本", "中文"],
               summary: "不到 1GB 的 Qwen2.5 1.5B，启动迅速，适合摘要、翻译、草稿和低内存设备。",
               citation: "bartowski · Qwen2.5",
               summaryEn: "Sub-1 GB Qwen2.5 1.5B with fast startup for summaries, translation, drafts and low-memory devices.",
               badgeEn: "Fast"),
        approx("qwen25-05b-q4km", "Qwen2.5 0.5B · Q4_K_M", "Qwen2.5 0.5B",
               repo: "bartowski/Qwen2.5-0.5B-Instruct-GGUF", file: "Qwen2.5-0.5B-Instruct-Q4_K_M.gguf",
               sizeGB: 0.398, params: 0.5, quant: "Q4_K_M", loadGB: 0.8,
               badge: "极速", family: "Qwen", caps: ["文本", "中文"],
               summary: "最小巧的 Qwen2.5 模型，400MB 级别即开即用，适合离线小工具和链路测试。",
               citation: "bartowski · Qwen2.5",
               summaryEn: "Tiny Qwen2.5 0.5B at ~400 MB, ready instantly for offline utilities and connectivity tests.",
               badgeEn: "Fast"),
        approx("qwen25-coder-1.5b-q4km", "Qwen2.5 Coder 1.5B · Q4_K_M", "Qwen2.5 Coder 1.5B",
               repo: "Qwen/Qwen2.5-Coder-1.5B-Instruct-GGUF", file: "qwen2.5-coder-1.5b-instruct-q4_k_m.gguf",
               sizeGB: 1.117, params: 1.5, quant: "Q4_K_M", loadGB: 1.7,
               badge: "代码轻量", family: "Qwen", caps: ["代码", "文本"],
               summary: "轻量代码模型，适合单文件补全、正则表达式和低内存设备上的脚本生成。",
               citation: "Qwen 官方 · ModelScope",
               summaryEn: "Lightweight coding model for single-file completion, regex and script generation on low-memory devices.",
               badgeEn: "Code Lite"),
        approx("qwen25-coder-05b-q4km", "Qwen2.5 Coder 0.5B · Q4_K_M", "Qwen2.5 Coder 0.5B",
               repo: "Qwen/Qwen2.5-Coder-0.5B-Instruct-GGUF", file: "qwen2.5-coder-0.5b-instruct-q4_k_m.gguf",
               sizeGB: 0.491, params: 0.5, quant: "Q4_K_M", loadGB: 0.9,
               badge: "代码极速", family: "Qwen", caps: ["代码", "文本"],
               summary: "极小代码模型，适合自动补全、语法修正和代码片段解释，内存占用极低。",
               citation: "Qwen 官方 · ModelScope",
               summaryEn: "Ultra-small coding model for autocomplete, syntax fixes and snippet explanations with minimal RAM.",
               badgeEn: "Code Fast"),
        // MARK: Gemma 4 / Gemma 3
        approx("gemma4-e2b-qat", "Gemma 4 E2B · QAT Q4", "Gemma 4 E2B",
               repo: "unsloth/gemma-4-E2B-it-qat-GGUF", file: "gemma-4-E2B-it-qat-UD-Q4_K_XL.gguf",
               sizeGB: 2.620, params: 5, quant: "UD-Q4_K_XL", loadGB: 3.3,
               badge: "端侧视觉", family: "Gemma", caps: ["文本", "视觉", "多语言"],
               summary: "Google Gemma 4 E2B QAT 量化版：原生支持图像与音频输入，2.6GB 非常适合移动端。",
               citation: "Unsloth · Google Gemma 4",
               summaryEn: "Google Gemma 4 E2B with QAT quantization: native image and audio input at just 2.6 GB, ideal for mobile.",
               badgeEn: "Edge Vision"),
        approx("gemma4-e4b-qat", "Gemma 4 E4B · QAT Q4", "Gemma 4 E4B",
               repo: "unsloth/gemma-4-E4B-it-qat-GGUF", file: "gemma-4-E4B-it-qat-UD-Q4_K_XL.gguf",
               sizeGB: 4.216, params: 8, quant: "UD-Q4_K_XL", loadGB: 5.0,
               badge: "多语言视觉", family: "Gemma", caps: ["文本", "视觉", "多语言"],
               summary: "Gemma 4 E4B 能力更完整的端侧版本，支持视觉/音频与多语言，8GB 以上设备推荐。",
               citation: "Unsloth · Google Gemma 4",
               summaryEn: "More capable Gemma 4 E4B on-device variant with vision, audio and multilingual support; recommended for 8 GB+ devices.",
               badgeEn: "Multilingual Vision"),
        approx("gemma4-12b-iq4xs", "Gemma 4 12B · IQ4_XS", "Gemma 4 12B",
               repo: "unsloth/gemma-4-12B-it-GGUF", file: "gemma-4-12b-it-IQ4_XS.gguf",
               sizeGB: 6.376, params: 12, quant: "IQ4_XS", loadGB: 7.2,
               badge: "16GB 视觉", family: "Gemma", caps: ["文本", "视觉", "多语言"],
               summary: "Gemma 4 12B 高质量多模态模型，IQ4_XS 约 6.4GB；12GB 机型较紧张，推荐 16GB 设备。",
               citation: "Unsloth · Google Gemma 4",
               summaryEn: "High-quality multimodal Gemma 4 12B in IQ4_XS at ~6.4 GB; tight on 12 GB iPhones, recommended for 16 GB devices.",
               badgeEn: "16GB+ Vision"),
        approx("gemma4-12b-qat", "Gemma 4 12B · QAT Q4", "Gemma 4 12B QAT",
               repo: "unsloth/gemma-4-12B-it-qat-GGUF", file: "gemma-4-12B-it-qat-UD-Q4_K_XL.gguf",
               sizeGB: 6.716, params: 12, quant: "UD-Q4_K_XL", loadGB: 7.5,
               badge: "QAT 视觉", family: "Gemma", caps: ["文本", "视觉", "多语言"],
               summary: "Gemma 4 12B 的 QAT 量化版本，保留多模态能力，精度接近原始权重的 4-bit 感知训练版本。",
               citation: "Unsloth · Google Gemma 4",
               summaryEn: "QAT-quantized Gemma 4 12B retaining multimodal abilities with quality-aware 4-bit training.",
               badgeEn: "QAT Vision"),
        // MARK: Llama
        approx("llama31-8b-iq4xs", "Llama 3.1 8B · IQ4_XS", "Llama 3.1 8B IQ4",
               repo: "unsloth/Llama-3.1-8B-Instruct-GGUF", file: "Llama-3.1-8B-Instruct-IQ4_XS.gguf",
               sizeGB: 4.464, params: 8, quant: "IQ4_XS", loadGB: 5.2,
               badge: "英文均衡", family: "Llama", caps: ["文本", "英文"],
               summary: "Llama 3.1 8B 的 IQ4_XS 版本，比 Q4_K_M 更省内存，适合 8GB 设备稳定运行英文对话。",
               citation: "Unsloth · Meta Llama 3.1",
               summaryEn: "Llama 3.1 8B in IQ4_XS: leaner than Q4_K_M and stable for English chat on 8 GB devices.",
               badgeEn: "English Balanced"),
        // MARK: DeepSeek
        approx("deepseek-r1-0528-qwen3-8b-iq4xs", "DeepSeek R1-0528 Qwen3 8B · IQ4_XS", "DeepSeek R1-0528 8B",
               repo: "unsloth/DeepSeek-R1-0528-Qwen3-8B-GGUF", file: "DeepSeek-R1-0528-Qwen3-8B-IQ4_XS.gguf",
               sizeGB: 4.581, params: 8, quant: "IQ4_XS", loadGB: 5.3,
               badge: "推理", family: "DeepSeek", caps: ["推理", "文本", "中文"],
               summary: "DeepSeek R1-0528 蒸馏到 Qwen3 8B 的新版推理模型，数学、代码与复杂推理更强。",
               citation: "Unsloth · DeepSeek R1-0528",
               summaryEn: "DeepSeek R1-0528 distilled into Qwen3 8B, offering stronger math, coding and complex reasoning.",
               badgeEn: "Reasoning"),
        approx("deepseek-r1-distill-llama-8b-iq4xs", "DeepSeek R1 Distill Llama 8B · IQ4_XS", "DeepSeek R1 Llama 8B",
               repo: "unsloth/DeepSeek-R1-Distill-Llama-8B-GGUF", file: "DeepSeek-R1-Distill-Llama-8B-IQ4_XS.gguf",
               sizeGB: 4.464, params: 8, quant: "IQ4_XS", loadGB: 5.2,
               badge: "推理英文", family: "DeepSeek", caps: ["推理", "文本", "英文"],
               summary: "基于 Llama 3.1 8B 的 R1 蒸馏模型，英文数学与逻辑推理表现稳定。",
               citation: "Unsloth · DeepSeek R1",
               summaryEn: "R1 distillation on Llama 3.1 8B with steady English math and logical reasoning.",
               badgeEn: "Reasoning EN"),
        approx("deepseek-r1-distill-qwen-14b-q4km", "DeepSeek R1 Distill Qwen 14B · Q4_K_M", "DeepSeek R1 14B",
               repo: "unsloth/DeepSeek-R1-Distill-Qwen-14B-GGUF", file: "DeepSeek-R1-Distill-Qwen-14B-Q4_K_M.gguf",
               sizeGB: 8.988, params: 14, quant: "Q4_K_M", loadGB: 9.8,
               badge: "16GB 推理", family: "DeepSeek", caps: ["推理", "文本", "中文"],
               summary: "14B 级 R1 蒸馏模型，复杂推理质量高，但需要 16GB 内存设备。",
               citation: "Unsloth · DeepSeek R1",
               summaryEn: "14B R1 distillation with high-end complex reasoning; requires a 16 GB device.",
               badgeEn: "16GB+ Reasoning"),
        // MARK: Mistral
        approx("mistral-nemo-12b-q4km", "Mistral Nemo 12B · Q4_K_M", "Mistral Nemo 12B",
               repo: "unsloth/Mistral-Nemo-Instruct-2407-GGUF", file: "Mistral-Nemo-Instruct-2407.Q4_K_M.gguf",
               sizeGB: 7.477, params: 12, quant: "Q4_K_M", loadGB: 8.2,
               badge: "16GB 多语言", family: "Mistral", caps: ["文本", "多语言"],
               summary: "Mistral 与 NVIDIA 合作的 12B 模型，多语言和长上下文强，适合 16GB 设备。",
               citation: "Unsloth · Mistral AI",
               summaryEn: "Mistral-Nemo 12B by Mistral AI and NVIDIA with strong multilingual and long-context skills for 16 GB devices.",
               badgeEn: "16GB+ Multilingual"),
        // MARK: Phi
        approx("phi4-mini-reasoning-q4km", "Phi-4 mini Reasoning · Q4_K_M", "Phi-4 mini R",
               repo: "unsloth/Phi-4-mini-reasoning-GGUF", file: "Phi-4-mini-reasoning-Q4_K_M.gguf",
               sizeGB: 2.492, params: 3.8, quant: "Q4_K_M", loadGB: 3.1,
               badge: "推理轻量", family: "Phi", caps: ["文本", "推理"],
               summary: "微软 Phi-4 mini 推理特化版，2.5GB 体积适合数学题和逻辑推理，6GB 设备可用。",
               citation: "Unsloth · Microsoft Phi-4",
               summaryEn: "Microsoft Phi-4 mini reasoning-specialized variant at 2.5 GB for math and logic on 6 GB devices.",
               badgeEn: "Lite Reasoning"),
        // MARK: SmolLM
        approx("smollm2-1.7b-q4km", "SmolLM2 1.7B · Q4_K_M", "SmolLM2 1.7B",
               repo: "unsloth/SmolLM2-1.7B-Instruct-GGUF", file: "SmolLM2-1.7B-Instruct-Q4_K_M.gguf",
               sizeGB: 1.056, params: 1.7, quant: "Q4_K_M", loadGB: 1.6,
               badge: "低内存", family: "SmolLM", caps: ["文本", "英文"],
               summary: "Hugging Face SmolLM2 1.7B 指令模型，1GB 体积，适合低内存设备和英文日常任务。",
               citation: "Unsloth · Hugging Face SmolLM2",
               summaryEn: "Hugging Face SmolLM2 1.7B instruct at ~1 GB for low-memory devices and everyday English tasks.",
               badgeEn: "Low Memory"),
        approx("smollm2-360m-q4km", "SmolLM2 360M · Q4_K_M", "SmolLM2 360M",
               repo: "unsloth/SmolLM2-360M-Instruct-GGUF", file: "SmolLM2-360M-Instruct-Q4_K_M.gguf",
               sizeGB: 0.271, params: 0.36, quant: "Q4_K_M", loadGB: 0.6,
               badge: "极速", family: "SmolLM", caps: ["文本", "英文"],
               summary: "270MB 的超小模型，加载和推理都极快，适合分类、改写和演示。",
               citation: "Unsloth · Hugging Face SmolLM2",
               summaryEn: "Ultra-tiny 270 MB model with instant load and inference for classification, rewriting and demos.",
               badgeEn: "Fast"),
        // MARK: OLMo
        approx("olmo2-1b-q4km", "OLMo 2 1B · Q4_K_M", "OLMo 2 1B",
               repo: "allenai/OLMo-2-0425-1B-Instruct-GGUF", file: "OLMo-2-0425-1B-Instruct-Q4_K_M.gguf",
               sizeGB: 0.936, params: 1, quant: "Q4_K_M", loadGB: 1.4,
               badge: "开源", family: "OLMo", caps: ["文本", "英文"],
               summary: "AllenAI 完全开源 OLMo 2 1B 指令模型，适合研究和低内存离线助手。",
               citation: "AllenAI · OLMo 2",
               summaryEn: "AllenAI fully open OLMo 2 1B instruct model for research and low-memory offline assistants.",
               badgeEn: "Open"),
        approx("olmo2-7b-q4km", "OLMo 2 7B · Q4_K_M", "OLMo 2 7B",
               repo: "allenai/OLMo-2-1124-7B-Instruct-GGUF", file: "olmo-2-1124-7B-instruct-Q4_K_M.gguf",
               sizeGB: 4.472, params: 7, quant: "Q4_K_M", loadGB: 5.2,
               badge: "通用", family: "OLMo", caps: ["文本", "英文"],
               summary: "OLMo 2 7B 开源模型，数据与训练过程完全透明，适合 8GB+ 设备英文对话。",
               citation: "AllenAI · OLMo 2",
               summaryEn: "OLMo 2 7B fully open model with transparent data and training, suited to 8 GB+ devices for English chat.",
               badgeEn: "General"),
        // MARK: Falcon
        approx("falcon3-3b-q4km", "Falcon3 3B · Q4_K_M", "Falcon3 3B",
               repo: "tiiuae/Falcon3-3B-Instruct-GGUF", file: "Falcon3-3B-Instruct-q4_k_m.gguf",
               sizeGB: 2.006, params: 3, quant: "Q4_K_M", loadGB: 2.8,
               badge: "轻量", family: "Falcon", caps: ["文本", "英文"],
               summary: "TII Falcon3 3B 指令模型，轻量高效，适合 6GB 设备和英文问答。",
               citation: "TII · Falcon3",
               summaryEn: "TII Falcon3 3B instruct: lightweight and efficient for 6 GB devices and English Q&A.",
               badgeEn: "Lightweight"),
        approx("falcon3-7b-q4km", "Falcon3 7B · Q4_K_M", "Falcon3 7B",
               repo: "tiiuae/Falcon3-7B-Instruct-GGUF", file: "Falcon3-7B-Instruct-q4_k_m.gguf",
               sizeGB: 4.570, params: 7, quant: "Q4_K_M", loadGB: 5.3,
               badge: "通用", family: "Falcon", caps: ["文本", "英文"],
               summary: "Falcon3 7B 通用英文模型，推理与写作均衡，适合 8GB 以上设备。",
               citation: "TII · Falcon3",
               summaryEn: "Falcon3 7B general English model with balanced reasoning and writing for 8 GB+ devices.",
               badgeEn: "General"),
        // MARK: MiniCPM
        approx("minicpm41-8b-q4km", "MiniCPM4.1 8B · Q4_K_M", "MiniCPM4.1 8B",
               repo: "OpenBMB/MiniCPM4.1-8B-gguf", file: "MiniCPM4.1-8B-Q4_K_M.gguf",
               sizeGB: 4.966, params: 8, quant: "Q4_K_M", loadGB: 5.7,
               badge: "高效推理", family: "MiniCPM", caps: ["文本", "推理", "中文"],
               summary: "面壁智能 MiniCPM4.1 8B 高效模型，推理速度快、中文能力强，5GB 级端侧选择。",
               citation: "OpenBMB · MiniCPM4.1",
               summaryEn: "OpenBMB MiniCPM4.1 8B efficient model with fast inference and strong Chinese at the ~5 GB tier.",
               badgeEn: "Efficient Reasoning"),
        approx("minicpm-v47-1b-q4km", "MiniCPM-V 4.7 1B · Q4_K_M", "MiniCPM-V 1B",
               repo: "OpenBMB/MiniCPM-V-4.7-1B-gguf", file: "MiniCPM-V-4_7-1B-Q4_K_M.gguf",
               sizeGB: 0.672, params: 1, quant: "Q4_K_M", loadGB: 1.2,
               badge: "端侧视觉", family: "MiniCPM", caps: ["文本", "视觉", "中文"],
               summary: "面壁 MiniCPM-V 4.7 1B 多模态模型，模型仅 672MB，配合视觉投影实现离线看图问答。",
               citation: "OpenBMB · MiniCPM-V 4.7",
               summaryEn: "OpenBMB MiniCPM-V 4.7 1B multimodal model: 672 MB weights plus a vision projector for offline image Q&A.",
               badgeEn: "Edge Vision"),
        // MARK: LFM
        approx("lfm25-1.2b-q4km", "LFM2.5 1.2B · Q4_K_M", "LFM2.5 1.2B",
               repo: "LiquidAI/LFM2.5-1.2B-Instruct-GGUF", file: "LFM2.5-1.2B-Instruct-Q4_K_M.gguf",
               sizeGB: 0.731, params: 1.2, quant: "Q4_K_M", loadGB: 1.3,
               badge: "超轻", family: "LFM", caps: ["文本", "英文"],
               summary: "Liquid AI LFM2.5 1.2B 架构高效，低延迟低内存，适合常驻端侧助手。",
               citation: "Liquid AI · LFM2.5",
               summaryEn: "Liquid AI LFM2.5 1.2B architecture with low latency and memory, ideal for an always-on device assistant.",
               badgeEn: "Ultra Lite"),
        approx("lfm25-2.6b-q4km", "LFM2.5 2.6B · Q4_K_M", "LFM2.5 2.6B",
               repo: "LiquidAI/LFM2.5-2.6B-GGUF", file: "LFM2.5-2.6B-Q4_K_M.gguf",
               sizeGB: 1.674, params: 2.6, quant: "Q4_K_M", loadGB: 2.3,
               badge: "轻量", family: "LFM", caps: ["文本", "英文"],
               summary: "LFM2.5 2.6B：在 1.7GB 体积下提供更完整的英文对话和轻量工具使用能力。",
               citation: "Liquid AI · LFM2.5",
               summaryEn: "LFM2.5 2.6B delivers fuller English chat and light tool use at 1.7 GB.",
               badgeEn: "Lite"),
        // MARK: TinyLlama
        approx("tinyllama-1.1b-q4km", "TinyLlama 1.1B · Q4_K_M", "TinyLlama 1.1B",
               repo: "TheBloke/TinyLlama-1.1B-Chat-v1.0-GGUF", file: "tinyllama-1.1b-chat-v1.0.Q4_K_M.gguf",
               sizeGB: 0.669, params: 1.1, quant: "Q4_K_M", loadGB: 1.2,
               badge: "经典", family: "TinyLlama", caps: ["文本", "英文"],
               summary: "经典 TinyLlama 1.1B 对话模型，体积小、兼容性好，适合测试和低配设备。",
               citation: "TheBloke · TinyLlama",
               summaryEn: "Classic TinyLlama 1.1B chat model: small, widely compatible and great for tests and low-end devices.",
               badgeEn: "Classic")
    ]

    static let all: [LocalModel] = core + extended + expanded

    private static func approx(_ id: String,
                               _ displayName: String,
                               _ shortName: String,
                               repo: String,
                               file: String,
                               sizeGB: Double,
                               params: Double,
                               quant: String,
                               loadGB: Double,
                               badge: String,
                               family: String,
                               caps: [String],
                               summary: String,
                               citation: String,
                               summaryEn: String = "",
                               badgeEn: String = "") -> LocalModel {
        LocalModel(id: id,
                   displayName: displayName,
                   shortName: shortName,
                   repository: repo,
                   filename: file,
                   bytes: 0,
                   paramsB: params,
                   quant: quant,
                   estimatedLoadedGB: loadGB,
                   badge: badge,
                   summary: summary,
                   citation: citation,
                   family: family,
                   capabilities: caps,
                   sizeHintBytes: Int64(sizeGB * 1_000_000_000),
                   summaryEn: summaryEn,
                   badgeEn: badgeEn)
    }

    /// 使用 App 实际识别到的物理内存和当前进程可用内存计算推荐预算。
    static var currentBudgetGB: Double {
        min(Hardware.budgetGB, max(2.0, Hardware.physicalGB * 0.65))
    }

    static func recommended(forRAMGB ram: Double) -> LocalModel {
        let budget = min(Hardware.budgetGB, max(2.0, ram * 0.65))
        let safe = all.filter { $0.estimatedLoadedGB <= budget - 0.40 && !$0.capabilities.contains("代码") }
        let pool = safe.isEmpty ? all.filter { $0.estimatedLoadedGB <= budget + 0.2 } : safe
        return pool.max { lhs, rhs in
            if abs(lhs.paramsB - rhs.paramsB) > 0.05 {
                return lhs.paramsB < rhs.paramsB
            }
            return lhs.estimatedLoadedGB < rhs.estimatedLoadedGB
        } ?? all.min { $0.estimatedLoadedGB < $1.estimatedLoadedGB }!
    }

    static func fit(for model: LocalModel, ramGB: Double? = nil) -> ModelFitLabel {
        let budget = ramGB.map { min(Hardware.budgetGB, max(2.0, $0 * 0.65)) } ?? currentBudgetGB
        if model.estimatedLoadedGB <= budget - 0.40 { return .perfect }
        if model.estimatedLoadedGB <= budget + 0.1 { return .tight }
        return .over
    }

    static func context(for model: LocalModel, requested: Int) -> Int {
        let free = currentBudgetGB - model.estimatedLoadedGB
        if free < 0.25 { return min(requested, 2048) }
        if Hardware.physicalGB < 8 { return min(requested, 4096) }
        if Hardware.physicalGB < 12 { return min(requested, 8192) }
        if model.paramsB >= 8 { return min(requested, 8192) }
        return min(requested, 16384)
    }

    static func model(id: String) -> LocalModel? {
        all.first { $0.id == id }
    }
}

enum ProjectorCatalog {
    /// Qwen3.5 GGUF text weights need the matching mmproj vision projector.
    static func info(for model: LocalModel) -> (remoteName: String, bytes: Int64)? {
        switch model.repository {
        case "unsloth/Qwen3.5-9B-GGUF":
            return ("mmproj-F16.gguf", 918_166_080)
        case "unsloth/Qwen3.5-4B-GGUF":
            return ("mmproj-F16.gguf", 672_423_616)
        case "unsloth/Qwen3.5-0.8B-GGUF":
            return ("mmproj-F16.gguf", 204_987_232)
        case "unsloth/Qwen3.5-2B-GGUF":
            return ("mmproj-F16.gguf", 668_227_264)
        case "unsloth/GLM-4.6V-Flash-GGUF":
            return ("mmproj-F16.gguf", 1_786_960_000)
        case "unsloth/gemma-4-E2B-it-qat-GGUF":
            return ("mmproj-F16.gguf", 985_654_080)
        case "unsloth/gemma-4-E4B-it-qat-GGUF":
            return ("mmproj-F16.gguf", 990_372_672)
        case "unsloth/gemma-4-12B-it-GGUF", "unsloth/gemma-4-12B-it-qat-GGUF":
            return ("mmproj-F16.gguf", 175_115_840)
        case "unsloth/gemma-3-4b-it-GGUF":
            return ("mmproj-F16.gguf", 851_251_328)
        case "unsloth/gemma-3-12b-it-GGUF":
            return ("mmproj-F16.gguf", 854_200_448)
        case "OpenBMB/MiniCPM-V-4.7-1B-gguf":
            return ("mmproj-model-f16.gguf", 1_110_117_984)
        default:
            return nil
        }
    }
}

extension LocalModel {
    var projectorInfo: (remoteName: String, bytes: Int64)? {
        ProjectorCatalog.info(for: self)
    }

    var hasProjector: Bool {
        projectorInfo != nil
    }

    var projectorLocalName: String {
        repository.replacingOccurrences(of: "/", with: "_") + "-mmproj-F16.gguf"
    }

    var projectorSizeText: String {
        guard let info = projectorInfo else { return "—" }
        return ByteCountFormatter.string(fromByteCount: info.bytes, countStyle: .file)
    }

    var projectorURL: URL? {
        guard hasProjector else { return nil }
        return ModelStore.projectorURL(for: self)
    }
}

enum SystemPromptMode: String, Codable {
    case auto
    case custom
}

struct AppSettings: Codable, Equatable {
    static let legacySystemPrompt = "你是 PeakLLM，一个完全运行在 iPhone 本地的助手。回答准确、直接、有条理；不确定时明确说明。默认使用简体中文。"

    var systemPrompt: String = AppSettings.legacySystemPrompt
    var systemPromptMode: String? = nil
    var contextSize: Int = 8192
    var kvType: String = "q8_0"
    var flashAttention: Bool = true
    var thinking: Bool = false
    var temperature: Double = 0.7
    var topP: Double = 0.8
    var topK: Int = 20
    var minP: Double = 0.0
    var repeatPenalty: Double = 1.05
    var maxTokens: Int = 1024
    var gpuLayers: Int = -1
    var threads: Int = 4
    var useSystemModel: Bool = false
    var keepScreenAwake: Bool = true
    var haptics: Bool = true
    var selectedModelID: String? = nil
    var webAccessEnabled: Bool = false
    var skillsInChat: Bool = false
    var agentAllowDelete: Bool = false
    /// 画中画悬浮窗后台运行（可选存储，兼容旧设置 JSON）。
    var backgroundPiPEnabled: Bool? = nil
    /// 外观模式：auto（跟随系统）/ light（普通模式·白色背景）/ dark（暗黑模式·黑色背景）。
    var colorSchemeMode: String? = nil

    static let contextChoices = [2048, 4096, 8192, 16384]
    static let kvChoices = ["f16", "q8_0", "q4_0"]

    var resolvedPromptMode: SystemPromptMode {
        if let raw = systemPromptMode, let mode = SystemPromptMode(rawValue: raw) {
            return mode
        }
        let trimmed = systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || systemPrompt == Self.legacySystemPrompt {
            return .auto
        }
        return .custom
    }
}
