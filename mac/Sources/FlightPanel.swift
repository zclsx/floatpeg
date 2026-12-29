import AppKit

final class FlightPanel: NSPanel {
    static let duration: TimeInterval = 0.38
    private static let shadowRoom: CGFloat = 80
    private let page = CALayer()
    private let shield = CALayer()
    private let float = CALayer()
    private let video = CALayer()
    private var loaded: WindowCapture.Picture?

    init(on screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        let view = NSView()
        view.wantsLayer = true
        contentView = view
        shield.backgroundColor = NSColor(white: 0, alpha: 0.02).cgColor
        view.layer?.addSublayer(shield)
        video.contentsGravity = .resizeAspect
        video.backgroundColor = NSColor.black.cgColor
        video.cornerRadius = VideoPanel.cornerRadius
        video.cornerCurve = .continuous
        video.masksToBounds = true
        float.addSublayer(video)
        for layer in [page, float] {
            layer.shadowOpacity = 0.35
            layer.shadowRadius = 18
            layer.shadowOffset = CGSize(width: 0, height: -10)
            layer.isHidden = true
            view.layer?.addSublayer(layer)
        }
        orderFrontRegardless()
    }

    func load(_ picture: WindowCapture.Picture, crop: CGRect, window: CGRect, video place: CGRect?, behind covers: [CGRect]) {
        loaded = picture
        change {
            page.frame = local(window)
            page.contents = picture.surface
            page.shadowPath = CGPath(roundedRect: page.bounds, cornerWidth: 10, cornerHeight: 10, transform: nil)
            let hole = CGRect(x: crop.minX * window.width, y: (1 - crop.maxY) * window.height,
                              width: crop.width * window.width, height: crop.height * window.height)
            page.mask = mask(leavingOut: covers.map { $0.offsetBy(dx: -window.minX, dy: -window.minY) } + [hole])
            page.isHidden = false
        }
        if let place {
            change {
                float.frame = local(place)
                video.frame = float.bounds
                float.shadowPath = shadow(of: float.bounds.size)
                float.isHidden = false
            }
            show(picture.surface, crop: crop)
        }
        orderFrontRegardless()
    }

    func guardClicks(in area: CGRect?) {
        change { shield.frame = area.map(local) ?? .zero }
        ignoresMouseEvents = area == nil
    }

    func show(_ surface: IOSurface, crop: CGRect) {
        change {
            video.contents = surface
            video.contentsRect = VideoPanel.contentsRect(of: crop)
        }
    }

    func depart(to landing: CGRect, onArrival: @escaping () -> Void) {
        let goal = local(landing), bounds = CGRect(origin: .zero, size: goal.size)
        let center = CGPoint(x: goal.midX, y: goal.midY), middle = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.begin()
        CATransaction.setCompletionBlock(onArrival)
        animate(page, "opacity", to: Float(0), CAMediaTimingFunction(name: .easeOut))
        let glide = CAMediaTimingFunction(controlPoints: 0.3, 0.7, 0.2, 1)
        animate(float, "position", to: center, glide)
        animate(float, "bounds", to: bounds, glide)
        animate(float, "shadowPath", to: shadow(of: goal.size), glide)
        animate(video, "position", to: middle, glide)
        animate(video, "bounds", to: bounds, glide)
        CATransaction.commit()
    }

    private func animate(_ layer: CALayer, _ key: String, to value: Any, _ timing: CAMediaTimingFunction) {
        let animation = CABasicAnimation(keyPath: key)
        animation.fromValue = layer.value(forKey: key)
        animation.toValue = value
        animation.duration = Self.duration
        animation.timingFunction = timing
        change { layer.setValue(value, forKey: key) }
        layer.add(animation, forKey: key)
    }

    private func change(_ body: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body()
        CATransaction.commit()
    }

    private func local(_ rect: CGRect) -> CGRect { rect.offsetBy(dx: -frame.minX, dy: -frame.minY) }

    private func shadow(of size: CGSize) -> CGPath {
        CGPath(roundedRect: CGRect(origin: .zero, size: size), cornerWidth: VideoPanel.cornerRadius, cornerHeight: VideoPanel.cornerRadius, transform: nil)
    }

    private func mask(leavingOut covers: [CGRect]) -> CAShapeLayer {
        let whole = page.bounds.insetBy(dx: -Self.shadowRoom, dy: -Self.shadowRoom), mask = CAShapeLayer()
        mask.path = covers.reduce(CGPath(rect: whole, transform: nil)) { $0.subtracting(CGPath(rect: $1, transform: nil)) }
        return mask
    }
}
