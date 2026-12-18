// Persistence/WallpaperStore.swift — lecture fiable du wallpaper courant

import AppKit
import CoreGraphics

/// Lit le wallpaper réellement défini par l'utilisateur depuis le store moderne
/// (`com.apple.wallpaper`). Nécessaire car `NSWorkspace.desktopImageURL(for:)`
/// renvoie `DefaultDesktop.heic` pour tout wallpaper défini via les Réglages
/// récents — on ne peut donc pas s'y fier pour capturer/restaurer l'original.
enum WallpaperStore {

    private static var indexURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/com.apple.wallpaper/Store/Index.plist")
    }

    /// UUID d'écran tel qu'utilisé comme clé dans le store (≠ displayID).
    static func displayUUID(for displayID: CGDirectDisplayID) -> String? {
        guard let cf = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, cf) as String?
    }

    /// Chemin du fichier image du wallpaper courant pour cet écran, lu depuis le store.
    /// Renvoie nil si le store est illisible ou si le wallpaper n'est pas basé sur un
    /// fichier image (ex. économiseur d'écran / aerial — non restaurable par fichier).
    static func currentImagePath(forDisplayID displayID: CGDirectDisplayID) -> String? {
        guard let uuid = displayUUID(for: displayID),
              let data = try? Data(contentsOf: indexURL),
              let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let displays = root["Displays"] as? [String: Any],
              let disp = displays[uuid] as? [String: Any],
              let desktop = disp["Desktop"] as? [String: Any],
              let content = desktop["Content"] as? [String: Any],
              let choices = content["Choices"] as? [[String: Any]],
              let first = choices.first,
              (first["Provider"] as? String) == "com.apple.wallpaper.choice.image",
              let cfg = first["Configuration"] as? Data,
              let inner = try? PropertyListSerialization.propertyList(from: cfg, format: nil) as? [String: Any],
              let urlDict = inner["url"] as? [String: Any],
              let rel = urlDict["relative"] as? String,
              let url = URL(string: rel)
        else { return nil }
        return url.path
    }

    /// Wallpaper courant le plus fiable pour un écran : store moderne, sinon API NSWorkspace.
    static func currentWallpaperURL(for screen: NSScreen) -> URL? {
        if let path = currentImagePath(forDisplayID: screen.displayID) {
            return URL(fileURLWithPath: path)
        }
        return NSWorkspace.shared.desktopImageURL(for: screen)
    }
}
