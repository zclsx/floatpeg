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

    static let phases = 9

    func samples(phase: Int) -> [UInt32] {
        guard lock(options: .readOnly, seed: nil) == 0 else { return [] }
        defer { unlock(options: .readOnly, seed: nil) }
        let steps = 64, parts = steps * 6, right = phase % 3 * 2 + 1, down = phase / 3 * 2 + 1
        var samples: [UInt32] = []
        samples.reserveCapacity(steps * steps)
        for row in 0..<steps {
            let line = baseAddress + (row * 6 + down) * height / parts * bytesPerRow
            for column in 0..<steps {
                let x = (column * 6 + right) * width / parts
                samples.append(line.loadUnaligned(fromByteOffset: x * bytesPerElement, as: UInt32.self))
            }
        }
        return samples
    }
}
