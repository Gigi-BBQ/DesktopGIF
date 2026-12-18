// AppState.swift — refactor écran→profil

import Foundation
import AppKit
import SwiftUI        // NSHostingController (fenêtre d'accueil)
import CoreGraphics   // CGMainDisplayID
import Combine

/// Requête d'import présentée par la fenêtre d'import (fileURL nil = onglet preset).
struct ProfileImportRequest: Identifiable, Equatable {
    let id = UUID()
    var fileURL: URL?
}

final class AppState: ObservableObject {

    // MARK: – État

    /// Bibliothèque de profils (source de vérité unique).
    @Published private(set) var profiles: [GIFProfile] = []

    /// Association écran → profil. Clé = String(displayID). Invariant : un profil
    /// apparaît au plus une fois en valeur (un profil = au plus un écran).
    // Association écran → liste temporelle de profils (toute la journée ou planifiés).
    @Published private(set) var assignments: [String: [TimedAssignment]] = [:]

    /// Profil ciblé par les onglets Settings (édition). N'affecte pas le rendu.
    @Published var editingProfileID: UUID? = nil

    /// Profil « principal » : son apparence (ProfileAppearance) pilote les réglages
    /// système globaux. nil = aucun profil ne pilote l'apparence. Voir applyAppearance().
    @Published var principalProfileID: UUID? = nil

    /// Requête d'ouverture de la fenêtre d'import de profil (bouton ou double-clic d'un
    /// .desktopgifprofile). Observée par SettingsView.
    @Published var importRequest: ProfileImportRequest? = nil

    // MARK: – Accesseurs profil d'édition

    var editingProfile: GIFProfile? {
        if let id = editingProfileID, let p = profiles.first(where: { $0.id == id }) { return p }
        return profiles.first
    }
    private var editingIdx: Int? {
        if let id = editingProfileID, let i = profiles.firstIndex(where: { $0.id == id }) { return i }
        return profiles.isEmpty ? nil : 0
    }
    var editingProfileName: String { editingProfile?.name ?? "—" }

    /// GIFs/groupes du profil d'édition (l'UI Settings continue de compiler).
    var gifs: [GIFItem] {
        get { editingProfile?.gifs ?? [] }
        set { guard let i = editingIdx else { return }; profiles[i].gifs = newValue; scheduleSave() }
    }
    var groups: [GIFGroup] {
        get { editingProfile?.groups ?? [] }
        set { guard let i = editingIdx else { return }; profiles[i].groups = newValue; scheduleSave() }
    }

    /// Profils actuellement actifs sur un écran connecté (sans doublon), pour l'UI/Add-GIF.
    var assignedProfileCandidates: [GIFProfile] {
        var seen = Set<UUID>(); var result: [GIFProfile] = []
        for screen in NSScreen.screens {
            guard let pid = activeProfileID(forScreen: String(screen.displayID)),
                  !seen.contains(pid),
                  let p = profiles.first(where: { $0.id == pid }) else { continue }
            seen.insert(pid); result.append(p)
        }
        return result
    }

    /// Profil à afficher maintenant sur un écran : créneau planifié couvrant `now` en
    /// priorité (ordre de liste), sinon entrée « toute la journée », sinon nil (écran nu).
    func activeProfileID(forScreen key: String, at now: Date = Date()) -> UUID? {
        guard let list = assignments[key] else { return nil }
        if let scheduled = list.first(where: {
            $0.isScheduled && scheduleContains(now, start: $0.scheduleStart, end: $0.scheduleEnd)
        }) {
            return scheduled.profileID
        }
        return list.first(where: { !$0.isScheduled })?.profileID
    }

    // MARK: – Localisation (id → (profil, index))

    private func gifLocation(_ id: UUID) -> (p: Int, g: Int)? {
        for i in profiles.indices {
            if let g = profiles[i].gifs.firstIndex(where: { $0.id == id }) { return (i, g) }
        }
        return nil
    }
    private func groupLocation(_ id: UUID) -> (p: Int, g: Int)? {
        for i in profiles.indices {
            if let g = profiles[i].groups.firstIndex(where: { $0.id == id }) { return (i, g) }
        }
        return nil
    }
    private func displayID(forProfile id: UUID) -> CGDirectDisplayID? {
        for (key, list) in assignments where list.contains(where: { $0.profileID == id }) {
            if let n = UInt32(key) { return n }
        }
        return nil
    }
    private func ownerGIF(_ id: UUID) -> GIFItem? {
        guard let loc = gifLocation(id) else { return nil }
        return profiles[loc.p].gifs[loc.g]
    }

    // MARK: – Infrastructure

    /// Référence partagée (pour présenter la fenêtre d'accueil depuis la couche App).
    static weak var shared: AppState?

    let windowManager = DesktopWindowManager()

    private var scheduleTimer: Timer?
    private var saveDebounceTask: DispatchWorkItem?
    private var welcomeWindowController: NSWindowController?

    // MARK: – Init

    init() {
        Self.shared = self
        loadState()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.rebuildWindows()
            self.applyBackgrounds()
            self.applySchedules()
        }

