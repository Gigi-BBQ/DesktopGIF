// SettingsView.swift

import SwiftUI
import AppKit
import ServiceManagement
internal import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        TabView {
            ContentSettingsTab()
                .tabItem { Label("GIFs", systemImage: "photo.fill") }

            ProfilesSettingsTab()                                       // ← P3
                .tabItem { Label("Profiles", systemImage: "person.2.fill") }

            GeneralSettingsTab()
                .tabItem { Label("General", systemImage: "gearshape") }

            CreditsTab()
                .tabItem { Label("Credits", systemImage: "heart.fill") }
        }
        .frame(width: 660, height: 580)
        .padding()
        // Fenêtre d'import (bouton ou double-clic d'un .desktopgifprofile), présentée
        // au niveau racine pour s'afficher quel que soit l'onglet actif.
        .sheet(item: $appState.importRequest) { req in
            ImportSheet(initialFileURL: req.fileURL).environmentObject(appState)
        }
    }
}

// MARK: – Onglet « GIFs » unifié (sélecteur de profil + sous-onglets GIFs / Groups)

private struct ContentSettingsTab: View {
    @EnvironmentObject var appState: AppState
    private enum Section: Hashable { case gifs, groups }
    @State private var section: Section = .gifs

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // ── Sélecteur de profil édité (source unique) ──
            HStack(spacing: 8) {
                if appState.profiles.isEmpty {
                    Text("No profiles").foregroundStyle(.tertiary)
                } else {
                    Picker("", selection: Binding(
                        get: { appState.editingProfileID ?? appState.profiles.first?.id },
                        set: { if let id = $0 { appState.setEditingProfile(id) } })) {
                        ForEach(appState.profiles) { p in Text(p.name).tag(Optional(p.id)) }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 220)
                    .help("Profile whose GIFs and groups you are editing")
                }
                Spacer()
            }
            .padding([.horizontal, .top])

            // ── Bascule GIFs / Groups ──
            Picker("", selection: $section) {
                Text("GIFs").tag(Section.gifs)
                Text("Groups").tag(Section.groups)
            }
            .pickerStyle(.segmented).labelsHidden()
            .padding(.horizontal).padding(.top, 8)

            Divider().padding(.top, 8)

            switch section {
            case .gifs:   GIFsSettingsTab().environmentObject(appState)
            case .groups: GroupsSettingsTab().environmentObject(appState)
            }
        }
    }
}

// MARK: – Sous-onglet GIFs

private struct GIFsSettingsTab: View {
    @EnvironmentObject var appState: AppState
    @State private var isImporting = false
    @State private var removeTarget: GIFItem? = nil
    @State private var showRemoveAlert = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button { isImporting = true } label: {
                    Label("Add a GIF…", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Spacer()

                Button { appState.resetAllWindows() } label: {
                    Label("Reset all windows", systemImage: "arrow.counterclockwise")
                }
                .controlSize(.small)
            }
            .padding(.bottom, 10)

            if appState.gifs.isEmpty {
                Spacer()
                HStack {
                    Spacer()
                    VStack(spacing: 6) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 32)).foregroundStyle(.tertiary)
                        Text("No GIFs added yet").foregroundStyle(.secondary).font(.callout)
                        Text("Click \"Add a GIF…\" to get started.")
                            .foregroundStyle(.tertiary).font(.caption)
                    }
                    Spacer()
                }
                Spacer()
            } else {
                List(appState.gifs) { item in
                    GIFFullRow(item: item, onRemove: {
                        removeTarget = item; showRemoveAlert = true
                    })
                    .environmentObject(appState)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }
        }
        .padding()
        .fileImporter(isPresented: $isImporting,
                      allowedContentTypes: [.gif],
                      allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first {
                appState.addGIF(at: url.path)
            }
        }
        .alert("Remove GIF?", isPresented: $showRemoveAlert, presenting: removeTarget) { target in
            Button("Remove", role: .destructive) { appState.remove(target) }
            Button("Cancel", role: .cancel) {}
        } message: { target in
            Text("\(target.label) will be removed from the desktop.")
        }
    }
}

// MARK: – Ligne GIF complète

private struct GIFFullRow: View {
    @EnvironmentObject var appState: AppState
    let item: GIFItem
    let onRemove: () -> Void

    private func speedLabel(_ v: Double) -> String {
        let f = v.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(v)) : String(format: "%g", v)
        return "\(f)×"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(item.label).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Toggle(isOn: Binding(get: { item.isVisible },
                                     set: { _ in appState.toggleVisibility(item) })) {
                    Image(systemName: item.isVisible ? "eye" : "eye.slash")
                }.toggleStyle(.button).buttonStyle(.borderless)
                 .help(item.isVisible ? "Hide" : "Show")

                Toggle(isOn: Binding(get: { item.isLocked },
                                     set: { _ in appState.toggleLock(item) })) {
                    Image(systemName: item.isLocked ? "lock.fill" : "lock.open")
                }.toggleStyle(.button).buttonStyle(.borderless)
                 .help(item.isLocked ? "Unlock" : "Lock")

