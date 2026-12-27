#if os(macOS)
import AppKit
#else
import UIKit
#endif
import WeatherCore

enum WindowExclusionMask {
    static func paths(excluding windows: [WindowGeometry], orderedWindows: [WindowGeometry]) -> [CGPath] {
        windows.map { window in
            let rect = CGRect(x: window.x, y: window.y, width: window.width, height: window.height)
            var path = CGPath(rect: rect, transform: nil)
            if let index = orderedWindows.firstIndex(where: { $0.id == window.id }) {
                for front in orderedWindows.prefix(index) {
                    let cover = CGRect(x: front.x, y: front.y, width: front.width, height: front.height)
                    guard rect.intersects(cover) else { continue }
                    path = path.subtracting(CGPath(roundedRect: cover, cornerWidth: front.cornerRadius,
                                                   cornerHeight: front.cornerRadius, transform: nil))
                }
            }
            return path
        }
    }
}

#if os(macOS)
typealias WeatherPlatformView = NSView
typealias DrawingColor = NSColor
#else
typealias WeatherPlatformView = UIView
typealias DrawingColor = UIColor
#endif

enum EffectContrast: String, CaseIterable {
    case standard, bright, high

    fileprivate var outline: CGFloat {
        switch self {
        case .standard: return 0
        case .bright: return 0.55
        case .high: return 0.95
        }
    }
}

class WeatherView: WeatherPlatformView {
    let simulation: WeatherSimulation
    var effectContrast: EffectContrast = .standard {
        didSet {
            guard oldValue != effectContrast else { return }
            settledTiles.removeAll()
            bubbleImages.removeAll()
#if os(macOS)
            needsDisplay = true
#else
            setNeedsDisplay()
#endif
        }
    }

    // Retain copy-on-write geometry, never full-screen bitmaps or screenshots.
    private struct Scene {
        let mode: WeatherMode
        let particles: [Particle]
        let settledParticles: [SettledParticle]
        let piles: [Pile]
        let splashes: [Splash]

        init(_ simulation: WeatherSimulation) {
            mode = simulation.mode
            particles = simulation.particles
            settledParticles = simulation.settledParticles
            piles = simulation.piles
            splashes = simulation.splashes
        }
    }
    private var fading: [(scene: Scene, opacity: Double)] = []
    private var fadeStart = 0.0

    func finishTransition() { fading.removeAll() }

    func transitionProgress(at now: TimeInterval) -> Double {
        fading.isEmpty ? 1 : min(1, max(0, (now - fadeStart) / 0.18))
    }

    func transition(to mode: WeatherMode, animated: Bool, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        if !animated { finishTransition() }
        guard simulation.mode != mode else { return }
        if animated {
            let amount = transitionProgress(at: now)
            // A second selection picks up at each visible layer’s current opacity.
            for index in fading.indices { fading[index].opacity *= 1 - amount }
            fading.removeAll { $0.opacity < 0.02 }
            if amount >= 0.02 { fading.append((Scene(simulation), amount)) }
            if fading.count > 3, let faintest = fading.indices.min(by: { fading[$0].opacity < fading[$1].opacity }) {
                fading.remove(at: faintest)
            }
            fadeStart = now
        }
        simulation.mode = mode
    }

