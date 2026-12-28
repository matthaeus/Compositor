import CoreImage
import Foundation
import simd

/// Filter › Volumetric Beam: a light placed in space behind the layer shines through it, as through a stained-glass
/// window, into hazy air in front of it. Every pixel that isn't clear lets the light through, colored by that pixel,
/// and the beams it makes travel on toward the viewer, seen in perspective. The light is placed on a hemisphere behind
/// the canvas, around its middle: turned by two angles, around the canvas's x axis and its y axis, and `distance` out
/// from the middle. Every length is in the document's pixels, not a share of the canvas, so the beams look the same
/// however big the canvas is.
nonisolated struct VolumetricBeamSettings: Equatable, Sendable {
    /// Where the light is on the hemisphere behind the canvas, in degrees, −85 to 85: turned up (positive) or down
    /// around the canvas's x axis, and right (positive) or left around its y axis. Each is the angle the light is at
    /// seen along that axis, from straight behind the canvas's middle: so 85 and 85 put it far up and to the right,
    /// low over the canvas's corner.
    var angleAroundX: Double = 24
    var angleAroundY: Double = -22
    /// How far from the canvas's middle the light is, 10–10,000 pixels, or infinitely far: near, the rays leave the
    /// layer at steep angles and fan out wide; far, they run nearly parallel, and infinitely far, exactly parallel, as
    /// sunlight does.
    var distance: Double = 881
    /// How thick the air is, 0–500%: how much of the beams' light it catches.
    var haze: Double = 149
    /// How bright the beams are, 0–300%. The layer itself glows as it's painted, with the light of the beams in front of
    /// it added.
    var intensity: Double = 300
    /// How far the rays carry past the layer before the haze takes them, along their own way, 5–5,000 pixels.
    var length: Double = 326
    /// How much of the rays' light the haze diverts off their paths by the time they've gone Length past the layer,
    /// 0–500%, in step with how far they've gone: at 100% a tenth of it a tenth of the way, and all of it by Length; at
    /// 200%, all of it halfway. The light they lose bounces between the haze's particles onto the air around them, so the
    /// beams melt into the glow. At 0 they stay sharp all the way.
    var diffusion: Double = 55
    /// Quality, 1–128: how many points on a Light Size light each step's rays come from, and how many random paths
    /// Diffusion's light is traced along at each step. More make the beams' soft edges and the glow smoother and take
    /// longer. The preview takes one of each, unless it's at full quality.
    var quality: Double = 128
    /// Keep Color in Highlights. On, each color channel stops at full on its own, so the brightest beams keep their
    /// color. Off, light past what its brightest channel can show spills into the others, so it fades evenly toward
    /// white, as light too bright for film does.
    var keepsColor = false
    /// How big the light is, 0–1,000 pixels across: a disk facing the canvas, 0 a point. The nearer
    /// it is, the bigger it looks from the layer, and the softer and wider the beams' edges grow as they go.
    var lightSize: Double = 73
    /// Beam Tint: the light's color. The layer is colored glass, so what comes through is the two multiplied, channel by
    /// channel, as with real light: red light through green glass leaves almost nothing. The lit layer, the beams and
    /// Bloom all follow. White light leaves the layer's colors as they're painted.
    var tint = AdjustmentColor(red: 1, green: 1, blue: 1)
    /// Bloom, 0–200%: the layer's own light glows out around it, the beams' doesn't. Where the light is seen behind the
    /// layer it spills out through it, so that part glows much more, over the disk the light is seen as (Light Size)
    /// and by as much brighter as Intensity makes it.
    var bloom: Double = 0

    var isIdentity: Bool { (haze == 0 || intensity == 0) && bloom == 0 }

    /// The light is infinitely far behind the layer, Light Distance at the top of its slider: its rays all run parallel.
    var isInfinitelyFar: Bool { distance == .infinity }

    static let distanceRange: ClosedRange<Double> = 10...10_000
    static let angleRange: ClosedRange<Double> = -85...85
    static let lengthRange: ClosedRange<Double> = 5...5_000
    static let lightSizeRange: ClosedRange<Double> = 0...1_000

    var normalized: Self {
        var result = self
        result.distance = isInfinitelyFar ? .infinity : ImageAdjustmentPixels.clamp(distance, Self.distanceRange, 881)
        result.angleAroundX = ImageAdjustmentPixels.clamp(angleAroundX, Self.angleRange, 24)
        result.angleAroundY = ImageAdjustmentPixels.clamp(angleAroundY, Self.angleRange, -22)
        result.haze = ImageAdjustmentPixels.clamp(haze, 0...500, 149)
        result.intensity = ImageAdjustmentPixels.clamp(intensity, 0...300, 300)
        result.length = ImageAdjustmentPixels.clamp(length, Self.lengthRange, 326)
        result.diffusion = ImageAdjustmentPixels.clamp(diffusion, 0...500, 55)
        result.quality = ImageAdjustmentPixels.clamp(quality, Self.qualityRange, 128).rounded()
        result.lightSize = ImageAdjustmentPixels.clamp(lightSize, Self.lightSizeRange, 73)
        result.bloom = ImageAdjustmentPixels.clamp(bloom, 0...200, 0)
        if !tint.isValid { result.tint = AdjustmentColor(red: 1, green: 1, blue: 1) }
        return result
    }

    /// The beams at full Haze and Intensity: the share of the light through the layer the air scatters toward the viewer.
    static let fullStrength: Double = 2
    /// The length of beam, in pixels, that scatters `fullStrength` of its light toward the viewer.
    static let strengthLength: Double = 300
    /// How far in front of the canvas the viewer is, in pixels: the lens, which sets how strongly the beams fan out in
    /// perspective. Fixed, rather than a share of the canvas, so a bigger canvas doesn't change the beams.
    static let viewerDistance: Double = 2_000
    /// How far diverted light goes between the haze's particles on average, in pixels, from no Diffusion to 100% (and on
    /// past it, up to 500%): bouncing more, it goes farther before it's seen.
    static let diffusionHop: ClosedRange<Double> = 18...90
    static let qualityRange: ClosedRange<Double> = 1...128
    /// Bloom's glow: the sizes it's spread at (Gaussian sigmas, in pixels) and how much of it each takes.
    static let bloomSpreads: [(Double, CGFloat)] = [(4, 0.5), (16, 0.3), (48, 0.2)]
    /// Where the light is seen behind the layer, at full Intensity, it's this many times as bright as the layer's own
    /// light; over the disk it's seen as, or at least this far around, in pixels.
    static let fullSpill: Double = 6
    static let smallestSpill: Double = 12

    // MARK: Tone curve
    //
    // As film's: light up to the shoulder (a share of full) is shown as it is; past it, brighter light is compressed more
    // and more, so it's never quite full, and the white point (times full) is shown 95% of the way from the shoulder to
    // full. Between them the highlights keep their gradation, rather than all clipping to the same.
    //
    // Past the shoulder the curve is 1 − (1 + s/n)^−n of the way from the shoulder to full, s how far past the shoulder
    // the light is (in the shoulder's remaining room to full): it leaves the shoulder at the same slope it arrives, so no
    // band shows there, and `n` (`tail`) sets how slowly it nears full, found so that the white point lands 95% of the way.

    static let shoulder: Double = 0.5
    static let whitePoint: Double = 4

    /// The curve's `n`.
    static let tail: Double = {
        let s = (whitePoint - shoulder) / (1 - shoulder)
        var low = 0.01, high = 10_000.0
        // (1 + s/n)^−n falls as n grows; find where it's 5%.
        for _ in 0..<60 {
            let n = sqrt(low * high)
            if pow(1 + s / n, -n) > 0.05 { low = n } else { high = n }
        }
        return sqrt(low * high)
    }()

    /// How brightly light `brightness` times full is shown, as a share of full.
    static func toned(_ brightness: Double) -> Double {
        guard brightness > shoulder else { return max(0, brightness) }
        let s = (brightness - shoulder) / (1 - shoulder)
        return shoulder + (1 - shoulder) * (1 - pow(1 + s / tail, -tail))
    }

    /// Linear light as it's shown, as the GPU does it (`shown`): its brightest channel through the curve, keeping its
    /// color; or, unless it keeps its color, turned toward white by as much as the curve took off it.
    func shown(_ light: SIMD3<Double>) -> SIMD3<Double> {
        let brightest = max(light.x, max(light.y, light.z))
        guard brightest > 0 else { return .zero }
        let shown = Self.toned(brightest)
        var hue = light / brightest
        if !keepsColor { hue += (SIMD3(repeating: 1) - hue) * (1 - shown / brightest) }
        return hue * shown
    }

    /// `image` (the layer's pixels, rows top-down from Core Image's top) lit from behind, with the beams in front of it.
    /// The canvas's `center` is in the image's pixels, rows top-down; `scale` is how many of them there are to a
    /// document pixel, for a preview made smaller.
    func apply(to image: CIImage, center: CGPoint, scale: CGFloat) throws -> CIImage {
        let settings = normalized
        guard !settings.isIdentity else { return image }
        return try MetalVolumetricBeam.beams(image, center: center, scale: scale, settings: settings)
            .cropped(to: image.extent)
    }

    // MARK: Where the light is

    /// The way from the canvas's middle to the light: x right, y up, z behind the canvas, away from the viewer.
    var direction: SIMD3<Double> {
        let toward = SIMD3(tan(angleAroundY * .pi / 180), tan(angleAroundX * .pi / 180), 1)
        return toward / simd_length(toward)
    }

    /// Where the light is over the canvas (rows down), and how far behind it, around `center`, in pixels `scale` to each
    /// of the document's. Nil infinitely far.
    func position(center: CGPoint, scale: Double = 1) -> (over: CGPoint, depth: Double)? {
        guard !isInfinitelyFar else { return nil }
        let way = direction, out = distance * scale
        return (CGPoint(x: center.x + way.x * out, y: center.y - way.y * out), way.z * out)
    }

    /// Where the viewer sees the light over the canvas: where the line from the viewer to it crosses the canvas.
    func seen(center: CGPoint, scale: Double = 1) -> CGPoint {
        let way = direction
        let along = SIMD2(way.x, way.y) / way.z
        let reach = Self.seenReach(depth: isInfinitelyFar ? .infinity : way.z * distance) * scale
        return CGPoint(x: center.x + along.x * reach, y: center.y - along.y * reach)
    }

    /// How far from the canvas's middle the light is seen, for each unit it leans out per unit behind: the light is
    /// `depth` behind the canvas and the viewer `viewerDistance` in front, so it's seen nearer the middle than it is.
    private static func seenReach(depth: Double) -> Double {
        depth == .infinity ? viewerDistance : depth * viewerDistance / (viewerDistance + depth)
    }

    /// Infinitely far, the light's a sun: as big in the sky as it is from the farthest Light Distance, so going on to
    /// infinity doesn't change it. This is how far it reaches out from its middle, per unit away (the tangent of half its
    /// angle across).
    var sunRadius: Double { lightSize / 2 / Self.distanceRange.upperBound }

    /// How big the light looks from the viewer, as a radius over the canvas, in document pixels.
    var seenRadius: Double {
        guard !isInfinitelyFar else { return sunRadius * Self.viewerDistance }
        let depth = direction.z * distance
        return lightSize / 2 * Self.viewerDistance / (Self.viewerDistance + depth)
    }

    /// The angles, and the distance, that put the light where the viewer sees it at `point` over the canvas (document
    /// coordinates). The distance stays as it is unless the angles can't reach that far out at it: then the light leans
    /// out as far as they go, and goes back just far enough to be seen there, infinitely far at most.
    func aimed(seeing point: CGPoint, center: CGPoint) -> (x: Double, y: Double, distance: Double) {
        let offset = SIMD2(point.x - center.x, center.y - point.y)
        let off = simd_length(offset)
        guard off > 1e-6 else { return (0, 0, distance) }
        let way = offset / off
        // How far it leans out per unit behind, at most: each angle stops at 85°, so diagonally it goes further.
        let most = tan(Self.angleRange.upperBound * .pi / 180) / max(abs(way.x), abs(way.y))
        // How far out it's seen, leaning `lean` at `distance`: it grows with the lean, so the lean is found by halving.
        func seenAt(_ lean: Double, _ distance: Double) -> Double {
            Self.seenReach(depth: distance == .infinity ? .infinity : distance / (1 + lean * lean).squareRoot()) * lean
        }
        var distance = distance, lean = most
        if seenAt(most, distance) < off {
            // Leaning `most`, it's seen `off` out at V·D·k / (V + D·c), k and c the lean's sine and cosine: solved for D.
            let v = Self.viewerDistance, c = 1 / (1 + most * most).squareRoot(), k = most * c
            let needed = v * k > off * c ? off * v / (v * k - off * c) : .infinity
            distance = needed <= Self.distanceRange.upperBound ? needed.rounded(.up) : .infinity
        }
        if seenAt(most, distance) > off {
            var low = 0.0, high = most
            for _ in 0..<50 {
                let middle = (low + high) / 2
                if seenAt(middle, distance) < off { low = middle } else { high = middle }
            }
            lean = low
        }
        let range = Self.angleRange
        return (min(range.upperBound, max(range.lowerBound, atan(way.y * lean) * 180 / .pi)),
                min(range.upperBound, max(range.lowerBound, atan(way.x * lean) * 180 / .pi)), distance)
    }
}

