// GIFRenderer/GIFRendererView.swift
// (downsampling à la taille d'affichage + cache de frames partagé entre vues)

import SwiftUI
import AppKit
import ImageIO
import CoreGraphics

// MARK: – NSViewRepresentable wrapper

struct GIFRendererView: NSViewRepresentable {
    let fileURL: URL

    func makeNSView(context: Context) -> GIFImageView {
        // Ne charge PAS ici — le contrôleur appelle resume() au bon moment.
        GIFImageView(fileURL: fileURL)
    }

    func updateNSView(_ view: GIFImageView, context: Context) {}
}

// MARK: – Jeu de frames décodées (partagé via NSCache)

/// Frames décodées + délais, immuable, partageable entre plusieurs GIFImageView
/// affichant le même fichier à la même taille cible.
final class GIFFrameSet {
    let frames: [CGImage]
    let delays: [TimeInterval]
    init(frames: [CGImage], delays: [TimeInterval]) {
        self.frames = frames
        self.delays = delays
    }
}

// MARK: – Vue AppKit gérant l'animation GIF frame par frame

final class GIFImageView: NSView {

    // MARK: Propriétés privées

    private let fileURL: URL

    private var frames:       [CGImage]      = []
    private var delays:       [TimeInterval] = []
    private var currentIndex: Int            = 0
    private var timer:        Timer?

    private var imageLayer = CALayer()

    // Jeton de génération : incrémenté à chaque pause() ou (re)décodage lancé.
    private var loadGeneration: Int = 0

    // État observable pour éviter des resume() redondants
    private var isLoaded = false

    // Signature (chemin + palier de taille + transform) du jeu de frames actuellement
    // chargé. "" = rien de chargé. Évite un re-décodage tant que rien ne change.
    private var loadedKey: String = ""

    // MARK: – Vitesse de lecture
    // Multiplicateur appliqué sur chaque délai inter-frames.
    // Modifiable à chaud via setPlaybackSpeed(_:) sans rechargement des frames.
    var playbackSpeed: Double = 1.0

    // MARK: – Transformations (bakées dans les frames au décodage)
    private(set) var rotationQuarters: Int = 0
    private(set) var mirrorH: Bool = false
    private(set) var mirrorV: Bool = false

    // MARK: – Cache partagé de frames (downsampling RAM)
    // Clé = chemin + palier de taille. Borné en coût (≈ octets décodés) : sous
    // pression mémoire NSCache évince. Accélère le re-affichage d'un GIF déjà vu
    // (changement de profil aller-retour) et le partage du même fichier.
    private static let cache: NSCache<NSString, GIFFrameSet> = {
        let c = NSCache<NSString, GIFFrameSet>()
        c.totalCostLimit = 256 * 1024 * 1024   // ~256 Mo
        return c
    }()

    // MARK: Init

    init(fileURL: URL) {
        self.fileURL = fileURL
        super.init(frame: .zero)

        wantsLayer = true
        layer?.backgroundColor = .clear

        imageLayer.contentsGravity = .resizeAspect
        imageLayer.backgroundColor = .clear
        layer?.addSublayer(imageLayer)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        imageLayer.frame = bounds
        // La taille réelle n'est connue qu'au 1er layout : c'est ici qu'on déclenche
        // le décodage initial (à la bonne résolution, une seule fois) ou un
        // re-décodage si le palier de taille a changé au resize.
        reloadForCurrentSizeIfNeeded()
    }

    // MARK: – API publique

    /// Active le rendu. Le décodage effectif est déclenché par layout() une fois la
    /// taille d'affichage connue, pour décoder directement à la bonne résolution
    /// (évite un double décodage). Idempotent.
    func resume() {
        guard !isLoaded else { return }
        isLoaded = true
        // Si bounds est déjà valide (vue déjà layoutée), charge tout de suite ;
        // sinon layout() s'en chargera.
        reloadForCurrentSizeIfNeeded()
    }

    /// Stoppe l'animation, vide les frames locales et efface le layer.
    /// Le cache partagé peut conserver le jeu de frames (borné, évincible).
    /// Idempotent : sans effet si déjà en pause.
    func pause() {
        guard isLoaded else { return }
        isLoaded = false

        loadGeneration &+= 1

        timer?.invalidate()
        timer = nil

        frames = []
        delays = []
        currentIndex = 0
        loadedKey = ""            // force un rechargement au prochain resume()

        imageLayer.contents = nil
    }

