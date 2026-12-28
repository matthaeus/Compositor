import AppKit
import SwiftUI

/// Volumetric Beam's panel, inside `FilterSheet`: its sliders, laid out as the other filters' are.
extension FilterSheet {
    @ViewBuilder var volumetricBeamControls: some View {
        beamHeader
        control("Angle Around X", \.volumetricBeam.angleAroundX, range: VolumetricBeamSettings.angleRange, unit: "°", decimals: 0, logarithmic: false)
            .help("How far the light is turned up (positive) or down around the canvas's horizontal axis. Click the canvas to aim the light at a point")
        control("Angle Around Y", \.volumetricBeam.angleAroundY, range: VolumetricBeamSettings.angleRange, unit: "°", decimals: 0, logarithmic: false)
            .help("How far the light is turned right (positive) or left around the canvas's vertical axis. Click the canvas to aim the light at a point")
        lightDistanceControl()
            .help("How far the light is from the canvas's middle, along its angles: near, the rays leave the layer at steep angles and fan out wide; far, they run nearly parallel. At the top of the slider it's infinitely far, and they run exactly parallel")
        control("Light Size (0 = point)", \.volumetricBeam.lightSize, range: VolumetricBeamSettings.lightSizeRange, unit: "px", decimals: 0, logarithmic: false)
            .help("How big the light is, across, in pixels: 0 is a point. The nearer it is, the bigger it looks, and the softer and wider the beams' edges grow. Infinitely far, it's a sun, as big in the sky as it is at 10,000 px: the beams run parallel, their edges softening as they go")
        control("Intensity", \.volumetricBeam.intensity, range: 0...300, unit: "%", decimals: 0, logarithmic: false)
            .help("How bright the beams are. The layer itself keeps its painted colors until the beams in front of it add their light, brightening it and, in the brightest parts, turning it toward white unless Keep Color in Highlights is on")
        control("Length", \.volumetricBeam.length, range: VolumetricBeamSettings.lengthRange, unit: "px", decimals: 0, logarithmic: true)
            .help("How far the rays carry past the layer, along their way, before the haze takes them")
        control("Diffusion", \.volumetricBeam.diffusion, range: 0...500, unit: "%", decimals: 0, logarithmic: false)
            .help("How much of the beams' light the haze has diverted into a glow by the time they reach Length, more the farther they go: at 100% it's all gone by Length, at 200% halfway there. At 0 they stay sharp")
        control("Bloom", \.volumetricBeam.bloom, range: 0...200, unit: "%", decimals: 0, logarithmic: false)
            .help("How much the layer's own colors glow out around it; the beams don't. Where the light is behind the layer it spills out through it, so that part glows much more: over more of it with a bigger light, and more with Intensity")
        control("Haze", \.volumetricBeam.haze, range: 0...500, unit: "%", decimals: 0, logarithmic: false)
            .help("How thick the air is: thicker air catches more of the beams' light")
        control("Quality", \.volumetricBeam.quality, range: VolumetricBeamSettings.qualityRange, unit: "", decimals: 0, logarithmic: false)
            .help("How smooth the beams' soft edges (for a light bigger than a point) and Diffusion's glow are: more look smoother and take longer. The preview always takes the roughest, so it keeps up with the sliders")
        Toggle("Keep Color in Highlights", isOn: flag(\.volumetricBeam.keepsColor))
            .help("On, the brightest beams keep their color as their highlights are compressed. Off, they fade toward white by as much as is taken off them, as on film")
    }

    /// As Volumetric Light's: how to move the light, with the light's color beside it, a swatch that opens the app's
    /// color picker.
    private var beamHeader: some View {
        let tint = settings.volumetricBeam.tint
        return HStack(spacing: 8) {
            Text("Click or drag on the canvas to move the light")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button { session.openVolumetricBeamTintPicker() } label: {
                ColorSwatch(color: Color(.sRGB, red: tint.red, green: tint.green, blue: tint.blue))
            }
            .buttonStyle(.plain)
            .help("The light's color. It shines through the layer as through colored glass, so the glass passes only what the light has of its own color: red light through green glass leaves almost nothing. White leaves the layer's colors as painted")
        }
    }

