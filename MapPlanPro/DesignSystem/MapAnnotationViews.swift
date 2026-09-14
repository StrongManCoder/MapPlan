import CoreLocation
import MAMapKit
import UIKit

final class EndpointAnnotationView: MAAnnotationView {
    enum Kind {
        case origin
        case destination
    }

    static let reuseIdentifier = "endpoint-annotation"

    private let pinView = EndpointPinShapeView()

    override init(annotation: MAAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 48, height: 48)
        centerOffset = .zero
        canShowCallout = true
        zIndex = 30
        pinView.isUserInteractionEnabled = false
        addSubview(pinView)
        pinView.frame = bounds
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(kind: Kind) {
        switch kind {
        case .origin:
            pinView.configure(color: .systemGreen, title: "起")
            accessibilityLabel = "起点"
        case .destination:
            pinView.configure(color: .systemRed, title: "终")
            accessibilityLabel = "终点"
        }
    }
}

final class HeadingUserLocationView: MAAnnotationView {
    static let reuseIdentifier = "heading-user-location"

    private let arrowView = HeadingArrowView()

    override init(annotation: MAAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 48, height: 48)
        centerOffset = .zero
        zIndex = 40
        isAccessibilityElement = true
        accessibilityLabel = "当前位置"
        accessibilityHint = "箭头表示当前朝向"
        arrowView.isUserInteractionEnabled = false
        addSubview(arrowView)
        arrowView.frame = bounds
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(heading: CLHeading?) {
        let trueHeading = heading?.trueHeading ?? -1
        let magneticHeading = heading?.magneticHeading ?? -1
        let degrees = trueHeading >= 0 ? trueHeading : magneticHeading
        guard degrees.isFinite, degrees >= 0 else { return }
        arrowView.headingDegrees = degrees
    }
}

private final class EndpointPinShapeView: UIView {
    private let shapeLayer = CAShapeLayer()
    private let titleLabel = UILabel()
    private var pinColor = UIColor.systemGreen

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.addSublayer(shapeLayer)
        titleLabel.textAlignment = .center
        titleLabel.textColor = .white
        titleLabel.font = UIFont.systemFont(ofSize: 16, weight: .bold)
        addSubview(titleLabel)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(color: UIColor, title: String) {
        pinColor = color
        titleLabel.text = title
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let circleRect = CGRect(
            x: 6,
            y: 6,
            width: bounds.width - 12,
            height: bounds.width - 12
        )

        shapeLayer.path = UIBezierPath(ovalIn: circleRect).cgPath
        shapeLayer.fillColor = pinColor.cgColor
        shapeLayer.strokeColor = UIColor.white.cgColor
        shapeLayer.lineWidth = 2
        titleLabel.frame = circleRect
    }
}

private final class HeadingArrowView: UIView {
    var headingDegrees: CLLocationDirection = 0 {
        didSet {
            transform = CGAffineTransform(
                rotationAngle: CGFloat(headingDegrees * .pi / 180)
            )
        }
    }

    private let arrowLayer = CAShapeLayer()
    private let outerCircleLayer = CAShapeLayer()
    private let dotLayer = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.22
        layer.shadowRadius = 4
        layer.shadowOffset = CGSize(width: 0, height: 2)
        layer.addSublayer(arrowLayer)
        layer.addSublayer(outerCircleLayer)
        layer.addSublayer(dotLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let arrowPath = UIBezierPath()
        arrowPath.move(to: CGPoint(x: center.x, y: bounds.minY + 3))
        arrowPath.addLine(to: CGPoint(x: center.x + 10, y: center.y + 2))
        arrowPath.addLine(to: CGPoint(x: center.x, y: center.y - 3))
        arrowPath.addLine(to: CGPoint(x: center.x - 10, y: center.y + 2))
        arrowPath.close()

        arrowLayer.path = arrowPath.cgPath
        arrowLayer.fillColor = UIColor.systemBlue.cgColor
        arrowLayer.strokeColor = UIColor.white.cgColor
        arrowLayer.lineWidth = 2
        arrowLayer.lineJoin = .round

        let circleRect = CGRect(
            x: center.x - 13,
            y: center.y - 9,
            width: 26,
            height: 26
        )
        outerCircleLayer.path = UIBezierPath(ovalIn: circleRect).cgPath
        outerCircleLayer.fillColor = UIColor.white.cgColor
        outerCircleLayer.strokeColor = UIColor.systemBlue.withAlphaComponent(0.16).cgColor
        outerCircleLayer.lineWidth = 1

        let dotRect = circleRect.insetBy(dx: 7, dy: 7)
        dotLayer.path = UIBezierPath(ovalIn: dotRect).cgPath
        dotLayer.fillColor = UIColor.systemBlue.cgColor
    }
}
