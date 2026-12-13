import AppKit
import ApplicationServices

// Saisie du mot de passe sur l'écran verrouillé.
//
// Méthode adaptée de KeystrokeInjector.swift de Glance (https://github.com/jonnyoo/glance),
// distribué sous licence MIT :
//
// MIT License
//
// Copyright (c) 2026 Jonathan Zhou
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.

/// Les frappes sont envoyées au seul processus `loginwindow` (l'écran verrouillé) et non au clavier
/// général : une touche arrivée après le déverrouillage ne peut pas atterrir dans une autre app.
/// Le verrouillage est revérifié avant chaque touche.
enum KeystrokeInjector {
    /// `false` si rien, ou seulement une partie, a été tapé. Bloquant : à appeler hors du fil principal.
    static func typeAndReturn(_ password: String, canContinue: () -> Bool) -> Bool {
        // Pas de repli sur le clavier général si loginwindow est introuvable : on ne tape rien.
        guard AXIsProcessTrusted(),
              let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.loginwindow")
                .first?.processIdentifier
        else { return false }
        return type(password, canContinue: canContinue) { event in
            event.postToPid(pid)
            usleep(6_000)
        }
    }

    /// Séquence des touches, séparée de l'envoi pour pouvoir être testée.
    static func type(_ password: String, canContinue: () -> Bool, post: (CGEvent) -> Void) -> Bool {
        let source = CGEventSource(stateID: .hidSystemState)

        func press(_ key: CGKeyCode, flags: CGEventFlags = [], unicode: [UniChar]? = nil) -> Bool {
            guard canContinue(),
                  let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
            else { return false }
            for event in [down, up] {
                event.flags = flags
                if let unicode { event.keyboardSetUnicodeString(stringLength: unicode.count, unicodeString: unicode) }
                post(event)
            }
            return true
        }

        /// ⌘ est toujours relâché, même si la saisie s'interrompt au milieu.
        func command(_ key: CGKeyCode) -> Bool {
            let commandKey: CGKeyCode = 0x37
            guard canContinue(),
                  let down = CGEvent(keyboardEventSource: source, virtualKey: commandKey, keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: commandKey, keyDown: false)
            else { return false }
            down.flags = .maskCommand
            up.flags = []
            post(down)
            defer { post(up) }
            return press(key, flags: .maskCommand)
        }

        // Vider le champ : ⌘→ puis ⌘⌫. Ces touches ont la même place sur tous les claviers,
        // contrairement à ⌘A (qui devient ⌘Q sur un clavier AZERTY).
        guard command(0x7C), command(0x33) else { return false }
        for batch in batches(password) {
            guard press(0, unicode: batch) else { return false }
        }
        return press(0x24)   // Entrée
    }

    /// Un événement clavier ne transporte qu'un texte court : découpe en paquets de 20 unités au plus,
    /// sans couper un caractère en deux.
    static func batches(_ text: String, size: Int = 20) -> [[UniChar]] {
        let units = Array(text.utf16)
        var result: [[UniChar]] = []
        var start = 0
        while start < units.count {
            var end = min(start + size, units.count)
            if end < units.count, UTF16.isLeadSurrogate(units[end - 1]) { end -= 1 }
            result.append(Array(units[start..<end]))
            start = end
        }
        return result
    }
}
