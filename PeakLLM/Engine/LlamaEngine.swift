import Foundation
import Darwin
import llama
import os

struct LlamaLoadConfig {
    var contextSize: Int
    var kvType: String
    var flashAttention: Bool
    var gpuLayers: Int
    var threads: Int
}

struct LlamaGenerationConfig {
    var maxTokens: Int
    var temperature: Double
    var topP: Double
    var topK: Int
    var minP: Double
    var repeatPenalty: Double
    var seed: UInt32 = UInt32.random(in: 1...UInt32.max)
}

struct LlamaModelInfo: Equatable {
    var name: String
    var description: String
    var fileSize: UInt64
    var parameters: UInt64
    var contextTrain: Int
    var contextSize: Int
    var layerCount: Int
    var embeddingSize: Int
    var kvHeadCount: Int
    var kvType: String
    var flashAttention: Bool
    var loadSeconds: Double
    var availableAfterLoad: UInt64
    var chatTemplate: String
    var kvCacheGB: Double
    var visionEnabled: Bool
}

enum LlamaStopReason: String {
    case eog
    case maxTokens
    case contextFull
    case cancelled
}

struct LlamaRunResult {
    var stopReason: LlamaStopReason
    var stats: GenerationStats
    var promptTokens: Int
    var reusedTokens: Int
}

enum LlamaError: LocalizedError, Equatable {
    case notLoaded
    case fileMissing
    case loadFailed(String)
    case contextFailed(String)
    case tokenizeFailed
    case decodeFailed(Int32)
    case contextOverflow(Int, Int)
    case cancelled
    case visionUnavailable

    var errorDescription: String? {
        switch self {
        case .notLoaded: return "模型尚未加载"
        case .fileMissing: return "模型文件不存在"
        case .loadFailed(let reason): return "模型加载失败：\(reason)"
        case .contextFailed(let reason): return "上下文创建失败：\(reason)"
        case .tokenizeFailed: return "分词失败"
        case .decodeFailed(let code): return "推理失败（llama_process 返回 \(code)）"
        case .contextOverflow(let needed, let limit): return "上下文不足：需要 \(needed) tokens，上限 \(limit)"
        case .cancelled: return "已取消"
        case .visionUnavailable: return "视觉组件未加载或不支持图片输入"
        }
    }
}

private final class LoadProgressBox {
    let engine: LlamaEngine
    let handler: (Double) -> Void
    init(engine: LlamaEngine, handler: @escaping (Double) -> Void) {
        self.engine = engine
        self.handler = handler
    }
}

