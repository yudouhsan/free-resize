import AppKit
import ApplicationServices
import Foundation

enum SnapLayout: String, CaseIterable, Identifiable, Sendable {
    case leftHalf
    case rightHalf
    case topHalf
    case bottomHalf
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight
    case center
    case maximize

    var id: String { rawValue }

    var title: String {
        switch self {
        case .leftHalf: return "左半分"
        case .rightHalf: return "右半分"
        case .topHalf: return "上半分"
        case .bottomHalf: return "下半分"
        case .topLeft: return "左上"
        case .topRight: return "右上"
        case .bottomLeft: return "左下"
        case .bottomRight: return "右下"
        case .center: return "中央"
        case .maximize: return "最大化"
        }
    }

    var systemImage: String {
        switch self {
        case .leftHalf: return "rectangle.lefthalf.filled"
        case .rightHalf: return "rectangle.righthalf.filled"
        case .topHalf: return "rectangle.tophalf.filled"
        case .bottomHalf: return "rectangle.bottomhalf.filled"
        case .topLeft: return "rectangle.inset.topleft.filled"
        case .topRight: return "rectangle.inset.topright.filled"
        case .bottomLeft: return "rectangle.inset.bottomleft.filled"
        case .bottomRight: return "rectangle.inset.bottomright.filled"
        case .center: return "rectangle.center.inset.filled"
        case .maximize: return "arrow.up.left.and.arrow.down.right.rectangle.fill"
        }
    }

    var shortcutHint: String? {
        switch self {
        case .leftHalf: return "⌃⌥←"
        case .rightHalf: return "⌃⌥→"
        case .topHalf: return "⌃⌥↑"
        case .bottomHalf: return "⌃⌥↓"
        case .center: return "⌃⌥C"
        case .maximize: return "⌃⌥↩"
        default: return nil
        }
    }
}

struct ManagedWindowInfo: Identifiable, Hashable {
    let id: String
    let pid: pid_t
    let appName: String
    let bundleID: String
    let windowTitle: String
    let frame: CGRect
    let axWindow: AXUIElement

    var displayName: String {
        if windowTitle.isEmpty {
            return appName
        }
        return "\(appName) — \(windowTitle)"
    }

    static func == (lhs: ManagedWindowInfo, rhs: ManagedWindowInfo) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

struct ResizeResult: Sendable {
    let success: Bool
    let requestedSize: CGSize
    let actualSize: CGSize
    let note: String?
}

@MainActor
final class WindowResizer {
    static let shared = WindowResizer()
    private init() {}

    var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    func promptAccessibilityPermission() {
        let key = "AXTrustedCheckOptionPrompt" as CFString
        let options = [key: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// 他アプリ（Finder、システム設定など）の現在開いているウィンドウ一覧を取得
    func listOpenWindows() -> [ManagedWindowInfo] {
        guard isAccessibilityTrusted else { return [] }
        let selfPID = ProcessInfo.processInfo.processIdentifier
        var results: [ManagedWindowInfo] = []

        for app in NSWorkspace.shared.runningApplications {
            guard app.activationPolicy == .regular else { continue }
            guard app.processIdentifier != selfPID else { continue }

            let appElement = AXUIElementCreateApplication(app.processIdentifier)
            var windowsRef: CFTypeRef?
            let err = AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef)
            guard err == .success, let axWindows = windowsRef as? [AXUIElement] else {
                continue
            }

            let appName = app.localizedName ?? "App"
            let bundleID = app.bundleIdentifier ?? ""

            for (idx, axWin) in axWindows.enumerated() {
                // 最小化中や極小の不可視ウィンドウをスキップ
                var minimizedRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(axWin, kAXMinimizedAttribute as CFString, &minimizedRef) == .success,
                   let isMinimized = minimizedRef as? Bool, isMinimized {
                    continue
                }

                guard let frame = getFrame(of: axWin), frame.width > 60, frame.height > 60 else {
                    continue
                }

                var titleRef: CFTypeRef?
                var title = ""
                if AXUIElementCopyAttributeValue(axWin, kAXTitleAttribute as CFString, &titleRef) == .success,
                   let str = titleRef as? String {
                    title = str
                }

                let id = "\(app.processIdentifier)-\(idx)-\(title)"
                results.append(
                    ManagedWindowInfo(
                        id: id,
                        pid: app.processIdentifier,
                        appName: appName,
                        bundleID: bundleID,
                        windowTitle: title,
                        frame: frame,
                        axWindow: axWin
                    )
                )
            }
        }
        return results
    }

    /// 最前面アプリのフォーカス中ウィンドウを取得（ホットキー用）
    func frontmostWindow() -> ManagedWindowInfo? {
        guard isAccessibilityTrusted,
              let frontApp = NSWorkspace.shared.frontmostApplication,
              frontApp.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            return nil
        }

        let appElement = AXUIElementCreateApplication(frontApp.processIdentifier)
        var focusedRef: CFTypeRef?
        var err = AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focusedRef)
        if err != .success || focusedRef == nil {
            err = AXUIElementCopyAttributeValue(appElement, kAXMainWindowAttribute as CFString, &focusedRef)
        }
        guard err == .success, let focusedRef else { return nil }
        let axWin = focusedRef as! AXUIElement
        guard let frame = getFrame(of: axWin) else { return nil }

