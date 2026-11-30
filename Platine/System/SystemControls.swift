import Foundation
import CoreAudio
import AudioToolbox
import CoreGraphics

/// Volume de la sortie audio (CoreAudio) et luminosité de l'écran intégré (DisplayServices, privé).
enum SystemControls {

    // MARK: Volume

    private static var outputDevice: AudioObjectID? {
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return status == noErr && id != kAudioObjectUnknown ? id : nil
    }

    private static var volumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain)

    static var volume: Float? {
        get {
            guard let device = outputDevice else { return nil }
            var v: Float32 = 0
            var size = UInt32(MemoryLayout<Float32>.size)
            var addr = volumeAddress
            guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &v) == noErr else { return nil }
            return v
        }
        set {
            guard let device = outputDevice, var v = newValue else { return }
            v = min(max(v, 0), 1)
            var addr = volumeAddress
            AudioObjectSetPropertyData(device, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
        }
    }

    // MARK: Luminosité

    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightness = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let displayServices = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)

    private static var getFn: GetBrightness? {
        guard let h = displayServices, let s = dlsym(h, "DisplayServicesGetBrightness") else { return nil }
        return unsafeBitCast(s, to: GetBrightness.self)
    }

    private static var setFn: SetBrightness? {
        guard let h = displayServices, let s = dlsym(h, "DisplayServicesSetBrightness") else { return nil }
        return unsafeBitCast(s, to: SetBrightness.self)
    }

    /// Écran intégré (MacBook). Nil sur un écran externe seul : sa luminosité ne se règle pas ainsi.
    private static var builtInDisplay: CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 8)
        var count: UInt32 = 0
        CGGetOnlineDisplayList(8, &ids, &count)
        return ids.prefix(Int(count)).first(where: { CGDisplayIsBuiltin($0) != 0 })
    }

    /// Vrai s'il y a un écran intégré dont on peut régler la luminosité (appel très léger).
    static var hasAdjustableBrightness: Bool { getFn != nil && builtInDisplay != nil }

    static var brightness: Float? {
        get {
            guard let getFn, let display = builtInDisplay else { return nil }
            var v: Float = 0
            return getFn(display, &v) == 0 ? v : nil
        }
        set {
            guard let setFn, let display = builtInDisplay, let v = newValue else { return }
            _ = setFn(display, min(max(v, 0), 1))
        }
    }
}