                Button { appState.rotateGIF(item) } label: {
                    Image(systemName: "rotate.right")
                }.buttonStyle(.borderless).help("Rotate 90°")

                Toggle(isOn: Binding(get: { item.mirrorH },
                                     set: { _ in appState.toggleMirrorH(item) })) {
                    Image(systemName: "arrow.left.and.right")
                }.toggleStyle(.button).buttonStyle(.borderless)
                 .help("Mirror horizontally")

                Toggle(isOn: Binding(get: { item.mirrorV },
                                     set: { _ in appState.toggleMirrorV(item) })) {
                    Image(systemName: "arrow.up.and.down")
                }.toggleStyle(.button).buttonStyle(.borderless)
                 .help("Mirror vertically")

                Button { appState.resetWindow(item) } label: {
                    Image(systemName: "arrow.counterclockwise")
                }.buttonStyle(.borderless).help("Reset window")

                Button(role: .destructive, action: onRemove) {
                    Image(systemName: "trash").foregroundStyle(.red)
                }.buttonStyle(.borderless).help("Remove GIF")
            }

            HStack(spacing: 8) {
                Image(systemName: "speedometer").font(.caption).foregroundStyle(.secondary)
                Slider(value: Binding(get: { item.playbackSpeed },
                                       set: { appState.setPlaybackSpeed(for: item, speed: $0) }),
                       in: 0.25...4.0, step: 0.25)
                .frame(maxWidth: 200)
                Text(speedLabel(item.playbackSpeed))
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    .frame(width: 36, alignment: .leading)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: – Sous-onglet Groups

private struct GroupsSettingsTab: View {
    @EnvironmentObject var appState: AppState
    @State private var newGroupName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                TextField("New group name…", text: $newGroupName)
                    .textFieldStyle(.roundedBorder).onSubmit { commitNewGroup() }
                Button("Add") { commitNewGroup() }
                    .buttonStyle(.borderedProminent).controlSize(.small)
                    .disabled(newGroupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.bottom, 10)

            if appState.groups.isEmpty {
                Spacer()
                HStack { Spacer()
                    VStack(spacing: 6) {
                        Image(systemName: "folder").font(.system(size: 32)).foregroundStyle(.tertiary)
                        Text("No groups yet").foregroundStyle(.secondary).font(.callout)
                        Text("Type a name above and click \"Add\" to create a group.")
                            .foregroundStyle(.tertiary).font(.caption)
                    }
                    Spacer() }
                Spacer()
            } else {
                List { ForEach(appState.groups) { group in
                    GroupSettingsRow(group: group).environmentObject(appState)
                }}
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }
        }
        .padding()
    }

    private func commitNewGroup() {
        let name = newGroupName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        appState.createGroup(name: name)
        newGroupName = ""
    }
}

// MARK: – Ligne groupe (inchangée — conservée entière pour compiler)

private struct GroupSettingsRow: View {
    @EnvironmentObject var appState: AppState
    let group: GIFGroup
    @State private var isExpanded = false
    @State private var isEditing  = false
    @State private var editName   = ""
    @State private var showDeleteGroupAlert = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button { withAnimation(.easeInOut(duration: 0.15)) { isExpanded.toggle() } } label: {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .frame(width: 14).foregroundStyle(.secondary)
                }.buttonStyle(.borderless)

                if isEditing {
                    TextField("Group name", text: $editName, onCommit: commitEdit)
                        .textFieldStyle(.roundedBorder).frame(maxWidth: .infinity)
                        .onExitCommand { cancelEdit() }
                } else {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(group.name).lineLimit(1).truncationMode(.tail)
                        Text("\(group.gifIDs.count) GIF\(group.gifIDs.count == 1 ? "" : "s")")
                            .font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                Spacer()
                if isEditing {
                    Button("Save")   { commitEdit()  }.buttonStyle(.borderedProminent).controlSize(.small)
                    Button("Cancel") { cancelEdit()  }.controlSize(.small)
                } else {
                    Button { editName = group.name; isEditing = true } label: {
                        Image(systemName: "pencil")
                    }.buttonStyle(.borderless).help("Rename group")
                    Button(role: .destructive) { showDeleteGroupAlert = true } label: {
                        Image(systemName: "trash").foregroundStyle(.red)
                    }.buttonStyle(.borderless).help("Delete group")
                }
            }
            .padding(.vertical, 6)