    /// Met à jour le multiplicateur de vitesse et relance immédiatement le timer
    /// avec le nouveau délai — sans recharger les frames.
    func setPlaybackSpeed(_ speed: Double) {
        playbackSpeed = speed
        guard isLoaded, !delays.isEmpty else { return }
        timer?.invalidate()
        timer = nil
        scheduleNext()
    }

    /// Met à jour la rotation/symétrie. Re-décode (re-bake) les frames si la vue est
    /// active ; sinon les nouvelles valeurs seront prises au prochain resume().
    func setTransform(rotationQuarters: Int, mirrorH: Bool, mirrorV: Bool) {
        self.rotationQuarters = ((rotationQuarters % 4) + 4) % 4
        self.mirrorH          = mirrorH
        self.mirrorV          = mirrorV
        reloadForCurrentSizeIfNeeded()
    }

    // MARK: – (Re)décodage piloté par la taille

    /// Décode (ou re-décode) les frames si la taille d'affichage a franchi un nouveau
    /// palier. Premier appel utile = quand bounds devient valide. Sans effet tant que
    /// la vue n'est pas active (isLoaded) ou que la taille n'est pas connue.
    private func reloadForCurrentSizeIfNeeded() {
        guard isLoaded else { return }
        let bucket = targetBucket()
        guard bucket > 0 else { return }
        let key = Self.cacheKey(path: fileURL.path, bucket: bucket,
                                rot: rotationQuarters, mirrorH: mirrorH, mirrorV: mirrorV)
        guard key != loadedKey else { return }
        loadedKey = key

        loadGeneration &+= 1
        let generation = loadGeneration
        let rot = rotationQuarters, mh = mirrorH, mv = mirrorV   // capture pour le thread

        // Cache chaud : application immédiate, sans toucher le disque.
        if let cached = Self.cache.object(forKey: key as NSString) {
            applyFrameSet(cached)
            return
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            guard let set = Self.decodeFrameSet(url: self.fileURL, maxPixel: bucket,
                                                rotationQuarters: rot, mirrorH: mh, mirrorV: mv) else {
                print("GIFImageView: impossible de lire \(self.fileURL)")
                return
            }
            Self.cache.setObject(set, forKey: key as NSString, cost: Self.cost(of: set))

            DispatchQueue.main.async { [weak self] in
                guard let self, self.loadGeneration == generation, self.isLoaded else { return }
                self.applyFrameSet(set)
            }
        }
    }

    /// Installe un jeu de frames : démarre l'animation au 1er chargement, ou la
    /// poursuit (swap en place) lors d'un re-décodage au resize.
    private func applyFrameSet(_ set: GIFFrameSet) {
        frames = set.frames
        delays = set.delays
        if currentIndex >= frames.count { currentIndex = 0 }
        if timer == nil {
            startAnimation()
        } else {
            showFrame(at: currentIndex)
        }
    }

    // MARK: – Taille cible / palier

    /// Plus grande dimension à décoder, en pixels écran (points × backingScaleFactor),
    /// arrondie au palier supérieur de 128 px pour limiter les re-décodages.
    /// Renvoie 0 tant que bounds n'est pas connu (avant le 1er layout).
    private func targetBucket() -> Int {
        let scale  = window?.backingScaleFactor ?? 2.0
        let maxDim = max(bounds.width, bounds.height) * scale
        guard maxDim >= 1 else { return 0 }
        let step: CGFloat = 128
        return max(Int(step), Int((maxDim / step).rounded(.up) * step))
    }

    private static func cacheKey(path: String, bucket: Int,
                                 rot: Int, mirrorH: Bool, mirrorV: Bool) -> String {
        "\(path)#\(bucket)#r\(rot)#h\(mirrorH ? 1 : 0)#v\(mirrorV ? 1 : 0)"
    }

    private static func cost(of set: GIFFrameSet) -> Int {
        set.frames.reduce(0) { $0 + $1.width * $1.height * 4 }
    }

    // MARK: – Décodage (downsamplé seulement si nécessaire)

    private static func decodeFrameSet(url: URL, maxPixel: Int,
                                       rotationQuarters rot: Int,
                                       mirrorH: Bool, mirrorV: Bool) -> GIFFrameSet? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let count = CGImageSourceGetCount(source)

