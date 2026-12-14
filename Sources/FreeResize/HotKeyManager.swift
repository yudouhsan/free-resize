import Carbon
import Foundation

@MainActor
final class HotKeyManager {
    static let shared = HotKeyManager()

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    private var actions: [UInt32: SnapLayout] = [:]
    var onTrigger: ((SnapLayout) -> Void)?

    private init() {}

    func registerDefaults() {
        unregisterAll()
        installEventHandlerIfNeeded()

        let modifiers = UInt32(controlKey | optionKey)
        let mappings: [(UInt32, UInt32, SnapLayout)] = [
            (1, UInt32(kVK_LeftArrow), .leftHalf),
            (2, UInt32(kVK_RightArrow), .rightHalf),
            (3, UInt32(kVK_UpArrow), .topHalf),
            (4, UInt32(kVK_DownArrow), .bottomHalf),
            (5, UInt32(kVK_ANSI_C), .center),
            (6, UInt32(kVK_Return), .maximize)
        ]

        let signature: OSType = 0x4652535A // "FRSZ"
        for (id, keyCode, layout) in mappings {
            var hotKeyRef: EventHotKeyRef?
            let hotKeyID = EventHotKeyID(signature: signature, id: id)
            let status = RegisterEventHotKey(
                keyCode,
                modifiers,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &hotKeyRef
            )
            if status == noErr, let hotKeyRef {
                hotKeyRefs[id] = hotKeyRef
                actions[id] = layout
            }
        }
    }

    func unregisterAll() {
        for (_, ref) in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        actions.removeAll()
    }

    private func installEventHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }

        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let callback: EventHandlerUPP = { _, event, _ -> OSStatus in
            var hotKeyID = EventHotKeyID()
            let err = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard err == noErr else { return err }

            let capturedID = hotKeyID.id
            Task { @MainActor in
                HotKeyManager.shared.handleHotKey(id: capturedID)
            }
            return noErr
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventSpec,
            nil,
            &eventHandlerRef
        )
    }

    private func handleHotKey(id: UInt32) {
        guard let layout = actions[id] else { return }
        onTrigger?(layout)
    }
}