    var demoBackground = false
    var windowGeometry: [WindowGeometry] = [] {
        didSet { if oldValue != windowGeometry { finishTransition(); rebuildExclusions() } }
    }
    var hiddenFocusedWindow: WindowGeometry?
    var hiddenWindows: [WindowGeometry] = [] {
        didSet { if oldValue != hiddenWindows { rebuildExclusions() } }
    }
    private var excludedPaths: [CGPath] = []
    // Used by previews. Desktop snowmen use their own small draggable panels.
    var showSnowman = true
    var snowmanAppearance = SnowmanAppearance()
#if os(macOS)
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

#endif
    init(frame: CGRect, seed: UInt64 = 42) {
        simulation = WeatherSimulation(width: frame.width, height: frame.height, seed: seed)
        super.init(frame: frame)
#if os(macOS)
        wantsLayer = true
        layer?.backgroundColor = DrawingColor.clear.cgColor
#else
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
#endif
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func rebuildExclusions() {
        excludedPaths = WindowExclusionMask.paths(excluding: hiddenWindows, orderedWindows: windowGeometry)
    }

    override func draw(_ dirtyRect: CGRect) {
#if os(macOS)
        guard let context = NSGraphicsContext.current?.cgContext else { return }
#else
        guard let context = UIGraphicsGetCurrentContext() else { return }
#endif
        context.clear(bounds)
#if os(macOS)
        if demoBackground { drawDemo(in: context) }
#else
        drawWindows(in: context)
        guard !effectsHidden else { return }
#endif
        let amount = transitionProgress(at: ProcessInfo.processInfo.systemUptime)
        if amount == 1 {
            if !fading.isEmpty { finishTransition() }
        } else {
            for frame in fading {
                drawWeather(in: context, simulation: frame.scene, alpha: frame.opacity * (1 - amount))
            }
        }
        drawWeather(in: context, simulation: Scene(simulation), alpha: amount)
    }

    private func drawWeather(in context: CGContext, simulation: Scene, alpha: Double) {
        context.saveGState()
        defer { context.restoreGState() }
        if alpha < 1 { context.setAlpha(alpha) }
        let excluded = hiddenWindows + (hiddenFocusedWindow.map { [$0] } ?? [])
        let excludedIDs = Set(excluded.map(\.id))
        if let hidden = hiddenFocusedWindow {
            // Clip entire shapes, including rain streaks and rotating leaves that
            // cross the boundary, rather than testing particle centers alone.
            let covered = bounds.intersection(CGRect(x: hidden.x, y: hidden.y,
                                                    width: hidden.width, height: hidden.height))
            if !covered.isNull, !covered.isEmpty {
                let visible = CGMutablePath()
                visible.addRect(bounds)
                visible.addRect(covered)
                context.addPath(visible)
                context.clip(using: .evenOdd)
            }
        }
        context.setLineCap(.round)
        if simulation.mode == .fireflies { context.setFillColor(Self.fireflyColor) }
        if effectContrast != .standard {
            context.setLineJoin(.round)
            context.setStrokeColor(simulation.mode == .fireflies ? Self.amberOutline : Self.blueOutline)
            context.setLineWidth(effectContrast.outline)
        }
        let settledBySurface = Dictionary(grouping: simulation.settledParticles, by: \.surfaceID)

        var nextTiles: [TileKey: Tile] = [:]
        var budget = 8 * 1024 * 1024
        let scale = drawingScale(in: context)
        // Paint rear accumulation first, just like the windows carrying it.
        for pile in simulation.piles.reversed() {
            // Mounds and settled shapes extend above the window's rectangle.
            guard !excludedIDs.contains(pile.surfaceID) else { continue }
            let settled = settledBySurface[pile.surfaceID] ?? []
            guard simulation.mode.hasSettledParticles ? !settled.isEmpty
                : pile.heights.contains(where: { $0 > 0.01 }) else { continue }
            context.saveGState()
            // A 20pt bubble can expand 1.22x when popping; include its rim and antialiasing.
            let sidePadding = simulation.mode == .bubbles ? 14.0 : 0
            let band = CGRect(x: pile.x - sidePadding, y: pile.y - 36,
                              width: pile.width + 2 * sidePadding, height: 44 + pile.cornerRadius)
            context.clip(to: band)
            let foreground = pile.surfaceID == 0 ? windowGeometry[...] : windowGeometry.prefix { $0.id != pile.surfaceID }
            // Baseline collision intervals cannot describe visibility above a mound.
            for window in foreground {
                let cover = CGRect(x: window.x, y: window.y, width: window.width, height: window.height)
                guard band.intersects(cover) else { continue }
                let visible = CGMutablePath()
                visible.addRect(band)
                visible.addRoundedRect(in: cover, cornerWidth: window.cornerRadius, cornerHeight: window.cornerRadius)
                context.addPath(visible)
                // Sequential clips subtract the union; one even-odd path would reopen overlaps.
                context.clip(using: .evenOdd)
            }
            guard !context.boundingBoxOfClipPath.isEmpty else { context.restoreGState(); continue }
            if simulation.mode.hasSettledParticles {
                // Fading and airborne objects keep their original draw order and opacity.
                var start = settled.endIndex
                if alpha == 1, scale > 0, !simulation.mode.isGlowing {
                    let cutoff = simulation.mode == .bubbles ? 0.45 : 8
                    let firstStable = settled.lastIndex { $0.life < cutoff }.map { $0 + 1 } ?? 0
                    if settled.count - firstStable >= 24 { start = firstStable }
                }
                for item in settled[..<start] {
                    let localX = item.position * pile.width
                    let restingY = pile.baselineY(at: localX) - item.offsetY
                    if item.mode == .bubbles {
                        let pop = max(0, 1 - item.life / 0.45)
                        drawBubble(in: context, x: pile.x + localX,
                                   y: restingY, size: item.size * (1 + pop * 0.22),
                                   opacity: alpha * 0.85 * (1 - pop))
                    } else if item.mode.isGlowing {
                        drawGlow(in: context, mode: item.mode, x: pile.x + localX, y: restingY,
                                 size: item.size, rotation: item.rotation, variant: item.variant,
                                 opacity: alpha * min(1, item.life / 0.8), phase: item.life * 3 + Double(item.id % 19))
                    } else {
                        drawSeasonal(in: context, mode: item.mode,
                                     x: pile.x + localX, y: restingY,
                                     size: item.size, rotation: item.rotation, variant: item.variant,
                                     opacity: alpha * min(1, item.life / 8), horizontalScale: 1)
                    }
                }
                if start < settled.endIndex {
                    drawSettled(settled[start...], on: pile, in: context, scale: scale, tiles: &nextTiles, budget: &budget)
                }
                context.restoreGState()
                continue
            }
            let step = pile.width / Double(max(1, pile.heights.count - 1))
            let path = CGMutablePath()
            path.move(to: CGPoint(x: pile.x, y: pile.baselineY(at: 0) + 0.4))
            for (index, height) in pile.heights.enumerated() {
                let localX = Double(index) * step
                path.addLine(to: CGPoint(x: pile.x + localX, y: pile.baselineY(at: localX) - height))
            }
            // Close along the same curve so the underside cannot bridge the empty corner.
            for index in pile.heights.indices.reversed() {
                let localX = Double(index) * step
                path.addLine(to: CGPoint(x: pile.x + localX, y: pile.baselineY(at: localX) + 0.4))
            }
            path.closeSubpath()
            let snow = simulation.mode == .snow
            if snow {
                context.setFillColor(DrawingColor(calibratedRed: 0.94, green: 0.98, blue: 1, alpha: 0.96).cgColor)
            } else if effectContrast == .standard {
                context.setFillColor(DrawingColor(calibratedRed: 0.34, green: 0.68, blue: 0.98, alpha: 0.46).cgColor)
            } else {
                context.setFillColor(Self.deepRain)
                context.setAlpha(alpha * (effectContrast == .high ? 0.8 : 0.55))
            }
            context.addPath(path)
            context.fillPath()
            if snow && effectContrast != .standard {
                // Keep the rim inside the existing mound, including its curved ends.
                context.addPath(path)
                context.clip()
                context.setLineWidth(2 * effectContrast.outline)
                context.addPath(path)
                context.strokePath()
            }
            context.restoreGState()
        }

        if alpha == 1 { settledTiles = nextTiles }

        // Foreground piles may rise above their own frames into an excluded rear
        // window. They already obey window order; only free objects use this mask.
        for path in excludedPaths {
            context.addRect(bounds)
            context.addPath(path)
            context.clip(using: .evenOdd)
        }

        if showSnowman, simulation.mode == .snow {
            SnowmanRenderer.draw(in: context, bounds: bounds, appearance: snowmanAppearance)
        }

        // At 1x the rim can be thinner than a pixel. Keep those bubbles and cross-fades vector-sharp.
        if simulation.mode == .bubbles && alpha == 1 && scale >= 2 {
            drawFlyingBubbles(simulation.particles, in: context, scale: scale, budget: budget)
            return
        }
        if alpha == 1, !bubbleImages.isEmpty { bubbleImages.removeAll() }
        if simulation.mode == .snow { context.setFillColor(DrawingColor.white.cgColor) }
        if simulation.mode == .rain {
            context.setStrokeColor(effectContrast == .standard ? Self.rainColor : Self.deepRain)
        }
        for particle in simulation.particles {
            if simulation.mode == .bubbles {
                drawBubble(in: context, x: particle.x, y: particle.y,
                           size: particle.size, opacity: alpha * particle.opacity)
            } else if simulation.mode.isGlowing {
                drawGlow(in: context, mode: simulation.mode, x: particle.x, y: particle.y,
                         size: particle.size, rotation: particle.rotation, variant: particle.variant,
                         opacity: alpha * particle.opacity * min(1, particle.life), phase: particle.phase + particle.life * 3)
            } else if simulation.mode.hasSettledParticles {
                let flip = 0.4 + 0.6 * abs(cos(particle.rotation * 0.7 + particle.phase))
                drawSeasonal(in: context, mode: simulation.mode,
                             x: particle.x, y: particle.y, size: particle.size,
                             rotation: particle.rotation, variant: particle.variant,
                             opacity: alpha * particle.opacity, horizontalScale: flip)
            } else if simulation.mode == .snow {
                context.setAlpha(alpha * particle.opacity)
                drawDot(in: context, x: particle.x, y: particle.y, width: particle.size)
            } else {
                let length = 9 + particle.size * 4
                context.setAlpha(alpha * particle.opacity * (effectContrast == .standard ? 0.72 : 1))
                context.setLineWidth(max(0.6, particle.size * 0.4) + effectContrast.outline * 0.5)
                context.move(to: CGPoint(x: particle.x, y: particle.y))
                context.addLine(to: CGPoint(x: particle.x - particle.vx / max(1, particle.vy) * length, y: particle.y - length))
                context.strokePath()
            }
        }
        for splash in simulation.splashes {
            context.setAlpha(alpha * min(0.95, splash.life * 2))
            drawDot(in: context, x: splash.x, y: splash.y, width: splash.size)
        }
    }

    private func drawDot(in context: CGContext, x: Double, y: Double, width: Double) {
        let rect = CGRect(x: x - width / 2, y: y - width / 2, width: width, height: width)
        context.fillEllipse(in: rect)
        if effectContrast != .standard { context.strokeEllipse(in: rect) }
    }

    private func drawingScale(in context: CGContext) -> Int {
        let transform = context.ctm
        guard transform.b == 0, transform.c == 0, transform.a == abs(transform.d) else { return 0 }
        var scale = transform.a
#if os(macOS)
        // AppKit can record drawing commands at 1x before compositing to a Retina panel.
        if scale == 1, let window { scale = window.backingScaleFactor }
#endif
        return (1...3).contains(scale) && scale.rounded() == scale ? Int(scale) : 0
    }

    private struct TileKey: Hashable {
        let surface: UInt32
        let column: Int
    }
    private struct Shape: Equatable {
        let x, y, size, rotation: Double
        let variant: Int
    }
    private struct Tile {
        let mode: WeatherMode
        let shapes: [Shape]
        let image: CGImage
    }
    private var settledTiles: [TileKey: Tile] = [:]

    private func artworkContext(width: Int, height: Int, scale: Int) -> CGContext? {
        let bitmap = CGContext(data: nil, width: width * scale, height: height * scale, bitsPerComponent: 8,
                               bytesPerRow: width * scale * 4, space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        bitmap?.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        bitmap?.setLineCap(.round)
        if effectContrast != .standard { bitmap?.setLineJoin(.round) }
        return bitmap
    }

    // Cache only narrow strips of stable artwork. Apply the current occlusion masks at composition.
    private func drawSettled(_ items: ArraySlice<SettledParticle>, on pile: Pile, in context: CGContext,
                             scale: Int, tiles: inout [TileKey: Tile], budget: inout Int) {
        let width = 192
        let clip = context.boundingBoxOfClipPath.intersection(bounds)
        var columns: [Int: [Shape]] = [:]
        for item in items {
            let local = item.position * pile.width
            let x = pile.x + local, y = pile.baselineY(at: local) - item.offsetY
            let pad = item.size + 1
            guard x + pad > clip.minX, x - pad < clip.maxX, y + pad > clip.minY, y - pad < clip.maxY else { continue }
            let shape = Shape(x: x, y: y, size: item.size, rotation: item.rotation, variant: item.variant)
            for column in Int(floor((x - pad) / Double(width)))...Int(floor((x + pad) / Double(width))) {
                columns[column, default: []].append(shape)
            }
        }
        for (column, shapes) in columns {
            let key = TileKey(surface: pile.surfaceID, column: column)
            guard let minY = shapes.lazy.map({ $0.y - $0.size - 1 }).min(),
                  let maxY = shapes.lazy.map({ $0.y + $0.size + 1 }).max() else { continue }
            let top = floor(minY), bottom = ceil(maxY)
            let rect = CGRect(x: Double(column * width), y: top, width: Double(width), height: bottom - top)
            guard rect.intersects(clip) else { continue }
            func paint(_ destination: CGContext) {
                for shape in shapes {
                    if pile.mode == .bubbles {
                        drawBubble(in: destination, x: shape.x, y: shape.y, size: shape.size, opacity: 0.85)
                    } else {
                        drawSeasonal(in: destination, mode: pile.mode, x: shape.x, y: shape.y, size: shape.size,
                                     rotation: shape.rotation, variant: shape.variant, opacity: 1, horizontalScale: 1)
                    }
                }
            }
            let cost = width * Int(rect.height) * 4 * scale * scale
            if let tile = settledTiles[key], tile.mode == pile.mode, tile.image.width == width * scale,
               tile.shapes == shapes, cost <= budget {
                tiles[key] = tile
            } else if cost <= budget, let bitmap = artworkContext(width: width, height: Int(rect.height), scale: scale) {
                bitmap.translateBy(x: -rect.minX, y: -rect.minY)
                paint(bitmap)
                if let image = bitmap.makeImage() { tiles[key] = Tile(mode: pile.mode, shapes: shapes, image: image) }
            }
            if let tile = tiles[key] {
                budget -= cost
                context.draw(tile.image, in: rect)
            } else {
                context.saveGState()
                context.clip(to: rect)
                paint(context)
                context.restoreGState()
            }
        }
    }

    private static let rainColor = DrawingColor(calibratedRed: 0.48, green: 0.75, blue: 1, alpha: 1).cgColor
    private static let deepRain = DrawingColor(calibratedRed: 0.08, green: 0.43, blue: 0.85, alpha: 1).cgColor
    private static let blueOutline = DrawingColor(calibratedRed: 0.14, green: 0.33, blue: 0.59, alpha: 0.84).cgColor
    private static let amberOutline = DrawingColor(calibratedRed: 0.54, green: 0.27, blue: 0.03, alpha: 0.85).cgColor
    private static let roseOutline = DrawingColor(calibratedRed: 0.63, green: 0.15, blue: 0.35, alpha: 0.78).cgColor
    private static let veinColor = DrawingColor(calibratedRed: 0.36, green: 0.17, blue: 0.07, alpha: 0.52).cgColor

    private func drawGlow(in context: CGContext, mode: WeatherMode, x: Double, y: Double,
                          size: Double, rotation: Double, variant: Int, opacity: Double, phase: Double) {
        let pulse = 0.55 + 0.45 * (0.5 + 0.5 * sin(phase))
        context.setAlpha(opacity * pulse)
        let silver = mode == .stardust && variant % 2 == 1
        if let gradient = silver ? Self.silverGlow : Self.warmGlow {
            let center = CGPoint(x: x, y: y)
            context.drawRadialGradient(gradient, startCenter: center, startRadius: 0,
                                       endCenter: center, endRadius: size * (mode == .fireflies ? 2.4 : 1.35), options: [])
        }
        if mode == .fireflies {
            drawDot(in: context, x: x, y: y, width: size * 0.72)
        } else {
            context.saveGState()
            defer { context.restoreGState() }
            context.translateBy(x: x, y: y)
            context.rotate(by: rotation)
            context.scaleBy(x: size, y: size)
            context.setFillColor(silver ? Self.silver : Self.gold)
            if effectContrast == .standard {
                context.setStrokeColor(silver ? Self.silverEdge : Self.goldEdge)
                context.setLineWidth(0.07)
            } else {
                context.setStrokeColor(silver ? Self.blueOutline : Self.amberOutline)
                context.setLineWidth(effectContrast.outline / size)
            }
            context.addPath(Self.starPath)
            context.drawPath(using: .fillStroke)
        }
    }

    private static let fireflyColor = DrawingColor(calibratedRed: 0.98, green: 1, blue: 0.62, alpha: 0.95).cgColor
    private static let silver = DrawingColor(calibratedRed: 0.86, green: 0.94, blue: 1, alpha: 1).cgColor
    private static let gold = DrawingColor(calibratedRed: 1, green: 0.85, blue: 0.42, alpha: 1).cgColor
    private static let silverEdge = DrawingColor(calibratedRed: 0.42, green: 0.55, blue: 0.70, alpha: 0.65).cgColor
    private static let goldEdge = DrawingColor(calibratedRed: 0.65, green: 0.43, blue: 0.12, alpha: 0.55).cgColor
    private static let warmGlow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
        DrawingColor(calibratedRed: 0.95, green: 1, blue: 0.40, alpha: 0.55).cgColor,
        DrawingColor(calibratedRed: 0.95, green: 0.88, blue: 0.25, alpha: 0).cgColor
    ] as CFArray, locations: [0, 1])
    private static let silverGlow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
        DrawingColor(calibratedRed: 0.78, green: 0.91, blue: 1, alpha: 0.4).cgColor,
        DrawingColor(calibratedRed: 0.78, green: 0.91, blue: 1, alpha: 0).cgColor
    ] as CFArray, locations: [0, 1])
    private static let starPath: CGPath = {
        let path = CGMutablePath()
        for index in 0..<10 {
            let angle = Double(index) * .pi / 5 - .pi / 2
            let radius = index.isMultiple(of: 2) ? 0.6 : 0.26
            let point = CGPoint(x: cos(angle) * radius, y: sin(angle) * radius)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }()

    /// Original vector shapes share the existing fall and settlement rendering path.
    private func drawSeasonal(in context: CGContext, mode: WeatherMode, x: Double, y: Double,
                              size: Double, rotation: Double, variant: Int,
                              opacity: Double, horizontalScale: Double) {
        context.saveGState()
        context.translateBy(x: x, y: y)
        context.rotate(by: rotation)
        context.scaleBy(x: size * horizontalScale, y: size)
        context.setAlpha(opacity)
        if effectContrast != .standard {
            let ink = mode == .autumn ? Self.amberOutline : mode == .confetti ? Self.blueOutline : Self.roseOutline
            context.setStrokeColor(ink)
            context.setLineWidth(effectContrast.outline / size)
        }
        if mode == .confetti {
            context.setFillColor(Self.confettiColors[abs(variant % Self.confettiColors.count)])
            context.addPath(Self.confettiPaths[abs(variant % Self.confettiPaths.count)])
        } else if mode == .autumn {
            context.setFillColor(Self.autumnColors[abs(variant % Self.autumnColors.count)])
            context.addPath(variant % 3 == 2 ? Self.maplePath : Self.leafPath)
        } else {
            context.setFillColor(Self.petalColors[abs(variant % Self.petalColors.count)])
            context.addPath(Self.petalPath)
        }
        context.drawPath(using: effectContrast == .standard ? .fill : .fillStroke)
        if mode == .autumn {
            context.setStrokeColor(Self.veinColor)
            context.setLineWidth(0.045)
            context.move(to: CGPoint(x: 0, y: -0.42))
            context.addLine(to: CGPoint(x: 0.025, y: 0.68))
            context.move(to: CGPoint(x: 0, y: 0.04))
            context.addLine(to: CGPoint(x: 0.24, y: -0.16))
            context.move(to: CGPoint(x: 0, y: 0.18))
            context.addLine(to: CGPoint(x: -0.22, y: -0.03))
            context.strokePath()
        }
        context.restoreGState()
    }

    // Only size and opacity affect a flying bubble's artwork. Discard it as soon as it lands.
    private struct BubbleKey: Hashable {
        let size, opacity: Double
        let scale: Int
    }
    private var bubbleImages: [BubbleKey: CGImage] = [:]

    private func drawFlyingBubbles(_ particles: [Particle], in context: CGContext, scale: Int, budget: Int) {
        var next: [BubbleKey: CGImage] = [:]
        next.reserveCapacity(particles.count)
        var remaining = budget
        context.interpolationQuality = .low
        for particle in particles {
            let key = BubbleKey(size: particle.size, opacity: particle.opacity, scale: scale)
            let side = ceil(particle.size) + 3
            let half = side / 2
            let width = Int(side)
            let bytes = width * width * 4 * scale * scale
            if bytes <= remaining, next[key] == nil {
                if let image = bubbleImages[key] {
                    next[key] = image
                } else if let bitmap = artworkContext(width: width, height: width, scale: scale) {
                    drawBubble(in: bitmap, x: half, y: half, size: particle.size, opacity: particle.opacity)
                    next[key] = bitmap.makeImage()
                }
                if next[key] != nil { remaining -= bytes }
            }
            if let image = next[key] {
                context.draw(image, in: CGRect(x: particle.x - half, y: particle.y - half, width: side, height: side))
            } else {
                drawBubble(in: context, x: particle.x, y: particle.y, size: particle.size, opacity: particle.opacity)
            }
        }
        bubbleImages = next
    }

    private func drawBubble(in context: CGContext, x: Double, y: Double,
                            size: Double, opacity: Double) {
        context.saveGState()
        context.translateBy(x: x, y: y)
        context.scaleBy(x: size, y: size)
        context.setAlpha(opacity)
        context.setFillColor(Self.bubbleFilm)
        let rim = max(0.75 / size, 0.045)
        context.setLineWidth(rim + effectContrast.outline / size)
        context.setStrokeColor(effectContrast == .standard ? Self.bubbleRim : Self.blueOutline)
        context.addPath(Self.bubbleOutline)
        context.drawPath(using: .fillStroke)
        if effectContrast != .standard { context.setLineWidth(rim) }
        context.setStrokeColor(Self.bubbleCyan)
        context.addPath(Self.bubbleCyanArc)
        context.strokePath()
        context.setStrokeColor(Self.bubblePink)
        context.addPath(Self.bubblePinkArc)
        context.strokePath()
        context.setStrokeColor(Self.bubbleHighlight)
        context.setLineWidth(max(1 / size, 0.055))
        context.addPath(Self.bubbleHighlightArc)
        context.strokePath()
        context.restoreGState()
    }

    // Geometry and base colors are identical for every particle and frame.
    private static let bubbleFilm = DrawingColor(calibratedRed: 0.76, green: 0.91, blue: 1, alpha: 0.06).cgColor
    private static let bubbleRim = DrawingColor(calibratedRed: 0.77, green: 0.91, blue: 1, alpha: 0.56).cgColor
    private static let bubbleCyan = DrawingColor(calibratedRed: 0.35, green: 0.94, blue: 0.95, alpha: 0.82).cgColor
    private static let bubblePink = DrawingColor(calibratedRed: 1, green: 0.65, blue: 0.85, alpha: 0.78).cgColor
    private static let bubbleHighlight = DrawingColor(calibratedWhite: 1, alpha: 0.9).cgColor
    private static let bubbleOutline = CGPath(ellipseIn: CGRect(x: -0.5, y: -0.5, width: 1, height: 1), transform: nil)
    private static let bubbleCyanArc: CGPath = {
        let path = CGMutablePath()
        path.addArc(center: .zero, radius: 0.5, startAngle: -.pi * 0.35, endAngle: .pi * 0.18, clockwise: false)
        return path
    }()
    private static let bubblePinkArc: CGPath = {
        let path = CGMutablePath()
        path.addArc(center: .zero, radius: 0.5, startAngle: .pi * 0.3, endAngle: .pi * 0.88, clockwise: false)
        return path
    }()
    private static let bubbleHighlightArc: CGPath = {
        let path = CGMutablePath()
        path.addArc(center: .zero, radius: 0.36, startAngle: -.pi * 0.87, endAngle: -.pi * 0.58, clockwise: false)
        return path
    }()
    private static let confettiColors = [
        DrawingColor(calibratedRed: 1, green: 0.39, blue: 0.49, alpha: 1),
        DrawingColor(calibratedRed: 1, green: 0.79, blue: 0.28, alpha: 1),
        DrawingColor(calibratedRed: 0.27, green: 0.86, blue: 0.85, alpha: 1),
        DrawingColor(calibratedRed: 0.37, green: 0.65, blue: 1, alpha: 1),
        DrawingColor(calibratedRed: 0.72, green: 0.52, blue: 0.98, alpha: 1),
        DrawingColor(calibratedRed: 1, green: 0.58, blue: 0.8, alpha: 1)
    ].map(\.cgColor)
    private static let confettiPaths = [
        CGPath(rect: CGRect(x: -0.36, y: -0.25, width: 0.72, height: 0.5), transform: nil),
        CGPath(rect: CGRect(x: -0.17, y: -0.48, width: 0.34, height: 0.96), transform: nil),
        CGPath(rect: CGRect(x: -0.31, y: -0.31, width: 0.62, height: 0.62), transform: nil)
    ]
    private static let autumnColors = [
        DrawingColor(calibratedRed: 0.91, green: 0.37, blue: 0.12, alpha: 1),
        DrawingColor(calibratedRed: 0.98, green: 0.65, blue: 0.19, alpha: 1),
        DrawingColor(calibratedRed: 0.74, green: 0.20, blue: 0.14, alpha: 1)
    ].map(\.cgColor)
    private static let petalColors = [
        DrawingColor(calibratedRed: 1, green: 0.77, blue: 0.86, alpha: 1),
        DrawingColor(calibratedRed: 1, green: 0.88, blue: 0.92, alpha: 1),
        DrawingColor(calibratedRed: 0.98, green: 0.60, blue: 0.75, alpha: 1)
    ].map(\.cgColor)
    private static let leafPath: CGPath = {
        let shape = CGMutablePath()
        shape.move(to: CGPoint(x: 0, y: -0.65))
        shape.addCurve(to: CGPoint(x: 0, y: 0.50), control1: CGPoint(x: 0.62, y: -0.25), control2: CGPoint(x: 0.46, y: 0.32))
        shape.addCurve(to: CGPoint(x: 0, y: -0.65), control1: CGPoint(x: -0.52, y: 0.21), control2: CGPoint(x: -0.41, y: -0.26))
        shape.closeSubpath()
        return shape
    }()
    private static let maplePath: CGPath = {
        let shape = CGMutablePath()
        let points: [CGPoint] = [
            .init(x: 0, y: -0.65), .init(x: 0.16, y: -0.28), .init(x: 0.34, y: -0.36),
            .init(x: 0.29, y: -0.04), .init(x: 0.55, y: -0.09), .init(x: 0.35, y: 0.20),
            .init(x: 0.41, y: 0.31), .init(x: 0.08, y: 0.36), .init(x: 0, y: 0.56),
            .init(x: -0.08, y: 0.36), .init(x: -0.41, y: 0.31), .init(x: -0.35, y: 0.20),
            .init(x: -0.55, y: -0.09), .init(x: -0.29, y: -0.04), .init(x: -0.34, y: -0.36),
            .init(x: -0.16, y: -0.28)
        ]
        shape.addLines(between: points)
        shape.closeSubpath()
        return shape
    }()
    private static let petalPath: CGPath = {
        let shape = CGMutablePath()
        // A petal's small notch and tapered base remain legible while tumbling.
        shape.move(to: CGPoint(x: 0, y: 0.60))
        shape.addCurve(to: CGPoint(x: -0.16, y: -0.54), control1: CGPoint(x: -0.57, y: 0.14), control2: CGPoint(x: -0.47, y: -0.64))
        shape.addLine(to: CGPoint(x: 0, y: -0.34))
        shape.addLine(to: CGPoint(x: 0.16, y: -0.54))
        shape.addCurve(to: CGPoint(x: 0, y: 0.60), control1: CGPoint(x: 0.47, y: -0.64), control2: CGPoint(x: 0.57, y: 0.14))
        shape.closeSubpath()
        return shape
    }()

#if !os(macOS)
    var effectsHidden = false
    func drawWindows(in context: CGContext) {}
#else
    private func drawDemo(in context: CGContext) {
        context.setFillColor(DrawingColor(calibratedRed: 0.06, green: 0.10, blue: 0.17, alpha: 1).cgColor)
        context.fill(bounds)
        let light = effectContrast != .standard
        let windowColor = light ? DrawingColor(calibratedWhite: 0.97, alpha: 1)
            : DrawingColor(calibratedRed: 0.13, green: 0.19, blue: 0.28, alpha: 1)
        for surface in simulation.surfaces where surface.id != 0 {
            let rect = CGRect(x: surface.x, y: surface.y, width: surface.width, height: bounds.height * 0.48)
            context.setFillColor(windowColor.cgColor)
            context.addPath(CGPath(roundedRect: rect, cornerWidth: surface.cornerRadius,
                                  cornerHeight: surface.cornerRadius, transform: nil))
            context.fillPath()
            for (index, color) in [DrawingColor.systemRed, .systemYellow, .systemGreen].enumerated() {
                context.setFillColor(color.withAlphaComponent(0.85).cgColor)
                context.fillEllipse(in: CGRect(x: rect.minX + 14 + Double(index) * 14, y: rect.minY + 13, width: 7, height: 7))
            }
            context.setFillColor((light ? DrawingColor.black : .white).withAlphaComponent(0.06).cgColor)
            for index in 0..<3 {
                context.fill(CGRect(x: rect.minX + 16, y: rect.minY + 45 + Double(index) * 20, width: rect.width * (index == 1 ? 0.6 : 0.78), height: 6))
            }
        }
    }
#endif
}

#if os(macOS)
final class WeatherPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isReleasedWhenClosed = false
        isExcludedFromWindowsMenu = true
        setAccessibilityElement(false)
    }
}
#endif
