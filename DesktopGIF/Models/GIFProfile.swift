// Models/GIFProfile.swift

import Foundation

struct GIFProfile: Identifiable, Codable {
    let id: UUID
    var name: String

    // GIFs et groupes appartenant à ce profil
    var gifs:   [GIFItem]
    var groups: [GIFGroup]

    // Fond d'écran unique du profil (chemin absolu local), appliqué à l'écran assigné
    // quand le profil est actif. La planification (quel profil sur quel écran et quand)
    // se fait au niveau de l'association écran→profil (voir ProfileIndex/TimedAssignment),
    // pas ici. nil = ne pas modifier le fond d'écran.
    var background: String?

    // true = preset bundlé en lecture seule (ne peut pas être supprimé ni renommé)
    var isPreset: Bool

    // Apparence système portée par ce profil (v5). nil = n'altère aucun réglage
    // système. Appliquée seulement si ce profil est désigné principal
    // (ProfileIndex.principalProfileID). Voir ProfileAppearance.
    var appearance: ProfileAppearance?

    // Version de schéma du profil. Sert de garde d'idempotence à la migration
    // (coordonnées absolues → relatives, wallpaperPaths/backgrounds → background).
    // nil ou < currentSchemaVersion ⇒ profil à migrer (voir PersistenceManager).
    var schemaVersion: Int?

    /// Version de schéma courante des profils.
    /// v3 : transformations GIF (rotationQuarters/mirrorH/mirrorV).
    /// v4 : planification déplacée au niveau écran→profil ; fond d'écran unique par profil
    ///      (un éventuel ancien `backgrounds[]` horaire est replié sur `background`).
    /// v5 : apparence système optionnelle par profil (`appearance`).
    /// Champs additifs / repli au décodage — aucune migration de données séparée requise.
    static let currentSchemaVersion = 5

    init(name: String, gifs: [GIFItem] = [], groups: [GIFGroup] = []) {
        self.id            = UUID()
        self.name          = name
        self.gifs          = gifs
        self.groups        = groups
        self.background    = nil
        self.isPreset      = false
        self.appearance    = nil
        self.schemaVersion = GIFProfile.currentSchemaVersion
    }

    // MARK: – Codable

    enum CodingKeys: String, CodingKey {
        case id, name, gifs, groups, background, isPreset, appearance, schemaVersion
        case backgrounds      // legacy court terme (fonds horaires) → replié sur background
        case wallpaperPaths   // legacy (décodage seulement, pour collapse)
    }

    /// Forme minimale d'un ancien fond horaire, pour repli sur `background`.
    private struct LegacyScheduledBackground: Decodable { var path: String }

    init(from decoder: Decoder) throws {
        let c          = try decoder.container(keyedBy: CodingKeys.self)
        id             = try c.decode(UUID.self,   forKey: .id)
        name           = try c.decode(String.self, forKey: .name)
        gifs           = try c.decodeIfPresent([GIFItem].self,  forKey: .gifs)   ?? []
        groups         = try c.decodeIfPresent([GIFGroup].self, forKey: .groups) ?? []
        isPreset       = try c.decodeIfPresent(Bool.self, forKey: .isPreset) ?? false
        appearance     = try c.decodeIfPresent(ProfileAppearance.self, forKey: .appearance)
        schemaVersion  = try c.decodeIfPresent(Int.self,  forKey: .schemaVersion)

        // Fond d'écran : champ courant, sinon repli d'un ancien `backgrounds[]` horaire
        // (premier élément), sinon collapse de l'ancien map `wallpaperPaths`.
        if let bg = try c.decodeIfPresent(String.self, forKey: .background) {
            background = bg
        } else if let legacy = try c.decodeIfPresent([LegacyScheduledBackground].self, forKey: .backgrounds),
                  let first = legacy.first {
            background = first.path
        } else if let legacy = try c.decodeIfPresent([String: String].self, forKey: .wallpaperPaths) {
            background = legacy.values.first
        } else {
            background = nil
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id,                    forKey: .id)
        try c.encode(name,                  forKey: .name)
        try c.encode(gifs,                  forKey: .gifs)
        try c.encode(groups,                forKey: .groups)
        try c.encodeIfPresent(background,   forKey: .background)
        try c.encode(isPreset,              forKey: .isPreset)
        try c.encodeIfPresent(appearance,   forKey: .appearance)
        try c.encodeIfPresent(schemaVersion, forKey: .schemaVersion)
        // backgrounds / wallpaperPaths legacy ne sont plus écrits.
    }
}
