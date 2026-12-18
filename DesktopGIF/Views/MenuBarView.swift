// MenuBarView.swift — menu minimal (l'essentiel se règle dans Settings)

import SwiftUI
import AppKit

struct MenuBarView: View {
    var body: some View {
        Group {
            SettingsLink { Text("Settings…") }
                .keyboardShortcut(",", modifiers: .command)

            Divider()

            Button("Quit") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q", modifiers: .command)
        }
    }
}