        // Si le GIF est déjà <= taille cible (cas le plus fréquent), on évite le
        // rééchantillonnage : CreateImageAtIndex est nettement plus rapide.
        let nativeMax = pixelMaxDimension(source: source)
        let needsDownsample = (nativeMax == 0) || (nativeMax > maxPixel)

        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform:   true,
            kCGImageSourceThumbnailMaxPixelSize:          maxPixel,
        ]

        var loadedFrames: [CGImage]      = []
        var loadedDelays: [TimeInterval] = []
        loadedFrames.reserveCapacity(count)
        loadedDelays.reserveCapacity(count)

        for i in 0..<count {
            let img = needsDownsample
                ? CGImageSourceCreateThumbnailAtIndex(source, i, thumbOptions as CFDictionary)
                : CGImageSourceCreateImageAtIndex(source, i, nil)
            guard let cgImage = img else { continue }
            loadedFrames.append(bake(cgImage, rotationQuarters: rot, mirrorH: mirrorH, mirrorV: mirrorV))
            loadedDelays.append(frameDelay(at: i, source: source))
        }

        guard !loadedFrames.isEmpty else { return nil }
        return GIFFrameSet(frames: loadedFrames, delays: loadedDelays)
    }

    /// Applique rotation (multiples de 90° horaires) + symétrie à une frame, en
    /// redessinant dans un nouveau contexte. Identité → renvoie l'image telle quelle.
    private static func bake(_ img: CGImage, rotationQuarters: Int,
                             mirrorH: Bool, mirrorV: Bool) -> CGImage {
        let k = ((rotationQuarters % 4) + 4) % 4
        guard k != 0 || mirrorH || mirrorV else { return img }

        let w = img.width, h = img.height
        let swap = (k % 2 != 0)            // 90° / 270° : la sortie échange largeur/hauteur
        let outW = swap ? h : w
        let outH = swap ? w : h

        guard let ctx = CGContext(
            data: nil, width: outW, height: outH,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return img }

        ctx.interpolationQuality = .high
        ctx.translateBy(x: CGFloat(outW) / 2, y: CGFloat(outH) / 2)
        if mirrorH || mirrorV {
            ctx.scaleBy(x: mirrorH ? -1 : 1, y: mirrorV ? -1 : 1)
        }
        // CGContext.rotate est anti-horaire pour un angle positif → -k·90° = horaire.
        ctx.rotate(by: -CGFloat(k) * .pi / 2)
        ctx.draw(img, in: CGRect(x: -CGFloat(w) / 2, y: -CGFloat(h) / 2,
                                 width: CGFloat(w), height: CGFloat(h)))
        return ctx.makeImage() ?? img
    }

    /// Plus grande dimension native en pixels (lue dans les métadonnées, sans décoder).
    private static func pixelMaxDimension(source: CGImageSource) -> Int {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
        else { return 0 }
        let w = (props[kCGImagePropertyPixelWidth  as String] as? Int) ?? 0
        let h = (props[kCGImagePropertyPixelHeight as String] as? Int) ?? 0
        return max(w, h)
    }

    // MARK: – Animation (privé)

    private func startAnimation() {
        guard !frames.isEmpty else { return }
        showFrame(at: currentIndex)
        scheduleNext()
    }

    private func scheduleNext() {
        guard !delays.isEmpty else { return }
        // Diviser le délai brut par playbackSpeed, plancher à 16 ms (~60 fps).
        let rawDelay      = delays[currentIndex]
        let adjustedDelay = max(0.016, rawDelay / playbackSpeed)

        let t = Timer(timeInterval: adjustedDelay, repeats: false) { [weak self] _ in
            guard let self, self.isLoaded, !self.frames.isEmpty else { return }
            self.currentIndex = (self.currentIndex + 1) % self.frames.count
            self.showFrame(at: self.currentIndex)
            self.scheduleNext()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func showFrame(at index: Int) {
        guard index < frames.count else { return }
        imageLayer.contents = frames[index]
    }

    // MARK: – Délai inter-frames (métadonnées ImageIO)

    private static func frameDelay(at index: Int, source: CGImageSource) -> TimeInterval {
        let fallback: TimeInterval = 0.1
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil)
                as? [String: Any],
              let gifProps = props[kCGImagePropertyGIFDictionary as String]
                as? [String: Any]
        else { return fallback }

        if let d = gifProps[kCGImagePropertyGIFUnclampedDelayTime as String] as? Double,
           d > 0 { return d }
        if let d = gifProps[kCGImagePropertyGIFDelayTime as String] as? Double,
           d > 0 { return d }
        return fallback
    }

    deinit {
        timer?.invalidate()
    }
}
