import SwiftUI
import UIKit

struct WorkspaceBrowserView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    let onSelect: (String) -> Void
    let initialPath: String?
    let enforceEscape: Bool
    let selectTitle: String
    let showSetAsWorkspace: Bool

    @State private var roots: [WorkspaceRoot] = []
    @State private var currentPath = ""
    @State private var entries: [WorkspaceEntry] = []
    @State private var errorText: String?
    @State private var loading = false
    @State private var query = ""
    @State private var showHidden = false
    @State private var sortMode: SortMode = .name
    @State private var prompt: PromptKind?
    @State private var promptText = ""
    @State private var previewEntry: WorkspaceEntry?
    @State private var renameTarget: WorkspaceEntry?
    @State private var deleteTarget: WorkspaceEntry?
    @State private var infoText: String?
    @State private var clipboardPath: String?
    @State private var clipboardIsCut = false

    init(initialPath: String? = nil,
         enforceEscape: Bool = true,
         selectTitle: String = "选择当前文件夹",
         showSetAsWorkspace: Bool = true,
         onSelect: @escaping (String) -> Void) {
        self.initialPath = initialPath
        self.enforceEscape = enforceEscape
        self.selectTitle = selectTitle
        self.showSetAsWorkspace = showSetAsWorkspace
        self.onSelect = onSelect
    }

    private enum SortMode: String, CaseIterable, Hashable {
        case name = "名称"
        case size = "大小"
        case date = "修改时间"
    }

    private enum PromptKind: Identifiable, Equatable {
        case newFolder
        case newFile
        case rename
        case jump

        var id: String {
            switch self {
            case .newFolder: return "folder"
            case .newFile: return "file"
            case .rename: return "rename"
            case .jump: return "jump"
            }
        }

        var title: String {
            switch self {
            case .newFolder: return "新建文件夹"
            case .newFile: return "新建文件"
            case .rename: return "重命名"
            case .jump: return "跳转到路径"
            }
        }
    }

    var body: some View {
        ZStack {
            Theme.bgGradient.ignoresSafeArea()
            VStack(spacing: 0) {
                pathBar
                Rectangle().fill(Theme.hairline).frame(height: 1)
                content
                bottomBar
            }
        }
        .navigationTitle("文件管理器")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("关闭") { dismiss() }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Section("新建") {
                        Button { beginPrompt(.newFolder, "新建文件夹") } label: {
                            Label("新建文件夹", systemImage: "folder.badge.plus")
                        }
                        Button { beginPrompt(.newFile, "untitled.txt") } label: {
                            Label("新建文件", systemImage: "doc.badge.plus")
                        }
                    }
                    Section("显示") {
                        Toggle("显示隐藏文件", isOn: $showHidden)
                        Picker("排序", selection: $sortMode) {
                            ForEach(SortMode.allCases, id: \.self) { Text(L10n.t($0.rawValue)).tag($0) }
                        }
                    }
                    Section("跳转") {
                        Button { beginPrompt(.jump, currentPath) } label: {
                            Label("跳转到路径…", systemImage: "arrow.right.circle")
                        }
                        Button { reload() } label: {
                            Label("刷新", systemImage: "arrow.clockwise")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundStyle(Theme.mint)
                }
            }
        }
        .sheet(item: $prompt) { kind in
            TextPromptSheet(title: kind.title,
                            text: $promptText,
                            placeholder: kind == .rename ? "新名称" : "路径或名称") {
                commit(kind)
            }
        }
        .sheet(item: $previewEntry) { entry in
            FilePreviewView(entry: entry).keyboardDismissOverlay()
        }
        .confirmationDialog("删除？", isPresented: Binding(
            get: { deleteTarget != nil },
            set: { if !$0 { deleteTarget = nil } }
        ), titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                if let target = deleteTarget { delete(target) }
            }
            Button("取消", role: .cancel) { deleteTarget = nil }
        } message: {
            Text(L10n.t("\(deleteTarget?.name ?? "") 将被永久删除。"))
        }
        .alert("信息", isPresented: Binding(
            get: { infoText != nil },
            set: { if !$0 { infoText = nil } }
        )) {
            Button("知道了", role: .cancel) { infoText = nil }
        } message: {
            Text(L10n.t(infoText ?? ""))
        }
        .onAppear {
            // 先让文件管理器界面立即弹出，避免首帧同步授权/目录枚举造成卡顿。
            roots = app.workspace.browserRoots()
            if currentPath.isEmpty {
                currentPath = initialPath
                    ?? app.workspace.selectedRoot?.path
                    ?? app.workspace.appWorkspacePath
            }
            loading = true
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 140_000_000)
                if enforceEscape && app.workspace.tier != .escapeFull {
                    app.workspace.setTier(.escapeFull)
                    roots = app.workspace.browserRoots()
                }
                reload()
            }
        }
    }

    // MARK: - Path bar

    private var pathBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Menu {
                    ForEach(roots) { root in
                        Button(L10n.t(root.name)) { jump(root.path) }
                    }
                } label: {
                    Label("根目录", systemImage: "externaldrive")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.mint)
                }
                Button { goUp() } label: {
                    Label("上一级", systemImage: "arrow.up")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(canGoUp ? Theme.textSecondary : Theme.textTertiary)
                }
                .disabled(!canGoUp)
                Button { reload() } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
                Button { beginPrompt(.jump, currentPath) } label: {
                    Label("路径", systemImage: "arrow.right.circle")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                if loading { ProgressView().controlSize(.mini).tint(Theme.mint) }
                Text(L10n.t("\(displayEntries.count) 项"))
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
            }

            Text(currentPath)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(2)

            ShortcutBar(shortcuts: [
                .init(title: "工作区", path: app.workspace.appWorkspacePath, color: Theme.mint),
                .init(title: "App 本体", path: app.workspace.appBundlePath, color: Theme.amber),
                .init(title: "命令快捷", path: app.workspace.commandLinksPath, color: Theme.amber),
                .init(title: "App 沙盒", path: NSHomeDirectory(), color: Theme.mint),
                .init(title: "Documents", path: (NSHomeDirectory() as NSString).appendingPathComponent("Documents"), color: Theme.mint),
                .init(title: "App Library", path: (NSHomeDirectory() as NSString).appendingPathComponent("Library"), color: Theme.mint),
                .init(title: "tmp", path: (NSHomeDirectory() as NSString).appendingPathComponent("tmp"), color: Theme.mint),
                .init(title: "应用容器", path: "/private/var/mobile/Containers/Data", color: Theme.amber),
                .init(title: "共享容器", path: "/private/var/mobile/Containers/Shared", color: Theme.amber),
                .init(title: "媒体", path: "/private/var/mobile/Media", color: Theme.amber),
                .init(title: "系统 Library", path: "/private/var/mobile/Library", color: Theme.amber),
                .init(title: "系统数据", path: "/var/containers/Data/System", color: Theme.red),
                .init(title: "系统组", path: "/var/containers/Shared/SystemGroup", color: Theme.red)
            ], onJump: jump)

            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textTertiary)
                TextField("过滤当前目录", text: $query)
                    .font(.system(size: 11))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 9).fill(Theme.dynamicBlack(0.18)))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.hairline, lineWidth: 1))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    // MARK: - List

    @ViewBuilder
    private var content: some View {
        if let errorText {
            VStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(Theme.amber)
                Text(L10n.t(errorText))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                Button("重试") { reload() }.buttonStyle(GhostButtonStyle())
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if displayEntries.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "folder")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(Theme.textTertiary)
                Text(L10n.t(query.isEmpty ? "空目录" : "没有匹配项"))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(displayEntries) { entry in
                        entryRow(entry)
                        Rectangle().fill(Theme.hairline).frame(height: 1)
                            .padding(.leading, 46)
                    }
                }
            }
        }
    }

    private var displayEntries: [WorkspaceEntry] {
        var result = entries.filter { showHidden || !$0.name.hasPrefix(".") }
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !needle.isEmpty {
            result = result.filter { $0.name.localizedCaseInsensitiveContains(needle) }
        }
        if sortMode == .name {
            result.sort {
                if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
        } else if sortMode == .size {
            result.sort {
                if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
                return $0.size > $1.size
            }
        } else {
            result.sort {
                if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
                return ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast)
            }
        }
        return result
    }

    private func entryRow(_ entry: WorkspaceEntry) -> some View {
        Button {
            if entry.isDirectory {
                currentPath = entry.path
                query = ""
                reload()
            } else {
                previewEntry = entry
            }
        } label: {
            HStack(spacing: 11) {
                Image(systemName: entry.isDirectory ? "folder.fill" : "doc.text")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(entry.isDirectory ? Theme.mint : Theme.textTertiary)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.name)
                        .font(.system(size: 13, weight: entry.isDirectory ? .medium : .regular))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Text(entry.isDirectory ? L10n.t("文件夹") : entry.sizeText)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                }
                Spacer()
                if entry.isDirectory {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if entry.isDirectory {
                Button { currentPath = entry.path; reload() } label: { Label("打开", systemImage: "folder") }
                if showSetAsWorkspace {
                    Button { onSelect(entry.path); dismiss() } label: { Label("设为工作区", systemImage: "checkmark.circle") }
                }
            } else {
                Button { previewEntry = entry } label: { Label("预览/编辑", systemImage: "eye") }
            }
            Button { clipboardPath = entry.path; clipboardIsCut = false } label: { Label("复制", systemImage: "doc.on.doc") }
            Button { clipboardPath = entry.path; clipboardIsCut = true } label: { Label("剪切", systemImage: "scissors") }
            Button { renameTarget = entry; beginPrompt(.rename, entry.name) } label: { Label("重命名", systemImage: "pencil") }
            Button { info(entry) } label: { Label("信息", systemImage: "info.circle") }
            Button { share(entry) } label: { Label("分享", systemImage: "square.and.arrow.up") }
            Divider()
            Button(role: .destructive) { deleteTarget = entry } label: { Label("删除", systemImage: "trash") }
        }
    }

    // MARK: - Bottom

    private var bottomBar: some View {
        VStack(spacing: 7) {
            if let clipboardPath {
                HStack(spacing: 8) {
                    Text(L10n.t(clipboardIsCut ? "剪切：\(clipboardPath)" : "复制：\(clipboardPath)"))
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                    Spacer()
                    Button("粘贴到此处") { paste() }
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.mint)
                    Button { self.clipboardPath = nil } label: {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.dynamicWhite(0.035)))
            }

            Button {
                onSelect(currentPath)
                dismiss()
            } label: {
                Label(L10n.t(selectTitle), systemImage: "checkmark.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(GradientButtonStyle())

            Text(L10n.t(enforceEscape
                        ? "App 沙盒内 → App 读写；沙盒外 → 逃逸完整。文件操作会直接落盘。"
                        : "文件操作会立即写入磁盘。"))
                .font(.system(size: 8.5))
                .foregroundStyle(Theme.textTertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Theme.bg)
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    // MARK: - Actions

    private var parentPath: String { (currentPath as NSString).deletingLastPathComponent }

    private var canGoUp: Bool {
        parentPath != currentPath && roots.contains {
            normalized(parentPath) == normalized($0.path) || normalized(parentPath).hasPrefix(normalized($0.path) + "/")
        }
    }

    private func normalized(_ path: String) -> String {
        var value = URL(fileURLWithPath: path).standardizedFileURL.path
        if value.hasPrefix("/private/var/") { value = String(value.dropFirst("/private".count)) }
        return value
    }

    private func goUp() {
        guard canGoUp else { return }
        currentPath = parentPath
        query = ""
        reload()
    }

    private func jump(_ path: String) {
        do {
            _ = try app.workspace.list(path)
            currentPath = path
            query = ""
            reload()
        } catch {
            errorText = "无法访问 \(path)：\(error.localizedDescription)"
        }
    }

    private func reload() {
        loading = true
        defer { loading = false }
        do {
            entries = try app.workspace.list(currentPath)
            errorText = nil
        } catch {
            entries = []
            errorText = error.localizedDescription
        }
    }

    private func beginPrompt(_ kind: PromptKind, _ text: String) {
        promptText = text
        prompt = kind
    }

    private func commit(_ kind: PromptKind) {
        prompt = nil
        switch kind {
        case .newFolder:
            try? app.workspace.mkdir((currentPath as NSString).appendingPathComponent(promptText))
            reload()
        case .newFile:
            try? app.workspace.write((currentPath as NSString).appendingPathComponent(promptText), data: Data())
            reload()
        case .rename:
            guard let target = renameTarget else { return }
            let destination = ((target.path as NSString).deletingLastPathComponent as NSString)
                .appendingPathComponent(promptText)
            do {
                _ = try copyPath(target.path, destination)
                try app.workspace.remove(target.path)
                reload()
            } catch {
                errorText = "重命名失败：\(error.localizedDescription)"
            }
        case .jump:
            jump(promptText)
        }
    }

    private func copyPath(_ source: String, _ destination: String) throws -> Int {
        if source == destination { return 0 }
        if destination.hasPrefix(source + "/") { throw WorkspaceError.io("不能复制到自身子目录") }
        if let children = try? app.workspace.list(source) {
            try app.workspace.mkdir(destination)
            var count = 0
            for child in children {
                count += try copyPath(child.path, (destination as NSString).appendingPathComponent(child.name))
            }
            return count
        }
        let data = try app.workspace.read(source, maxBytes: 64_000_000)
        try app.workspace.write(destination, data: data)
        return 1
    }

    private func paste() {
        guard let source = clipboardPath else { return }
        let name = (source as NSString).lastPathComponent
        var destination = (currentPath as NSString).appendingPathComponent(name)
        var suffix = 2
        while (try? app.workspace.list(destination)) != nil {
            destination = (currentPath as NSString).appendingPathComponent("\(name)-\(suffix)")
            suffix += 1
        }
        do {
            _ = try copyPath(source, destination)
            if clipboardIsCut {
                try app.workspace.remove(source)
                clipboardPath = nil
            }
            reload()
        } catch {
            errorText = "粘贴失败：\(error.localizedDescription)"
        }
    }

    private func delete(_ entry: WorkspaceEntry) {
        do {
            try app.workspace.remove(entry.path)
            deleteTarget = nil
            reload()
        } catch {
            errorText = "删除失败：\(error.localizedDescription)"
        }
    }

    private func info(_ entry: WorkspaceEntry) {
        let stat = app.workspace.stat(entry.path) ?? [:]
        infoText = "路径：\(entry.path)\n" + stat.sorted { $0.key < $1.key }
            .map { "\($0.key): \($0.value)" }
            .joined(separator: "\n")
    }

    private func share(_ entry: WorkspaceEntry) {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              let window = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first,
              var top = window.rootViewController else { return }
        while let presented = top.presentedViewController { top = presented }
        let controller = UIActivityViewController(activityItems: [URL(fileURLWithPath: entry.path)],
                                                   applicationActivities: nil)
        if let popover = controller.popoverPresentationController {
            popover.sourceView = top.view
            popover.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
        }
        top.present(controller, animated: true)
    }
}

private struct ShortcutBar: View {
    struct Shortcut: Identifiable {
        let title: String
        let path: String
        let color: Color
        var id: String { title + path }
    }

    let shortcuts: [Shortcut]
    let onJump: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                ForEach(shortcuts) { shortcut in
                    Button {
                        onJump(shortcut.path)
                    } label: {
                        Text(L10n.t(shortcut.title))
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(shortcut.color)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(shortcut.color.opacity(0.10)))
                            .overlay(Capsule().stroke(shortcut.color.opacity(0.22), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct TextPromptSheet: View {
    let title: String
    @Binding var text: String
    let placeholder: String
    let onSubmit: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                TextField(L10n.t(placeholder), text: $text)
                    .font(.system(size: 14, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.dynamicBlack(0.22)))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.hairline, lineWidth: 1))
                Button {
                    onSubmit()
                    dismiss()
                } label: {
                    Text("确定").frame(maxWidth: .infinity)
                }
                .buttonStyle(GradientButtonStyle())
                Spacer()
            }
            .padding(18)
            .background(Theme.bgGradient.ignoresSafeArea())
            .navigationTitle(L10n.t(title))
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.height(220)])
    }
}
