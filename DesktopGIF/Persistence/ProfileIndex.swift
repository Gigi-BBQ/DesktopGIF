// Persistence/ProfileIndex.swift — refactor écran→profil + planification temporelle

import Foundation

/// Association temporelle d'un profil à un écran. Plage horaire optionnelle :
/// plage complète ⇒ « planifié », plage absente ⇒ « toute la journée ».
struct TimedAssignment: Codable, Equatable {
    var profileID: UUID
    var scheduleStart: DateComponents?
    var scheduleEnd:   DateComponents?

    /// true si une plage horaire complète est définie.
    var isScheduled: Bool { scheduleStart != nil && scheduleEnd != nil }
}

struct ProfileIndex: Codable {
    var profileIDs: [UUID]              // ordre d'affichage dans l'UI

    // Association écran → liste de profils dans le temps. Clé = String(CGDirectDisplayID).
    // Invariant : un même profileID apparaît au plus une fois (un profil = un seul
    // créneau, sur un seul écran). Les plages d'un même écran ne se chevauchent pas.
    var assignments: [String: [TimedAssignment]]

    // Profil ciblé par les onglets Settings (pointeur d'édition, n'affecte pas le rendu).
    var editingProfileID: UUID?

    // Profil « principal » : celui dont l'apparence système (ProfileAppearance) pilote
    // les réglages globaux de macOS. L'apparence étant globale (pas par écran), un seul
    // profil la porte. nil = aucun profil ne pilote l'apparence (réglages système intacts).
    var principalProfileID: UUID?

    init(profileIDs: [UUID],
         assignments: [String: [TimedAssignment]] = [:],
         editingProfileID: UUID? = nil,
         principalProfileID: UUID? = nil) {
        self.profileIDs         = profileIDs
        self.assignments        = assignments
        self.editingProfileID   = editingProfileID
        self.principalProfileID = principalProfileID
    }

    // MARK: – Codable
    //  - migre l'ancien `activeProfileID` → `editingProfileID`
    //  - migre l'ancien `assignments: [String: UUID]` → liste « toute la journée »
    //  - `principalProfileID` additif (decodeIfPresent ⇒ nil pour les anciens index)

    enum CodingKeys: String, CodingKey {
        case profileIDs, assignments, editingProfileID, principalProfileID
        case activeProfileID   // legacy
    }

    init(from decoder: Decoder) throws {
        let c            = try decoder.container(keyedBy: CodingKeys.self)
        profileIDs       = try c.decode([UUID].self, forKey: .profileIDs)
        editingProfileID = try c.decodeIfPresent(UUID.self, forKey: .editingProfileID)
                        ?? c.decodeIfPresent(UUID.self, forKey: .activeProfileID)
        principalProfileID = try c.decodeIfPresent(UUID.self, forKey: .principalProfileID)

        if let timed = try? c.decode([String: [TimedAssignment]].self, forKey: .assignments) {
            assignments = timed
        } else if let legacy = try? c.decode([String: UUID].self, forKey: .assignments) {
            // Ancien format : un seul profil par écran → entrée « toute la journée ».
            assignments = legacy.mapValues { [TimedAssignment(profileID: $0)] }
        } else {
            assignments = [:]
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(profileIDs,                 forKey: .profileIDs)
        try c.encode(assignments,                forKey: .assignments)
        try c.encodeIfPresent(editingProfileID,  forKey: .editingProfileID)
        try c.encodeIfPresent(principalProfileID, forKey: .principalProfileID)
    }
}
