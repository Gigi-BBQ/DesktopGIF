// DesktopGIFApp.swift

import SwiftUI
import AppKit

@main
struct GIFDesktopApp: App {
    @StateObject private var appState = AppState()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra("Desktop GIFs", systemImage: "paintbrush.fill") {
            MenuBarView()
                .environmentObject(appState)
        }

        Settings {
            SettingsView()
                .environmentObject(appState)
        }
    }

    init() {
        // P6 : détection premier lancement
        let hasLaunched = UserDefaults.standard.bool(forKey: "hasLaunchedBefore")
        let hasLegacy   = FileManager.default.fileExists(atPath: PersistenceManager.stateURL.path)
        let hasIndex    = FileManager.default.fileExists(
            atPath: PersistenceManager.profilesDirectory()
                .appendingPathComponent("index.json").path)

        UserDefaults.standard.set(true, forKey: "hasLaunchedBefore")

        if !hasLaunched && !hasLegacy && !hasIndex {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                AppState.shared?.presentWelcome()
            }
        }
    }
}

// MARK: – Panneau d'accueil (premier lancement + relecture)

struct WelcomeView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "paintbrush.fill")
                .font(.system(size: 44)).foregroundStyle(.tint)
            Text("Welcome to Desktop GIF").font(.title.bold())
            Text("Bring your desktop to life — animated GIFs living right on your wallpaper.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 12) {
                tip("gearshape",
                    "Open Settings with ⌘, from the menu bar icon — it's where everything is configured.")
                tip("person.2.fill",
                    "A profile is a whole desktop: its GIFs, groups and wallpaper. In Settings ▸ Profiles, just pick which profile shows on each screen.")
                tip("photo.on.rectangle.angled",
                    "In Settings ▸ GIFs, add your own GIFs or start from a preset, then drag, resize, rotate and mirror them right on the desktop.")
                tip("paintpalette",
                    "A profile can also set your wallpaper and the macOS look (light/dark, accent). On a single display it applies automatically.")
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))

            HStack {
                Button("Browse presets…") { startPreset() }
                    .buttonStyle(.borderedProminent)
                Button("Open settings") { openSettings(); appState.dismissWelcome() }
                Spacer()
                Button("Got it") { appState.dismissWelcome() }
            }
        }
        .padding(24)
        .frame(width: 470)
    }

    private func tip(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(.tint).frame(width: 22)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func startPreset() {
        openSettings()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            appState.requestProfileImport(fileURL: nil)
        }
        appState.dismissWelcome()
    }

    private func openSettings() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
    }
}

// MARK: – AppDelegate (P5 : restauration wallpapers à la fermeture)

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillTerminate(_ notification: Notification) {
        // Déclencher la restauration via notification — AppState l'observe dans son init.
        NotificationCenter.default.post(name: .appWillTerminate, object: nil)
    }

    /// Ouverture d'un paquet .desktopgifprofile reçu (double-clic Finder, pièce jointe Mail…).
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            NotificationCenter.default.post(name: .openProfilePackage, object: nil,
                                            userInfo: ["url": url])
        }
    }
}

extension Notification.Name {
    static let appWillTerminate    = Notification.Name("appWillTerminate")
    static let openProfilePackage  = Notification.Name("openProfilePackage")
}
