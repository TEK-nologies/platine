import AppKit

/// Pont vers le framework privé SkyLight pour afficher une fenêtre au-dessus de l'écran verrouillé.
/// C'est une API non documentée : si un symbole manque (mise à jour de macOS), on retombe sur
/// une fenêtre ordinaire de niveau très élevé, sans planter.
final class SkyLightBridge {
    static let shared = SkyLightBridge()

    private typealias MainConnectionFn = @convention(c) () -> Int32
    private typealias SpaceCreateFn = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias SpaceSetAbsoluteLevelFn = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias ShowSpacesFn = @convention(c) (Int32, CFArray) -> Int32
    private typealias AddWindowsFn = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32

    private var mainConnection: MainConnectionFn?
    private var spaceCreate: SpaceCreateFn?
    private var setLevel: SpaceSetAbsoluteLevelFn?
    private var showSpaces: ShowSpacesFn?
    private var addWindows: AddWindowsFn?

    private var connection: Int32 = 0
    private var space: Int32 = 0

    var isAvailable: Bool { mainConnection != nil && spaceCreate != nil && setLevel != nil && showSpaces != nil && addWindows != nil }

    private init() {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) else { return }
        func load<T>(_ name: String, as: T.Type) -> T? {
            guard let sym = dlsym(handle, name) else { return nil }
            return unsafeBitCast(sym, to: T.self)
        }
        mainConnection = load("SLSMainConnectionID", as: MainConnectionFn.self)
        spaceCreate = load("SLSSpaceCreate", as: SpaceCreateFn.self)
        setLevel = load("SLSSpaceSetAbsoluteLevel", as: SpaceSetAbsoluteLevelFn.self)
        showSpaces = load("SLSShowSpaces", as: ShowSpacesFn.self)
        addWindows = load("SLSSpaceAddWindowsAndRemoveFromSpaces", as: AddWindowsFn.self)
    }

    /// Place la fenêtre dans un espace au-dessus de l'écran de verrouillage. Renvoie false si impossible.
    @discardableResult
    func moveToLockScreen(_ window: NSWindow) -> Bool {
        guard isAvailable, let mainConnection, let spaceCreate, let setLevel, let showSpaces, let addWindows else {
            return false
        }
        if space == 0 {
            connection = mainConnection()
            space = spaceCreate(connection, 1, 0)
            // L'écran de verrouillage est au niveau 300 : il faut être au-dessus (400).
            // Réglable : defaults write local.platine.app skyLightLevel -int 350
            let level = UserDefaults.standard.integer(forKey: "skyLightLevel")
            _ = setLevel(connection, space, Int32(level > 0 ? level : 400))
            // Sur macOS 27, SLSShowSpaces renvoie une valeur non nulle même quand ça marche : on ne la teste pas.
            _ = showSpaces(connection, [space] as CFArray)
        }
        guard space != 0 else { return false }
        _ = addWindows(connection, space, [window.windowNumber] as CFArray, 7)
        return true
    }
}
