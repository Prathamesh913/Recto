import SwiftUI
import UIKit
import RectoCore

/// Visual state for a single literal 3D dice toss played over the Library Reel.
struct ActiveDiceRoll: Equatable {
    let id = UUID()
    let landedFace: Int
    let startTime: Date
    let duration: TimeInterval
    let style: DiceRollAnimationStyle

    init(
        landedFace: Int,
        startTime: Date,
        duration: TimeInterval,
        style: DiceRollAnimationStyle = .dieDrivesReel
    ) {
        self.landedFace = landedFace
        self.startTime = startTime
        self.duration = duration
        self.style = style
    }
}

/// Pure SwiftUI `Canvas` 3D tumbling die overlay with a watertight solid bevel
/// core, perspective-projected rounded faces, directional matte shading,
/// recessed accent pips, a parabolic throw arc from the top-right dice button,
/// decaying table bounces, and a soft radial-gradient contact shadow.
struct LibraryDiceRollOverlay: View {
    let roll: ActiveDiceRoll
    let isExiting: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isDark: Bool { colorScheme == .dark }

    private var backdropOpacity: Double {
        switch roll.style {
        case .dieDrivesReel: return isDark ? 0.22 : 0.12
        case .throwAndReveal: return isDark ? 0.18 : 0.08
        case .reelSpin: return 0
        }
    }

