import AppKit

// Platine est une app « accessoire » : pas d'icône dans le Dock, un disque dans la barre des menus.
let app = NSApplication.shared
let appDelegate = AppDelegate()
app.delegate = appDelegate
app.setActivationPolicy(.accessory)
app.run()
