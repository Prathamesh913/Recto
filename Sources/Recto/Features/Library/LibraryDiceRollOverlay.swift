import SwiftUI
import UIKit

/// Visual state for a single literal 3D dice toss played over the Library Reel.
struct ActiveDiceRoll: Equatable {
    let id = UUID()
    let landedFace: Int
    let startTime: Date
    let duration: TimeInterval
}

/// Pure SwiftUI `Canvas` 3D tumbling die overlay with perspective-projected
/// rounded faces, directional matte shading, recessed accent pips, a parabolic
/// throw arc from the top-right dice button, decaying table bounces, and a
/// dynamic contact shadow.
struct LibraryDiceRollOverlay: View {
    let roll: ActiveDiceRoll
    let isVisible: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        ZStack {
            Color.black
                .opacity(isDark ? 0.38 : 0.22)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            TimelineView(.animation(paused: reduceMotion)) { timeline in
                let elapsed = timeline.date.timeIntervalSince(roll.startTime)
                let t = max(0, min(elapsed / max(roll.duration, 0.001), 1))
                let pose = DicePhysics.pose(at: t, landedFace: roll.landedFace)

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

                        // Dynamic contact shadow — shrinks & sharpens on impact,
                        // softens & widens as the die arcs upward.
                        let shadowScale = 1.0 + pose.bounceHeight * 0.55
                        let shadowAlpha = (isDark ? 0.62 : 0.34) * (1.0 - min(pose.bounceHeight * 0.55, 0.68))
                        let shadowW = dieRadius * 2.15 * shadowScale
                        let shadowH = dieRadius * 0.62 * shadowScale
                        let shadowRect = CGRect(
                            x: groundX - shadowW * 0.5,
                            y: groundY - shadowH * 0.5 + pose.bounceHeight * 8,
                            width: shadowW,
                            height: shadowH
                        )
                        context.drawLayer { layer in
                            layer.addFilter(.blur(radius: 5 + pose.bounceHeight * 8))
                            layer.fill(
                                Path(ellipseIn: shadowRect),
                                with: .color(.black.opacity(shadowAlpha))
                            )
                        }

                        // Draw the 3D cube centered above its ground point.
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
        }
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

    /// Normalized timestamps for each table impact (sum ≈ 1.45 s roll).
    static let impactFractions: [Double] = [0.28, 0.56, 0.78, 0.89]

    static func pose(at t: Double, landedFace: Int) -> Pose {
        let clamped = max(0, min(t, 1))

        // Throw travel from the top-right dice button into the center of the Reel.
        let travelRaw = min(clamped / 0.62, 1)
        let horizontalRemaining = CGFloat(pow(1 - travelRaw, 2.35))

        // Parabolic drop + 3 decaying bounces ending cleanly on the table.
        let bounceHeight: CGFloat
        if clamped < 0.28 {
            let u = clamped / 0.28
            bounceHeight = CGFloat(max(0, 1 - u * u))
        } else if clamped < 0.56 {
            let u = (clamped - 0.28) / 0.28
            bounceHeight = CGFloat(4 * u * (1 - u) * 0.74)
        } else if clamped < 0.78 {
            let u = (clamped - 0.56) / 0.22
            bounceHeight = CGFloat(4 * u * (1 - u) * 0.30)
        } else if clamped < 0.89 {
            let u = (clamped - 0.78) / 0.11
            bounceHeight = CGFloat(4 * u * (1 - u) * 0.09)
        } else {
            bounceHeight = 0
        }

        // Spin quickly on release and decelerate naturally to the target face.
        let spinT = min(clamped / 0.89, 1)
        let spinEase = 1 - pow(1 - spinT, 3.0)
        let target = targetEuler(for: landedFace)
        let extraX = Double.pi * 4.0
        let extraY = Double.pi * (landedFace.isMultiple(of: 2) ? 6.0 : 4.0)
        let extraZ = Double.pi * 2.0
        let restZ = (landedFace.isMultiple(of: 2) ? -0.11 : 0.11) // subtle hand-tossed rest tilt

        let rx = target.x - extraX * (1 - spinEase)
        let ry = target.y - extraY * (1 - spinEase)
        let rz = restZ - extraZ * (1 - spinEase)

        // Small perspective swell on launch & crisp settle pop on landing.
        let scale: CGFloat
        if clamped < 0.28 {
            scale = CGFloat(0.45 + 0.61 * (clamped / 0.28))
        } else if clamped < 0.89 {
            scale = 1.0 + bounceHeight * 0.06
        } else {
            let u = (clamped - 0.89) / 0.11
            scale = CGFloat(1.0 + sin(u * Double.pi) * 0.07)
        }

        return Pose(
            horizontalRemaining: horizontalRemaining,
            bounceHeight: bounceHeight,
            rotation: SIMD3<Double>(rx, ry, rz),
            scale: scale
        )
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

    private static let lightDir: SIMD3<Double> = {
        let raw = SIMD3<Double>(-0.32, -0.52, 0.80)
        let len = (raw.x * raw.x + raw.y * raw.y + raw.z * raw.z).squareRoot()
        return raw / len
    }()

    private static func pipCoordinates(for value: Int) -> [CGPoint] {
        let d: CGFloat = 0.50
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

        func rotate(_ p: SIMD3<Double>) -> SIMD3<Double> {
            // Rx
            let cx = cos(rotation.x), sx = sin(rotation.x)
            let p1 = SIMD3<Double>(p.x, p.y * cx - p.z * sx, p.y * sx + p.z * cx)
            // Ry
            let cy = cos(rotation.y), sy = sin(rotation.y)
            let p2 = SIMD3<Double>(p1.x * cy + p1.z * sy, p1.y, -p1.x * sy + p1.z * cy)
            // Rz
            let cz = cos(rotation.z), sz = sin(rotation.z)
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

        let cornerFrac = 0.24
        let arcSteps = 4

        for entry in visible {
            let face = entry.face
            let normal = entry.normal
            let brightness = max(0, min(normal.x * lightDir.x + normal.y * lightDir.y + normal.z * lightDir.z, 1))

            // Base matte ivory (Light) or matte obsidian (Dark).
            let faceColor: Color
            let strokeColor: Color
            if isDark {
                let base = 0.13 + brightness * 0.14
                faceColor = Color(red: base * 1.02, green: base * 0.99, blue: base * 0.96)
                strokeColor = Color.white.opacity(0.14 + brightness * 0.14)
            } else {
                let r = 0.88 + brightness * 0.11
                let g = 0.85 + brightness * 0.11
                let b = 0.80 + brightness * 0.11
                faceColor = Color(red: r, green: g, blue: b)
                strokeColor = Color.black.opacity(0.10 + (1 - brightness) * 0.10)
            }

            // Build perspective-projected rounded face polygon.
            let localPoints = roundedSquarePoints(cornerRadius: cornerFrac, arcSteps: arcSteps)
            var path = Path()
            for (idx, lp) in localPoints.enumerated() {
                let world = face.normal + face.u * Double(lp.x) + face.v * Double(lp.y)
                let pt = project(rotate(world))
                if idx == 0 {
                    path.move(to: pt)
                } else {
                    path.addLine(to: pt)
                }
            }
            path.closeSubpath()

            context.fill(path, with: .color(faceColor))
            context.stroke(path, with: .color(strokeColor), lineWidth: 1.0)

            // Draw projected recessed pips on the face surface.
            let pipRadius = 0.18
            let pipSegments = 12
            let pipColor = face.value == 1
                ? accent
                : (isDark ? Color(red: 0.95, green: 0.93, blue: 0.89).opacity(0.92) : Color(red: 0.12, green: 0.11, blue: 0.10).opacity(0.90))
            let pipRimColor = isDark ? Color.black.opacity(0.35) : Color.white.opacity(0.28)

            for pip in pipCoordinates(for: face.value) {
                var pipPath = Path()
                let effectiveRadius = face.value == 1 ? pipRadius * 1.24 : pipRadius
                for s in 0..<pipSegments {
                    let angle = (Double(s) / Double(pipSegments)) * Double.pi * 2
                    let lx = Double(pip.x) + cos(angle) * effectiveRadius
                    let ly = Double(pip.y) + sin(angle) * effectiveRadius
                    let world = face.normal + face.u * lx + face.v * ly
                    let pt = project(rotate(world))
                    if s == 0 { pipPath.move(to: pt) } else { pipPath.addLine(to: pt) }
                }
                pipPath.closeSubpath()
                context.fill(pipPath, with: .color(pipColor))
                context.stroke(pipPath, with: .color(pipRimColor), lineWidth: 0.6)
            }
        }
    }

    private static func roundedSquarePoints(cornerRadius r: Double, arcSteps: Int) -> [CGPoint] {
        let half = 0.96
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