            if isExpanded {
                VStack(alignment: .leading, spacing: 12) {
                    Divider()
                    GroupQuickControls(group: group).environmentObject(appState)
                    Divider()
                    GroupMembersSection(group: group).environmentObject(appState)
                }
                .padding(.leading, 22).padding(.bottom, 10)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .alert("Delete group \(group.name)?", isPresented: $showDeleteGroupAlert) {
            Button("Delete group", role: .destructive) { appState.deleteGroup(group) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("GIFs will remain on the desktop.") }
    }

    private func commitEdit() {
        let t = editName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { appState.renameGroup(group, to: t) }
        isEditing = false
    }
    private func cancelEdit() { isEditing = false }
}

private struct GroupQuickControls: View {
    @EnvironmentObject var appState: AppState
    let group: GIFGroup
    @State private var showDeleteAllAlert = false
    private var isVisible: Bool { appState.groupIsVisible(group) }
    private var isLocked:  Bool { appState.groupIsLocked(group)  }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Group controls", systemImage: "slider.horizontal.3")
                .font(.caption).foregroundStyle(.secondary).textCase(.uppercase)
            HStack(spacing: 10) {
                Button { appState.toggleGroupVisibility(group) } label: {
                    Label(isVisible ? "Hide all" : "Show all",
                          systemImage: isVisible ? "eye.slash" : "eye")
                }.controlSize(.small)
                Button { appState.toggleGroupLock(group) } label: {
                    Label(isLocked ? "Unlock all" : "Lock all",
                          systemImage: isLocked ? "lock.open" : "lock")
                }.controlSize(.small)
                Button { appState.resetGroupWindows(group) } label: {
                    Label("Reset windows", systemImage: "arrow.counterclockwise")
                }.controlSize(.small)
                Spacer()
                Button(role: .destructive) { showDeleteAllAlert = true } label: {
                    Label("Delete group and all GIFs", systemImage: "trash.fill").foregroundStyle(.red)
                }.controlSize(.small)
            }
        }
        .alert("Delete group and all GIFs?", isPresented: $showDeleteAllAlert) {
            Button("Delete all", role: .destructive) { appState.removeGroup(group) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("All \(group.gifIDs.count) GIFs will be permanently removed.") }
    }
}

private struct GroupMembersSection: View {
    @EnvironmentObject var appState: AppState
    let group: GIFGroup
    private var memberGIFs: [GIFItem] {
        group.gifIDs.compactMap { id in appState.gifs.first { $0.id == id } }
    }
    private var ungroupedGIFs: [GIFItem] {
        let allGrouped = Set(appState.groups.flatMap { $0.gifIDs })
        return appState.gifs.filter { !allGrouped.contains($0.id) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Members", systemImage: "photo.stack")
                .font(.caption).foregroundStyle(.secondary).textCase(.uppercase)
            if memberGIFs.isEmpty {
                Text("No GIFs in this group.").font(.caption).foregroundStyle(.tertiary).padding(.vertical, 2)
            } else {
                ForEach(memberGIFs) { item in
                    HStack {
                        Image(systemName: "photo").foregroundStyle(.secondary).font(.caption)
                        Text(item.label).font(.callout).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button { appState.removeGIF(item, from: group) } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                        }.buttonStyle(.borderless).help("Remove from group")
                    }.padding(.vertical, 1)
                }
            }
            if !ungroupedGIFs.isEmpty {
                Menu {
                    ForEach(ungroupedGIFs) { item in
                        Button(item.label) { appState.addGIF(item, to: group) }
                    }
                } label: { Label("Add GIF…", systemImage: "plus.circle").font(.callout) }
                .menuStyle(.borderlessButton).fixedSize()
            }
        }
    }
}

// MARK: ─────────────────────────────────────────────────────────────
// MARK: – P3 : Onglet Profiles
// MARK: ─────────────────────────────────────────────────────────────

struct ProfilesSettingsTab: View {
    @EnvironmentObject var appState: AppState

    /// Profil en cours de renommage (nil = aucun)
    @State private var renamingID:    UUID?   = nil
    @State private var renameBuffer:  String  = ""

    /// Alert de suppression
    @State private var deleteTarget:  GIFProfile? = nil
    @State private var showDeleteAlert = false