extension EditorSession {
    /// Volumetric Beam's light, turned on its hemisphere so the viewer sees it at `point` over the canvas (document
    /// coordinates): at the same distance, or farther if it can't be seen there from it.
    func moveVolumetricBeamLight(to point: CGPoint) {
        guard let edit = filterEdit, edit.kind == .volumetricBeam, !edit.committing, let document else { return }
        var settings = edit.settings
        let aimed = settings.volumetricBeam.aimed(seeing: point, center: CGPoint(x: document.size.width / 2, y: document.size.height / 2))
        settings.volumetricBeam.angleAroundX = aimed.x
        settings.volumetricBeam.angleAroundY = aimed.y
        settings.volumetricBeam.distance = aimed.distance
        updateFilter(settings, preview: edit.preview)
    }

    /// Opens the app's color picker on Volumetric Beam's tint.
    func openVolumetricBeamTintPicker() {
        guard canEditPalette, colorPicker == nil, let edit = filterEdit, edit.kind == .volumetricBeam, !edit.committing else { return }
        let value = edit.settings.volumetricBeam.tint
        colorPicker = ColorPickerState(target: .volumetricBeam, original: PaletteColor(red: value.red, green: value.green, blue: value.blue))
    }
    func previewVolumetricBeamTint() {
        guard let colorPicker, case .volumetricBeam = colorPicker.target else { return }
        setVolumetricBeamTint(colorPicker.color)
    }
    /// The tint as the color picker has it, or as it was before it opened (`closeColorPicker`).
    func setVolumetricBeamTint(_ color: PaletteColor) {
        guard let edit = filterEdit, edit.kind == .volumetricBeam, !edit.committing else { return }
        var settings = edit.settings
        settings.volumetricBeam.tint = AdjustmentColor(color)
        guard settings != edit.settings else { return }
        updateFilter(settings, preview: edit.preview)
    }
}

extension FilterEdit {
    /// Volumetric Beam's room: the whole canvas, as the beams fanning out toward the viewer may reach anywhere on it.
    /// A layer too small for that grid (one scaled up a long way) gets a quarter of its longer side on each side instead.
    func growForBeams(canvas: CGRect) throws {
        let toPixels = BrushRaster.pixelToDocument(transform, width: original.image.width, height: original.image.height).inverted()
        do { try grow(to: canvas.applying(toPixels).integral) } catch {
            try grow(by: CGFloat(max(original.image.width, original.image.height)) / 4)
        }
    }
}
