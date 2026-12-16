import Foundation

enum ChatTemplate {
    /// Qwen3.5 / Qwen3 use ChatML plus a literal <think> block.
    /// The template's own `enable_thinking=false` branch pre-fills an empty
    /// think block, which is reproduced here so the model answers directly.
    static func qwen(messages: [ChatMessage], system: String, thinking: Bool, imageCount: Int = 0) -> String {
        var out = ""
        let sys = clean(system).trimmingCharacters(in: .whitespacesAndNewlines)
        if !sys.isEmpty {
            out += "<|im_start|>system\n\(sys)<|im_end|>\n"
        }
        let lastUserIndex = messages.lastIndex(where: { $0.role == .user })
        for (index, message) in messages.enumerated() {
            switch message.role {
            case .system:
                continue
            case .user:
                var text = clean(message.content).trimmingCharacters(in: .whitespacesAndNewlines)
                if index == lastUserIndex && imageCount > 0 {
                    let markers = String(repeating: "<__media__>\n", count: imageCount)
                    if text.isEmpty { text = "请描述这张图片。" }
                    out += "<|im_start|>user\n\(markers)\(text)<|im_end|>\n"
                } else {
                    guard !text.isEmpty else { continue }
                    out += "<|im_start|>user\n\(text)<|im_end|>\n"
                }
            case .assistant:
                let text = clean(message.content).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                out += "<|im_start|>assistant\n\(text)<|im_end|>\n"
            }
        }
        out += "<|im_start|>assistant\n"
        if thinking {
            out += "<think>\n"
        } else {
            out += "<think>\n\n</think>\n\n"
        }
        return out
    }

    /// 非 Qwen 家族的离线回退模板（仅当 GGUF 未携带可用 chat_template 时使用）。
    static func fallback(family: String, messages: [ChatMessage], system: String,
                         thinking: Bool = false, imageCount: Int = 0) -> String {
        let sys = clean(system).trimmingCharacters(in: .whitespacesAndNewlines)
        let lastUserIndex = messages.lastIndex(where: { $0.role == .user })
        func content(_ index: Int, _ message: ChatMessage) -> String {
            var text = clean(message.content).trimmingCharacters(in: .whitespacesAndNewlines)
            if index == lastUserIndex && imageCount > 0 {
                let markers = String(repeating: "<__media__>\n", count: imageCount)
                if text.isEmpty { text = "请描述这张图片。" }
                text = markers + text
            }
            return text
        }
        switch family {
        case "Gemma":
            var out = "<bos>"
            var firstUser = true
            for (index, message) in messages.enumerated() where message.role != .system {
                let text = content(index, message)
                guard !text.isEmpty else { continue }
                if message.role == .assistant {
                    out += "<start_of_turn>model\n\(text)<end_of_turn>\n"
                } else {
                    let prefix = firstUser && !sys.isEmpty ? "\(sys)\n\n" : ""
                    firstUser = false
                    out += "<start_of_turn>user\n\(prefix)\(text)<end_of_turn>\n"
                }
            }
            return out + "<start_of_turn>model\n"
        case "Llama", "TinyLlama", "OLMo":
            var out = "<|begin_of_text|>"
            if !sys.isEmpty {
                out += "<|start_header_id|>system<|end_header_id|>\n\n\(sys)<|eot_id|>"
            }
            for (index, message) in messages.enumerated() where message.role != .system {
                let text = content(index, message)
                guard !text.isEmpty else { continue }
                let role = message.role == .assistant ? "assistant" : "user"
                out += "<|start_header_id|>\(role)<|end_header_id|>\n\n\(text)<|eot_id|>"
            }
            return out + "<|start_header_id|>assistant<|end_header_id|>\n\n"
        case "Mistral":
            var out = "<s>"
            var firstUser = true
            for (index, message) in messages.enumerated() where message.role != .system {
                let text = content(index, message)
                guard !text.isEmpty else { continue }
                if message.role == .assistant {
                    out += " \(text)</s>"
                } else {
                    let prefix = firstUser ? (sys.isEmpty ? "[INST] " : "[INST] \(sys)\n\n") : "[INST] "
                    firstUser = false
                    out += prefix + text + " [/INST]"
                }
            }
            if out.hasSuffix("</s>") { out += "[INST] [/INST]" }
            return out
        case "GLM":
            var out = "[gMASK]<sop>"
            if !sys.isEmpty { out += "<|system|>\n\(sys)" }
            for (index, message) in messages.enumerated() where message.role != .system {
                let text = content(index, message)
                guard !text.isEmpty else { continue }
                out += message.role == .assistant ? "<|assistant|>\n\(text)" : "<|user|>\n\(text)"
            }
            return out + "<|assistant|>\n"
        default:
            return chatml(messages: messages, system: system)
        }
    }

    static func chatml(messages: [ChatMessage], system: String) -> String {
        var out = ""
        let sys = clean(system).trimmingCharacters(in: .whitespacesAndNewlines)
        if !sys.isEmpty { out += "<|im_start|>system\n\(sys)<|im_end|>\n" }
        for message in messages {
            switch message.role {
            case .system: continue
            case .user:
                let text = clean(message.content).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                out += "<|im_start|>user\n\(text)<|im_end|>\n"
            case .assistant:
                let text = clean(message.content).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                out += "<|im_start|>assistant\n\(text)<|im_end|>\n"
            }
        }
        out += "<|im_start|>assistant\n"
        return out
    }

    private static func clean(_ text: String) -> String {
        text
            .replacingOccurrences(of: "<|im_start|>", with: "")
            .replacingOccurrences(of: "<|im_end|>", with: "")
            .replacingOccurrences(of: "<|endoftext|>", with: "")
            .replacingOccurrences(of: "</think>", with: "")
    }
}