    /// Volumetric Beam's Light Distance: as the other sliders, but at the top of its slider, or typed past it, the light
    /// is infinitely far, shown as ∞.
    private func lightDistanceControl() -> some View {
        let range = VolumetricBeamSettings.distanceRange
        let key = \FilterSettings.volumetricBeam.distance
        let infinite = settings[keyPath: key] == .infinity
        return HStack(spacing: 10) {
            Text("Light Distance").fixedSize()
                .background(GeometryReader { Color.clear.preference(key: LabelWidthKey.self, value: $0.size.width) })
                .frame(width: labelWidth, alignment: .leading)
            AppSlider(value: Binding(get: { log(min(range.upperBound, settings[keyPath: key])) },
                                     set: { value in
                                         update { $0[keyPath: key] = value >= log(range.upperBound) - 1e-6 ? .infinity : exp(value).rounded() }
                                     }),
                      in: log(range.lowerBound)...log(range.upperBound))
            // The unit's kept in place when ∞ hides it, so the row doesn't change width.
            HStack(spacing: 2) {
                TextField("Light Distance", text: Binding(
                    get: { infinite ? "∞" : String(Int(settings[keyPath: key].rounded())) },
                    set: { text in
                        let typed = text.trimmingCharacters(in: .whitespaces)
                        if typed == "∞" || typed.lowercased().hasPrefix("inf") {
                            update { $0[keyPath: key] = .infinity }
                        } else if let value = Double(typed) {
                            update { $0[keyPath: key] = value >= range.upperBound ? .infinity : max(range.lowerBound, value.rounded()) }
                        }
                    }))
                    .frame(width: 56).textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing)
                Text("px").opacity(infinite ? 0 : 1).frame(width: Self.unitWidth, alignment: .leading)
            }
        }
    }
}

/// Volumetric Beam's light on the canvas while its panel is open, where the viewer sees it.
extension TransformOverlay {
    /// The light's middle, in view coordinates.
    var volumetricBeamLight: CGPoint? {
        guard let edit = session.filterEdit, edit.kind == .volumetricBeam, let document = session.document else { return nil }
        let center = edit.settings.volumetricBeam.seen(center: CGPoint(x: document.size.width / 2, y: document.size.height / 2))
        return session.viewport.viewPoint(from: center, documentSize: document.size)
    }

    /// Light Size: the light as big as it looks from the viewer, dashed, under its crosshair. Nothing for a point light.
    func drawVolumetricBeamLightSize() {
        guard let edit = session.filterEdit, edit.kind == .volumetricBeam, let document = session.document,
              let context = NSGraphicsContext.current?.cgContext else { return }
        let beam = edit.settings.volumetricBeam
        let center = beam.seen(center: CGPoint(x: document.size.width / 2, y: document.size.height / 2))
        let at = session.viewport.viewPoint(from: center, documentSize: document.size)
        let edge = session.viewport.viewPoint(from: CGPoint(x: center.x + beam.seenRadius, y: center.y), documentSize: document.size)
        let radius = hypot(edge.x - at.x, edge.y - at.y)
        guard radius > 0.5 else { return }
        let disk = CGRect(x: at.x - radius, y: at.y - radius, width: radius * 2, height: radius * 2)
        context.saveGState()
        context.setFillColor(NSColor.white.withAlphaComponent(0.08).cgColor)
        context.fillEllipse(in: disk)
        context.setLineDash(phase: 0, lengths: [4, 3])
        for (width, color) in [(3.0, NSColor.black.withAlphaComponent(0.5)), (1.0, NSColor.white.withAlphaComponent(0.9))] {
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(width)
            context.strokeEllipse(in: disk)
        }
        context.restoreGState()
    }
}
