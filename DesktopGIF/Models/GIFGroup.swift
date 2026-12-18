// Models/GIFGroup.swift

import Foundation

// MARK: – Plage horaire partagée (groupes + planification écran→profil)

/// True si `now` (heure+minute locale) tombe dans [start, end]. Gère le passage
/// minuit (start > end). True si start/end est incomplet (= pas de contrainte).
func scheduleContains(_ now: Date, start: DateComponents?, end: DateComponents?) -> Bool {
    guard let sh = start?.hour, let sm = start?.minute,
          let eh = end?.hour,   let em = end?.minute else { return true }

    let cal  = Calendar.current
    let nowC = cal.dateComponents([.hour, .minute], from: now)
    guard let nh = nowC.hour, let nm = nowC.minute else { return true }

    let n = nh * 60 + nm
    let s = sh * 60 + sm
    let e = eh * 60 + em
    return s <= e ? (n >= s && n <= e) : (n >= s || n <= e)
}

struct GIFGroup: Identifiable, Codable {
    let id: UUID
    var name: String
    var gifIDs: [UUID]

    // MARK: – Plage horaire
    // nil sur l'un ou l'autre = pas de contrainte.
    // La plage peut traverser minuit (ex. 22:00 → 02:00).
    var scheduleStart: DateComponents?
    var scheduleEnd:   DateComponents?

    // MARK: – Ancrage écran par groupe
    // nil = pas d'ancrage groupe.
    // Quand non-nil, setGroupPinnedScreen() propage screenID à tous les membres.
    var pinnedScreenID: UInt32?

    init(name: String, gifIDs: [UUID] = []) {
        self.id             = UUID()
        self.name           = name
        self.gifIDs         = gifIDs
        self.scheduleStart  = nil
        self.scheduleEnd    = nil
        self.pinnedScreenID = nil
    }

    /// Copie profonde avec nouvel id, en remappant les gifIDs membres via la table
    /// fournie (pour dupliquer un profil avec des id de GIF neufs).
    init(copying o: GIFGroup, newID: UUID = UUID(), gifIDMap: [UUID: UUID]) {
        self.id             = newID
        self.name           = o.name
        self.gifIDs         = o.gifIDs.map { gifIDMap[$0] ?? $0 }
        self.scheduleStart  = o.scheduleStart
        self.scheduleEnd    = o.scheduleEnd
        self.pinnedScreenID = o.pinnedScreenID
    }

    // MARK: – Codable (decodeIfPresent — compatible JSON existant sans ces clés)

    enum CodingKeys: String, CodingKey {
        case id, name, gifIDs
        case scheduleStart, scheduleEnd, pinnedScreenID
    }

    init(from decoder: Decoder) throws {
        let c           = try decoder.container(keyedBy: CodingKeys.self)
        id              = try c.decode(UUID.self,   forKey: .id)
        name            = try c.decode(String.self, forKey: .name)
        gifIDs          = try c.decode([UUID].self, forKey: .gifIDs)
        scheduleStart   = try c.decodeIfPresent(DateComponents.self, forKey: .scheduleStart)
        scheduleEnd     = try c.decodeIfPresent(DateComponents.self, forKey: .scheduleEnd)
        pinnedScreenID  = try c.decodeIfPresent(UInt32.self,         forKey: .pinnedScreenID)
    }

    // MARK: – Schedule helper

    /// Retourne true si l'heure courante est dans [scheduleStart, scheduleEnd].
    /// Gère le passage minuit : si start > end (en minutes), la plage englobe minuit.
    /// Retourne toujours true si scheduleStart ou scheduleEnd est nil.
    func isCurrentlyInSchedule() -> Bool {
        scheduleContains(Date(), start: scheduleStart, end: scheduleEnd)
    }
}
