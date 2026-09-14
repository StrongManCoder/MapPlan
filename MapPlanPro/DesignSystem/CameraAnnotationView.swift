import MAMapKit
import UIKit

final class CameraAnnotationView: MAAnnotationView {
    static let reuseIdentifier = "camera-annotation"
    private static let pinWidth: CGFloat = 22

    private let pinImageView = UIImageView()
    private let redPinImage = UIImage(named: "camera_pin_red")
    private let grayPinImage = UIImage(named: "camera_pin_gray")

    override init(annotation: MAAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        setupView()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupView() {
        // Keep the image's transparent canvas and anchor its bottom tip to the coordinate.
        apply(image: redPinImage)
        canShowCallout = true
        // Collision detection becomes expensive when many pins move together.
        isOpenCollisionDetection = false
        zIndex = 10

        pinImageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        pinImageView.contentMode = .scaleAspectFit
        pinImageView.isUserInteractionEnabled = false
        addSubview(pinImageView)
    }

    func configure(isDiscarded: Bool) {
        apply(image: isDiscarded ? grayPinImage : redPinImage)
        accessibilityValue = isDiscarded ? "已废弃，仅展示" : "正常"
    }

    private func apply(image: UIImage?) {
        guard let image else {
            pinImageView.image = nil
            return
        }

        let aspectRatio = image.size.height / image.size.width
        let pinSize = CGSize(
            width: Self.pinWidth,
            height: Self.pinWidth * aspectRatio
        )

        pinImageView.image = image
        frame = CGRect(origin: frame.origin, size: pinSize)
        centerOffset = CGPoint(x: 0, y: -pinSize.height / 2)
        pinImageView.frame = bounds
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        annotation = nil
        configure(isDiscarded: false)
    }
}
