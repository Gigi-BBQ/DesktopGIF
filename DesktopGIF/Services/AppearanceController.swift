// Services/AppearanceController.swift

import Foundation

/// Écrit l'apparence système GLOBALE de macOS (v5 — theming système minimal).
///
/// Pilote les clés `NSGlobalDomain` :
///   - `AppleInterfaceStyle`        (clair / sombre)
///   - `AppleAccentColor` + `AppleAquaColorVariant`  (accent, presets + variante compagnon)
///   - `AppleHighlightColor`        (surlignage, libre)
///   - `AppleIconAppearanceTheme`   (« Style des icônes » macOS 26+, gardé derrière #available)
///
/// IMPORTANT (constat du test live A5) : aucune API publique ne permet à une app tierce
/// d'appliquer ces changements EN DIRECT — macOS ne les prend en compte qu'au **prochain
/// login / redémarrage**. On se contente donc d'ÉCRIRE les valeurs dans le domaine global
/// (pas d'AppleScript, pas de notification distribuée, pas de permission Automation).
/// L'UI prévient l'utilisateur que l'effet est différé.
///
/// Accès au domaine global via CFPreferences + `kCFPreferencesAnyApplication` : écrire dans
/// `UserDefaults.standard` toucherait le domaine de l'app (`Gigi.DesktopGif`), pas le global.
///
/// L'apparence macOS est globale (pas par écran) : c'est le « profil principal »
/// (`ProfileIndex.principalProfileID`) qui décide quelle `ProfileAppearance` est écrite.
/// Tout champ `nil` d'une `ProfileAppearance` est ignoré (le réglage système est laissé tel quel).
enum AppearanceController {

    private static let globalDomain = kCFPreferencesAnyApplication

    /// Écrit une `ProfileAppearance` dans le domaine global. Effet au prochain login.
    /// Chaque champ `nil` est ignoré.
    static func apply(_ appearance: ProfileAppearance) {
        switch appearance.interfaceStyle {
        case .dark?:  setGlobal("AppleInterfaceStyle", "Dark" as CFString)
        case .light?: setGlobal("AppleInterfaceStyle", nil)   // clair = absence de la clé
        case nil:     break
        }

        if let accent = appearance.accentColor {
            setGlobal("AppleAccentColor", accent as CFNumber)
            // Clé compagnon obligatoire (constat A5) : sans `AppleAquaColorVariant`, l'accent
            // n'est pas pris en compte. Accent coloré (>= 0) ⇒ variante 1 ; graphite (< 0) ⇒ 6.
            setGlobal("AppleAquaColorVariant", (accent < 0 ? 6 : 1) as CFNumber)
        }

        if let highlight = appearance.highlightColor {
            setGlobal("AppleHighlightColor", highlight as CFString)
        }

        if #available(macOS 26.0, *), let icon = appearance.iconAppearanceTheme {
            setGlobal("AppleIconAppearanceTheme", icon as CFString)
        }

        CFPreferencesAppSynchronize(globalDomain)
    }

    /// Écrit (ou supprime si `value == nil`) une clé du domaine global.
    private static func setGlobal(_ key: String, _ value: CFPropertyList?) {
        CFPreferencesSetAppValue(key as CFString, value, globalDomain)
    }
}
