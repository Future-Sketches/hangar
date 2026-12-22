import Carbon.HIToolbox
import CompanionCore

private struct HotkeyCallbacks: Sendable {
    let onPress: @Sendable () -> Void
    let onRelease: (@Sendable () -> Void)?
}

/// Carbon's global hotkey registration: needs no Accessibility or Input Monitoring permission.
/// The C callback can't capture Swift state, so callbacks route through this main-thread table by slot id.
private nonisolated(unsafe) var hotkeyCallbacks: [UInt32: HotkeyCallbacks] = [:]

@MainActor
final class HotkeyManager {
    private var refs: [AppHotkeyAction: EventHotKeyRef] = [:]
    private var specs: [AppHotkeyAction: HotkeySpec] = [:]
    private var handler: EventHandlerRef?

    func current(for action: AppHotkeyAction) -> HotkeySpec? { specs[action] }
    var registered: [AppHotkeyAction: HotkeySpec] { specs }

    /// False when the system refused (someone else owns the combo).
    func register(
        _ spec: HotkeySpec,
        for action: AppHotkeyAction,
        onPress: @escaping @MainActor () -> Void,
        onRelease: (@MainActor () -> Void)? = nil
    ) -> Bool {
        unregister(action)
        guard let code = spec.keyCode else { return false }
        let releaseHandler: (@Sendable () -> Void)? = if let onRelease {
            { Task { @MainActor in onRelease() } }
        } else {
            nil
        }
        hotkeyCallbacks[action.slotId] = HotkeyCallbacks(
            onPress: { Task { @MainActor in onPress() } },
            onRelease: releaseHandler
        )
        if handler == nil {
            var types = [
                EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
            ]
            let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                guard let event else { return OSStatus(eventNotHandledErr) }
                var hkID = EventHotKeyID()
                let paramStatus = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hkID
                )
                guard paramStatus == noErr, let cb = hotkeyCallbacks[hkID.id] else {
                    return OSStatus(eventNotHandledErr)
                }
                switch GetEventKind(event) {
                case UInt32(kEventHotKeyPressed): cb.onPress()
                case UInt32(kEventHotKeyReleased): cb.onRelease?()
                default: break
                }
                return noErr
            }, types.count, &types, nil, &handler)
            guard status == noErr else {
                hotkeyCallbacks.removeValue(forKey: action.slotId)
                return false
            }
        }
        var mods: UInt32 = 0
        if spec.modifiers.contains(.cmd) { mods |= UInt32(cmdKey) }
        if spec.modifiers.contains(.alt) { mods |= UInt32(optionKey) }
        if spec.modifiers.contains(.ctrl) { mods |= UInt32(controlKey) }
        if spec.modifiers.contains(.shift) { mods |= UInt32(shiftKey) }
        let id = EventHotKeyID(signature: OSType(0x4143_4F4D), id: action.slotId) // 'ACOM'
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(code, mods, id, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else {
            hotkeyCallbacks.removeValue(forKey: action.slotId)
            return false
        }
        refs[action] = ref
        specs[action] = spec
        return true
    }

    func unregister(_ action: AppHotkeyAction) {
        if let ref = refs.removeValue(forKey: action) { UnregisterEventHotKey(ref) }
        specs.removeValue(forKey: action)
        hotkeyCallbacks.removeValue(forKey: action.slotId)
    }
}