        NotificationCenter.default.addObserver(
            self, selector: #selector(handleMoveEnded(_:)),
            name: .gifDidMoveEnded, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(handleResizeEnded(_:)),
            name: .gifDidResizeEnded, object: nil)

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(handleOtherAppActivated(_:)),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(handleSpaceChange),
            name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(handleScreenParametersChange),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)

        startScheduleTimer()

        NotificationCenter.default.addObserver(
            self, selector: #selector(handleWillTerminate),
            name: .appWillTerminate, object: nil)

        NotificationCenter.default.addObserver(
            self, selector: #selector(handleOpenProfilePackage),
            name: .openProfilePackage, object: nil)
    }

    @objc private func handleOpenProfilePackage(_ n: Notification) {
        guard let url = n.userInfo?["url"] as? URL else { return }
        // Ouvrir la fenêtre d'import (onglet fichier pré-rempli) pour laisser choisir
        // l'écran de normalisation, plutôt que d'importer en aveugle.
        requestProfileImport(fileURL: url)
        NSApp.activate(ignoringOtherApps: true)
        NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
    }

    deinit {
        scheduleTimer?.invalidate()
        saveDebounceTask?.cancel()
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    // MARK: – Chargement

    func loadState() {
        do { try PersistenceManager.migrateIfNeeded() }
        catch { print("AppState: migration échouée — \(error)") }

        PersistenceManager.installPresetsIfNeeded()

        guard let index = try? PersistenceManager.loadIndex() else {
            bootstrapDefault(); return
        }

        var loaded: [GIFProfile] = []
        for id in index.profileIDs {
            if let p = try? PersistenceManager.loadProfile(id: id) { loaded.append(p) }
        }
        if loaded.isEmpty { bootstrapDefault(); return }

        profiles = loaded
        // Ne conserver que les créneaux dont le profil existe encore, et imposer
        // l'invariant (un profil apparaît au plus une fois) en filet de sécurité.
        var seenProfiles = Set<UUID>()
        var cleaned: [String: [TimedAssignment]] = [:]
        for (key, list) in index.assignments {
            let kept = list.filter { a in
                loaded.contains { $0.id == a.profileID } && seenProfiles.insert(a.profileID).inserted
            }
            if !kept.isEmpty { cleaned[key] = kept }
        }
        assignments = cleaned
        editingProfileID = index.editingProfileID ?? loaded.first?.id
        // Profil principal : ne garder que s'il existe encore.
        principalProfileID = index.principalProfileID.flatMap { id in
            loaded.contains { $0.id == id } ? id : nil
        }

        // Réconciliation : si rien n'est assigné, mettre le profil d'édition sur l'écran principal.
        if assignments.isEmpty, let pid = editingProfileID ?? loaded.first?.id {
            assignments[String(CGMainDisplayID())] = [TimedAssignment(profileID: pid)]
        }
    }

    private func bootstrapDefault() {
        let fresh = GIFProfile(name: "Default")
        profiles = [fresh]
        editingProfileID = fresh.id
        assignments = [String(CGMainDisplayID()): [TimedAssignment(profileID: fresh.id)]]
        saveImmediate()
    }

    // MARK: – Sauvegarde

    func scheduleSave() {
        saveDebounceTask?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.saveImmediate() }
        saveDebounceTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: task)
    }

    /// Sauvegarde tous les profils + l'index (assignments + editingProfileID).
    func saveImmediate() {
        do {
            for p in profiles { try PersistenceManager.saveProfile(p) }
            let index = ProfileIndex(profileIDs: profiles.map { $0.id },
                                     assignments: assignments,
                                     editingProfileID: editingProfileID,
                                     principalProfileID: principalProfileID)
            try PersistenceManager.saveIndex(index)
        } catch { print("AppState: sauvegarde échouée — \(error)") }
    }

    func save() { scheduleSave() }

    // MARK: – Rendu (réconciliation des fenêtres)

    /// Placements désirés : pour chaque écran connecté assigné, les GIFs de son profil.
    private func currentPlacements() -> [(item: GIFItem, displayID: CGDirectDisplayID)] {
        var result: [(item: GIFItem, displayID: CGDirectDisplayID)] = []
        for screen in NSScreen.screens {
            guard let pid = activeProfileID(forScreen: String(screen.displayID)),
                  let profile = profiles.first(where: { $0.id == pid }) else { continue }
            for gif in profile.gifs { result.append((item: gif, displayID: screen.displayID)) }
        }
        return result
    }

    /// Reconstruit toutes les fenêtres puis ré-injecte les menus contextuels.
    func rebuildWindows() {
        let placements = currentPlacements()
        windowManager.syncWindows(placements: placements)
        for p in placements { injectContextMenu(for: p.item.id) }
    }

    // MARK: – Assignation écran ↔ profil (planification temporelle)

    /// Ajoute un profil à un écran sur une plage (nil/nil = toute la journée).
    /// Invariant : retire d'abord le profil de tout autre créneau. Refuse (renvoie false)
    /// si la plage chevauche un créneau déjà présent sur cet écran.
    @discardableResult
    func assignProfile(_ profileID: UUID, toDisplay key: String,
                       start: DateComponents? = nil, end: DateComponents? = nil) -> Bool {
        let candidate = TimedAssignment(profileID: profileID, scheduleStart: start, scheduleEnd: end)
        removeAssignmentEntry(profileID: profileID)
        if (assignments[key] ?? []).contains(where: { Self.rangesOverlap($0, candidate) }) {
            return false
        }
        assignments[key, default: []].append(candidate)
        commitAssignments()
        return true
    }

    /// Modifie la plage d'un créneau existant (nil/nil = toute la journée).
    /// Refuse si la nouvelle plage chevauche un autre créneau du même écran.
    @discardableResult
    func setAssignmentRange(profileID: UUID,
                            start: DateComponents?, end: DateComponents?) -> Bool {
        guard let (key, idx) = assignmentLocation(profileID) else { return false }
        let candidate = TimedAssignment(profileID: profileID, scheduleStart: start, scheduleEnd: end)
        let others = (assignments[key] ?? []).enumerated().filter { $0.offset != idx }
        if others.contains(where: { Self.rangesOverlap($0.element, candidate) }) { return false }
        assignments[key]?[idx] = candidate
        commitAssignments()
        return true
    }

    /// Retire un profil de son créneau (où qu'il soit).
    func unassignProfile(_ profileID: UUID) {
        removeAssignmentEntry(profileID: profileID)
        commitAssignments()
    }

    /// Ajoute un profil à un écran depuis l'UI : « toute la journée » si l'écran est
    /// vide, sinon dans le premier créneau libre de 2 h. Renvoie false si impossible
    /// (écran déjà occupé toute la journée, ou aucun créneau libre).
    @discardableResult
    func addProfileToScreen(_ profileID: UUID, display key: String) -> Bool {
        let list = assignments[key] ?? []
        if list.isEmpty { return assignProfile(profileID, toDisplay: key) }
        if list.contains(where: { !$0.isScheduled }) { return false }   // toute la journée occupe l'écran

        var covered = Set<Int>()
        for a in list { covered.formUnion(Self.coveredMinutes(a)) }
        var m = 0
        while m + 60 <= 1440 {
            let e = min(m + 120, 1440)
            if Set(m..<e).isDisjoint(with: covered) {
                let endH = e == 1440 ? 23 : e / 60
                let endM = e == 1440 ? 59 : e % 60
                return assignProfile(profileID, toDisplay: key,
                                     start: DateComponents(hour: m / 60, minute: m % 60),
                                     end:   DateComponents(hour: endH, minute: endM))
            }
            m += 60
        }
        return false
    }

    /// Remet un écran à un unique profil « toute la journée » (chemin rapide du menu).
    /// nil = vide l'écran.
    func setScreenSingleProfile(_ profileID: UUID?, display key: String) {
        assignments.removeValue(forKey: key)
        if let pid = profileID {
            removeAssignmentEntry(profileID: pid)
            assignments[key] = [TimedAssignment(profileID: pid)]
        }
        commitAssignments()
    }

    private func commitAssignments() {
        rebuildWindows()
        applyBackgrounds()
        applyAppearance()   // mono-écran : le profil affiché pilote le thème système
        saveImmediate()
    }

    private func removeAssignmentEntry(profileID: UUID) {
        for key in Array(assignments.keys) {
            assignments[key]?.removeAll { $0.profileID == profileID }
            if assignments[key]?.isEmpty == true { assignments.removeValue(forKey: key) }
        }
    }

    private func assignmentLocation(_ profileID: UUID) -> (key: String, idx: Int)? {
        for (key, list) in assignments {
            if let i = list.firstIndex(where: { $0.profileID == profileID }) { return (key, i) }
        }
        return nil
    }

    /// Deux créneaux se chevauchent-ils ? Un créneau « toute la journée » couvre 24 h.
    /// Plages traitées en demi-ouvert pour autoriser l'adjacence (ex. 09–12 et 12–18).
    static func rangesOverlap(_ a: TimedAssignment, _ b: TimedAssignment) -> Bool {
        if !a.isScheduled || !b.isScheduled { return true }
        return !coveredMinutes(a).isDisjoint(with: coveredMinutes(b))
    }

    private static func coveredMinutes(_ a: TimedAssignment) -> Set<Int> {
        guard let s = a.scheduleStart.flatMap(minutesOfDay),
              let e = a.scheduleEnd.flatMap(minutesOfDay), s != e else { return Set(0..<1440) }
        return s < e ? Set(s..<e) : Set(s..<1440).union(0..<e)   // demi-ouvert, passage minuit
    }

    private static func minutesOfDay(_ dc: DateComponents) -> Int? {
        guard let h = dc.hour, let m = dc.minute else { return nil }
        return h * 60 + m
    }

    func setEditingProfile(_ id: UUID) {
        editingProfileID = id
        saveImmediate()
    }

    // MARK: – Gestion des profils

    func createEmptyProfile(name: String) {
        let p = GIFProfile(name: name)
        profiles.append(p)
        if editingProfileID == nil { editingProfileID = p.id }
        do { try PersistenceManager.saveProfile(p) } catch { print(error) }
        saveImmediate()
    }

    /// Duplique un profil avec des id de GIF/groupe NEUFS (préserve l'unicité id→profil).
    func duplicateProfile(_ id: UUID) {
        guard let src = profiles.first(where: { $0.id == id }) else { return }
        var idMap: [UUID: UUID] = [:]
        let newGifs = src.gifs.map { gif -> GIFItem in
            let copy = GIFItem(copying: gif)
            idMap[gif.id] = copy.id
            return copy
        }
        let newGroups = src.groups.map { GIFGroup(copying: $0, gifIDMap: idMap) }
        var copy = GIFProfile(name: "\(src.name) Copy", gifs: newGifs, groups: newGroups)
        copy.background = src.background
        profiles.append(copy)
        do { try PersistenceManager.saveProfile(copy) } catch { print(error) }
        saveImmediate()
    }

    func deleteProfile(_ id: UUID) {
        guard profiles.count > 1 else { return }
        guard let profile = profiles.first(where: { $0.id == id }), !profile.isPreset else { return }

        for gif in profile.gifs { windowManager.closeWindow(for: gif.id) }
        removeAssignmentEntry(profileID: id)
        profiles.removeAll { $0.id == id }
        if editingProfileID == id { editingProfileID = profiles.first?.id }
        try? PersistenceManager.deleteProfileFile(id: id)
        rebuildWindows()
        applyBackgrounds()
        saveImmediate()
    }

    func renameProfile(_ id: UUID, name: String) {
        guard let idx = profiles.firstIndex(where: { $0.id == id }), !profiles[idx].isPreset else { return }
        profiles[idx].name = name
        do { try PersistenceManager.saveProfile(profiles[idx]) } catch { print(error) }
        saveImmediate()
    }

    // MARK: – Schedule timer

    private func startScheduleTimer() {
        scheduleTimer?.invalidate()
        scheduleTimer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            self?.applySchedules()
        }
        RunLoop.main.add(scheduleTimer!, forMode: .common)
    }

    // Dernier profil actif appliqué par écran : ne reconstruit les fenêtres qu'aux
    // bascules de créneau (et non à chaque tick).
    private var lastActiveAssignment: [String: UUID] = [:]

    /// Tick périodique : réévalue le profil actif de chaque écran et reconstruit les
    /// fenêtres uniquement si l'un d'eux a changé de créneau ; réapplique les fonds.
    func applySchedules() {
        var current: [String: UUID] = [:]
        for screen in NSScreen.screens {
            let key = String(screen.displayID)
            if let pid = activeProfileID(forScreen: key) { current[key] = pid }
        }
        if current != lastActiveAssignment {
            lastActiveAssignment = current
            rebuildWindows()
            applyAppearance()   // mono-écran : un changement de créneau peut changer le thème
        }
        applyBackgrounds()   // idempotent (ne re-pose que si le fond a changé)
    }

    // MARK: – GIF CRUD

    /// Ajoute un GIF à un profil donné (cf. prompt de choix côté UI).
    func addGIF(at path: String, toProfile profileID: UUID) {
        guard let i = profiles.firstIndex(where: { $0.id == profileID }) else { return }
        var item = GIFItem(filePath: path)

        // Position par défaut : centré dans l'écran assigné (coords relatives).
        if let did = displayID(forProfile: profileID), let screen = nsScreen(for: did) {
            item.positionX = max(0, (Double(screen.frame.width)  - item.width)  / 2)
            item.positionY = max(0, (Double(screen.frame.height) - item.height) / 2)
        }

        let autoRename = UserDefaults.standard.object(forKey: "autoRenameDuplicates") as? Bool ?? true
        if autoRename {
            let base = URL(fileURLWithPath: path).lastPathComponent
            let dup  = profiles[i].gifs.filter { $0.filePath == path }.count
            if dup > 0 { item.displayName = "\(base) - \(dup + 1)" }
        }

        profiles[i].gifs.append(item)
        if let did = displayID(forProfile: profileID), nsScreen(for: did) != nil {
            windowManager.openWindow(for: item, on: did)
            injectContextMenu(for: item.id)
        }
        scheduleSave()
    }

    /// Convenance : ajoute au profil d'édition (utilisé quand le choix est sans ambiguïté).
    func addGIF(at path: String) {
        guard let id = editingProfileID ?? profiles.first?.id else { return }
        addGIF(at: path, toProfile: id)
    }

    func remove(_ item: GIFItem) { removeGIF(byID: item.id) }

    private func removeGIF(byID id: UUID) {
        windowManager.closeWindow(for: id)
        guard let loc = gifLocation(id) else { return }
        profiles[loc.p].gifs.removeAll { $0.id == id }
        for g in profiles[loc.p].groups.indices {
            profiles[loc.p].groups[g].gifIDs.removeAll { $0 == id }
        }
        scheduleSave()
    }

    func toggleLock(_ item: GIFItem) {
        guard let loc = gifLocation(item.id) else { return }
        profiles[loc.p].gifs[loc.g].isLocked.toggle()
        windowManager.updateLock(for: item.id, locked: profiles[loc.p].gifs[loc.g].isLocked)
        scheduleSave()
    }

    func toggleVisibility(_ item: GIFItem) {
        guard let loc = gifLocation(item.id) else { return }
        profiles[loc.p].gifs[loc.g].isVisible.toggle()
        windowManager.updateVisibility(for: item.id, visible: profiles[loc.p].gifs[loc.g].isVisible)
        scheduleSave()
    }

    func resetWindow(_ item: GIFItem) { windowManager.resetWindow(for: item.id) }

    func resetAllWindows() {
        for p in assignedProfileCandidates {
            for g in p.gifs where g.isVisible { windowManager.resetWindow(for: g.id) }
        }
    }

    func setPlaybackSpeed(for item: GIFItem, speed: Double) {
        guard let loc = gifLocation(item.id) else { return }
        profiles[loc.p].gifs[loc.g].playbackSpeed = speed
        windowManager.setPlaybackSpeed(for: item.id, speed: speed)
        scheduleSave()
    }

    // MARK: – Transformations (rotation 90° / symétrie)

    /// Pivote le GIF d'un quart de tour horaire. La boîte d'affichage échange
    /// largeur/hauteur pour épouser le contenu pivoté ; rebuildWindows applique la
    /// nouvelle géométrie et re-bake la transform.
    func rotateGIF(_ item: GIFItem) {
        guard let loc = gifLocation(item.id) else { return }
        profiles[loc.p].gifs[loc.g].rotationQuarters =
            (profiles[loc.p].gifs[loc.g].rotationQuarters + 1) % 4
        let w = profiles[loc.p].gifs[loc.g].width
        profiles[loc.p].gifs[loc.g].width  = profiles[loc.p].gifs[loc.g].height
        profiles[loc.p].gifs[loc.g].height = w
        scheduleSave()
        rebuildWindows()
    }

    func toggleMirrorH(_ item: GIFItem) {
        guard let loc = gifLocation(item.id) else { return }
        profiles[loc.p].gifs[loc.g].mirrorH.toggle()
        let g = profiles[loc.p].gifs[loc.g]
        windowManager.setTransform(for: item.id, rotationQuarters: g.rotationQuarters,
                                   mirrorH: g.mirrorH, mirrorV: g.mirrorV)
        scheduleSave()
    }

    func toggleMirrorV(_ item: GIFItem) {
        guard let loc = gifLocation(item.id) else { return }
        profiles[loc.p].gifs[loc.g].mirrorV.toggle()
        let g = profiles[loc.p].gifs[loc.g]
        windowManager.setTransform(for: item.id, rotationQuarters: g.rotationQuarters,
                                   mirrorH: g.mirrorH, mirrorV: g.mirrorV)
        scheduleSave()
    }

    // MARK: – Group management

    func createGroup(name: String, gifIDs: [UUID] = []) {
        guard let i = editingIdx else { return }
        profiles[i].groups.append(GIFGroup(name: name, gifIDs: gifIDs))
        scheduleSave()
    }

    func renameGroup(_ group: GIFGroup, to name: String) {
        guard let loc = groupLocation(group.id) else { return }
        profiles[loc.p].groups[loc.g].name = name
        scheduleSave()
    }

    func deleteGroup(_ group: GIFGroup) {
        guard let loc = groupLocation(group.id) else { return }
        profiles[loc.p].groups.remove(at: loc.g)
        scheduleSave()
    }

    func addGIF(_ item: GIFItem, to group: GIFGroup) {
        guard let loc = groupLocation(group.id),
              !profiles[loc.p].groups[loc.g].gifIDs.contains(item.id) else { return }
        profiles[loc.p].groups[loc.g].gifIDs.append(item.id)
        scheduleSave()
    }

    func removeGIF(_ item: GIFItem, from group: GIFGroup) {
        guard let loc = groupLocation(group.id) else { return }
        profiles[loc.p].groups[loc.g].gifIDs.removeAll { $0 == item.id }
        scheduleSave()
    }

    func toggleGroupVisibility(_ group: GIFGroup) {
        guard let loc = groupLocation(group.id) else { return }
        let p = loc.p
        let members = group.gifIDs.compactMap { gid in profiles[p].gifs.firstIndex(where: { $0.id == gid }) }
        let target  = !members.contains { profiles[p].gifs[$0].isVisible }
        for g in members {
            profiles[p].gifs[g].isVisible = target
            windowManager.updateVisibility(for: profiles[p].gifs[g].id, visible: target)
        }
        scheduleSave()
    }

    func groupIsVisible(_ group: GIFGroup) -> Bool {
        guard let loc = groupLocation(group.id) else { return false }
        return group.gifIDs.contains { gid in profiles[loc.p].gifs.first { $0.id == gid }?.isVisible == true }
    }

    func groupIsLocked(_ group: GIFGroup) -> Bool {
        guard let loc = groupLocation(group.id) else { return false }
        return group.gifIDs.contains { gid in profiles[loc.p].gifs.first { $0.id == gid }?.isLocked == true }
    }

    func toggleGroupLock(_ group: GIFGroup) {
        guard let loc = groupLocation(group.id) else { return }
        let p = loc.p
        let members = group.gifIDs.compactMap { gid in profiles[p].gifs.firstIndex(where: { $0.id == gid }) }
        let target  = members.contains { !profiles[p].gifs[$0].isLocked }
        for g in members {
            profiles[p].gifs[g].isLocked = target
            windowManager.updateLock(for: profiles[p].gifs[g].id, locked: target)
        }
        scheduleSave()
    }

    func resetGroupWindows(_ group: GIFGroup) {
        guard let loc = groupLocation(group.id) else { return }
        for gid in group.gifIDs where profiles[loc.p].gifs.first(where: { $0.id == gid })?.isVisible == true {
            windowManager.resetWindow(for: gid)
        }
    }

    func removeGroup(_ group: GIFGroup) {
        guard let loc = groupLocation(group.id) else { return }
        let p = loc.p
        let memberIDs = Set(group.gifIDs)
        for gid in memberIDs {
            windowManager.closeWindow(for: gid)
            profiles[p].gifs.removeAll { $0.id == gid }
        }
        profiles[p].groups.removeAll { $0.id == group.id }
        for g in profiles[p].groups.indices {
            profiles[p].groups[g].gifIDs.removeAll { memberIDs.contains($0) }
        }
        scheduleSave()
    }

    // MARK: – Context menu (routé par GIF → profil propriétaire)

    private func injectContextMenu(for id: UUID) {
        windowManager.setContextMenuBuilder(for: id) { [weak self] in
            self?.buildContextMenu(for: id)
        }
    }

    private func buildContextMenu(for id: UUID) -> NSMenu? {
        guard let item = ownerGIF(id) else { return nil }
        let name = item.label
        let menu = NSMenu(title: name)
        let title = NSMenuItem(title: name, action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        menu.addItem(.separator())
        menu.addItem(makeItem(title: item.isLocked  ? "Unlock" : "Lock",
                              icon:  item.isLocked  ? "lock.open" : "lock",
                              action: #selector(contextToggleLock(_:)), id: id))
        menu.addItem(makeItem(title: item.isVisible ? "Hide" : "Show",
                              icon:  item.isVisible ? "eye.slash" : "eye",
                              action: #selector(contextToggleVisibility(_:)), id: id))
        menu.addItem(makeItem(title: "Reset window", icon: "arrow.counterclockwise",
                              action: #selector(contextResetWindow(_:)), id: id))
        menu.addItem(.separator())
        menu.addItem(makeItem(title: "Remove", icon: "trash",
                              action: #selector(contextRemove(_:)), id: id))
        return menu
    }

    private func makeItem(title: String, icon: String, action: Selector, id: UUID) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
        item.representedObject = id
        item.target = self
        return item
    }

    @objc private func contextToggleLock(_ s: NSMenuItem) {
        guard let id = s.representedObject as? UUID, let item = ownerGIF(id) else { return }
        toggleLock(item)
    }
    @objc private func contextToggleVisibility(_ s: NSMenuItem) {
        guard let id = s.representedObject as? UUID, let item = ownerGIF(id) else { return }
        toggleVisibility(item)
    }
    @objc private func contextResetWindow(_ s: NSMenuItem) {
        guard let id = s.representedObject as? UUID else { return }
        windowManager.resetWindow(for: id)
    }
    @objc private func contextRemove(_ s: NSMenuItem) {
        guard let id = s.representedObject as? UUID else { return }
        removeGIF(byID: id)
    }

    // MARK: – Focus-loss / space / screen

    @objc private func handleWillTerminate(_ n: Notification) {
        let shouldRestore = UserDefaults.standard.object(forKey: "restoreWallpaperOnQuit") as? Bool ?? true
        if shouldRestore { restorePreviousWallpapers() }
    }

    @objc private func handleOtherAppActivated(_ n: Notification) { reorderVisibleWindows() }
    @objc private func handleSpaceChange()                        { reorderVisibleWindows() }

    @objc private func handleScreenParametersChange() {
        rebuildWindows()
        applyBackgrounds()
        reorderVisibleWindows()
    }

    private func reorderVisibleWindows() {
        var ids = Set<UUID>()
        for p in assignedProfileCandidates {
            for g in p.gifs where g.isVisible && !g.isLocked { ids.insert(g.id) }
        }
        windowManager.reorderAllVisible(visibleIDs: ids)
    }

    // MARK: – Notification handlers (drag/resize terminés, routés par GIF → profil)

    @objc private func handleMoveEnded(_ n: Notification) {
        guard let info = n.userInfo,
              let id   = info["id"] as? UUID,
              let relX = info["relX"] as? Double,
              let relY = info["relY"] as? Double,
              let loc  = gifLocation(id) else { return }
        profiles[loc.p].gifs[loc.g].positionX = max(0, relX)
        profiles[loc.p].gifs[loc.g].positionY = max(0, relY)
        scheduleSave()
    }

    @objc private func handleResizeEnded(_ n: Notification) {
        guard let info = n.userInfo,
              let id  = info["id"] as? UUID,
              let w   = info["w"] as? Double,
              let h   = info["h"] as? Double,
              let loc = gifLocation(id) else { return }
        profiles[loc.p].gifs[loc.g].width  = w
        profiles[loc.p].gifs[loc.g].height = h
        scheduleSave()
    }

    // MARK: ──────────────────────────────────────────────────────────
    // MARK: – P4 : Import d'un preset

    /// Copie les assets d'un preset depuis le bundle, puis crée un profil éditable (non assigné).
    /// `referenceSize` : résolution de l'écran cible utilisée pour dénormaliser les coordonnées
    /// (nil = écran principal). Le profil reste non assigné ; l'utilisateur l'assigne ensuite.
    func importPreset(folderName: String, presetName: String, referenceSize: CGSize? = nil) {
        guard let bundlePresetDir = PersistenceManager.bundlePresetFolderURL(folderName) else {
            print("AppState: preset folder '\(folderName)' not found in bundle.")
            return
        }
        importProfile(fromDirectory: bundlePresetDir, assetSubfolder: folderName,
                      name: presetName, referenceSize: referenceSize)
    }

    /// Cœur d'import (preset bundlé OU profil externe partagé) : lit `profile.json`
    /// (positions normalisées `norm:`), copie les assets sous `assetSubfolder`, régénère
    /// les id et crée un profil éditable non assigné. Renvoie l'id créé, ou nil si échec.
    @discardableResult
    func importProfile(fromDirectory dir: URL, assetSubfolder: String,
                       name: String, referenceSize: CGSize?) -> UUID? {
        let profileURL = dir.appendingPathComponent("profile.json")
        let data: Data
        do { data = try Data(contentsOf: profileURL) }
        catch { print("AppState: profile.json illisible à \(profileURL.path) — \(error)"); return nil }

        var src: GIFProfile
        do { src = try JSONDecoder().decode(GIFProfile.self, from: data) }
        catch { print("AppState: profile.json non décodable — \(error)"); return nil }

        let destGIFsDir       = PersistenceManager.defaultAssetsDirectory()
            .appendingPathComponent(assetSubfolder, isDirectory: true)
        let destWallpapersDir = PersistenceManager.wallpapersDirectory()
            .appendingPathComponent(assetSubfolder, isDirectory: true)
        let fm = FileManager.default
        try? fm.createDirectory(at: destGIFsDir,       withIntermediateDirectories: true)
        try? fm.createDirectory(at: destWallpapersDir, withIntermediateDirectories: true)

        // Dénormaliser vers la résolution cible, puis copier les GIFs.
        let refSize = referenceSize ?? NSScreen.main?.frame.size ?? CGSize(width: 1920, height: 1080)
        denormalizePositions(in: &src, referenceSize: refSize)

        for idx in src.gifs.indices {
            let fileName = URL(fileURLWithPath: src.gifs[idx].filePath).lastPathComponent
            let srcURL   = dir.appendingPathComponent(fileName)
            let destURL  = destGIFsDir.appendingPathComponent(fileName)
            if !fm.fileExists(atPath: destURL.path) {
                do { try fm.copyItem(at: srcURL, to: destURL) }
                catch { print("AppState: copie GIF '\(fileName)' échouée — \(error) (src: \(srcURL.path))") }
            }
            src.gifs[idx].filePath = destURL.path
        }

        // Fond d'écran unique : copier l'asset et réécrire le chemin.
        var background: String? = nil
        if let bg = src.background {
            let fileName = URL(fileURLWithPath: bg).lastPathComponent
            let srcURL   = dir.appendingPathComponent(fileName)
            let destURL  = destWallpapersDir.appendingPathComponent(fileName)
            if !fm.fileExists(atPath: destURL.path) {
                do { try fm.copyItem(at: srcURL, to: destURL) }
                catch { print("AppState: copie wallpaper '\(fileName)' échouée — \(error)") }
            }
            background = destURL.path
        }

        // Régénérer les id (GIF/groupe) pour préserver l'unicité id→profil.
        var idMap: [UUID: UUID] = [:]
        let newGifs = src.gifs.map { g -> GIFItem in
            let c = GIFItem(copying: g); idMap[g.id] = c.id; return c
        }
        let newGroups = src.groups.map { GIFGroup(copying: $0, gifIDMap: idMap) }

        var editableCopy = GIFProfile(name: name, gifs: newGifs, groups: newGroups)
        editableCopy.background = background
        profiles.append(editableCopy)
        if editingProfileID == nil { editingProfileID = editableCopy.id }
        do { try PersistenceManager.saveProfile(editableCopy) } catch { print(error) }
        saveImmediate()
        return editableCopy.id
    }

    // MARK: – Partage de profil (.desktopgifprofile)

    /// Construit un paquet `.desktopgifprofile` (zip) du profil : profile.json à positions
    /// normalisées + assets (GIFs, fond). Renvoie l'URL du fichier temporaire à partager.
    func exportProfile(_ id: UUID) -> URL? {
        guard let profile = profiles.first(where: { $0.id == id }) else { return nil }
        let fm = FileManager.default

        // Résolution de référence : l'écran du profil s'il est assigné, sinon principal.
        let refSize = displayID(forProfile: id).flatMap { nsScreen(for: $0)?.frame.size }
            ?? NSScreen.main?.frame.size ?? CGSize(width: 1920, height: 1080)
        let w = Double(refSize.width), h = Double(refSize.height)

        // On ne partage que le nom de base (sans le suffixe « (écran) ») : l'import
        // redécorera avec l'écran cible choisi par le destinataire.
        let bareName = Self.baseName(profile.name)
        let pkgName  = Self.sanitizedFileName(bareName)
        let staging  = fm.temporaryDirectory
            .appendingPathComponent("DesktopGIFExport-\(UUID().uuidString)", isDirectory: true)
        let pkgDir   = staging.appendingPathComponent(pkgName, isDirectory: true)

        do {
            try fm.createDirectory(at: pkgDir, withIntermediateDirectories: true)

            var exported = profile
            exported.name = bareName
            for idx in exported.gifs.indices {
                let g = exported.gifs[idx]
                let fileName = URL(fileURLWithPath: g.filePath).lastPathComponent
                try? fm.copyItem(at: URL(fileURLWithPath: g.filePath),
                                 to: pkgDir.appendingPathComponent(fileName))
                let nx = w > 0 ? g.positionX / w : 0, ny = h > 0 ? g.positionY / h : 0
                let nw = w > 0 ? g.width     / w : 0, nh = h > 0 ? g.height    / h : 0
                exported.gifs[idx].filePath =
                    String(format: "norm:%.4f,%.4f,%.4f,%.4f|%@", nx, ny, nw, nh, fileName)
            }
            if let bg = profile.background {
                let fileName = URL(fileURLWithPath: bg).lastPathComponent
                try? fm.copyItem(at: URL(fileURLWithPath: bg),
                                 to: pkgDir.appendingPathComponent(fileName))
                exported.background = fileName
            }

            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            try enc.encode(exported).write(to: pkgDir.appendingPathComponent("profile.json"))

            let dest = fm.temporaryDirectory.appendingPathComponent("\(pkgName).desktopgifprofile")
            try PersistenceManager.zipDirectory(pkgDir, to: dest)
            try? fm.removeItem(at: staging)
            return dest
        } catch {
            print("AppState: export du profil échoué — \(error)")
            try? fm.removeItem(at: staging)
            return nil
        }
    }

    /// Importe un paquet `.desktopgifprofile` : dézip, validation, création d'un profil
    /// éditable. Le nom devient « <nom partagé> (<écran cible>) ». `referenceSize` =
    /// résolution d'écran pour dénormaliser, `screenName` = son nom (nil = principal).
    @discardableResult
    func importProfilePackage(at url: URL, referenceSize: CGSize?, screenName: String?) -> Bool {
        let fm = FileManager.default
        do {
            let (root, profileDir) = try PersistenceManager.unzipPackage(url)
            defer { try? fm.removeItem(at: root) }
            let base = Self.baseName(url.deletingPathExtension().lastPathComponent)
            let name = Self.decoratedName(base: base, screen: screenName)
            let newID = importProfile(fromDirectory: profileDir,
                                      assetSubfolder: UUID().uuidString,
                                      name: name, referenceSize: referenceSize)
            return newID != nil
        } catch {
            print("AppState: import du paquet échoué — \(error)")
            return false
        }
    }

    /// Demande l'ouverture de la fenêtre d'import (onglet preset si fileURL == nil,
    /// sinon onglet fichier pré-rempli). Observé par SettingsView.
    func requestProfileImport(fileURL: URL?) {
        importRequest = ProfileImportRequest(fileURL: fileURL)
    }

    // MARK: – Fenêtre d'accueil (premier lancement + relecture)

    func presentWelcome() {
        if let wc = welcomeWindowController {
            NSApp.activate(ignoringOtherApps: true)
            wc.showWindow(nil)
            wc.window?.makeKeyAndOrderFront(nil)
            return
        }
        let hosting = NSHostingController(rootView: WelcomeView().environmentObject(self))
        let window  = NSWindow(contentViewController: hosting)
        window.title = "Welcome to Desktop GIF"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        let wc = NSWindowController(window: window)
        welcomeWindowController = wc
        NSApp.activate(ignoringOtherApps: true)
        wc.showWindow(nil)
        window.makeKeyAndOrderFront(nil)
    }

    func dismissWelcome() {
        welcomeWindowController?.close()
    }

    /// Nom de base : retire un éventuel suffixe « (nom d'écran) » final.
    static func baseName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasSuffix(")"),
              let open = trimmed.range(of: " (", options: .backwards) else { return trimmed }
        return String(trimmed[..<open.lowerBound]).trimmingCharacters(in: .whitespaces)
    }

    /// Décore un nom de base avec l'écran de référence : « base (écran) ».
    static func decoratedName(base: String, screen: String?) -> String {
        guard let screen, !screen.isEmpty else { return base }
        return "\(base) (\(screen))"
    }

    private static func sanitizedFileName(_ name: String) -> String {
        let cleaned = name.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>"))
            .joined(separator: "-")
        let trimmed = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Profile" : trimmed
    }

    /// Convertit "norm:nx,ny,nw,nh|fichier.gif" en coordonnées RELATIVES à l'écran
    /// (taille de référence `referenceSize`) + filePath = nom de fichier nu.
    func denormalizePositions(in profile: inout GIFProfile, referenceSize: CGSize) {
        let w = Double(referenceSize.width)
        let h = Double(referenceSize.height)
        for i in profile.gifs.indices {
            let path = profile.gifs[i].filePath
            guard path.hasPrefix("norm:") else { continue }
            let payload = path.dropFirst(5)
            let parts   = payload.split(separator: "|", maxSplits: 1)
            let coords  = parts.first?
                .split(separator: ",")
                .map { Double($0.trimmingCharacters(in: .whitespaces)) }
            guard parts.count == 2,
                  let coords, coords.count == 4,
                  let nx = coords[0], let ny = coords[1],
                  let nw = coords[2], let nh = coords[3]
            else {
                print("AppState: filePath 'norm:' mal formé, ignoré — \(path)")
                continue
            }
            profile.gifs[i].positionX = nx * w
            profile.gifs[i].positionY = ny * h
            profile.gifs[i].width     = nw * w
            profile.gifs[i].height    = nh * h
            profile.gifs[i].filePath  = parts[1].trimmingCharacters(in: .whitespaces)
        }
    }

    // MARK: ──────────────────────────────────────────────────────────
    // MARK: – Backgrounds (un par profil, appliqué à son écran assigné)

    private var previousWallpapers: [String: URL] = [:]
    // Dernier fond effectivement posé par écran : évite de re-poser le même à chaque
    // tick (60 s) — pas de scintillement, pas de travail inutile.
    private var appliedBackgrounds: [String: String] = [:]

    // MARK: – Fond d'écran (un par profil)

    /// Définit le fond d'écran d'un profil (nil = aucun) et l'applique s'il est actif.
    func setBackground(_ path: String?, forProfile id: UUID) {
        guard let i = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles[i].background = path
        saveImmediate()
        applyBackgrounds()
    }

    /// Applique, pour chaque écran connecté, le fond du profil actif maintenant ;
    /// restaure l'original sur les écrans sans profil actif (écran nu).
    func applyBackgrounds() {
        let ownDir = PersistenceManager.wallpapersDirectory().path
        for screen in NSScreen.screens {
            let key = String(screen.displayID)
            // Fond du profil actif maintenant sur cet écran.
            let bg: String? = activeProfileID(forScreen: key).flatMap { pid in
                profiles.first(where: { $0.id == pid })?.background
            }
            if let bg {
                // Capturer le VRAI wallpaper original (store moderne) avant de le changer,
                // une seule fois, et jamais l'un de nos propres backgrounds.
                if previousWallpapers[key] == nil,
                   let original = WallpaperStore.currentWallpaperURL(for: screen),
                   !original.path.hasPrefix(ownDir) {
                    previousWallpapers[key] = original
                }
                // Ne re-poser que si le fond actif a changé (le tick 60 s appelle ceci).
                if appliedBackgrounds[key] != bg {
                    try? NSWorkspace.shared.setDesktopImageURL(URL(fileURLWithPath: bg), for: screen, options: [:])
                    appliedBackgrounds[key] = bg
                }
            } else if let original = previousWallpapers[key] {
                // Plus de fond assigné : restaurer l'original immédiatement.
                try? NSWorkspace.shared.setDesktopImageURL(original, for: screen, options: [:])
                previousWallpapers.removeValue(forKey: key)
                appliedBackgrounds.removeValue(forKey: key)
            }
        }
    }

    func restorePreviousWallpapers() {
        for screen in NSScreen.screens {
            let key = String(screen.displayID)
            guard let original = previousWallpapers[key] else { continue }
            try? NSWorkspace.shared.setDesktopImageURL(original, for: screen, options: [:])
        }
    }

    // MARK: – Apparence système (portée par le profil principal)

    // L'apparence macOS étant globale (pas par écran) et NON applicable en direct par une
    // app tierce (constat A5), on se contente d'écrire l'apparence du profil principal dans
    // le domaine global : elle prend effet au prochain login. Pas de capture/restauration.

    /// Profil qui pilote RÉELLEMENT l'apparence système.
    ///
    /// En mono-écran (cas du Mac « moyen »), l'utilisateur n'a rien à désigner : c'est
    /// automatiquement le profil actif sur l'écran principal qui dicte le thème système.
    /// En multi-écran (l'apparence macOS est globale, pas par écran), on retombe sur le
    /// profil explicitement marqué principal par l'utilisateur.
    var effectivePrincipalProfileID: UUID? {
        if NSScreen.screens.count <= 1 {
            return activeProfileID(forScreen: String(CGMainDisplayID()))
        }
        return principalProfileID
    }

    /// Écrit l'apparence du profil principal effectif (si non vide) dans les réglages
    /// système. Effet différé au prochain login. No-op sinon.
    func applyAppearance() {
        guard let pid = effectivePrincipalProfileID,
              let appearance = profiles.first(where: { $0.id == pid })?.appearance,
              !appearance.isEmpty
        else { return }
        AppearanceController.apply(appearance)
    }

    /// Désigne (ou retire) le profil principal et écrit son apparence.
    func setPrincipalProfile(_ id: UUID?) {
        principalProfileID = id
        saveImmediate()
        applyAppearance()
    }

    /// Définit l'apparence d'un profil (nil ou vide = aucune) et l'écrit si principal.
    func setAppearance(_ appearance: ProfileAppearance?, forProfile id: UUID) {
        guard let i = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles[i].appearance = (appearance?.isEmpty ?? true) ? nil : appearance
        saveImmediate()
        applyAppearance()
    }
}
