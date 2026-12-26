// Puts a clip back on the clipboard and presses paste for you. Terminals get pictures as attachments.

import AppKit
import ApplicationServices

enum Paster {
    static let agentApps: Set<String> = [
        "com.todesktop.230313mzl4w4u92",
        "com.microsoft.VSCode", "com.apple.Terminal", "com.googlecode.iterm2",
        "dev.warp.Warp-Stable", "com.mitchellh.ghostty", "net.kovidgoyal.kitty",
        "com.anthropic.claudefordesktop", "com.openai.chat", "com.openai.codex"
    ]

    static let terminalApps: Set<String> = [
        "com.todesktop.230313mzl4w4u92", "com.microsoft.VSCode", "com.apple.Terminal",
        "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.mitchellh.ghostty", "net.kovidgoyal.kitty"
    ]

    static var trusted: Bool { AXIsProcessTrusted() }

    static func key(_ code: CGKeyCode, _ flags: CGEventFlags) {
        let src = CGEventSource(stateID: .combinedSessionState)
        let down = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: true)
        let up = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: false)
        down?.flags = flags; up?.flags = flags
        down?.post(tap: .cghidEventTap); up?.post(tap: .cghidEventTap)
    }

    static func attach(text: String?, images: [Data], into app: NSRunningApplication?, pb: NSPasteboard, done: @escaping () -> Void) {
        app?.activate()
        guard trusted else { done(); return }
        var steps: [() -> Void] = []
        if let text {
            steps.append { pb.clearContents(); pb.setString(text, forType: .string); key(9, .maskCommand) }
        }
        for img in images {
            steps.append { pb.clearContents(); pb.setData(img, forType: .png); key(9, .maskControl) }
        }
        func run(_ i: Int) {
            guard i < steps.count else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: done); return }
            steps[i]()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { run(i + 1) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { run(0) }
    }

    static func askForAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!

    // Remembers that pasting was allowed, so a later version can tell "lost it" from "never had it". A new
    // signature makes macOS treat Graffiti as a new app and forget the permission.
    static func remember() {
        guard trusted else { return }
        UserDefaults.standard.set(true, forKey: "pastingAllowed")
        UserDefaults.standard.set(false, forKey: "pastingLost")
    }

    // After an update that changed the signature, walks you through allowing pasting again.
    static func checkAfterUpdate() {
        let d = UserDefaults.standard
        let last = d.string(forKey: "lastRunVersion")
        d.set(Updater.current, forKey: "lastRunVersion")
        if trusted { remember(); return }
        let updated = last != nil && last != Updater.current
        guard d.bool(forKey: "pastingAllowed"), updated || d.bool(forKey: "pastingLost") else { return }
        d.set(true, forKey: "pastingLost")
        showReallow()
    }

    // The steps, spelled out. Switching Graffiti off and on in the list isn't enough after a signature change.
    static func showReallow() {
        let choice = Dialog.show("Allow pasting again",
            "This update changed Graffiti's signature, and your Mac treats a new signature as a new app, so pasting needs allowing again. Switching it off and on isn't enough.\n\n"
            + "1. Click Open Accessibility Settings below.\n"
            + "2. In the list, click Graffiti.app, then press − under the list to remove it.\n"
            + "3. Press +. Your Applications folder opens. Pick Graffiti and click Open.\n"
            + "4. Graffiti.app is back in the list with its switch on. That's it.",
            buttons: ["Open Accessibility Settings", "Later"])
        guard choice == 0 else { return }
        NSWorkspace.shared.open(settingsURL)
        watch()
    }

    private static var watcher: Timer?
    private static var watchedSince = Date()
    static func watch() {
        watcher?.invalidate(); watchedSince = Date()
        watcher = Timer(timeInterval: 1, repeats: true) { t in
            if trusted { remember(); t.invalidate(); watcher = nil }
            else if Date().timeIntervalSince(watchedSince) > 600 { t.invalidate(); watcher = nil }
        }
        RunLoop.main.add(watcher!, forMode: .common)
    }

    static func confirmSecret(into app: NSRunningApplication?) -> Bool {
        guard let id = app?.bundleIdentifier, agentApps.contains(id) else { return true }
        let ok = Dialog.show("Paste a secret into \(app?.localizedName ?? "this app")?", "This looks like a password or key, and \(app?.localizedName ?? "this app") is an app where AI agents read what you paste.", buttons: ["Paste Anyway", "Don't Paste"]) == 0
        app?.activate()
        return ok
    }

    static func paste(into app: NSRunningApplication?) {
        app?.activate()
        guard trusted else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            let src = CGEventSource(stateID: .combinedSessionState)
            let down = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: true)
            let up = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: false)
            down?.flags = .maskCommand; up?.flags = .maskCommand
            down?.post(tap: .cghidEventTap); up?.post(tap: .cghidEventTap)
        }
    }
}