    /// Nom de l'écran sur lequel ce profil est assigné (n'importe quel créneau), le cas échéant.
    private func assignedScreenName(for profile: GIFProfile) -> String? {
        for screen in NSScreen.screens
            where (appState.assignments[String(screen.displayID)] ?? [])
                .contains(where: { $0.profileID == profile.id }) {
            return screen.localizedName
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {

            // ── Barre d'outils ────────────────────────────────────────
            HStack(spacing: 8) {
                Button {
                    appState.createEmptyProfile(name: "New Profile")
                } label: {
                    Label("New empty profile", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button {
                    appState.requestProfileImport(fileURL: nil)
                } label: {
                    Label("Import…", systemImage: "square.and.arrow.down")
                }
                .controlSize(.small)
                .help("Import a profile from a preset or a shared file")

                Spacer()
            }
            .padding(.bottom, 10)

            // ── Liste des profils ─────────────────────────────────────
            if appState.profiles.isEmpty {
                Spacer()
                HStack { Spacer()
                    VStack(spacing: 6) {
                        Image(systemName: "person.2").font(.system(size: 32)).foregroundStyle(.tertiary)
                        Text("No profiles").foregroundStyle(.secondary).font(.callout)
                    }
                    Spacer() }
                Spacer()
            } else {
                // ── Assignation écran → profil ────────────────────────
                ScreensSection().environmentObject(appState)
                Divider().padding(.vertical, 8)

                List(appState.profiles) { profile in
                    ProfileRow(
                        profile:            profile,
                        isEditing:          profile.id == (appState.editingProfileID ?? appState.profiles.first?.id),
                        assignedScreenName: assignedScreenName(for: profile),
                        renamingID:         $renamingID,
                        renameBuffer:       $renameBuffer,
                        onEdit:       { appState.setEditingProfile(profile.id) },
                        onDuplicate:  { appState.duplicateProfile(profile.id) },
                        onDelete: {
                            deleteTarget  = profile
                            showDeleteAlert = true
                        },
                        onRenameCommit: {
                            appState.renameProfile(profile.id, name: renameBuffer)
                            renamingID = nil
                        }
                    )
                    .environmentObject(appState)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }
        }
        .padding()
        // Alert suppression
        .alert("Delete profile?", isPresented: $showDeleteAlert, presenting: deleteTarget) { target in
            Button("Delete", role: .destructive) { appState.deleteProfile(target.id) }
            Button("Cancel", role: .cancel) {}
        } message: { target in
            Text("\(target.name) and all its GIFs will be permanently removed.")
        }
    }
}

// MARK: – Ligne profil

private struct ProfileRow: View {
    @EnvironmentObject var appState: AppState
    let profile:            GIFProfile
    let isEditing:          Bool
    let assignedScreenName: String?
    @Binding var renamingID:    UUID?
    @Binding var renameBuffer:  String
    let onEdit:          () -> Void
    let onDuplicate:     () -> Void
    let onDelete:        () -> Void
    let onRenameCommit:  () -> Void

    private var isRenaming: Bool { renamingID == profile.id }
    private var canDelete:  Bool { appState.profiles.count > 1 && !profile.isPreset }
    private var isMultiScreen: Bool { NSScreen.screens.count > 1 }
    private var isPrincipal: Bool { appState.principalProfileID == profile.id }

    @State private var showAppearance = false

    /// Apparence courante du profil (source de vérité = AppState), jamais nil pour l'édition.
    private var liveAppearance: ProfileAppearance {
        appState.profiles.first(where: { $0.id == profile.id })?.appearance ?? ProfileAppearance()
    }
    private func updateAppearance(_ mutate: (inout ProfileAppearance) -> Void) {
        var a = liveAppearance
        mutate(&a)
        appState.setAppearance(a, forProfile: profile.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 10) {

                // ── Indicateur d'assignation à un écran (pastille d'état, pas un bouton) ──
                Image(systemName: assignedScreenName != nil ? "circle.fill" : "circle")
                    .font(.system(size: 9))
                    .foregroundStyle(assignedScreenName != nil ? Color.green : Color.secondary.opacity(0.4))
                    .frame(width: 18)
                    .help(assignedScreenName.map { "Shown on \($0)" } ?? "Not assigned to a screen")

                if isRenaming {
                    TextField("Profile name", text: $renameBuffer)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: .infinity)
                        .onSubmit  { onRenameCommit() }
                        .onExitCommand { renamingID = nil }
                    Button("Save")   { onRenameCommit() }.buttonStyle(.borderedProminent).controlSize(.small)
                    Button("Cancel") { renamingID = nil }.controlSize(.small)
                } else {
                    // ── Nom + badges ──
                    HStack(spacing: 6) {
                        Text(profile.name)
                            .fontWeight(isEditing ? .semibold : .regular)
                            .lineLimit(1).truncationMode(.middle)
                        if isEditing { badge("Editing", color: .accentColor) }
                        if profile.isPreset { badge("Preset", color: .secondary) }
                        if !liveAppearance.isEmpty { badge("Themed", color: .secondary) }
                        // En multi-écran, rappeler sur quel écran le profil est affiché.
                        if isMultiScreen, let s = assignedScreenName {
                            badge("On \(s)", color: .accentColor)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    // ── Actions rapides (icônes) + menu de débordement ──
                    if !profile.isPreset {
                        Button { renameBuffer = profile.name; renamingID = profile.id } label: {
                            Image(systemName: "pencil")
                        }.buttonStyle(.borderless).help("Rename")
                    }
                    Button { onDuplicate() } label: { Image(systemName: "doc.on.doc") }
                        .buttonStyle(.borderless).help("Duplicate")
                    Button { shareProfile() } label: { Image(systemName: "square.and.arrow.up") }
                        .buttonStyle(.borderless).help("Share this profile (e.g. by email)")

                    Menu {
                        Button(profile.background == nil ? "Set background…" : "Change background…") {
                            chooseBackground()
                        }
                        if profile.background != nil {
                            Button("Remove background") { appState.setBackground(nil, forProfile: profile.id) }
                        }
                        Button { showAppearance = true } label: {
                            Label("Appearance…", systemImage: "paintpalette")
                        }

                        // Le choix manuel du « principal » n'a de sens qu'en multi-écran ;
                        // en mono-écran, le profil affiché pilote le thème automatiquement.
                        if isMultiScreen {
                            Divider()
                            Button(isPrincipal ? "Stop driving system appearance" : "Drive system appearance") {
                                appState.setPrincipalProfile(isPrincipal ? nil : profile.id)
                            }
                        }

                        Divider()

                        Button("Delete", role: .destructive) { onDelete() }
                            .disabled(!canDelete)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("More actions")
                    .popover(isPresented: $showAppearance, arrowEdge: .bottom) { appearanceEditor }
                }
            }

            // ── Résumé : compteurs + fond d'écran ──
            if !isRenaming {
                HStack(spacing: 5) {
                    Text("\(profile.gifs.count) GIF\(profile.gifs.count == 1 ? "" : "s")  ·  \(profile.groups.count) group\(profile.groups.count == 1 ? "" : "s")")
                        .font(.caption).foregroundStyle(.secondary)
                    if let bg = profile.background {
                        Text("·").font(.caption).foregroundStyle(.tertiary)
                        Image(systemName: "photo").font(.caption2).foregroundStyle(.tertiary)
                        Text(URL(fileURLWithPath: bg).lastPathComponent)
                            .font(.caption).foregroundStyle(.tertiary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                }
                .padding(.leading, 28)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { onEdit() }
        .help("Double-click to edit this profile's GIFs and groups")
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text).font(.caption2)
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }

    // MARK: – Éditeur d'apparence (popover)

    // Mapping AppleAccentColor : Blue=4 et Graphite=-1 confirmés au test live A5 ;
    // les autres suivent le mapping standard macOS (cohérent avec ces deux points).
    private static let accentChoices: [(label: String, value: Int?)] = [
        ("System",   nil),
        ("Graphite", -1),
        ("Red",       0), ("Orange", 1), ("Yellow", 2), ("Green", 3),
        ("Blue",      4), ("Purple", 5), ("Pink",   6),
    ]
    // AppleIconAppearanceTheme (macOS 26) : on expose les variantes « automatiques »
    // (macOS choisit clair/sombre tout seul), jamais la variante figée -Dark.
    // Valeurs confirmées par lecture `defaults read NSGlobalDomain AppleIconAppearanceTheme` :
    // « Tinted » = "TintedAutomatic", « Transparent » = "ClearAutomatic" (thème « Clear »).
    private static let iconThemeChoices: [(label: String, value: String?)] = [
        ("System (unchanged)", nil),
        ("Tinted",             "TintedAutomatic"),
        ("Transparent",        "ClearAutomatic"),
    ]

    @ViewBuilder private var appearanceEditor: some View {
        let a = liveAppearance
        Form {
            Picker("Light / Dark", selection: Binding(
                get: { a.interfaceStyle },
                set: { v in updateAppearance { $0.interfaceStyle = v } })) {
                Text("System").tag(ProfileAppearance.InterfaceStyle?.none)
                Text("Light").tag(Optional(ProfileAppearance.InterfaceStyle.light))
                Text("Dark").tag(Optional(ProfileAppearance.InterfaceStyle.dark))
            }

            Picker("Accent", selection: Binding(
                get: { a.accentColor },
                set: { v in updateAppearance { $0.accentColor = v } })) {
                ForEach(Self.accentChoices, id: \.label) { c in
                    Text(c.label).tag(c.value)
                }
            }

            if #available(macOS 26.0, *) {
                Picker("Icon style", selection: Binding(
                    get: { a.iconAppearanceTheme },
                    set: { v in updateAppearance { $0.iconAppearanceTheme = v } })) {
                    ForEach(Self.iconThemeChoices, id: \.label) { c in
                        Text(c.label).tag(c.value)
                    }
                }
            } else {
                LabeledContent("Icon style", value: "Requires macOS 26")
                    .foregroundStyle(.secondary)
            }

            if !a.isEmpty {
                Button("Clear appearance", role: .destructive) {
                    appState.setAppearance(nil, forProfile: profile.id)
                }
            }

            Text("Appearance changes take effect after you restart or log back in — macOS does not let an app apply them live.")
                .font(.caption2).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding()
        .frame(width: 280)
    }

    private func chooseBackground() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories    = false
        panel.allowedContentTypes     = [.jpeg, .png, .heic, .tiff, .bmp]
        panel.begin { [appState, profile] response in
            guard response == .OK, let url = panel.url else { return }
            appState.setBackground(url.path, forProfile: profile.id)
        }
    }

    /// Exporte le profil en paquet partageable et présente la feuille de partage (Mail, etc.).
    private func shareProfile() {
        guard let url = appState.exportProfile(profile.id) else {
            NSSound.beep(); return
        }
        let picker = NSSharingServicePicker(items: [url])
        if let view = NSApp.keyWindow?.contentView {
            picker.show(relativeTo: .zero, of: view, preferredEdge: .minY)
        }
    }
}

// MARK: – Section Screens (assignation écran → profil)

private struct ScreensSection: View {
    @EnvironmentObject var appState: AppState

    /// Écrans pour lesquels l'utilisateur a ouvert l'éditeur de planification (opt-in).
    @State private var advancedScreens: Set<String> = []

    private var isSingleScreen: Bool { NSScreen.screens.count <= 1 }

    /// Profils non encore assignés à un écran (invariant : un profil = un seul créneau).
    private var unassignedProfiles: [GIFProfile] {
        let assigned = Set(appState.assignments.values.flatMap { $0.map(\.profileID) })
        return appState.profiles.filter { !assigned.contains($0.id) }
    }

    /// Un écran est en mode « planifié » s'il a plusieurs créneaux ou un créneau horaire,
    /// ou si l'utilisateur a explicitement ouvert l'éditeur. Sinon : choix simple par menu.
    private func isScheduled(_ key: String) -> Bool {
        let list = appState.assignments[key] ?? []
        return advancedScreens.contains(key) || list.count > 1 || list.contains { $0.isScheduled }
    }

    /// Sélection « un profil toute la journée » pour le menu déroulant simple.
    private func singleBinding(_ key: String) -> Binding<UUID?> {
        Binding(
            get: {
                let list = appState.assignments[key] ?? []
                if list.count == 1, !list[0].isScheduled { return list[0].profileID }
                return nil
            },
            set: { appState.setScreenSingleProfile($0, display: key) }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Screens", systemImage: "display")
                .font(.caption).foregroundStyle(.secondary).textCase(.uppercase)

            ForEach(NSScreen.screens, id: \.displayID) { screen in
                let key = String(screen.displayID)
                let scheduled = isScheduled(key)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Image(systemName: "display").foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(screen.localizedName).font(.callout)
                            if isSingleScreen {
                                Text("The profile shown here also drives the system appearance.")
                                    .font(.caption2).foregroundStyle(.tertiary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        // Cas courant : un simple menu déroulant pour choisir le profil.
                        if !scheduled {
                            Picker("", selection: singleBinding(key)) {
                                Text("None").tag(UUID?.none)
                                ForEach(appState.profiles) { p in
                                    Text(p.name).tag(Optional(p.id))
                                }
                            }
                            .labelsHidden().frame(width: 180)
                        }

                        Button(scheduled ? "Use one profile" : "Schedule…") {
                            if scheduled {
                                // Repli sur le profil actuellement actif, toute la journée.
                                appState.setScreenSingleProfile(
                                    appState.activeProfileID(forScreen: key), display: key)
                                advancedScreens.remove(key)
                            } else {
                                advancedScreens.insert(key)
                            }
                        }
                        .controlSize(.small)
                        .help(scheduled ? "Switch back to a single profile shown all day"
                                        : "Show different profiles at different times of day")
                    }

                    if scheduled { scheduledEditor(key: key).padding(.leading, 24) }
                }
                .padding(.vertical, 3)
            }
        }
    }

    @ViewBuilder private func scheduledEditor(key: String) -> some View {
        let list = appState.assignments[key] ?? []
        VStack(alignment: .leading, spacing: 4) {
            Text("Give each profile a time range (no overlaps). Outside any range the screen is left untouched.")
                .font(.caption2).foregroundStyle(.tertiary)

            if list.isEmpty {
                Text("No profiles scheduled.").font(.caption).foregroundStyle(.tertiary)
            } else {
                ForEach(list, id: \.profileID) { a in
                    ScreenAssignmentRow(screenKey: key, assignment: a)
                        .environmentObject(appState)
                }
            }

            Menu("Add profile…") {
                if unassignedProfiles.isEmpty {
                    Text("All profiles are assigned")
                } else {
                    ForEach(unassignedProfiles) { p in
                        Button(p.name) { appState.addProfileToScreen(p.id, display: key) }
                    }
                }
            }
            .controlSize(.small).fixedSize()
            .disabled(list.contains(where: { !$0.isScheduled }) || unassignedProfiles.isEmpty)
        }
    }
}

// MARK: – Ligne d'un créneau écran→profil (toute la journée ↔ planifié)

private struct ScreenAssignmentRow: View {
    @EnvironmentObject var appState: AppState
    let screenKey: String
    let assignment: TimedAssignment

    @State private var startDate: Date = Calendar.current.date(bySettingHour: 9,  minute: 0, second: 0, of: Date()) ?? Date()
    @State private var endDate:   Date = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: Date()) ?? Date()

    private var profileName: String {
        appState.profiles.first(where: { $0.id == assignment.profileID })?.name ?? "—"
    }
    private var isActive: Bool {
        appState.activeProfileID(forScreen: screenKey) == assignment.profileID
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Circle().fill(isActive ? Color.green : Color.secondary.opacity(0.35))
                    .frame(width: 7, height: 7)
                    .help(isActive ? "Showing now" : "Not showing now")

                Text(profileName).font(.callout)
                    .lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Picker("", selection: scheduledBinding) {
                    Text("All day").tag(false)
                    Text("Scheduled").tag(true)
                }
                .labelsHidden().pickerStyle(.segmented).controlSize(.small).fixedSize()

                Button(role: .destructive) {
                    appState.unassignProfile(assignment.profileID)
                } label: {
                    Image(systemName: "minus.circle").foregroundStyle(.red)
                }.buttonStyle(.borderless).controlSize(.small).help("Remove from screen")
            }

            if assignment.isScheduled {
                HStack(spacing: 8) {
                    Text("From").font(.caption2).foregroundStyle(.secondary)
                    DatePicker("", selection: $startDate, displayedComponents: .hourAndMinute)
                        .labelsHidden().controlSize(.small)
                        .onChange(of: startDate) { _, _ in commitRange() }
                    Text("to").font(.caption2).foregroundStyle(.secondary)
                    DatePicker("", selection: $endDate, displayedComponents: .hourAndMinute)
                        .labelsHidden().controlSize(.small)
                        .onChange(of: endDate) { _, _ in commitRange() }
                    Spacer()
                }
                .padding(.leading, 15)
            }
        }
        .onAppear(perform: loadRange)
        .onChange(of: assignment.scheduleStart) { _, _ in loadRange() }
        .onChange(of: assignment.scheduleEnd)   { _, _ in loadRange() }
    }

    /// Bascule « toute la journée » ↔ « planifié ». En cas de chevauchement refusé,
    /// loadRange() resynchronise l'UI sur l'état réel.
    private var scheduledBinding: Binding<Bool> {
        Binding(
            get: { assignment.isScheduled },
            set: { on in
                if on { commitRange() }
                else  { _ = appState.setAssignmentRange(profileID: assignment.profileID,
                                                        start: nil, end: nil) }
                loadRange()
            })
    }

    private func loadRange() {
        let cal = Calendar.current
        if let s = assignment.scheduleStart, let sh = s.hour, let sm = s.minute {
            startDate = cal.date(bySettingHour: sh, minute: sm, second: 0, of: Date()) ?? startDate
        }
        if let e = assignment.scheduleEnd, let eh = e.hour, let em = e.minute {
            endDate = cal.date(bySettingHour: eh, minute: em, second: 0, of: Date()) ?? endDate
        }
    }

    private func commitRange() {
        let cal = Calendar.current
        let start = DateComponents(hour: cal.component(.hour, from: startDate),
                                   minute: cal.component(.minute, from: startDate))
        let end   = DateComponents(hour: cal.component(.hour, from: endDate),
                                   minute: cal.component(.minute, from: endDate))
        if !appState.setAssignmentRange(profileID: assignment.profileID, start: start, end: end) {
            loadRange()   // chevauchement refusé → revert
        }
    }
}

// MARK: ─────────────────────────────────────────────────────────────
// MARK: – P4 : Sheet de sélection des presets
// MARK: ─────────────────────────────────────────────────────────────

/// Entrée dans Resources/Presets/index.json
struct PresetIndexEntry: Codable, Identifiable {
    let id:   String   // nom du dossier, ex. "lofi-desk"
    let name: String   // ex. "Lofi Desk"
}

/// Fenêtre d'import unifiée : onglet « From preset » + onglet « From file » (profil
/// partagé), avec un sélecteur d'écran de référence commun pour la normalisation.
private struct ImportSheet: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss

    enum Tab: Hashable { case preset, file }

    @State private var tab: Tab
    @State private var targetDisplay: CGDirectDisplayID? = nil

    // Onglet preset
    @State private var entries:  [PresetIndexEntry] = []
    @State private var selected: Set<String>        = []

    // Onglet fichier
    @State private var fileURL: URL?

    init(initialFileURL: URL?) {
        _fileURL = State(initialValue: initialFileURL)
        _tab     = State(initialValue: initialFileURL == nil ? .preset : .file)
    }

    private var resolvedTargetScreen: NSScreen? {
        if let did = targetDisplay, let s = nsScreen(for: did) { return s }
        return NSScreen.main
    }
    private var referenceSize: CGSize? {
        guard let did = targetDisplay, let s = nsScreen(for: did) else { return nil }
        return s.frame.size
    }
    private var targetScreenName: String? { resolvedTargetScreen?.localizedName }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Import a profile").font(.title2.bold()).padding(.top, 4)

            // ── Écran de référence (partagé par les deux onglets) ──
            HStack(spacing: 10) {
                Image(systemName: "display").foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Normalize for screen").font(.callout)
                    Text("GIF positions & sizes are scaled to this screen's resolution.")
                        .font(.caption2).foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Picker("", selection: $targetDisplay) {
                    Text("Main screen").tag(CGDirectDisplayID?.none)
                    Divider()
                    ForEach(NSScreen.screens, id: \.displayID) { screen in
                        let f = screen.frame.size
                        Text("\(screen.localizedName) — \(Int(f.width))×\(Int(f.height))")
                            .tag(Optional(screen.displayID))
                    }
                }
                .frame(width: 220)
            }

            TabView(selection: $tab) {
                presetTab.tag(Tab.preset).tabItem { Label("From preset", systemImage: "sparkles") }
                fileTab.tag(Tab.file).tabItem { Label("From file", systemImage: "doc") }
            }
            .frame(minHeight: 190)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Import") { performImport() }
                    .buttonStyle(.borderedProminent)
                    .disabled(importDisabled)
            }
        }
        .padding(24)
        .frame(width: 480, height: 440)
        .onAppear { entries = loadPresetIndex() }
    }

