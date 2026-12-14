import Carbon.HIToolbox
import AppKit

/// Raccourci clavier global (API Carbon d'Apple, sans autorisation Accessibilité).
/// ⌃⌥P : ouvrir ou fermer l'île. ⌃⌥Espace : lecture / pause. ⌃⌥L : paroles en grand (Scène).
final class HotKeys {
    static let shared = HotKeys()
    private var refs: [EventHotKeyRef?] = []
    private var actions: [UInt32: () -> Void] = [:]
    private var handler: EventHandlerRef?

    func start() {
        stop()
        guard Prefs.shared.shortcutsEnabled else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            DispatchQueue.main.async { HotKeys.shared.actions[id.id]?() }
            return noErr
        }, 1, &spec, nil, &handler)
        register(1, key: kVK_ANSI_P, mods: controlKey | optionKey) { IslandController.shared.toggleFromShortcut() }
        register(3, key: kVK_ANSI_L, mods: controlKey | optionKey) { LyricsStageController.shared.toggle() }
        register(2, key: kVK_Space, mods: controlKey | optionKey) { MusicController.shared.playPause() }
    }

    func stop() {
        refs.forEach { if let r = $0 { UnregisterEventHotKey(r) } }
        refs = []
        actions = [:]
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }

    private func register(_ id: UInt32, key: Int, mods: Int, action: @escaping () -> Void) {
        var ref: EventHotKeyRef?
        let hid = EventHotKeyID(signature: OSType(0x504C_544E), id: id)   // « PLTN »
        let status = RegisterEventHotKey(UInt32(key), UInt32(mods), hid, GetApplicationEventTarget(), 0, &ref)
        if status == noErr {
            refs.append(ref)
            actions[id] = action
        } else {
            Diagnostics.log(String(localized: "Raccourci \(id) déjà pris par une autre app (\(status))"))
        }
    }
}
