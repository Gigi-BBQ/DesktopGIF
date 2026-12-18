// Models/ProfileAppearance.swift

import Foundation

/// Apparence système portée par un profil (v4 — theming système minimal).
///
/// Tous les champs sont **optionnels** : `nil` = « ne pas toucher ce réglage ».
/// Un profil dont l'apparence est `nil` (ou dont tous les champs le sont)
/// n'altère AUCUN réglage système — invariant critique pour la migration des
/// profils existants (cf. `GIFProfile`, schéma v5).
///
/// Les valeurs reflètent directement les clés `NSGlobalDomain` pilotées par
/// `AppearanceController`. L'apparence macOS étant GLOBALE (pas par écran), c'est
/// le « profil principal » désigné dans `ProfileIndex.principalProfileID` qui
/// décide quelle apparence est appliquée au système.
struct ProfileAppearance: Codable, Equatable {

    /// `AppleInterfaceStyle` : présence de la clé = sombre, absence = clair.
    enum InterfaceStyle: String, Codable {
        case light, dark
    }

    /// Clair / sombre. `nil` = ne pas toucher `AppleInterfaceStyle`.
    var interfaceStyle: InterfaceStyle?

    /// `AppleAccentColor` : entier presets uniquement (-1 = multicolore/défaut,
    /// 0…7 = couleurs Apple). Pas de couleur libre. `nil` = ne pas toucher.
    var accentColor: Int?

    /// `AppleHighlightColor` : chaîne `"r g b Nom"` (composantes 0…1). Couleur
    /// libre. `nil` = ne pas toucher.
    var highlightColor: String?

    /// `AppleIconAppearanceTheme` : « Style des icônes » de macOS 26 (Tahoe).
    /// Ex. `Default`, `Dark`, `TintedDark`, … (énumération exacte à confirmer en
    /// A5). Réglage **macOS 26+ uniquement** — ignoré/masqué sur versions
    /// antérieures. `nil` = ne pas toucher.
    var iconAppearanceTheme: String?

    /// Aucun réglage défini ⇒ no-op total côté système.
    var isEmpty: Bool {
        interfaceStyle == nil
            && accentColor == nil
            && highlightColor == nil
            && iconAppearanceTheme == nil
    }
}
