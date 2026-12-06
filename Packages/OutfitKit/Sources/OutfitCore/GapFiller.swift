import Foundation

/// Fills gaps in a garment (where an arm, hand or hair covered it, or a hole
/// was closed) with colour propagated from the surrounding fabric. Works on
/// 8-bit RGBA pixels (premultiplied or not; alpha is left untouched).
///
/// Onion-peel diffusion: unknown pixels are filled ring by ring from the
/// outside in, each with the average of its already-known 8-neighbours, so
/// the fabric colour (and gentle shading) flows into the gap.
public enum GapFiller {
    /// - Parameters:
    ///   - pixels: RGBA, row-major, `width * height * 4` bytes; modified in place.
    ///   - region: mask of pixels to repaint (>= 128).
    ///   - known: mask of pixels whose colour may be used as a source (>= 128);
    ///     region pixels are never sources until filled.
    /// - Returns: number of pixels filled.
    @discardableResult
    public static func fill(pixels: inout [UInt8], width: Int, height: Int, region: AlphaMask, known: AlphaMask) -> Int {
        precondition(pixels.count == width * height * 4, "pixel buffer size mismatch")
        precondition(region.width == width && region.height == height && known.width == width && known.height == height, "mask size mismatch")
        let n = width * height
        var state = [UInt8](repeating: 0, count: n) // 0 = unusable, 1 = known, 2 = to fill
        var pending = 0
        for i in 0..<n {
            if region.values[i] >= 128 {
                state[i] = 2
                pending += 1
            } else if known.values[i] >= 128 {
                state[i] = 1
            }
        }
        guard pending > 0 else { return 0 }
        var frontier: [Int] = []
        func hasKnownNeighbour(_ i: Int) -> Bool {
            let x = i % width, y = i / width
            for dy in -1...1 {
                let ny = y + dy
                if ny < 0 || ny >= height { continue }
                for dx in -1...1 where dx != 0 || dy != 0 {
                    let nx = x + dx
                    if nx >= 0 && nx < width && state[ny * width + nx] == 1 { return true }
                }
            }
            return false
        }
        for i in 0..<n where state[i] == 2 && hasKnownNeighbour(i) { frontier.append(i) }
        var filled = 0
        while !frontier.isEmpty {
            var colors: [(Int, UInt8, UInt8, UInt8)] = []
            colors.reserveCapacity(frontier.count)
            for i in frontier {
                let x = i % width, y = i / width
                var r = 0, g = 0, b = 0, c = 0
                for dy in -1...1 {
                    let ny = y + dy
                    if ny < 0 || ny >= height { continue }
                    for dx in -1...1 where dx != 0 || dy != 0 {
                        let nx = x + dx
                        guard nx >= 0 && nx < width else { continue }
                        let j = ny * width + nx
                        if state[j] == 1 {
                            r += Int(pixels[j * 4]); g += Int(pixels[j * 4 + 1]); b += Int(pixels[j * 4 + 2]); c += 1
                        }
                    }
                }
                if c > 0 { colors.append((i, UInt8(r / c), UInt8(g / c), UInt8(b / c))) }
            }
            // Commit the whole ring at once so the result does not depend on scan order.
            var next: [Int] = []
            for (i, r, g, b) in colors {
                pixels[i * 4] = r; pixels[i * 4 + 1] = g; pixels[i * 4 + 2] = b
                state[i] = 1
                filled += 1
            }
            for (i, _, _, _) in colors {
                let x = i % width, y = i / width
                for dy in -1...1 {
                    let ny = y + dy
                    if ny < 0 || ny >= height { continue }
                    for dx in -1...1 where dx != 0 || dy != 0 {
                        let nx = x + dx
                        guard nx >= 0 && nx < width else { continue }
                        let j = ny * width + nx
                        if state[j] == 2 {
                            state[j] = 3 // queued
                            next.append(j)
                        }
                    }
                }
            }
            for j in next { state[j] = 2 }
            frontier = next
        }
        return filled
    }
}
