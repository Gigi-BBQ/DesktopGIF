// DesktopWindowManager.swift

import AppKit

final class DesktopWindowManager {
    private var controllers: [UUID: GIFWindowController] = [:]

    // MARK: – Résolution de position (coords RELATIVES à l'écran → absolues)

    /// Convertit la position relative d'un GIF en origine absolue sur `displayID`.
    /// L'offset relatif est borné dans la taille de l'écran (gère les résolutions différentes).
    /// Retourne nil si l'écran n'est pas connecté.
    private func resolvedOrigin(for item: GIFItem, on displayID: CGDirectDisplayID) -> NSPoint? {
        guard let screen = nsScreen(for: displayID) else { return nil }
        let f = screen.frame
        let x = f.origin.x + max(0, min(item.positionX, f.width  - 1))
        let y = f.origin.y + max(0, min(item.positionY, f.height - 1))
        return NSPoint(x: x, y: y)
    }

    // MARK: – Ouverture / enregistrement

    func openWindow(for item: GIFItem, on displayID: CGDirectDisplayID) {
        guard controllers[item.id] == nil else { return }

        var placed = item
        if let origin = resolvedOrigin(for: item, on: displayID) {
            placed.positionX = origin.x
            placed.positionY = origin.y
        }

        let controller = GIFWindowController(item: placed, displayID: displayID)
        controllers[item.id] = controller

        controller.resumeRendering()
        controller.window?.orderFront(nil)
    }

    /// Enregistrement différé (GIF masqué au démarrage) : crée la fenêtre sans la rendre.
    func registerWithoutOpening(for item: GIFItem, on displayID: CGDirectDisplayID) {
        guard controllers[item.id] == nil else { return }

        var placed = item
        if let origin = resolvedOrigin(for: item, on: displayID) {
            placed.positionX = origin.x
            placed.positionY = origin.y
        }

        controllers[item.id] = GIFWindowController(item: placed, displayID: displayID)
    }

    func closeWindow(for id: UUID) {
        controllers[id]?.pauseRendering()
        controllers[id]?.window?.orderOut(nil)
        controllers[id]?.window?.close()
        controllers.removeValue(forKey: id)
    }

    func updateLock(for id: UUID, locked: Bool) {
        controllers[id]?.setLocked(locked)
    }

    func updateVisibility(for id: UUID, visible: Bool) {
        guard let controller = controllers[id] else { return }
        if visible {
            controller.resumeRendering()
            controller.window?.orderFront(nil)
        } else {
            controller.window?.orderOut(nil)
            controller.pauseRendering()
        }
    }

    func resetWindow(for id: UUID) {
        guard let controller = controllers[id] else { return }
        controller.setLocked(false)   // unlocks + restores resize handle
        controller.window?.orderOut(nil)
        controller.resumeRendering()
        controller.window?.orderFront(nil)
    }

    func reorderAllVisible(visibleIDs: Set<UUID>) {
        for id in visibleIDs {
            guard let win = controllers[id]?.window else { continue }
            win.orderOut(nil)
            win.orderFront(nil)
        }
    }

    func setPlaybackSpeed(for id: UUID, speed: Double) {
        controllers[id]?.setPlaybackSpeed(speed)
    }

    func setTransform(for id: UUID, rotationQuarters: Int, mirrorH: Bool, mirrorV: Bool) {
        controllers[id]?.setTransform(rotationQuarters: rotationQuarters,
                                      mirrorH: mirrorH, mirrorV: mirrorV)
    }

    func setContextMenuBuilder(for id: UUID, builder: @escaping () -> NSMenu?) {
        controllers[id]?.contextMenuBuilder = builder
    }

    /// Met à jour la géométrie d'une fenêtre existante (après drag/resize ou changement d'écran).
    func updateGeometry(for item: GIFItem, on displayID: CGDirectDisplayID) {
        guard let controller = controllers[item.id],
              let origin = resolvedOrigin(for: item, on: displayID) else { return }
        controller.relocate(to: displayID,
                             origin: origin,
                             size: NSSize(width: item.width, height: item.height))
    }

    // MARK: – Réconciliation déclarative (remplace launch loop / switch / screen availability)

    /// État désiré : pour chaque (GIF, écran connecté), une fenêtre placée sur cet écran.
    /// Ferme l'obsolète, ouvre le manquant, rafraîchit l'existant.
    func syncWindows(placements: [(item: GIFItem, displayID: CGDirectDisplayID)]) {
        var desired: [UUID: (item: GIFItem, displayID: CGDirectDisplayID)] = [:]
        for p in placements { desired[p.item.id] = p }

        // 1. Fermer les fenêtres dont le GIF n'est plus désiré.
        for id in Array(controllers.keys) where desired[id] == nil {
            closeWindow(for: id)
        }

        // 2. Ouvrir / rafraîchir.
        for (id, p) in desired {
            let item = p.item
            if controllers[id] != nil {
                setTransform(for: id, rotationQuarters: item.rotationQuarters,
                             mirrorH: item.mirrorH, mirrorV: item.mirrorV)
                updateGeometry(for: item, on: p.displayID)
                setPlaybackSpeed(for: id, speed: item.playbackSpeed)
                updateLock(for: id, locked: item.isLocked)
                updateVisibility(for: id, visible: item.isVisible)
            } else if item.isVisible {
                openWindow(for: item, on: p.displayID)
            } else {
                registerWithoutOpening(for: item, on: p.displayID)
            }
        }
    }
}