    // ── Onglet preset ──
    private var presetTab: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Select one or more presets. Each is copied as a new editable profile.")
                .font(.caption).foregroundStyle(.secondary)
            if entries.isEmpty {
                emptyState("No presets bundled in this build.")
            } else {
                List(entries, selection: $selected) { entry in
                    HStack {
                        Image(systemName: "sparkles").foregroundStyle(Color.accentColor)
                        Text(entry.name)
                        Spacer()
                        if selected.contains(entry.id) {
                            Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if selected.contains(entry.id) { selected.remove(entry.id) }
                        else                           { selected.insert(entry.id) }
                    }
                    .padding(.vertical, 2)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
            }
        }
        .padding(.top, 4)
    }

    // ── Onglet fichier ──
    private var fileTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Import a shared profile (.desktopgifprofile), e.g. received by email.")
                .font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Image(systemName: "doc").foregroundStyle(.secondary)
                Text(fileURL?.lastPathComponent ?? "No file selected")
                    .font(.callout).foregroundStyle(fileURL == nil ? .secondary : .primary)
                    .lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Choose file…") { chooseFile() }.controlSize(.small)
            }
            Spacer()
        }
        .padding(.top, 4)
    }

    private func emptyState(_ msg: String) -> some View {
        HStack { Spacer()
            VStack(spacing: 8) {
                Image(systemName: "tray").font(.system(size: 28)).foregroundStyle(.tertiary)
                Text(msg).foregroundStyle(.secondary)
            }
            Spacer()
        }.padding(.vertical, 24)
    }

    private var importDisabled: Bool {
        switch tab {
        case .preset: return selected.isEmpty
        case .file:   return fileURL == nil
        }
    }

    private func performImport() {
        switch tab {
        case .preset:
            let refSize = referenceSize
            let screenName = targetScreenName
            for entry in entries where selected.contains(entry.id) {
                let name = AppState.decoratedName(base: entry.name, screen: screenName)
                appState.importPreset(folderName: entry.id, presetName: name, referenceSize: refSize)
            }
        case .file:
            if let url = fileURL {
                appState.importProfilePackage(at: url, referenceSize: referenceSize,
                                              screenName: targetScreenName)
            }
        }
        dismiss()
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories    = false
        if let type = UTType(filenameExtension: "desktopgifprofile") { panel.allowedContentTypes = [type] }
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            fileURL = url
        }
    }

    /// Lit l'index.json des presets depuis le bundle (folder reference ou layout aplati).
    private func loadPresetIndex() -> [PresetIndexEntry] {
        guard let url  = PersistenceManager.bundlePresetIndexURL(),
              let data = try? Data(contentsOf: url)
        else { return [] }
        do {
            return try JSONDecoder().decode([PresetIndexEntry].self, from: data)
        } catch {
            print("SettingsView: index.json non décodable — \(error)")
            return []
        }
    }
}

