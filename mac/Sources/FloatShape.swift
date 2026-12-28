import CoreGraphics

enum FloatShape {
    enum Part { case picture, controls, corner }

    static let smallestWidth: CGFloat = 200
    static let cornerReach: CGFloat = 46
    static let controlsShare: CGFloat = 0.16

    static func part(at point: CGPoint, in size: CGSize) -> Part {
        if point.x > size.width - cornerReach, point.y > size.height - cornerReach { return .corner }
        return point.y < size.height * controlsShare ? .controls : .picture
    }

    static func resized(_ frame: CGRect, by move: CGPoint, ratio: CGFloat, largest: CGFloat) -> CGRect {
        let width = min(largest, max(smallestWidth, frame.width + max(move.x, move.y / ratio))).rounded()
        return CGRect(x: frame.minX, y: frame.minY, width: width, height: (width * ratio).rounded())
    }

    static func fitted(_ frame: CGRect, ratio: CGFloat, top: CGFloat?) -> CGRect? {
        let height = (frame.width * ratio).rounded()
        guard abs(frame.height - height) > 1 else { return nil }
        var place = CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: height)
        if let top, frame.maxY <= top { place.origin.y = min(place.minY, top - height) }
        return place
    }

    static func crop(of video: CGRect, in window: CGRect) -> CGRect? {
        guard window.insetBy(dx: -1, dy: -1).contains(video) else { return nil }
        return CGRect(x: (video.minX - window.minX) / window.width, y: (video.minY - window.minY) / window.height,
                      width: video.width / window.width, height: video.height / window.height)
    }

    static func place(of point: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: min(1, max(0, point.x / size.width)), y: min(1, max(0, 1 - point.y / size.height)))
    }

    static func point(at place: CGPoint, in crop: CGRect, of window: CGSize) -> CGPoint {
        CGPoint(x: (crop.minX + place.x * crop.width) * window.width, y: (crop.minY + place.y * crop.height) * window.height)
    }

    static func isPlayer(_ outer: CGRect, around video: CGRect) -> Bool {
        abs(outer.midX - video.midX) < 2 && abs(outer.midY - video.midY) < 2
            && (abs(outer.height - video.height) < 2 || abs(outer.width - video.width) < 2)
            && outer.width * outer.height <= video.width * video.height * 2
    }
}