        var titleRef: CFTypeRef?
        var title = ""
        if AXUIElementCopyAttributeValue(axWin, kAXTitleAttribute as CFString, &titleRef) == .success,
           let str = titleRef as? String {
            title = str
        }

        return ManagedWindowInfo(
            id: "\(frontApp.processIdentifier)-front",
            pid: frontApp.processIdentifier,
            appName: frontApp.localizedName ?? "App",
            bundleID: frontApp.bundleIdentifier ?? "",
            windowTitle: title,
            frame: frame,
            axWindow: axWin
        )
    }

    /// 画面分割プリセットを適用
    @discardableResult
    func applyLayout(_ layout: SnapLayout, to window: ManagedWindowInfo) -> ResizeResult {
        let visibleAXRect = visibleAXRectForWindow(frame: window.frame)
        let target: CGRect

        switch layout {
        case .leftHalf:
            target = CGRect(
                x: visibleAXRect.minX,
                y: visibleAXRect.minY,
                width: floor(visibleAXRect.width / 2),
                height: visibleAXRect.height
            )
        case .rightHalf:
            let halfW = floor(visibleAXRect.width / 2)
            target = CGRect(
                x: visibleAXRect.minX + halfW,
                y: visibleAXRect.minY,
                width: visibleAXRect.width - halfW,
                height: visibleAXRect.height
            )
        case .topHalf:
            target = CGRect(
                x: visibleAXRect.minX,
                y: visibleAXRect.minY,
                width: visibleAXRect.width,
                height: floor(visibleAXRect.height / 2)
            )
        case .bottomHalf:
            let halfH = floor(visibleAXRect.height / 2)
            target = CGRect(
                x: visibleAXRect.minX,
                y: visibleAXRect.minY + halfH,
                width: visibleAXRect.width,
                height: visibleAXRect.height - halfH
            )
        case .topLeft:
            target = CGRect(
                x: visibleAXRect.minX,
                y: visibleAXRect.minY,
                width: floor(visibleAXRect.width / 2),
                height: floor(visibleAXRect.height / 2)
            )
        case .topRight:
            let halfW = floor(visibleAXRect.width / 2)
            target = CGRect(
                x: visibleAXRect.minX + halfW,
                y: visibleAXRect.minY,
                width: visibleAXRect.width - halfW,
                height: floor(visibleAXRect.height / 2)
            )
        case .bottomLeft:
            let halfH = floor(visibleAXRect.height / 2)
            target = CGRect(
                x: visibleAXRect.minX,
                y: visibleAXRect.minY + halfH,
                width: floor(visibleAXRect.width / 2),
                height: visibleAXRect.height - halfH
            )
        case .bottomRight:
            let halfW = floor(visibleAXRect.width / 2)
            let halfH = floor(visibleAXRect.height / 2)
            target = CGRect(
                x: visibleAXRect.minX + halfW,
                y: visibleAXRect.minY + halfH,
                width: visibleAXRect.width - halfW,
                height: visibleAXRect.height - halfH
            )
        case .center:
            let w = min(visibleAXRect.width * 0.72, 1080)
            let h = min(visibleAXRect.height * 0.78, 760)
            target = CGRect(
                x: visibleAXRect.midX - w / 2,
                y: visibleAXRect.midY - h / 2,
                width: w,
                height: h
            )
        case .maximize:
            target = visibleAXRect
        }

        return setFrame(target, on: window.axWindow, appName: window.appName)
    }

