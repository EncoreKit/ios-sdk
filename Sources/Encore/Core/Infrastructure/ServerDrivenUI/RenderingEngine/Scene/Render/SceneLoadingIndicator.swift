// What a scene shows while its load beat runs, so a cold load never reads as an empty stage: an `onAccent` spinner on
// an `accent` chip, a pair that contrasts by design over whatever sky the variant draws. Core Animation drives it on the
// render server, so it keeps turning while SceneKit compiles on the main thread.

#if canImport(UIKit)
import UIKit

final class SceneLoadingIndicator: UIView {
    static let chipDiameter: CGFloat = 56
    static let arcDiameter: CGFloat = 28
    private let chip = CAShapeLayer()
    private let track = CAShapeLayer()
    private let arc = CAShapeLayer()

    init(accent: UIColor, onAccent: UIColor) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        backgroundColor = .clear
        chip.fillColor = accent.cgColor
        chip.shadowColor = UIColor.black.cgColor
        chip.shadowOpacity = 0.25
        chip.shadowRadius = 10
        chip.shadowOffset = CGSize(width: 0, height: 3)
        layer.addSublayer(chip)
        for (shape, alpha, end) in [(track, 0.3, 1.0), (arc, 1.0, 0.3)] {
            shape.fillColor = UIColor.clear.cgColor
            shape.strokeColor = onAccent.withAlphaComponent(alpha).cgColor
            shape.lineWidth = 3
            shape.lineCap = .round
            shape.strokeEnd = end
            layer.addSublayer(shape)
        }
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = 0
        spin.toValue = 2 * Double.pi
        spin.duration = 0.9
        spin.repeatCount = .infinity
        spin.isRemovedOnCompletion = false
        arc.add(spin, forKey: "spin")
        // Opaque from the first frame; only the scale eases in, so even a sheet's first frame shows it.
        let pop = CABasicAnimation(keyPath: "transform.scale")
        pop.fromValue = 0.85
        pop.toValue = 1
        pop.duration = 0.18
        pop.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(pop, forKey: "pop")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        let c = CGPoint(x: bounds.midX, y: bounds.midY)
        let chipRect = CGRect(x: c.x - Self.chipDiameter / 2, y: c.y - Self.chipDiameter / 2, width: Self.chipDiameter, height: Self.chipDiameter)
        chip.frame = chipRect
        chip.path = UIBezierPath(ovalIn: CGRect(origin: .zero, size: chipRect.size)).cgPath
        chip.shadowPath = chip.path
        let d = Self.arcDiameter
        let arcRect = CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d)
        let path = UIBezierPath(ovalIn: CGRect(origin: .zero, size: arcRect.size).insetBy(dx: 1.5, dy: 1.5)).cgPath
        for shape in [track, arc] {
            shape.frame = arcRect
            shape.path = path
        }
    }

    /// Fades out and removes itself, as the scene's first state starts underneath.
    func dismiss() {
        UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction],
                       animations: { self.alpha = 0 }, completion: { _ in self.removeFromSuperview() })
    }
}
#endif
