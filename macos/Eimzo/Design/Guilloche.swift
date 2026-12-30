import CryptoKit
import SwiftUI

/// The engraved rosette a key is recognised by.
///
/// Banknotes, passports and paper certificates carry guilloché because it is hard to copy and
/// easy to tell apart at a glance. Every number in this one comes from the key's own hash, so a
/// key always draws the same figure and two different keys draw different ones.
///
/// Built the way an engraving lathe builds it: concentric rings, each a single wave repeated at
/// evenly spaced phases, so the lines weave into a lattice with clean scalloped edges. Every wave
/// count is a multiple of `symmetry`, which is what keeps the whole figure exactly symmetrical.
struct Guilloche: Equatable, Sendable {
    struct Ring: Equatable, Sendable {
        /// Centre line and half-width, as fractions of the radius.
        let middle: Double
        let width: Double
        let waves: Int
        let strands: Int
        /// How far the ring's edges scallop.
        let scallop: Double
        let flip: Double
    }

    let symmetry: Int
    let rings: [Ring]

    /// The app's own figure, on its icon and wherever there is no key to show. Drawn by hand
    /// rather than from a hash.
    static let brand = Guilloche(symmetry: 12, rings: [
        Ring(middle: 0.74, width: 0.22, waves: 24, strands: 6, scallop: 0.018, flip: 1),
        Ring(middle: 0.37, width: 0.14, waves: 12, strands: 6, scallop: 0.012, flip: 1),
    ])

    init(symmetry: Int, rings: [Ring]) {
        self.symmetry = symmetry
        self.rings = rings
    }

    init(seed: String) {
        let bytes = Array(SHA256.hash(data: Data(seed.utf8)))
        func pick(_ index: Int, _ count: Int) -> Int { Int(bytes[index]) % count }
        func unit(_ index: Int) -> Double { Double(bytes[index]) / 255 }

        let symmetry = 6 + pick(0, 7)
        self.symmetry = symmetry
        let split = 0.50 + unit(1) * 0.12
        rings = [
            Ring(middle: (split + 0.93) / 2, width: (0.93 - split) / 2 + 0.03, waves: symmetry * (1 + pick(2, 3)),
                 strands: 12 + pick(3, 4) * 2, scallop: 0.022 + unit(4) * 0.03, flip: 1),
            Ring(middle: (0.24 + split) / 2, width: (split - 0.24) / 2 + 0.02, waves: symmetry * (1 + pick(5, 2)),
                 strands: 8 + pick(6, 4) * 2, scallop: 0.015 + unit(7) * 0.03, flip: pick(8, 2) == 0 ? 1 : -1),
            Ring(middle: 0.16, width: 0.05 + unit(9) * 0.03, waves: symmetry, strands: 4, scallop: 0.01, flip: 1),
        ]
    }

    /// Every strand to draw. `.seal` is the same figure's symmetry in a single sparse ring, for
    /// sizes where the full lattice would close up into a grey disc.
    func strands(detail: Detail) -> [(ring: Ring, phase: Double)] {
        switch detail {
        case .full:
            rings.flatMap { ring in (0..<ring.strands).map { (ring, Double($0) / Double(ring.strands)) } }
        case .seal:
            [Ring(middle: 0.66, width: 0.29, waves: symmetry, strands: 4, scallop: 0, flip: 1)]
                .flatMap { ring in (0..<ring.strands).map { (ring, Double($0) / Double(ring.strands)) } }
        }
    }

    enum Detail { case full, seal }

    /// One closed strand, or only its first `progress` part while the figure is being drawn.
    func path(_ ring: Ring, phase: Double, progress: Double = 1, in rect: CGRect) -> Path {
        let radius = min(rect.width, rect.height) / 2
        let shift = phase * 2 * .pi
        let steps = max(240, ring.waves * 24)
        var path = Path()
        for step in 0...max(1, Int(Double(steps) * min(1, max(0, progress)))) {
            let angle = Double(step) / Double(steps) * 2 * .pi
            let edge = cos(Double(symmetry) * angle) * ring.flip
            let wave = sin(Double(ring.waves) * angle + shift)
            let reach = radius * (ring.middle + ring.scallop * edge + ring.width * (1 + 0.18 * edge) * wave * 0.88)
            let point = CGPoint(x: rect.midX + reach * sin(angle), y: rect.midY - reach * cos(angle))
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        if progress >= 1 { path.closeSubpath() }
        return path
    }
}

/// The rosette, in hairlines of the current foreground style.
struct GuillocheView: View, Animatable {
    let figure: Guilloche
    var detail = Guilloche.Detail.full
    var lineWidth: CGFloat = 0.5
    /// 0 is an empty plate, 1 the finished engraving.
    var progress: Double = 1

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: lineWidth, dy: lineWidth)
            for strand in figure.strands(detail: detail) {
                let path = figure.path(strand.ring, phase: strand.phase, progress: progress, in: rect)
                context.stroke(path, with: .foreground, lineWidth: lineWidth)
            }
        }
        .accessibilityHidden(true)
    }
}
