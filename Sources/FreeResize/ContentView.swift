import AppKit
import SwiftUI

@MainActor
final class FreeResizeViewModel: ObservableObject {
    @Published var isTrusted: Bool = false
    @Published var windows: [ManagedWindowInfo] = []
    @Published var selectedWindowID: String?
    @Published var targetWidth: Double = 800
    @Published var targetHeight: Double = 600
    @Published var centerOnResize: Bool = true
    @Published var livePreviewResize: Bool = true
    @Published var statusNote: String?
    @Published var newPresetName: String = ""

    let store = CustomPresetStore()

    init() {
        refreshPermissionAndWindows()
        setupHotKeys()
    }

    var selectedWindow: ManagedWindowInfo? {
        if let id = selectedWindowID,
           let match = windows.first(where: { $0.id == id }) {
            return match
        }
        return windows.first
    }

    func refreshPermissionAndWindows() {
        isTrusted = WindowResizer.shared.isAccessibilityTrusted
        guard isTrusted else {
            windows = []
            return
        }

        let listed = WindowResizer.shared.listOpenWindows()
        windows = listed

        if let currentID = selectedWindowID,
           let match = listed.first(where: { $0.id == currentID }) {
            targetWidth = Double(Int(match.frame.width))
            targetHeight = Double(Int(match.frame.height))
        } else if let first = listed.first {
            selectedWindowID = first.id
            targetWidth = Double(Int(first.frame.width))
            targetHeight = Double(Int(first.frame.height))
        }
    }

    func selectWindow(id: String?) {
        selectedWindowID = id
        if let win = selectedWindow {
            targetWidth = Double(Int(win.frame.width))
            targetHeight = Double(Int(win.frame.height))
            statusNote = "\(win.displayName) を選択中（現在 \(Int(win.frame.width)) × \(Int(win.frame.height))）"
        }
    }

    func applyCustomSize(force: Bool = false) {
        guard let win = selectedWindow else { return }
        if !force && !livePreviewResize { return }

        let result = WindowResizer.shared.applyCustomSize(
            width: targetWidth,
            height: targetHeight,
            centerOnScreen: centerOnResize,
            to: win
        )
        handleResizeResult(result, windowName: win.appName)
    }

    func applyPreset(_ preset: SizePreset) {
        targetWidth = preset.width
        targetHeight = preset.height
        applyCustomSize(force: true)
    }

    func applySnapLayout(_ layout: SnapLayout) {
        guard let win = selectedWindow else { return }
        let result = WindowResizer.shared.applyLayout(layout, to: win)
        targetWidth = Double(Int(result.actualSize.width))
        targetHeight = Double(Int(result.actualSize.height))
        handleResizeResult(result, windowName: win.appName)
    }

    func saveCurrentAsPreset() {
        store.addPreset(name: newPresetName, width: targetWidth, height: targetHeight)
        newPresetName = ""
    }

    func updateHotKeyState(_ enabled: Bool) {
        store.hotKeysEnabled = enabled
        if enabled {
            HotKeyManager.shared.registerDefaults()
        } else {
            HotKeyManager.shared.unregisterAll()
        }
    }

    private func setupHotKeys() {
        HotKeyManager.shared.onTrigger = { [weak self] layout in
            guard let self else { return }
            guard WindowResizer.shared.isAccessibilityTrusted else { return }
            if let frontWin = WindowResizer.shared.frontmostWindow() {
                WindowResizer.shared.applyLayout(layout, to: frontWin)
            } else if let selected = self.selectedWindow {
                WindowResizer.shared.applyLayout(layout, to: selected)
            }
        }
        if store.hotKeysEnabled {
            HotKeyManager.shared.registerDefaults()
        }
    }

    private func handleResizeResult(_ result: ResizeResult, windowName: String) {
        if let note = result.note {
            statusNote = "⚠️ \(note)"
        } else {
            statusNote = "✅ \(windowName) を \(Int(result.actualSize.width)) × \(Int(result.actualSize.height)) に変更しました"
        }
    }
}

