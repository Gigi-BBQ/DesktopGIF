// Persistence/PersistenceManager.swift

import Foundation
import CoreGraphics   // CGMainDisplayID

// MARK: – Codable snapshot (legacy — conservé pour compatibilité)

struct AppPersistedState: Codable {
    var gifs:   [GIFItem]
    var groups: [GIFGroup]
}

// MARK: – Persistence manager

struct PersistenceManager {

    // MARK: – Chemins de base

    /// ~/Library/Application Support/DesktopGIF/
    static let appSupportDirectory: URL = {
        let appSupport = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = appSupport.appendingPathComponent("DesktopGIF", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// ~/Library/Application Support/DesktopGIF/state.json (legacy)
    static let stateURL: URL = appSupportDirectory.appendingPathComponent("state.json")

    // MARK: – Legacy save/load (conservés pour compatibilité avec AppState existant)

    static func save(_ state: AppPersistedState) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        let data = try encoder.encode(state)
        try data.write(to: stateURL, options: .atomic)
    }

    static func load() throws -> AppPersistedState {
        let data = try Data(contentsOf: stateURL)
        return try JSONDecoder().decode(AppPersistedState.self, from: data)
    }

    // MARK: – Nouveaux répertoires

    /// ~/Library/Application Support/DesktopGIF/profiles/
    static func profilesDirectory() -> URL {
        let dir = appSupportDirectory.appendingPathComponent("profiles", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// ~/Library/Application Support/DesktopGIF/wallpapers/
    static func wallpapersDirectory() -> URL {
        let dir = appSupportDirectory.appendingPathComponent("wallpapers", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// ~/Library/Application Support/DesktopGIF/Default/
    static func defaultAssetsDirectory() -> URL {
        let dir = appSupportDirectory.appendingPathComponent("Default", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: – Profils individuels

    /// Sauvegarde un profil dans profiles/<profile.id>.json
    static func saveProfile(_ profile: GIFProfile) throws {
        let url = profilesDirectory().appendingPathComponent("\(profile.id).json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        let data = try encoder.encode(profile)
        try data.write(to: url, options: .atomic)
    }

    /// Charge un profil depuis profiles/<id>.json, en appliquant si besoin la
    /// migration de schéma (one-shot, idempotente via schemaVersion).
    static func loadProfile(id: UUID) throws -> GIFProfile {
        let url = profilesDirectory().appendingPathComponent("\(id).json")
        let data = try Data(contentsOf: url)
        var profile = try JSONDecoder().decode(GIFProfile.self, from: data)
        if (profile.schemaVersion ?? 1) < GIFProfile.currentSchemaVersion {
            migrateProfileSchema(&profile)
            try? saveProfile(profile)   // persiste la version migrée
        }
        return profile
    }

    /// Migration one-shot vers le schéma courant. `background` est déjà collapsé
    /// depuis l'ancien `wallpaperPaths` par `GIFProfile.init(from:)`. Ici on
    /// convertit les coordonnées globales absolues en coordonnées relatives à
    /// l'écran (best-effort) puis on marque la version pour ne jamais ré-appliquer.
    /// v3 (transformations GIF) : aucun champ à migrer — `rotationQuarters`/`mirrorH`/
    /// `mirrorV` ont des valeurs neutres par défaut via `decodeIfPresent`.
    /// v5 (apparence système) : aucun champ à migrer — `appearance` est nil par défaut
    /// via `decodeIfPresent` (un profil migré n'altère donc aucun réglage système).
    private static func migrateProfileSchema(_ profile: inout GIFProfile) {
        for i in profile.gifs.indices {
            if profile.gifs[i].screenID != 0 {
                // Anciennement ancré : screenRelativeX/Y portait déjà la position relative.
                profile.gifs[i].positionX = max(0, profile.gifs[i].screenRelativeX)
                profile.gifs[i].positionY = max(0, profile.gifs[i].screenRelativeY)
            } else {
                // Non ancré : coords globales ≈ relatives à l'écran principal (origine ~ 0,0).
                profile.gifs[i].positionX = max(0, profile.gifs[i].positionX)
                profile.gifs[i].positionY = max(0, profile.gifs[i].positionY)
            }
        }
        profile.schemaVersion = GIFProfile.currentSchemaVersion
    }

    /// Supprime le fichier JSON d'un profil.
    static func deleteProfileFile(id: UUID) throws {
        let url = profilesDirectory().appendingPathComponent("\(id).json")
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    // MARK: – Index

    /// Chemin de l'index : profiles/index.json
    private static var indexURL: URL {
        profilesDirectory().appendingPathComponent("index.json")
    }

    /// Charge l'index des profils.
    static func loadIndex() throws -> ProfileIndex {
        let data = try Data(contentsOf: indexURL)
        return try JSONDecoder().decode(ProfileIndex.self, from: data)
    }

    /// Sauvegarde l'index des profils.
    static func saveIndex(_ index: ProfileIndex) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        let data = try encoder.encode(index)
        try data.write(to: indexURL, options: .atomic)
    }

    // MARK: – Migration

    /// Migre state.json vers le nouveau système multi-fichiers si nécessaire.
    /// Idempotent : sans effet si index.json existe déjà.
    static func migrateIfNeeded() throws {
        // Si l'index existe déjà, rien à faire.
        guard !FileManager.default.fileExists(atPath: indexURL.path) else { return }

        // Construire le profil "Default" à partir de l'état legacy s'il existe,
        // ou créer un profil vide si state.json est absent.
        let legacyGIFs:   [GIFItem]
        let legacyGroups: [GIFGroup]

        if FileManager.default.fileExists(atPath: stateURL.path),
           let state = try? load() {
            legacyGIFs   = state.gifs
            legacyGroups = state.groups
        } else {
            legacyGIFs   = []
            legacyGroups = []
        }

        let defaultProfile = GIFProfile(
            name: "Default",
            gifs: legacyGIFs,
            groups: legacyGroups
        )

        // Sauvegarder le profil
        try saveProfile(defaultProfile)

        // Créer et sauvegarder l'index : le profil Default est assigné à l'écran principal.
        let mainKey = String(CGMainDisplayID())
        let index = ProfileIndex(
            profileIDs:       [defaultProfile.id],
            assignments:      [mainKey: [TimedAssignment(profileID: defaultProfile.id)]],
            editingProfileID: defaultProfile.id
        )
        try saveIndex(index)

        // Archiver state.json pour éviter toute relecture accidentelle
        if FileManager.default.fileExists(atPath: stateURL.path) {
            let migratedURL = appSupportDirectory.appendingPathComponent("state.json.migrated")
            // Supprimer une archive précédente si elle existe
            try? FileManager.default.removeItem(at: migratedURL)
            try FileManager.default.moveItem(at: stateURL, to: migratedURL)
        }

        print("PersistenceManager: migration vers le système de profils effectuée.")
    }

    // MARK: – Résolution des presets dans le bundle

    /// Racine du dossier Presets dans le bundle.
    ///
    /// Préfère la *folder reference* `Contents/Resources/Presets/` (structure
    /// préservée — requis pour plusieurs presets). Si le projet aplatit les
    /// ressources (synchronized folders sans folder reference), tombe sur
    /// `Contents/Resources/` directement, ce qui ne supporte qu'un seul preset.
    ///
    /// `isFolderRef == false` signale que la folder reference manque dans Xcode.
    static func bundlePresetsRoot() -> (url: URL, isFolderRef: Bool)? {
        if let dir = Bundle.main.url(forResource: "Presets", withExtension: nil),
           (try? dir.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
            return (dir, true)
        }
        // Fallback : layout aplati — index.json est directement dans Resources/.
        if Bundle.main.url(forResource: "index", withExtension: "json") != nil,
           let res = Bundle.main.resourceURL {
            return (res, false)
        }
        return nil
    }

    /// URL de l'index.json des presets dans le bundle, quel que soit le layout.
    static func bundlePresetIndexURL() -> URL? {
        Bundle.main.url(forResource: "index", withExtension: "json", subdirectory: "Presets")
            ?? Bundle.main.url(forResource: "index", withExtension: "json")
    }

    /// URL du dossier d'un preset dans le bundle. En layout aplati, renvoie la
    /// racine Resources/ (utilisable pour un unique preset seulement).
    static func bundlePresetFolderURL(_ folderName: String) -> URL? {
        guard let root = bundlePresetsRoot() else { return nil }
        return root.isFolderRef ? root.url.appendingPathComponent(folderName, isDirectory: true)
                                : root.url
    }

    // MARK: – Installation des presets

    /// Copie les assets des presets depuis le bundle vers Application Support.
    /// Idempotent : ne recopie pas les fichiers déjà présents.
    static func installPresetsIfNeeded() {
        guard let indexURL = bundlePresetIndexURL(),
              let data      = try? Data(contentsOf: indexURL)
        else {
            print("PersistenceManager: aucun Presets/index.json dans le bundle — build sans presets.")
            return
        }

        let entries: [[String: String]]
        do {
            entries = try JSONDecoder().decode([[String: String]].self, from: data)
        } catch {
            print("PersistenceManager: index.json invalide — \(error). Vérifie l'absence de virgule traînante.")
            return
        }

        if bundlePresetsRoot()?.isFolderRef == false {
            print("⚠️ PersistenceManager: Presets copié À PLAT (pas de folder reference). " +
                  "Un seul preset fonctionnera et les noms de fichiers risquent de se télescoper. " +
                  "Ajoute Presets/ comme « Create folder references » dans Xcode.")
        }

        let fm = FileManager.default

        for entry in entries {
            guard let folderName = entry["id"],
                  let bundleFolderURL = bundlePresetFolderURL(folderName)
            else { continue }

            let destGIFsDir    = defaultAssetsDirectory().appendingPathComponent(folderName)
            let destWallpapDir = wallpapersDirectory().appendingPathComponent(folderName)

            try? fm.createDirectory(at: destGIFsDir,    withIntermediateDirectories: true)
            try? fm.createDirectory(at: destWallpapDir, withIntermediateDirectories: true)

            guard let files = try? fm.contentsOfDirectory(at: bundleFolderURL,
                                                           includingPropertiesForKeys: nil)
            else { continue }

            for file in files where file.lastPathComponent != "profile.json"
                                 && file.lastPathComponent != "index.json" {
                let ext  = file.pathExtension.lowercased()
                let dest = ext == "gif"
                    ? destGIFsDir.appendingPathComponent(file.lastPathComponent)
                    : destWallpapDir.appendingPathComponent(file.lastPathComponent)
                if !fm.fileExists(atPath: dest.path) {
                    do { try fm.copyItem(at: file, to: dest) }
                    catch { print("PersistenceManager: copie '\(file.lastPathComponent)' échouée — \(error)") }
                }
            }
        }
    }

    // MARK: – Archive de paquet de profil (.desktopgifprofile)

    /// Zippe un dossier vers `destination` (zip, via NSFileCoordinator — API Apple, zéro dépendance).
    static func zipDirectory(_ directory: URL, to destination: URL) throws {
        let fm = FileManager.default
        var coordError: NSError?
        var ioError: Error?
        NSFileCoordinator().coordinate(readingItemAt: directory,
                                       options: [.forUploading], error: &coordError) { zipped in
            do {
                if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
                try fm.copyItem(at: zipped, to: destination)
            } catch { ioError = error }
        }
        if let coordError { throw coordError }
        if let ioError { throw ioError }
    }

    /// Dézippe un paquet `.desktopgifprofile` vers un dossier temporaire (via `ditto`,
    /// outil système — zéro dépendance). Renvoie le dossier racine extrait (à nettoyer
    /// par l'appelant) et le dossier contenant `profile.json`.
    static func unzipPackage(_ archive: URL) throws -> (root: URL, profileDir: URL) {
        let fm = FileManager.default
        let root = fm.temporaryDirectory
            .appendingPathComponent("DesktopGIFImport-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-x", "-k", archive.path, root.path]
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else {
            throw NSError(domain: "DesktopGIF", code: Int(p.terminationStatus),
                          userInfo: [NSLocalizedDescriptionKey: "Extraction (ditto) échouée"])
        }

        // profile.json à la racine, ou un niveau en dessous (zip d'un dossier nommé).
        if fm.fileExists(atPath: root.appendingPathComponent("profile.json").path) {
            return (root, root)
        }
        let entries = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        for sub in entries {
            let isDir = (try? sub.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
            if isDir, fm.fileExists(atPath: sub.appendingPathComponent("profile.json").path) {
                return (root, sub)
            }
        }
        try? fm.removeItem(at: root)
        throw NSError(domain: "DesktopGIF", code: 1,
                      userInfo: [NSLocalizedDescriptionKey: "profile.json introuvable dans le paquet"])
    }

}
