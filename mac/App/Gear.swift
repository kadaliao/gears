import SwiftUI

/// One gear of the column. Its pitch circle is exactly as high as a row, so each gear meshes with the next.
struct GearShape: Shape {
    static let teeth = 20
    static let pitch: CGFloat = 72

    /// Tooth proportions as on the store page, in units of the module (pitch diameter / teeth).
    func path(in rect: CGRect) -> Path {
        let module = rect.width / CGFloat(Self.teeth)
        let pitch = CGFloat(Self.teeth) / 2
        let profile: [(radius: CGFloat, half: CGFloat)] = [(pitch - 1.25, 1.06), (pitch, 0.70), (pitch + 0.94, 0.34)]
        let centre = CGPoint(x: rect.midX, y: rect.midY)
        var path = Path()
        for tooth in 0..<Self.teeth {
            let middle = 2 * .pi * CGFloat(tooth) / CGFloat(Self.teeth) - .pi / 2
            for (radius, half, side) in profile.map({ ($0.radius, $0.half, CGFloat(-1)) }) + profile.reversed().map({ ($0.radius, $0.half, 1) }) {
                let angle = middle + side * half / radius
                let point = CGPoint(x: centre.x + cos(angle) * radius * module, y: centre.y + sin(angle) * radius * module)
                if path.isEmpty { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
        path.closeSubpath()
        return path
    }
}

/// How the whole column moves: it turns while there is work, and runs out afterwards. Core Animation does the
/// turning, so a long download costs no processor time here; this only says when it starts and stops.
@MainActor
@Observable
final class Drive {
    enum Motion: Equatable {
        case still(at: Double)
        /// Every gear starts from the same angle at the same moment, so they stay in mesh.
        case turning(from: Double, since: CFTimeInterval)
    }

    private(set) var motion: Motion = .still(at: 0)
    static let speed = 26.0 // degrees a second
    static let runOut = 9.0 // degrees after the power goes

    func power(_ on: Bool) {
        let now = CACurrentMediaTime()
        switch motion {
        case .still(let angle) where on: motion = .turning(from: angle, since: now)
        case .turning(let angle, let since) where !on:
            motion = .still(at: (angle + (now - since) * Self.speed + Self.runOut).truncatingRemainder(dividingBy: 360))
        default: break
        }
    }
}

/// An app's icon on its gear. Installed: a solid gear. Not installed: only the outline of one.
/// While it downloads, the outline fills in tooth by tooth.
struct GearView: View {
    /// Odd gears turn the other way, half a tooth further on.
    var position: Int
    var material: Look.Material
    /// From 0, not there, to 1, all there.
    var solid: Double
    var icon: NSImage?

    @Environment(Drive.self) private var drive
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            GearLayers(isEven: position.isMultiple(of: 2), material: material, solid: solid, motion: reduceMotion ? .still(at: 0) : drive.motion)
            Group {
                if let icon {
                    Image(nsImage: icon).resizable().interpolation(.high)
                } else {
                    RoundedRectangle(cornerRadius: 9).fill(Look.line)
                }
            }
            .frame(width: 40, height: 40)
        }
        .frame(width: GearShape.pitch, height: GearShape.pitch)
        .accessibilityHidden(true)
    }
}

private struct GearLayers: NSViewRepresentable {
    var isEven: Bool
    var material: Look.Material
    var solid: Double
    var motion: Drive.Motion

    func makeNSView(context: Context) -> GearNSView { GearNSView(isEven: isEven, material: material) }

    func updateNSView(_ view: GearNSView, context: Context) {
        view.solid = solid
        view.motion = motion
    }
}

private final class GearNSView: NSView {
    var solid = 0.0 { didSet { if solid != oldValue { fill(from: oldValue) } } }
    var motion: Drive.Motion = .still(at: 0) { didSet { if motion != oldValue { turn(after: oldValue) } } }

    private let isEven: Bool
    private let material: Look.Material
    private let outline = CAShapeLayer(), side = CAShapeLayer(), face = CAShapeLayer(), recess = CAShapeLayer()
    private let body = CALayer(), wedge = CAShapeLayer()

    init(isEven: Bool, material: Look.Material) {
        self.isEven = isEven
        self.material = material
        super.init(frame: CGRect(x: 0, y: 0, width: GearShape.pitch, height: GearShape.pitch))
        wantsLayer = true
        clipsToBounds = false
        let teeth = GearShape().path(in: bounds).cgPath
        for layer in [outline, side, face, recess, wedge] { layer.frame = bounds }
        for layer in [outline, side, face] { layer.path = teeth }
        side.position.y += 2.5
        recess.path = CGPath(ellipseIn: bounds.insetBy(dx: 10, dy: 10), transform: nil)
        outline.fillColor = nil
        outline.lineWidth = 1
        outline.lineDashPattern = [3, 2.5]

        // Everything clockwise from the top, as a stroke as thick as the gear: its end can be animated.
        let radius = GearShape.pitch * 0.3
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        let round = CGMutablePath()
        round.addArc(center: centre, radius: radius, startAngle: -.pi / 2, endAngle: 1.5 * .pi, clockwise: false)
        wedge.path = round
        wedge.lineWidth = radius * 2
        wedge.fillColor = nil
        wedge.strokeColor = .black
        body.frame = bounds
        body.mask = wedge
        for part in [side, face, recess] { body.addSublayer(part) }
        layer?.addSublayer(outline)
        layer?.addSublayer(body)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        turn(after: motion)
        fill(from: nil)
        CATransaction.commit()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Angles and tooth positions count from the top, downwards, as in SwiftUI.
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        paint()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        paint()
    }

    private func paint() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            outline.strokeColor = NSColor(Look.ghost).cgColor
            side.fillColor = NSColor(material.side).cgColor
            face.fillColor = NSColor(material.face).cgColor
            recess.fillColor = NSColor.black.withAlphaComponent(0.12).cgColor
            CATransaction.commit()
        }
    }

    private func fill(from old: Double?) {
        CATransaction.begin()
        CATransaction.setDisableActions(old == nil)
        CATransaction.setAnimationDuration(0.25)
        wedge.strokeEnd = solid
        // A full turn, drawn as a stroke, would leave a hairline where its ends meet.
        body.mask = solid >= 1 ? nil : wedge
        body.isHidden = solid <= 0
        outline.isHidden = solid >= 1
        CATransaction.commit()
    }

    // MARK: Turning

    private func radians(_ angle: Double) -> Double {
        (isEven ? angle : 180 / Double(GearShape.teeth) - angle) * .pi / 180
    }

    private func turn(after old: Drive.Motion) {
        for layer in [outline, side, face] {
            layer.removeAnimation(forKey: "turn")
            let animation = CABasicAnimation(keyPath: "transform.rotation.z")
            switch motion {
            case .turning(let angle, let since):
                animation.fromValue = radians(angle)
                animation.toValue = radians(angle + 360)
                animation.duration = 360 / Drive.speed
                animation.repeatCount = .infinity
                animation.beginTime = layer.convertTime(since, from: nil)
                layer.add(animation, forKey: "turn")
            case .still(let angle):
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.transform = CATransform3DMakeRotation(radians(angle), 0, 0, 1)
                CATransaction.commit()
                guard case .turning = old else { continue }
                animation.fromValue = radians(angle - Drive.runOut)
                animation.toValue = radians(angle)
                // Starts as fast as it was turning, and slows to nothing.
                animation.duration = 2 * Drive.runOut / Drive.speed
                animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.33, 0.66, 0.66, 1)
                layer.add(animation, forKey: "turn")
            }
        }
    }
}