final class LlamaEngine: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.peakllm.llama", qos: .userInitiated)
    private let stateLock = NSLock()

    private var backendReady = false
    private var model: OpaquePointer?
    private var ctx: OpaquePointer?
    private var vocab: OpaquePointer?
    private var batch: OpaquePointer?
    private var mctx: OpaquePointer?

    private var cachedTokens: [llama_token] = []
    private var nPast: Int32 = 0
    private var contextSize: Int = 4096
    private var generationActive = false
    private var cancelRequested = false
    private var loadCancelRequested = false

    private(set) var info: LlamaModelInfo?
    var isLoaded: Bool { model != nil && ctx != nil }

    // MARK: - Load / unload

    func load(path: String,
              mmprojPath: String? = nil,
              config: LlamaLoadConfig,
              progress: @escaping (Double) -> Void,
              completion: @escaping (Result<LlamaModelInfo, Error>) -> Void) {
        queue.async { [weak self] in
            guard let self else { return }
            self.unloadLocked()
            self.setLoadCancelled(false)
            self.setCancel(false)

            guard FileManager.default.fileExists(atPath: path) else {
                self.finishOnMain(completion, .failure(LlamaError.fileMissing))
                return
            }

            if !self.backendReady {
                llama_backend_init()
                self.backendReady = true
                EngineLog.shared.add("llama_backend_init · Metal 初始化")
            }

            let started = DispatchTime.now().uptimeNanoseconds
            var mp = llama_model_default_params()
            mp.n_gpu_layers = Int32(config.gpuLayers)
            mp.load_mode = LLAMA_LOAD_MODE_MMAP
            mp.check_tensors = false
            mp.use_extra_bufts = false

            let box = LoadProgressBox(engine: self) { value in
                DispatchQueue.main.async { progress(value) }
            }
            let boxPtr = Unmanaged.passRetained(box).toOpaque()
            mp.progress_callback_user_data = boxPtr
            mp.progress_callback = { value, userData in
                guard let userData else { return true }
                let box = Unmanaged<LoadProgressBox>.fromOpaque(userData).takeUnretainedValue()
                box.handler(Double(value))
                return !box.engine.isLoadCancelled()
            }
            defer { Unmanaged<LoadProgressBox>.fromOpaque(boxPtr).release() }

            EngineLog.shared.add("开始加载 \((path as NSString).lastPathComponent) · ctx=\(config.contextSize) · kv=\(config.kvType) · FA=\(config.flashAttention)")

            let loadedModel = llama_model_load_from_file(path, mp)
            if self.isLoadCancelled() {
                if let loadedModel { llama_model_free(loadedModel) }
                self.finishOnMain(completion, .failure(LlamaError.cancelled))
                return
            }
            guard let loadedModel else {
                self.finishOnMain(completion, .failure(LlamaError.loadFailed("llama_model_load_from_file 返回空，可能是内存不足或 GGUF 不兼容")))
                return
            }

            let modelVocab = llama_model_get_vocab(loadedModel)
            let modelHasEncoder = llama_model_has_encoder(loadedModel)
            if modelHasEncoder {
                EngineLog.shared.add("注意：该模型带 encoder，当前仅支持 decoder-only 文本模型")
            }

            var usedContext = config.contextSize
            var usedKV = config.kvType
            var usedFA = config.flashAttention
            var newCtx: OpaquePointer?

            func makeContext(contextSize: Int, kv: String, flash: Bool) -> OpaquePointer? {
                var cp = llama_context_default_params()
                cp.n_ctx = UInt32(contextSize)
                cp.n_batch = 512
                cp.n_ubatch = 256
                cp.n_seq_max = 1
                cp.n_rs_seq = 1
                cp.n_outputs_max = 1
                cp.n_threads = Int32(max(1, config.threads))
                cp.n_threads_batch = Int32(max(1, config.threads))
                cp.flash_attn_type = flash ? LLAMA_FLASH_ATTN_TYPE_ENABLED : LLAMA_FLASH_ATTN_TYPE_DISABLED
                cp.type_k = Self.ggmlType(kv)
                cp.type_v = Self.ggmlType(kv)
                cp.offload_kqv = true
                cp.op_offload = true
                cp.no_perf = false
                cp.swa_full = false
                cp.kv_unified = true
                cp.ctx_type = LLAMA_CONTEXT_TYPE_DEFAULT
                return llama_init_from_model(loadedModel, cp)
            }

            newCtx = makeContext(contextSize: usedContext, kv: usedKV, flash: usedFA)
            if newCtx == nil {
                EngineLog.shared.add("上下文初始化失败，重试：无 rollback 快照")
                var cp = llama_context_default_params()
                cp.n_ctx = UInt32(usedContext)
                cp.n_batch = 512
                cp.n_ubatch = 256
                cp.n_seq_max = 1
                cp.n_rs_seq = 0
                cp.n_outputs_max = 0
                cp.n_threads = Int32(max(1, config.threads))
                cp.n_threads_batch = Int32(max(1, config.threads))
                cp.flash_attn_type = usedFA ? LLAMA_FLASH_ATTN_TYPE_ENABLED : LLAMA_FLASH_ATTN_TYPE_DISABLED
                cp.type_k = Self.ggmlType(usedKV)
                cp.type_v = Self.ggmlType(usedKV)
                cp.offload_kqv = true
                cp.op_offload = true
                cp.no_perf = false
                cp.swa_full = false
                cp.kv_unified = true
                newCtx = llama_init_from_model(loadedModel, cp)
            }
            if newCtx == nil {
                EngineLog.shared.add("上下文初始化再次失败，回退到 4K / F16 / 关闭 FA")
                usedContext = min(4096, usedContext)
                usedKV = "f16"
                usedFA = false
                var cp = llama_context_default_params()
                cp.n_ctx = UInt32(usedContext)
                cp.n_batch = 512
                cp.n_ubatch = 256
                cp.n_seq_max = 1
                cp.n_rs_seq = 0
                cp.n_outputs_max = 0
                cp.n_threads = Int32(max(1, config.threads))
                cp.n_threads_batch = Int32(max(1, config.threads))
                cp.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_DISABLED
                cp.type_k = GGML_TYPE_F16
                cp.type_v = GGML_TYPE_F16
                cp.offload_kqv = true
                cp.op_offload = true
                cp.no_perf = false
                cp.swa_full = false
                cp.kv_unified = true
                newCtx = llama_init_from_model(loadedModel, cp)
            }

            guard let newCtx else {
                llama_model_free(loadedModel)
                self.finishOnMain(completion, .failure(LlamaError.contextFailed("内存不足或参数不受支持")))
                return
            }

            guard let newBatch = llama_batch_ext_init(newCtx) else {
                llama_free(newCtx)
                llama_model_free(loadedModel)
                self.finishOnMain(completion, .failure(LlamaError.contextFailed("llama_batch_ext_init 失败")))
                return
            }

            self.model = loadedModel
            self.ctx = newCtx
            self.vocab = modelVocab
            self.batch = newBatch
            self.cachedTokens = []
            self.nPast = 0
            self.contextSize = usedContext

            llama_memory_clear(llama_get_memory(newCtx), true)

            var descBuf = [CChar](repeating: 0, count: 512)
            llama_model_desc(loadedModel, &descBuf, descBuf.count)
            let desc = String(cString: descBuf)

            var nameBuf = [CChar](repeating: 0, count: 512)
            llama_model_meta_val_str(loadedModel, "general.name", &nameBuf, nameBuf.count)
            let name = String(cString: nameBuf).isEmpty ? desc : String(cString: nameBuf)

            let template = llama_model_chat_template(loadedModel, nil).map { String(cString: $0) } ?? ""
            let elapsed = Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000_000.0
            let fileSize = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.uint64Value ?? 0
            let kvGB = Self.estimateKVGB(context: usedContext, paramsB: Double(llama_model_n_params(loadedModel)) / 1_000_000_000.0, kv: usedKV)

            var loadedInfo = LlamaModelInfo(
                name: name,
                description: desc,
                fileSize: fileSize,
                parameters: llama_model_n_params(loadedModel),
                contextTrain: Int(llama_model_n_ctx_train(loadedModel)),
                contextSize: usedContext,
                layerCount: Int(llama_model_n_layer(loadedModel)),
                embeddingSize: Int(llama_model_n_embd(loadedModel)),
                kvHeadCount: Int(llama_model_n_head_kv(loadedModel)),
                kvType: usedKV,
                flashAttention: usedFA,
                loadSeconds: elapsed,
                availableAfterLoad: Hardware.availableBytes(),
                chatTemplate: template,
                kvCacheGB: kvGB,
                visionEnabled: false
            )
            if let mmprojPath, FileManager.default.fileExists(atPath: mmprojPath) {
                let vision = self.loadProjectorLocked(path: mmprojPath, threads: config.threads)
                loadedInfo.visionEnabled = vision
                EngineLog.shared.add(vision ? "视觉投影已加载 · \((mmprojPath as NSString).lastPathComponent)" : "视觉投影加载失败，继续纯文本模式")
            }
            self.info = loadedInfo

            EngineLog.shared.add(String(format: "加载完成 %.1fs · %@ · %@ · KV %.2fGB · 视觉=%@ · 可用 %.2fGB",
                                       elapsed, desc, Self.sizeText(fileSize), kvGB, loadedInfo.visionEnabled ? "开" : "关", Hardware.availableGB()))
            self.finishOnMain(completion, .success(loadedInfo))
        }
    }

    private func loadProjectorLocked(path: String, threads: Int) -> Bool {
        guard let model else { return false }
        if mctx != nil { return true }
        guard FileManager.default.fileExists(atPath: path) else { return false }

        var params = mtmd_context_params_default()
        params.use_gpu = true
        params.print_timings = false
        params.n_threads = Int32(max(1, threads))
        params.media_marker = mtmd_default_marker()
        params.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_AUTO
        params.warmup = false
        params.image_max_tokens = 1024
        params.batch_max_tokens = 1024

        guard let context = mtmd_init_from_file(path, model, params) else {
            EngineLog.shared.add("mtmd_init_from_file 失败：\(path)")
            return false
        }
        guard mtmd_support_vision(context) else {
            mtmd_free(context)
            EngineLog.shared.add("该 mmproj 不支持视觉输入")
            return false
        }
        mctx = context
        return true
    }

    func loadProjector(path: String, completion: @escaping (Bool) -> Void) {
        queue.async { [weak self] in
            guard let self, self.model != nil else {
                DispatchQueue.main.async { completion(false) }
                return
            }
            let ok = self.loadProjectorLocked(path: path, threads: 4)
            if ok, var info = self.info {
                info.visionEnabled = true
                self.info = info
            }
            DispatchQueue.main.async { completion(ok) }
        }
    }

    func unload(completion: (() -> Void)? = nil) {
        queue.async { [weak self] in
            self?.unloadLocked()
            if let completion { DispatchQueue.main.async { completion() } }
        }
    }

    private func unloadLocked() {
        if let mctx { mtmd_free(mctx) }
        mctx = nil
        if let batch { llama_batch_ext_free(batch) }
        batch = nil
        if let ctx { llama_free(ctx) }
        ctx = nil
        if let model { llama_model_free(model) }
        model = nil
        vocab = nil
        cachedTokens = []
        nPast = 0
        info = nil
    }

    func clearContext(completion: (() -> Void)? = nil) {
        queue.async { [weak self] in
            guard let self, let ctx = self.ctx else {
                if let completion { DispatchQueue.main.async { completion() } }
                return
            }
            llama_memory_clear(llama_get_memory(ctx), true)
            self.cachedTokens = []
            self.nPast = 0
            EngineLog.shared.add("上下文已清空")
            if let completion { DispatchQueue.main.async { completion() } }
        }
    }

    func cancel() {
        setCancel(true)
    }

    func cancelLoad() {
        setLoadCancelled(true)
    }

    // MARK: - Chat template

    /// 使用 GGUF 内置 chat_template 格式化对话（由 llama.cpp 的 llama_chat_apply_template 解析）。
    /// 对非 Qwen 家族模型优先尝试该模板，失败时 AppState 会回退到本地家族模板。
    func formatChat(messages: [ChatMessage], system: String, imageCount: Int = 0) -> String? {
        guard let template = info?.chatTemplate, !template.isEmpty else { return nil }
        let sys = system.trimmingCharacters(in: .whitespacesAndNewlines)
        let lastUserIndex = messages.lastIndex(where: { $0.role == .user })
        var prepared: [(role: String, content: String)] = []
        if !sys.isEmpty { prepared.append(("system", sys)) }
        for (index, message) in messages.enumerated() where message.role != .system {
            var text = message.content.trimmingCharacters(in: .whitespacesAndNewlines)
            if index == lastUserIndex, imageCount > 0 {
                let markers = String(repeating: "<__media__>\n", count: imageCount)
                if text.isEmpty { text = "请描述这张图片。" }
                text = markers + text
            }
            guard !text.isEmpty else { continue }
            prepared.append((message.role == .assistant ? "assistant" : "user", text))
        }
        guard !prepared.isEmpty else { return nil }
        var cRoles: [UnsafeMutablePointer<CChar>?] = []
        var cContents: [UnsafeMutablePointer<CChar>?] = []
        defer {
            for p in cRoles { if let p { free(p) } }
            for p in cContents { if let p { free(p) } }
        }
        var cMessages: [llama_chat_message] = []
        for item in prepared {
            guard let role = strdup(item.role), let content = strdup(item.content) else { continue }
            cRoles.append(role)
            cContents.append(content)
            cMessages.append(llama_chat_message(role: UnsafePointer(role), content: UnsafePointer(content)))
        }
        guard !cMessages.isEmpty else { return nil }
        let needed = template.withCString { tmpl in
            llama_chat_apply_template(tmpl, cMessages, cMessages.count, true, nil, 0)
        }
        guard needed > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: Int(needed) + 1)
        let written = template.withCString { tmpl in
            llama_chat_apply_template(tmpl, cMessages, cMessages.count, true, &buffer, Int32(buffer.count))
        }
        guard written > 0 else { return nil }
        let count = min(Int(written), buffer.count)
        return String(decoding: buffer.prefix(count).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    // MARK: - Generation

    func generate(prompt: String,
                  config: LlamaGenerationConfig,
                  onToken: @escaping (String) -> Void,
                  completion: @escaping (Result<LlamaRunResult, Error>) -> Void) {
        queue.async { [weak self] in
            guard let self else { return }
            guard let ctx = self.ctx, self.model != nil, let vocab = self.vocab, let batch = self.batch else {
                self.finishOnMain(completion, .failure(LlamaError.notLoaded))
                return
            }
            guard !self.generationActive else {
                self.finishOnMain(completion, .failure(LlamaError.loadFailed("已有生成任务在运行")))
                return
            }
            self.generationActive = true
            self.setCancel(false)
            defer {
                self.generationActive = false
                self.setCancel(false)
            }

            let decoder = UTF8StreamDecoder()
            let start = DispatchTime.now().uptimeNanoseconds

            do {
                let tokens = try self.tokenize(prompt)
                let nCtx = self.contextSize
                guard tokens.count < nCtx - 8 else {
                    throw LlamaError.contextOverflow(tokens.count, nCtx)
                }
                let maxNew = min(config.maxTokens, nCtx - tokens.count - 1)
                guard maxNew > 0 else {
                    throw LlamaError.contextOverflow(tokens.count, nCtx)
                }

                let mem = llama_get_memory(ctx)
                var common = 0
                let compareLimit = min(tokens.count, self.cachedTokens.count)
                while common < compareLimit && tokens[common] == self.cachedTokens[common] {
                    common += 1
                }
                if common < self.cachedTokens.count {
                    let removed = llama_memory_seq_rm(mem, 0, llama_pos(common), -1)
                    if !removed {
                        llama_memory_clear(mem, true)
                        common = 0
                    }
                }
                self.cachedTokens = Array(tokens.prefix(common))
                self.nPast = Int32(common)
                let reused = common

                if common < tokens.count {
                    var index = common
                    while index < tokens.count {
                        if self.isCancelled() { throw LlamaError.cancelled }
                        let end = min(index + 512, tokens.count)
                        llama_batch_ext_clear(batch)
                        for position in index..<end {
                            let batchIndex = llama_batch_ext_add_token(batch, 0, tokens[position])
                            guard batchIndex >= 0 else { throw LlamaError.decodeFailed(batchIndex) }
                            var pos = llama_pos(position)
                            llama_batch_ext_set_pos(batch, batchIndex, &pos)
                        }
                        let lastIndex = Int32(end - index - 1)
                        llama_batch_ext_set_output_logits(batch, lastIndex, true)
                        let rc = llama_process(ctx, LLAMA_PROCESS_TYPE_DECODE, batch)
                        guard rc == 0 else { throw LlamaError.decodeFailed(rc) }
                        index = end
                    }
                }
                self.cachedTokens = tokens
                self.nPast = Int32(tokens.count)

                let chain = llama_sampler_chain_init(llama_sampler_chain_default_params())
                guard let chain else { throw LlamaError.loadFailed("采样器创建失败") }
                defer { llama_sampler_free(chain) }
                if config.temperature <= 0.01 {
                    llama_sampler_chain_add(chain, llama_sampler_init_greedy())
                } else {
                    let nVocab = llama_vocab_n_tokens(vocab)
                    llama_sampler_chain_add(chain, llama_sampler_init_penalties(nVocab, 64, Float(config.repeatPenalty), 0, 0))
                    llama_sampler_chain_add(chain, llama_sampler_init_top_k(Int32(config.topK)))
                    llama_sampler_chain_add(chain, llama_sampler_init_top_p(Float(config.topP), 1))
                    llama_sampler_chain_add(chain, llama_sampler_init_min_p(Float(config.minP), 1))
                    llama_sampler_chain_add(chain, llama_sampler_init_temp(Float(config.temperature)))
                    llama_sampler_chain_add(chain, llama_sampler_init_dist(config.seed))
                }

                var generated = 0
                var firstTokenAt: UInt64?
                var stopReason: LlamaStopReason = .maxTokens
                var outputText = ""

                while generated < maxNew {
                    if self.isCancelled() { stopReason = .cancelled; break }
                    let token = llama_sampler_sample(chain, ctx, -1)
                    if llama_vocab_is_eog(vocab, token) { stopReason = .eog; break }
                    if firstTokenAt == nil { firstTokenAt = DispatchTime.now().uptimeNanoseconds }

                    if let piece = self.tokenText(token, decoder: decoder), !piece.isEmpty {
                        outputText += piece
                        onToken(piece)
                    }
                    generated += 1

                    if generated >= maxNew { stopReason = .maxTokens; break }
                    if Int(self.nPast) + 1 >= nCtx { stopReason = .contextFull; break }

                    llama_batch_ext_clear(batch)
                    let batchIndex = llama_batch_ext_add_token(batch, 0, token)
                    guard batchIndex >= 0 else { throw LlamaError.decodeFailed(batchIndex) }
                    var pos = llama_pos(self.nPast)
                    llama_batch_ext_set_pos(batch, batchIndex, &pos)
                    llama_batch_ext_set_output_logits(batch, batchIndex, true)
                    let rc = llama_process(ctx, LLAMA_PROCESS_TYPE_DECODE, batch)
                    guard rc == 0 else { throw LlamaError.decodeFailed(rc) }
                    self.nPast += 1
                    self.cachedTokens.append(token)
                }

                let tail = decoder.flush()
                if !tail.isEmpty {
                    outputText += tail
                    onToken(tail)
                }
                let end = DispatchTime.now().uptimeNanoseconds
                let first = firstTokenAt ?? end
                let promptSeconds = max(0.0001, Double(first - start) / 1_000_000_000.0)
                let decodeSeconds = max(0.0001, Double(end - first) / 1_000_000_000.0)
                let stats = GenerationStats(
                    promptTokens: tokens.count,
                    outputTokens: generated,
                    promptTPS: Double(tokens.count - reused) / promptSeconds,
                    decodeTPS: Double(generated) / decodeSeconds,
                    ttft: Double(first - start) / 1_000_000_000.0,
                    totalTime: Double(end - start) / 1_000_000_000.0
                )
                let result = LlamaRunResult(stopReason: stopReason, stats: stats, promptTokens: tokens.count, reusedTokens: reused)
                EngineLog.shared.add(String(format: "生成结束 %@ · %d tok · 解码 %.1f t/s · 预填 %.1f t/s · 可用 %.2fGB",
                                           stopReason.rawValue, generated, stats.decodeTPS, stats.promptTPS, Hardware.availableGB()))
                self.finishOnMain(completion, .success(result))
            } catch {
                if let ctx = self.ctx {
                    llama_memory_clear(llama_get_memory(ctx), true)
                }
                self.cachedTokens = []
                self.nPast = 0
                let tail = decoder.flush()
                if !tail.isEmpty { onToken(tail) }
                EngineLog.shared.add("生成失败：\(error.localizedDescription)")
                self.finishOnMain(completion, .failure(error))
            }
        }
    }

    func generateVision(prompt: String,
                        imageData: Data,
                        config: LlamaGenerationConfig,
                        onToken: @escaping (String) -> Void,
                        completion: @escaping (Result<LlamaRunResult, Error>) -> Void) {
        queue.async { [weak self] in
            guard let self else { return }
            guard let ctx = self.ctx, let vocab = self.vocab, let batch = self.batch, let mctx = self.mctx else {
                self.finishOnMain(completion, .failure(LlamaError.visionUnavailable))
                return
            }
            guard !self.generationActive else {
                self.finishOnMain(completion, .failure(LlamaError.loadFailed("已有生成任务在运行")))
                return
            }
            self.generationActive = true
            self.setCancel(false)
            defer {
                self.generationActive = false
                self.setCancel(false)
            }

            let decoder = UTF8StreamDecoder()
            let start = DispatchTime.now().uptimeNanoseconds
            let nCtx = self.contextSize

            do {
                llama_memory_clear(llama_get_memory(ctx), true)
                self.cachedTokens = []
                self.nPast = 0

                let wrapper = imageData.withUnsafeBytes { raw -> mtmd_helper_bitmap_wrapper in
                    let pointer = raw.bindMemory(to: UInt8.self).baseAddress
                    return mtmd_helper_bitmap_init_from_buf(mctx, pointer, imageData.count, false, mtmd_helper_init_opt_default())
                }
                guard let bitmap = wrapper.bitmap else {
                    throw LlamaError.visionUnavailable
                }
                defer { mtmd_bitmap_free(bitmap) }
                guard let chunks = mtmd_input_chunks_init() else {
                    throw LlamaError.visionUnavailable
                }
                defer { mtmd_input_chunks_free(chunks) }

                var inputText = mtmd_input_text(text: nil, text_len: 0, add_special: true, parse_special: true)
                let tokenizeResult: Int32 = prompt.withCString { cstr in
                    inputText.text = cstr
                    inputText.text_len = strlen(cstr)
                    var bitmapPointer: OpaquePointer? = bitmap
                    return mtmd_tokenize(mctx, chunks, &inputText, &bitmapPointer, 1)
                }
                guard tokenizeResult == 0 else { throw LlamaError.visionUnavailable }

                let promptTokens = Int(mtmd_helper_get_n_tokens(chunks))
                let promptPositions = Int(mtmd_helper_get_n_pos(chunks))
                guard promptPositions + 8 < nCtx else {
                    throw LlamaError.contextOverflow(promptPositions, nCtx)
                }
                let maxNew = min(config.maxTokens, nCtx - promptPositions - 1)
                guard maxNew > 0 else { throw LlamaError.contextOverflow(promptPositions, nCtx) }

                var newNPast: llama_pos = 0
                let evalResult = mtmd_helper_eval_chunks(mctx, ctx, chunks, 0, 0, 512, true, &newNPast)
                guard evalResult == 0 else { throw LlamaError.decodeFailed(evalResult) }
                self.nPast = newNPast

                let chain = llama_sampler_chain_init(llama_sampler_chain_default_params())
                guard let chain else { throw LlamaError.loadFailed("采样器创建失败") }
                defer { llama_sampler_free(chain) }
                if config.temperature <= 0.01 {
                    llama_sampler_chain_add(chain, llama_sampler_init_greedy())
                } else {
                    let nVocab = llama_vocab_n_tokens(vocab)
                    llama_sampler_chain_add(chain, llama_sampler_init_penalties(nVocab, 64, Float(config.repeatPenalty), 0, 0))
                    llama_sampler_chain_add(chain, llama_sampler_init_top_k(Int32(config.topK)))
                    llama_sampler_chain_add(chain, llama_sampler_init_top_p(Float(config.topP), 1))
                    llama_sampler_chain_add(chain, llama_sampler_init_min_p(Float(config.minP), 1))
                    llama_sampler_chain_add(chain, llama_sampler_init_temp(Float(config.temperature)))
                    llama_sampler_chain_add(chain, llama_sampler_init_dist(config.seed))
                }

                var generated = 0
                var firstTokenAt: UInt64?
                var stopReason: LlamaStopReason = .maxTokens

                while generated < maxNew {
                    if self.isCancelled() { stopReason = .cancelled; break }
                    let token = llama_sampler_sample(chain, ctx, -1)
                    if llama_vocab_is_eog(vocab, token) { stopReason = .eog; break }
                    if firstTokenAt == nil { firstTokenAt = DispatchTime.now().uptimeNanoseconds }

                    if let piece = self.tokenText(token, decoder: decoder), !piece.isEmpty {
                        onToken(piece)
                    }
                    generated += 1

                    if generated >= maxNew { stopReason = .maxTokens; break }
                    if Int(self.nPast) + 1 >= nCtx { stopReason = .contextFull; break }

                    llama_batch_ext_clear(batch)
                    let batchIndex = llama_batch_ext_add_token(batch, 0, token)
                    guard batchIndex >= 0 else { throw LlamaError.decodeFailed(batchIndex) }
                    var pos = llama_pos(self.nPast)
                    llama_batch_ext_set_pos(batch, batchIndex, &pos)
                    llama_batch_ext_set_output_logits(batch, batchIndex, true)
                    let rc = llama_process(ctx, LLAMA_PROCESS_TYPE_DECODE, batch)
                    guard rc == 0 else { throw LlamaError.decodeFailed(rc) }
                    self.nPast += 1
                    self.cachedTokens.append(token)
                }

                let tail = decoder.flush()
                if !tail.isEmpty { onToken(tail) }
                let end = DispatchTime.now().uptimeNanoseconds
                let first = firstTokenAt ?? end
                let promptSeconds = max(0.0001, Double(first - start) / 1_000_000_000.0)
                let decodeSeconds = max(0.0001, Double(end - first) / 1_000_000_000.0)
                let stats = GenerationStats(
                    promptTokens: promptTokens,
                    outputTokens: generated,
                    promptTPS: Double(promptTokens) / promptSeconds,
                    decodeTPS: Double(generated) / decodeSeconds,
                    ttft: Double(first - start) / 1_000_000_000.0,
                    totalTime: Double(end - start) / 1_000_000_000.0
                )
                let result = LlamaRunResult(stopReason: stopReason, stats: stats, promptTokens: promptTokens, reusedTokens: 0)
                EngineLog.shared.add(String(format: "视觉生成结束 %@ · %d tok · 解码 %.1f t/s · 预填 %.1f t/s",
                                           stopReason.rawValue, generated, stats.decodeTPS, stats.promptTPS))
                llama_memory_clear(llama_get_memory(ctx), true)
                self.cachedTokens = []
                self.nPast = 0
                self.finishOnMain(completion, .success(result))
            } catch {
                llama_memory_clear(llama_get_memory(ctx), true)
                self.cachedTokens = []
                self.nPast = 0
                let tail = decoder.flush()
                if !tail.isEmpty { onToken(tail) }
                EngineLog.shared.add("视觉生成失败：\(error.localizedDescription)")
                self.finishOnMain(completion, .failure(error))
            }
        }
    }

    // MARK: - Helpers

    private func tokenize(_ text: String) throws -> [llama_token] {
        guard let vocab else { throw LlamaError.notLoaded }
        let byteCount = Int32(text.utf8.count)
        let needed = llama_tokenize(vocab, text, byteCount, nil, 0, true, true)
        if needed < 0 {
            let count = Int(-needed)
            var tokens = [llama_token](repeating: 0, count: count)
            let written = llama_tokenize(vocab, text, byteCount, &tokens, Int32(count), true, true)
            guard written >= 0 else { throw LlamaError.tokenizeFailed }
            return Array(tokens.prefix(Int(written)))
        }
        if needed == 0 { return [] }
        var tokens = [llama_token](repeating: 0, count: Int(needed))
        let written = llama_tokenize(vocab, text, byteCount, &tokens, needed, true, true)
        guard written >= 0 else { throw LlamaError.tokenizeFailed }
        return Array(tokens.prefix(Int(written)))
    }

    private func tokenText(_ token: llama_token, decoder: UTF8StreamDecoder) -> String? {
        guard let vocab else { return nil }
        var buffer = [CChar](repeating: 0, count: 256)
        var written = llama_token_to_piece(vocab, token, &buffer, Int32(buffer.count), 0, false)
        if written < 0 {
            let needed = Int(-written)
            buffer = [CChar](repeating: 0, count: max(needed, 16))
            written = llama_token_to_piece(vocab, token, &buffer, Int32(buffer.count), 0, false)
        }
        guard written > 0 else { return nil }
        let data = buffer.withUnsafeBytes { Data($0.prefix(Int(written))) }
        return decoder.push(data)
    }

    private static func ggmlType(_ name: String) -> ggml_type {
        switch name {
        case "f16": return GGML_TYPE_F16
        case "q4_0": return GGML_TYPE_Q4_0
        case "q8_0":
            return GGML_TYPE_Q8_0
        default:
            return GGML_TYPE_Q8_0
        }
    }

    private static func estimateKVGB(context: Int, paramsB: Double, kv: String) -> Double {
        let base = Double(context) * max(paramsB, 0.5) * 0.000005
        switch kv {
        case "f16": return base * 1.9
        case "q4_0": return base * 0.56
        default: return base
        }
    }

    private static func sizeText(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private func setCancel(_ value: Bool) {
        stateLock.lock()
        cancelRequested = value
        stateLock.unlock()
    }

    private func isCancelled() -> Bool {
        stateLock.lock()
        let value = cancelRequested
        stateLock.unlock()
        return value
    }

    private func setLoadCancelled(_ value: Bool) {
        stateLock.lock()
        loadCancelRequested = value
        stateLock.unlock()
    }

    private func isLoadCancelled() -> Bool {
        stateLock.lock()
        let value = loadCancelRequested
        stateLock.unlock()
        return value
    }

    private func finishOnMain<T>(_ completion: @escaping (Result<T, Error>) -> Void, _ result: Result<T, Error>) {
        DispatchQueue.main.async { completion(result) }
    }
}