// MARK: ─────────────────────────────────────────────────────────────
// MARK: – Onglet General (+ P5 : option restore wallpaper)
// MARK: ─────────────────────────────────────────────────────────────

private struct GeneralSettingsTab: View {
    @EnvironmentObject var appState: AppState
    @State private var launchAtLogin: Bool = {
        if #available(macOS 13, *) { return SMAppService.mainApp.status == .enabled }
        return false
    }()
    @AppStorage("autoRenameDuplicates")    private var autoRenameDuplicates:    Bool = true
    @AppStorage("restoreWallpaperOnQuit")  private var restoreWallpaperOnQuit:  Bool = true

    var body: some View {
        Form {
            Section("Startup") {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, newValue in
                        if #available(macOS 13, *) {
                            try? newValue ? SMAppService.mainApp.register()
                                          : SMAppService.mainApp.unregister()
                        }
                    }
            }

            Section("GIF import") {
                Toggle("Auto-rename duplicate GIFs", isOn: $autoRenameDuplicates)
                Text("When the same file is added more than once, a suffix (- 2, - 3…) is appended to the display name.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Wallpapers") {
                Toggle("Restore wallpapers when quitting Desktop GIF",
                       isOn: $restoreWallpaperOnQuit)
                Text("When enabled, the wallpapers that were set before Desktop GIF changed them will be restored on quit.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Help") {
                Button("Show welcome guide…") { appState.presentWelcome() }
            }
        }
        .formStyle(.grouped)
        .padding()
    }
}