    var body: some View {
        ZStack {
            Color.black
                .opacity(isExiting ? 0 : backdropOpacity)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            TimelineView(.animation(paused: reduceMotion)) { timeline in
                let elapsed = timeline.date.timeIntervalSince(roll.startTime)
                let t = max(0, min(elapsed / max(roll.duration, 0.001), 1))
                let pose = DicePhysics.pose(
                    at: t,
                    landedFace: roll.landedFace,
                    style: roll.style
                )

                GeometryReader { proxy in
                    let center = CGPoint(x: proxy.size.width * 0.5, y: proxy.size.height * 0.42)
                    let dieRadius = min(max(proxy.size.width * 0.105, 36), 44)
                    let originOffset = CGPoint(
                        x: proxy.size.width * 0.34,
                        y: -proxy.size.height * 0.34
                    )

                    Canvas { context, _ in
                        let groundX = center.x + originOffset.x * pose.horizontalRemaining
                        let groundY = center.y + originOffset.y * pose.horizontalRemaining + dieRadius * 1.15
                        let lift = pose.bounceHeight * dieRadius * 1.85

                        // Soft radial-gradient contact shadow (no offscreen blur pass).
                        let shadowScale = 1.0 + pose.bounceHeight * 0.55
                        let shadowAlpha = (isDark ? 0.58 : 0.32) * (1.0 - min(pose.bounceHeight * 0.55, 0.68))
                        let shadowW = dieRadius * 2.55 * shadowScale
                        let shadowH = dieRadius * 0.85 * shadowScale
                        let shadowCenter = CGPoint(x: groundX, y: groundY + pose.bounceHeight * 8)
                        var shadowTransform = CGAffineTransform.identity
                        shadowTransform = shadowTransform.translatedBy(x: shadowCenter.x, y: shadowCenter.y)
                        shadowTransform = shadowTransform.scaledBy(x: 1, y: shadowH / max(shadowW, 1))
                        shadowTransform = shadowTransform.translatedBy(x: -shadowCenter.x, y: -shadowCenter.y)
                        let gradient = Gradient(colors: [
                            .black.opacity(shadowAlpha),
                            .black.opacity(shadowAlpha * 0.42),
                            .clear,
                        ])
                        context.drawLayer { layer in
                            layer.concatenate(shadowTransform)
                            layer.fill(
                                Path(ellipseIn: CGRect(
                                    x: shadowCenter.x - shadowW * 0.5,
                                    y: shadowCenter.y - shadowW * 0.5,
                                    width: shadowW,
                                    height: shadowW
                                )),
                                with: .radialGradient(
                                    gradient,
                                    center: shadowCenter,
                                    startRadius: 0,
                                    endRadius: shadowW * 0.5
                                )
                            )
                        }

                        // Draw the watertight 3D cube centered above its ground point.
                        let dieCenter = CGPoint(
                            x: groundX,
                            y: center.y + originOffset.y * pose.horizontalRemaining - lift
                        )
                        DiceCubeRenderer.draw(
                            in: &context,
                            center: dieCenter,
                            halfSize: dieRadius * pose.scale,
                            rotation: pose.rotation,
                            isDark: isDark,
                            accent: RectoColors.accent
                        )
                    }
                }
            }
            .scaleEffect(isExiting && !reduceMotion ? 0.90 : 1.0)
            .opacity(isExiting ? 0 : 1)
        }
        .animation(
            reduceMotion
                ? .easeOut(duration: 0.16)
                : .timingCurve(0.23, 1, 0.32, 1, duration: 0.15),
            value: isExiting
        )
        .transition(.opacity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Throw & Bounce Physics

enum DicePhysics {
    struct Pose {
        let horizontalRemaining: CGFloat
        let bounceHeight: CGFloat
        let rotation: SIMD3<Double>
        let scale: CGFloat
    }

    /// Normalized timestamps for each table impact across the full roll duration.
    static let impactFractions: [Double] = DicePhysics.impactFractions(for: .dieDrivesReel)

    static func impactFractions(for style: DiceRollAnimationStyle) -> [Double] {
        switch style {
        case .dieDrivesReel: return [0.28, 0.56, 0.78, 0.92]
        case .throwAndReveal: return [0.46, 0.84]
        case .reelSpin: return []
        }
    }

    static func pose(
        at t: Double,
        landedFace: Int,
        style: DiceRollAnimationStyle = .dieDrivesReel
    ) -> Pose {
        let clamped = max(0, min(t, 1))
        let target = targetEuler(for: landedFace)
        let extraX = Double.pi * 4.0
        let extraY = Double.pi * (landedFace.isMultiple(of: 2) ? 6.0 : 4.0)
        let extraZ = Double.pi * 2.0
        let restZ = (landedFace.isMultiple(of: 2) ? -0.09 : 0.09)

        switch style {
        case .dieDrivesReel:
            // Throw travel from the top-right dice button into the center of the Reel.
            let travelRaw = min(clamped / 0.72, 1)
            let horizontalRemaining = CGFloat(pow(1 - travelRaw, 2.15))

            // Parabolic drop + 3 decaying bounces synced to finish with the roll.
            let bounceHeight: CGFloat
            if clamped < 0.28 {
                let u = clamped / 0.28
                bounceHeight = CGFloat(max(0, 1 - u * u))
            } else if clamped < 0.56 {
                let u = (clamped - 0.28) / 0.28
                bounceHeight = CGFloat(4 * u * (1 - u) * 0.72)
            } else if clamped < 0.78 {
                let u = (clamped - 0.56) / 0.22
                bounceHeight = CGFloat(4 * u * (1 - u) * 0.30)
            } else if clamped < 0.92 {
                let u = (clamped - 0.78) / 0.14
                bounceHeight = CGFloat(4 * u * (1 - u) * 0.09)
            } else {
                bounceHeight = 0
            }

            // Spin continuously across all bounces using a 2.2 power ease-out so
            // the die never freezes early before the final book lands.
            let spinT = min(clamped / 0.92, 1)
            let spinEase = 1 - pow(1 - spinT, 2.2)

            let rx = target.x - extraX * (1 - spinEase)
            let ry = target.y - extraY * (1 - spinEase)
            let rz = restZ - extraZ * (1 - spinEase)

            let scale: CGFloat
            if clamped < 0.28 {
                scale = CGFloat(0.46 + 0.59 * (clamped / 0.28))
            } else if clamped < 0.92 {
                scale = 1.0 + bounceHeight * 0.06
            } else {
                let u = (clamped - 0.92) / 0.08
                scale = CGFloat(1.0 + sin(u * Double.pi) * 0.06)
            }

            return Pose(
                horizontalRemaining: horizontalRemaining,
                bounceHeight: bounceHeight,
                rotation: SIMD3<Double>(rx, ry, rz),
                scale: scale
            )

        case .throwAndReveal:
            // Fast travel into the center that settles well before the landing.
            let travelRaw = min(clamped / 0.62, 1)
            let horizontalRemaining = CGFloat(pow(1 - travelRaw, 2.15))

            // Snappy drop + one crisp bounce, then settle.
            let bounceHeight: CGFloat
            if clamped < 0.46 {
                let u = clamped / 0.46
                bounceHeight = CGFloat(max(0, 1 - u * u))
            } else if clamped < 0.84 {
                let u = (clamped - 0.46) / 0.38
                bounceHeight = CGFloat(4 * u * (1 - u) * 0.48)
            } else {
                bounceHeight = 0
            }

            let spinT = min(clamped / 0.84, 1)
            let spinEase = 1 - pow(1 - spinT, 2.2)
            let rx = target.x - extraX * (1 - spinEase)
            let ry = target.y - extraY * (1 - spinEase)
            let rz = restZ - extraZ * (1 - spinEase)

            let scale: CGFloat
            if clamped < 0.46 {
                scale = CGFloat(0.46 + 0.59 * (clamped / 0.46))
            } else if clamped < 0.84 {
                scale = 1.0 + bounceHeight * 0.06
            } else {
                scale = 1.0
            }

            return Pose(
                horizontalRemaining: horizontalRemaining,
                bounceHeight: bounceHeight,
                rotation: SIMD3<Double>(rx, ry, rz),
                scale: scale
            )

        case .reelSpin:
            // No 3D die is presented for this style; keep a clean settled pose.
            return Pose(
                horizontalRemaining: 0,
                bounceHeight: 0,
                rotation: SIMD3<Double>(target.x, target.y, restZ),
                scale: 1.0
            )
        }
    }

    /// Euler angles (Rx, Ry, Rz) that rotate each standard die face (opposite
    /// faces sum to 7) straight toward the viewer (`+Z`).
    private static func targetEuler(for face: Int) -> SIMD3<Double> {
        switch face {
        case 2: return SIMD3<Double>(-Double.pi / 2, 0, 0)
        case 3: return SIMD3<Double>(0, -Double.pi / 2, 0)
        case 4: return SIMD3<Double>(0, Double.pi / 2, 0)
        case 5: return SIMD3<Double>(Double.pi / 2, 0, 0)
        case 6: return SIMD3<Double>(0, Double.pi, 0)
        default: return SIMD3<Double>(0, 0, 0)
        }
    }
}

// MARK: - 3D Perspective Cube Renderer

private enum DiceCubeRenderer {
    private struct FaceDef {
        let value: Int
        let normal: SIMD3<Double>
        let u: SIMD3<Double>
        let v: SIMD3<Double>
    }

    /// Right-handed standard die layout (opposite faces sum to 7; screen Y down).
    private static let faces: [FaceDef] = [
        FaceDef(value: 1, normal: .init(0, 0, 1),  u: .init(1, 0, 0),  v: .init(0, 1, 0)),
        FaceDef(value: 6, normal: .init(0, 0, -1), u: .init(-1, 0, 0), v: .init(0, 1, 0)),
        FaceDef(value: 3, normal: .init(1, 0, 0),  u: .init(0, 0, -1), v: .init(0, 1, 0)),
        FaceDef(value: 4, normal: .init(-1, 0, 0), u: .init(0, 0, 1),  v: .init(0, 1, 0)),
        FaceDef(value: 5, normal: .init(0, 1, 0),  u: .init(1, 0, 0),  v: .init(0, 0, -1)),
        FaceDef(value: 2, normal: .init(0, -1, 0), u: .init(1, 0, 0),  v: .init(0, 0, 1)),
    ]

    /// Precomputed full face quad corners (watertight bevel backing behind each
    /// rounded inset face so oblique angles never show gaps or slivers).
    private static let fullQuadCorners: [CGPoint] = [
        .init(x: -1.0, y: -1.0),
        .init(x: 1.0, y: -1.0),
        .init(x: 1.0, y: 1.0),
        .init(x: -1.0, y: 1.0),
    ]

    /// Precomputed rounded inset face polygon (zero per-frame allocation).
    private static let roundedFacePoints: [CGPoint] = {
        let half = 0.93
        let r = 0.21
        let arcSteps = 4
        let inner = half - r
        let corners: [(cx: Double, cy: Double, start: Double)] = [
            (inner, -inner, -Double.pi / 2),
            (inner, inner, 0),
            (-inner, inner, Double.pi / 2),
            (-inner, -inner, Double.pi),
        ]
        var pts: [CGPoint] = []
        pts.reserveCapacity(corners.count * (arcSteps + 1))
        for corner in corners {
            for s in 0...arcSteps {
                let a = corner.start + (Double(s) / Double(arcSteps)) * (Double.pi / 2)
                pts.append(CGPoint(x: corner.cx + cos(a) * r, y: corner.cy + sin(a) * r))
            }
        }
        return pts
    }()

    /// Precomputed unit circle offsets for projected pips.
    private static let unitCirclePoints: [CGPoint] = {
        let segments = 12
        return (0..<segments).map { s in
            let angle = (Double(s) / Double(segments)) * Double.pi * 2
            return CGPoint(x: cos(angle), y: sin(angle))
        }
    }()

    private static let lightDir: SIMD3<Double> = {
        let raw = SIMD3<Double>(-0.32, -0.52, 0.80)
        let len = (raw.x * raw.x + raw.y * raw.y + raw.z * raw.z).squareRoot()
        return raw / len
    }()

    private static func pipCoordinates(for value: Int) -> [CGPoint] {
        let d: CGFloat = 0.49
        switch value {
        case 1: return [.zero]
        case 2: return [.init(x: -d, y: -d), .init(x: d, y: d)]
        case 3: return [.init(x: -d, y: -d), .zero, .init(x: d, y: d)]
        case 4: return [.init(x: -d, y: -d), .init(x: d, y: -d), .init(x: -d, y: d), .init(x: d, y: d)]
        case 5: return [.init(x: -d, y: -d), .init(x: d, y: -d), .zero, .init(x: -d, y: d), .init(x: d, y: d)]
        case 6: return [
            .init(x: -d, y: -d), .init(x: d, y: -d),
            .init(x: -d, y: 0),  .init(x: d, y: 0),
            .init(x: -d, y: d),  .init(x: d, y: d),
        ]
        default: return [.zero]
        }
    }

    static func draw(
        in context: inout GraphicsContext,
        center: CGPoint,
        halfSize: CGFloat,
        rotation: SIMD3<Double>,
        isDark: Bool,
        accent: Color
    ) {
        let focal: Double = 4.6
        let cx = cos(rotation.x), sx = sin(rotation.x)
        let cy = cos(rotation.y), sy = sin(rotation.y)
        let cz = cos(rotation.z), sz = sin(rotation.z)

        func rotate(_ p: SIMD3<Double>) -> SIMD3<Double> {
            let p1 = SIMD3<Double>(p.x, p.y * cx - p.z * sx, p.y * sx + p.z * cx)
            let p2 = SIMD3<Double>(p1.x * cy + p1.z * sy, p1.y, -p1.x * sy + p1.z * cy)
            return SIMD3<Double>(p2.x * cz - p2.y * sz, p2.x * sz + p2.y * cz, p2.z)
        }

        func project(_ p: SIMD3<Double>) -> CGPoint {
            let scale = focal / max(focal - p.z, 0.4)
            return CGPoint(
                x: center.x + CGFloat(p.x * scale) * halfSize,
                y: center.y + CGFloat(p.y * scale) * halfSize
            )
        }

        // Back-face cull and depth-sort visible faces.
        let visible: [(face: FaceDef, normal: SIMD3<Double>)] = faces
            .map { (face: $0, normal: rotate($0.normal)) }
            .filter { $0.normal.z > 0.001 }
            .sorted { $0.normal.z < $1.normal.z }

        // Pass 1: draw watertight bevel quads matching the full cube bounds so
        // rotating corners never expose hollow gaps or opposite-face slivers.
        let bevelColor = isDark
            ? Color(red: 0.08, green: 0.075, blue: 0.07)
            : Color(red: 0.78, green: 0.74, blue: 0.68)
        for entry in visible {
            let face = entry.face
            var quad = Path()
            for (idx, lp) in fullQuadCorners.enumerated() {
                let world = face.normal + face.u * Double(lp.x) + face.v * Double(lp.y)
                let pt = project(rotate(world))
                if idx == 0 { quad.move(to: pt) } else { quad.addLine(to: pt) }
            }
            quad.closeSubpath()
            context.fill(quad, with: .color(bevelColor))
        }

        // Pass 2: draw shaded rounded faces & recessed pips on top.
        for entry in visible {
            let face = entry.face
            let normal = entry.normal
            let brightness = max(0, min(normal.x * lightDir.x + normal.y * lightDir.y + normal.z * lightDir.z, 1))

            let faceColor: Color
            let strokeColor: Color
            if isDark {
                let base = 0.14 + brightness * 0.15
                faceColor = Color(red: base * 1.02, green: base * 0.99, blue: base * 0.96)
                strokeColor = Color.white.opacity(0.14 + brightness * 0.12)
            } else {
                let r = 0.89 + brightness * 0.10
                let g = 0.86 + brightness * 0.10
                let b = 0.81 + brightness * 0.10
                faceColor = Color(red: r, green: g, blue: b)
                strokeColor = Color.black.opacity(0.08 + (1 - brightness) * 0.10)
            }

            var path = Path()
            for (idx, lp) in roundedFacePoints.enumerated() {
                let world = face.normal + face.u * Double(lp.x) + face.v * Double(lp.y)
                let pt = project(rotate(world))
                if idx == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            path.closeSubpath()

            context.fill(path, with: .color(faceColor))
            context.stroke(path, with: .color(strokeColor), lineWidth: 0.75)

            let pipRadius = 0.175
            let pipColor = face.value == 1
                ? accent
                : (isDark ? Color(red: 0.95, green: 0.93, blue: 0.89).opacity(0.92) : Color(red: 0.12, green: 0.11, blue: 0.10).opacity(0.90))
            let pipRimColor = isDark ? Color.black.opacity(0.32) : Color.white.opacity(0.28)

            for pip in pipCoordinates(for: face.value) {
                var pipPath = Path()
                let effectiveRadius = face.value == 1 ? pipRadius * 1.24 : pipRadius
                for (s, unit) in unitCirclePoints.enumerated() {
                    let lx = Double(pip.x) + Double(unit.x) * effectiveRadius
                    let ly = Double(pip.y) + Double(unit.y) * effectiveRadius
                    let world = face.normal + face.u * lx + face.v * ly
                    let pt = project(rotate(world))
                    if s == 0 { pipPath.move(to: pt) } else { pipPath.addLine(to: pt) }
                }
                pipPath.closeSubpath()
                context.fill(pipPath, with: .color(pipColor))
                context.stroke(pipPath, with: .color(pipRimColor), lineWidth: 0.5)
            }
        }
    }
}

/// Bounce-synced haptic impacts for the physical dice toss.
@MainActor
final class DiceBounceHaptics {
    private let heavy = UIImpactFeedbackGenerator(style: .heavy)
    private let medium = UIImpactFeedbackGenerator(style: .medium)
    private let light = UIImpactFeedbackGenerator(style: .light)

    func prepare(enabled: Bool) {
        guard enabled else { return }
        heavy.prepare()
        medium.prepare()
        light.prepare()
    }

    func impact(bounceIndex: Int, enabled: Bool) {
        guard enabled else { return }
        switch bounceIndex {
        case 0: heavy.impactOccurred(intensity: 0.95)
        case 1: medium.impactOccurred(intensity: 0.72)
        case 2: light.impactOccurred(intensity: 0.55)
        default: light.impactOccurred(intensity: 0.40)
        }
    }
}