struct ContentView: View {
    @StateObject private var viewModel = FreeResizeViewModel()

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            if !viewModel.isTrusted {
                permissionBanner
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    targetWindowSection
                    customSizeSection
                    snapLayoutSection
                    presetSection
                    hotKeySection
                }
                .padding(18)
            }

            Divider()

            footerStatusBar
        }
        .frame(minWidth: 580, minHeight: 680)
        .onAppear {
            viewModel.refreshPermissionAndWindows()
        }
    }

    // MARK: - ヘッダー

    private var headerBar: some View {
        HStack(spacing: 12) {
            if let icon = NSApp.applicationIconImage {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 40, height: 40)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("FreeResize")
                    .font(.title3.bold())
                Text("Finder やシステム設定など、あらゆるウィンドウのサイズと配置を自在に変更")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                viewModel.refreshPermissionAndWindows()
            } label: {
                Label("ウィンドウ更新", systemImage: "arrow.clockwise")
            }
        }
        .padding(16)
        .background(.bar)
    }

    // MARK: - アクセシビリティ権限バナー

    private var permissionBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "hand.raised.fill")
                .font(.title2)
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("アクセシビリティ権限が必要です")
                    .font(.subheadline.bold())
                Text("Finder や他アプリのウィンドウサイズを変更するには許可が必要です。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("許可ダイアログを表示") {
                WindowResizer.shared.promptAccessibilityPermission()
            }
            Button("設定を開く") {
                WindowResizer.shared.openAccessibilitySettings()
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
        }
        .padding(14)
        .background(.orange.opacity(0.12))
    }

    // MARK: - 対象ウィンドウ選択

    private var targetWindowSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("操作するウィンドウ", systemImage: "macwindow")
                .font(.subheadline.bold())

            if viewModel.windows.isEmpty {
                Text("変更可能なウィンドウが見つかりません（Finder やシステム設定などを開いて「ウィンドウ更新」を押してください）")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Picker("", selection: Binding(
                    get: { viewModel.selectedWindowID ?? viewModel.windows.first?.id },
                    set: { viewModel.selectWindow(id: $0) }
                )) {
                    ForEach(viewModel.windows) { win in
                        Text("\(win.displayName)  (\(Int(win.frame.width))×\(Int(win.frame.height)))")
                            .tag(Optional(win.id))
                    }
                }
                .labelsHidden()
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - 自由サイズ変更

    private var customSizeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("自由サイズ指定 (px)", systemImage: "arrow.up.left.and.arrow.down.right")
                    .font(.subheadline.bold())
                Spacer()
                Toggle("リアルタイム反映", isOn: $viewModel.livePreviewResize)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                Toggle("変更時に中央配置", isOn: $viewModel.centerOnResize)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
            }

            HStack(spacing: 12) {
                Text("幅 (W):")
                    .frame(width: 54, alignment: .leading)
                Slider(value: $viewModel.targetWidth, in: 280...2400, step: 10)
                    .onChange(of: viewModel.targetWidth) { _, _ in
                        viewModel.applyCustomSize()
                    }
                TextField("", value: $viewModel.targetWidth, format: .number)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 72)
                    .onSubmit { viewModel.applyCustomSize(force: true) }
            }

            HStack(spacing: 12) {
                Text("高さ (H):")
                    .frame(width: 54, alignment: .leading)
                Slider(value: $viewModel.targetHeight, in: 200...1600, step: 10)
                    .onChange(of: viewModel.targetHeight) { _, _ in
                        viewModel.applyCustomSize()
                    }
                TextField("", value: $viewModel.targetHeight, format: .number)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 72)
                    .onSubmit { viewModel.applyCustomSize(force: true) }
            }

            HStack {
                Button("このサイズを適用") {
                    viewModel.applyCustomSize(force: true)
                }
                .buttonStyle(.borderedProminent)
                .tint(.teal)
                .disabled(viewModel.selectedWindow == nil)

                Spacer()

                Text("※ システム設定など一部アプリは OS 側の最小幅以下には縮まない場合があります")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - 画面分割＆配置

    private var snapLayoutSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("ワンクリック配置＆画面分割", systemImage: "rectangle.split.2x2")
                .font(.subheadline.bold())

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                ForEach(SnapLayout.allCases) { layout in
                    Button {
                        viewModel.applySnapLayout(layout)
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: layout.systemImage)
                                .font(.system(size: 16))
                            Text(layout.title)
                                .font(.caption2.weight(.medium))
                            if let hint = layout.shortcutHint {
                                Text(hint)
                                    .font(.system(size: 9))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 54)
                    }
                    .buttonStyle(.bordered)
                    .disabled(viewModel.selectedWindow == nil)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - お気に入りサイズプリセット

    private var presetSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("よく使うマイサイズ", systemImage: "bookmark.fill")
                .font(.subheadline.bold())

            HStack(spacing: 8) {
                TextField("プリセット名（例：Finder コンパクト）", text: $viewModel.newPresetName)
                    .textFieldStyle(.roundedBorder)
                Button("現在のサイズを登録") {
                    viewModel.saveCurrentAsPreset()
                }
            }

            if !viewModel.store.presets.isEmpty {
                FlowPresetList(
                    presets: viewModel.store.presets,
                    onApply: { viewModel.applyPreset($0) },
                    onDelete: { viewModel.store.deletePreset($0) }
                )
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - ショートカット設定

    private var hotKeySection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("グローバルショートカットを有効にする（ウィンドウを閉じても動作）", isOn: Binding(
                get: { viewModel.store.hotKeysEnabled },
                set: { viewModel.updateHotKeyState($0) }
            ))
            .toggleStyle(.switch)

            Text("⌃⌥←/→/↑/↓（画面半分）、⌃⌥C（中央）、⌃⌥↩（最大化）を最前面ウィンドウに適用します。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - フッター

    private var footerStatusBar: some View {
        HStack {
            Text(viewModel.statusNote ?? "準備完了")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }
}

private struct FlowPresetList: View {
    let presets: [SizePreset]
    let onApply: (SizePreset) -> Void
    let onDelete: (SizePreset) -> Void

    var body: some View {
        VStack(spacing: 6) {
            ForEach(presets) { preset in
                HStack {
                    Button {
                        onApply(preset)
                    } label: {
                        HStack {
                            Text(preset.name)
                                .font(.caption.weight(.medium))
                            Spacer()
                            Text("\(Int(preset.width)) × \(Int(preset.height))")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        onDelete(preset)
                    } label: {
                        Image(systemName: "trash")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
    }
}