    /// 任意の自由サイズを適用（centerOnScreen = true なら画面中央へ配置）
    @discardableResult
    func applyCustomSize(
        width: CGFloat,
        height: CGFloat,
        centerOnScreen: Bool,
        to window: ManagedWindowInfo
    ) -> ResizeResult {
        let visibleAXRect = visibleAXRectForWindow(frame: window.frame)
        let current = getFrame(of: window.axWindow) ?? window.frame

        let clampedW = min(max(width, 200), visibleAXRect.width)
        let clampedH = min(max(height, 160), visibleAXRect.height)

        let targetOrigin: CGPoint
        if centerOnScreen {
            targetOrigin = CGPoint(
                x: visibleAXRect.midX - clampedW / 2,
                y: visibleAXRect.midY - clampedH / 2
            )
        } else {
            let maxX = visibleAXRect.maxX - clampedW
            let maxY = visibleAXRect.maxY - clampedH
            targetOrigin = CGPoint(
                x: min(max(current.minX, visibleAXRect.minX), max(visibleAXRect.minX, maxX)),
                y: min(max(current.minY, visibleAXRect.minY), max(visibleAXRect.minY, maxY))
            )
        }

        let target = CGRect(origin: targetOrigin, size: CGSize(width: clampedW, height: clampedH))
        return setFrame(target, on: window.axWindow, appName: window.appName)
    }

    // MARK: - AXUIElement ヘルパー

    func getFrame(of axWindow: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axWindow, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(axWindow, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posVal = posRef, let sizeVal = sizeRef else {
            return nil
        }
        var pos = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(posVal as! AXValue, .cgPoint, &pos)
        AXValueGetValue(sizeVal as! AXValue, .cgSize, &size)
        return CGRect(origin: pos, size: size)
    }

    private func setFrame(_ rect: CGRect, on axWindow: AXUIElement, appName: String) -> ResizeResult {
        var origin = rect.origin
        var size = rect.size

        if let posValue = AXValueCreate(.cgPoint, &origin) {
            AXUIElementSetAttributeValue(axWindow, kAXPositionAttribute as CFString, posValue)
        }
        if let sizeValue = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(axWindow, kAXSizeAttribute as CFString, sizeValue)
        }
        if let posValue = AXValueCreate(.cgPoint, &origin) {
            AXUIElementSetAttributeValue(axWindow, kAXPositionAttribute as CFString, posValue)
        }

        let actual = getFrame(of: axWindow)?.size ?? size
        let diffW = abs(actual.width - size.width)
        let diffH = abs(actual.height - size.height)

        let note: String?
        if diffW > 8 || diffH > 8 {
            note = "\(appName) 側の最小・固定サイズ制限により \(Int(actual.width)) × \(Int(actual.height)) に調整されました"
        } else {
            note = nil
        }

        return ResizeResult(
            success: true,
            requestedSize: size,
            actualSize: actual,
            note: note
        )
    }

    /// 指定 AX ウィンドウがあるスクリーンの visibleFrame を AX 座標（メイン画面左上原点）へ変換
    private func visibleAXRectForWindow(frame: CGRect) -> CGRect {
        let screens = NSScreen.screens
        guard let primary = screens.first else {
            return CGRect(x: 0, y: 25, width: 1440, height: 875)
        }
        let primaryHeight = primary.frame.height

        let matchingScreen = screens.first { screen in
            let axScreenRect = CGRect(
                x: screen.frame.minX,
                y: primaryHeight - screen.frame.maxY,
                width: screen.frame.width,
                height: screen.frame.height
            )
            return axScreenRect.contains(CGPoint(x: frame.midX, y: frame.midY))
        } ?? primary

        let vf = matchingScreen.visibleFrame
        return CGRect(
            x: vf.minX,
            y: primaryHeight - vf.maxY,
            width: vf.width,
            height: vf.height
        )
    }
}