// MARK: – Onglet Credits (inchangé)

private struct CreditsTab: View {
    private var appVersion: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build  = Bundle.main.infoDictionary?["CFBundleVersion"]           as? String ?? "?"
        return "\(short) (\(build))"
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .center, spacing: 24) {
                VStack(spacing: 6) {
                    Image(systemName: "paintbrush.fill").font(.system(size: 48)).foregroundStyle(.tint)
                    Text("Desktop GIF").font(.title2.bold())
                    Text("Version \(appVersion)").font(.caption).foregroundStyle(.secondary)
                    Text("Made by Gigi ★").font(.callout).foregroundStyle(.secondary)
                    Link("View source on GitHub",
                         destination: URL(string: "https://github.com/robespierreprime/DesktopGIF")!)
                        .font(.callout)
                }
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("Open Source").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                    Text("No third-party dependencies.").font(.callout).foregroundStyle(.secondary)
                    Text("Built with SwiftUI, AppKit, ImageIO, and CoreGraphics.")
                        .font(.caption).foregroundStyle(.tertiary).multilineTextAlignment(.leading)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("Preset Artwork").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                    Text("Pokémon preset GIFs by @PixelDex.").font(.callout).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("License").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                    Text("GPL v2.0 License").font(.callout.bold())
                    Text("Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the \"Software\"), to deal in the Software without restriction.")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(24)
        }
    }
}
