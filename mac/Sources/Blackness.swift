import IOSurface
import CoreGraphics

extension IOSurface {
    func isBlack(in crop: CGRect) -> Bool {
        guard lock(options: [.readOnly, .avoidSync], seed: nil) == 0 || lock(options: .readOnly, seed: nil) == 0 else { return false }
        defer { unlock(options: .readOnly, seed: nil) }
        let steps = 12
        for row in 1..<steps {
            let y = Int((crop.minY + crop.height * CGFloat(row) / CGFloat(steps)) * CGFloat(height))
            for column in 1..<steps {
                let x = Int((crop.minX + crop.width * CGFloat(column) / CGFloat(steps)) * CGFloat(width))
                guard (0..<height).contains(y), (0..<width).contains(x) else { continue }
                let pixel = baseAddress.loadUnaligned(fromByteOffset: y * bytesPerRow + x * bytesPerElement, as: UInt32.self)
                if pixel & 0x00FF_FFFF != 0 { return false }
            }
        }
        return true
    }
}
