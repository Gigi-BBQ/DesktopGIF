// Models/GIFItem.swift

import Foundation
import CoreGraphics

struct GIFItem: Identifiable, Codable {
    let id: UUID
    var filePath: String        // chemin absolu local
    // Refactor écran→profil : positionX/Y sont des points RELATIFS à l'origine
    // (bas-gauche) de l'écran assigné au profil propriétaire, et non plus des
    // coordonnées globales absolues.
    var positionX: Double
    var positionY: Double
    var width: Double
    var height: Double
    var isLocked: Bool
    var isVisible: Bool

    // MARK: – Ancrage écran (DÉPRÉCIÉ depuis le refactor écran→profil)
    // Conservés pour la compatibilité Codable et la migration ; plus utilisés par
    // la logique (le profil porte désormais l'association à l'écran).
    var screenID: UInt32
    var screenRelativeX: Double
    var screenRelativeY: Double

    // MARK: – Vitesse de lecture
    // Multiplicateur de vitesse. 1.0 = vitesse normale.
    // Plage recommandée [0.25, 4.0].
    var playbackSpeed: Double

    // MARK: – Nom d'affichage
    // nil = utiliser lastPathComponent du filePath.
    // Suffixé automatiquement si doublon à l'import.
    var displayName: String?

    // MARK: – Transformations (rotation multiples de 90° + symétrie)
    // Appliquées au rendu (« bakées » dans les frames décodées). La géométrie de la
    // fenêtre/drag/resize n'en dépend pas.
    var rotationQuarters: Int   // nombre de quarts de tour horaires (0…3)
    var mirrorH: Bool           // symétrie horizontale
    var mirrorV: Bool           // symétrie verticale

    // MARK: – Init

    init(filePath: String,
         position: CGPoint = .init(x: 100, y: 100),
         size: CGSize = .init(width: 200, height: 200)) {
        self.id              = UUID()
        self.filePath        = filePath
        self.positionX       = position.x
        self.positionY       = position.y
        self.width           = size.width
        self.height          = size.height
        self.isLocked        = false
        self.isVisible       = true
        self.screenID        = 0
        self.screenRelativeX = 0
        self.screenRelativeY = 0
        self.playbackSpeed   = 1.0
        self.displayName     = nil
        self.rotationQuarters = 0
        self.mirrorH          = false
        self.mirrorV          = false
    }

    /// Copie profonde avec un nouvel identifiant (pour dupliquer un profil sans
    /// partager d'id de GIF entre profils — l'unicité id→profil doit être préservée).
    init(copying o: GIFItem, newID: UUID = UUID()) {
        self.id              = newID
        self.filePath        = o.filePath
        self.positionX       = o.positionX
        self.positionY       = o.positionY
        self.width           = o.width
        self.height          = o.height
        self.isLocked        = o.isLocked
        self.isVisible       = o.isVisible
        self.screenID        = o.screenID
        self.screenRelativeX = o.screenRelativeX
        self.screenRelativeY = o.screenRelativeY
        self.playbackSpeed   = o.playbackSpeed
        self.displayName     = o.displayName
        self.rotationQuarters = o.rotationQuarters
        self.mirrorH          = o.mirrorH
        self.mirrorV          = o.mirrorV
    }

    // MARK: – Computed helpers

    var frame: CGRect {
        CGRect(x: positionX, y: positionY, width: width, height: height)
    }

    var fileURL: URL {
        URL(fileURLWithPath: filePath)
    }

    /// Nom affiché dans l'UI. Utilise displayName si défini, sinon le lastPathComponent.
    var label: String {
        displayName ?? fileURL.lastPathComponent
    }

    // MARK: – Codable

    enum CodingKeys: String, CodingKey {
        case id, filePath, positionX, positionY
        case width, height, isLocked, isVisible
        case screenID, screenRelativeX, screenRelativeY
        case playbackSpeed, displayName
        case rotationQuarters, mirrorH, mirrorV
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id        = try c.decode(UUID.self,   forKey: .id)
        filePath  = try c.decode(String.self, forKey: .filePath)
        positionX = try c.decode(Double.self, forKey: .positionX)
        positionY = try c.decode(Double.self, forKey: .positionY)
        width     = try c.decode(Double.self, forKey: .width)
        height    = try c.decode(Double.self, forKey: .height)
        isLocked  = try c.decode(Bool.self,   forKey: .isLocked)
        isVisible = try c.decode(Bool.self,   forKey: .isVisible)
        screenID        = try c.decodeIfPresent(UInt32.self,  forKey: .screenID)        ?? 0
        screenRelativeX = try c.decodeIfPresent(Double.self,  forKey: .screenRelativeX) ?? 0
        screenRelativeY = try c.decodeIfPresent(Double.self,  forKey: .screenRelativeY) ?? 0
        playbackSpeed   = try c.decodeIfPresent(Double.self,  forKey: .playbackSpeed)   ?? 1.0
        displayName     = try c.decodeIfPresent(String.self,  forKey: .displayName)
        rotationQuarters = ((try c.decodeIfPresent(Int.self, forKey: .rotationQuarters) ?? 0) % 4 + 4) % 4
        mirrorH          = try c.decodeIfPresent(Bool.self, forKey: .mirrorH) ?? false
        mirrorV          = try c.decodeIfPresent(Bool.self, forKey: .mirrorV) ?? false
    }
}
