import Foundation

/// Files out of a ZIP archive, which is how the Russian register sends its
/// extracts and what a KMZ is.
///
/// Written out here because neither Foundation opens an archive, and a
/// library for it would be the only one the app has. Stored and deflated
/// entries, no passwords; anything broken gives what was read before it.
enum Unzip {
    /// More than any plot needs, and little enough to hold: a few kilobytes can
    /// be made to unpack into gigabytes.
    static let most = 80_000_000

    static func isArchive(_ data: Data) -> Bool { data.starts(with: [0x50, 0x4B, 0x03, 0x04]) }

    /// The entries with one of these extensions, archives inside it opened too.
    static func files(in data: Data, kinds: Set<String>) -> [Data] {
        var left = most, out: [Data] = []
        open([UInt8](data), kinds, depth: 0, &left, &out)
        return out
    }

    private static func open(_ b: [UInt8], _ kinds: Set<String>, depth: Int, _ left: inout Int, _ out: inout [Data]) {
        func number(_ i: Int, _ n: Int) -> Int { (0..<n).reduce(0) { $0 | Int(b[i + $1]) << (8 * $1) } }
        // The list of what is inside is at the end, before a comment.
        guard b.count > 22, let end = (max(0, b.count - 65_557)...(b.count - 22)).last(where: { number($0, 4) == 0x0605_4B50 }) else { return }
        var at = number(end + 16, 4)
        for _ in 0..<min(number(end + 10, 2), 2_000) {
            guard at + 46 <= b.count, number(at, 4) == 0x0201_4B50 else { return }
            let isLocked = b[at + 8] & 1 != 0, method = number(at + 10, 2), packed = number(at + 20, 4), size = number(at + 24, 4)
            let name = number(at + 28, 2), local = number(at + 42, 4), next = at + 46 + name + number(at + 30, 2) + number(at + 32, 2)
            guard at + 46 + name <= b.count else { return }
            let kind = String(decoding: b[(at + 46)..<(at + 46 + name)], as: UTF8.self).lowercased().split(separator: ".").last.map(String.init) ?? ""
            at = next
            guard !isLocked, size > 0, size <= left, kinds.contains(kind) || (kind == "zip" && depth < 3) else { continue }
            guard local + 30 <= b.count, number(local, 4) == 0x0403_4B50 else { continue }
            let start = local + 30 + number(local + 26, 2) + number(local + 28, 2)
            guard start + packed <= b.count else { continue }
            let body = b[start..<(start + packed)]
            guard let file = method == 0 ? Array(body) : method == 8 ? inflate(body, size: size) : nil, file.count == size else { continue }
            left -= size
            if kind == "zip" { open(file, kinds, depth: depth + 1, &left, &out) } else { out.append(Data(file)) }
        }
    }

    // MARK: - Deflate (RFC 1951)

    /// Codes of one length follow each other in order, so how many there are of
    /// each length is all it takes to read them.
    private struct Codes {
        var count = [Int](repeating: 0, count: 16), symbol: [Int]

        init(_ lengths: ArraySlice<Int>) {
            symbol = [Int](repeating: 0, count: lengths.count)
            for l in lengths { count[l] += 1 }
            count[0] = 0
            var next = [Int](repeating: 0, count: 17)
            for l in 1...15 { next[l + 1] = next[l] + count[l] }
            for (i, l) in lengths.enumerated() where l > 0 { symbol[next[l]] = i; next[l] += 1 }
        }
    }

    private struct Bits {
        let b: ArraySlice<UInt8>
        var at: Int, held = 0, n = 0

        init(_ b: ArraySlice<UInt8>) { self.b = b; at = b.startIndex }

        mutating func take(_ k: Int) -> Int? {
            while n < k {
                guard at < b.endIndex else { return nil }
                held |= Int(b[at]) << n; at += 1; n += 8
            }
            defer { held >>= k; n -= k }
            return held & (1 << k - 1)
        }

        mutating func symbol(_ codes: Codes) -> Int? {
            var code = 0, first = 0, index = 0
            for l in 1...15 {
                guard let bit = take(1) else { return nil }
                code |= bit
                let c = codes.count[l]
                if code - c < first { return codes.symbol[index + code - first] }
                index += c; first = (first + c) << 1; code <<= 1
            }
            return nil
        }
    }

    private static let lengths = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
    private static let distances = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
    private static let order = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]

    static func inflate(_ packed: ArraySlice<UInt8>, size: Int) -> [UInt8]? {
        var bits = Bits(packed), out: [UInt8] = [], isLast = false
        out.reserveCapacity(size)
        while !isLast {
            guard let last = bits.take(1), let kind = bits.take(2) else { return nil }
            isLast = last == 1
            var literal: Codes, distance: Codes
            switch kind {
            case 0:
                bits.held = 0; bits.n = 0
                guard let n = bits.take(16), bits.take(16) != nil, bits.at + n <= packed.endIndex, out.count + n <= size else { return nil }
                out += packed[bits.at..<(bits.at + n)]
                bits.at += n
                continue
            case 1:
                let fixed: [Int] = (0..<288).map { $0 < 144 ? 8 : $0 < 256 ? 9 : $0 < 280 ? 7 : 8 }
                literal = Codes(fixed[...])
                distance = Codes([Int](repeating: 5, count: 30)[...])
            case 2:
                guard let a = bits.take(5), let b = bits.take(5), let c = bits.take(4) else { return nil }
                var l = [Int](repeating: 0, count: 19)
                for i in 0..<(c + 4) { guard let v = bits.take(3) else { return nil }; l[order[i]] = v }
                let codes = Codes(l[...]), all = a + 257 + b + 1
                var read: [Int] = []
                while read.count < all {
                    guard let s = bits.symbol(codes) else { return nil }
                    switch s {
                    case 16: guard let was = read.last, let n = bits.take(2) else { return nil }; read += [Int](repeating: was, count: n + 3)
                    case 17: guard let n = bits.take(3) else { return nil }; read += [Int](repeating: 0, count: n + 3)
                    case 18: guard let n = bits.take(7) else { return nil }; read += [Int](repeating: 0, count: n + 11)
                    default: read.append(s)
                    }
                }
                guard read.count == all else { return nil }
                literal = Codes(read[..<(a + 257)]); distance = Codes(read[(a + 257)...])
            default: return nil
            }
            while true {
                guard let s = bits.symbol(literal) else { return nil }
                if s == 256 { break }
                if s < 256 {
                    guard out.count < size else { return nil }
                    out.append(UInt8(s))
                    continue
                }
                guard s - 257 < lengths.count, let more = bits.take(s < 265 || s == 285 ? 0 : (s - 261) / 4),
                      let d = bits.symbol(distance), d < 30, let far = bits.take(d < 4 ? 0 : d / 2 - 1) else { return nil }
                let n = lengths[s - 257] + more, back = distances[d] + far
                guard back <= out.count, out.count + n <= size else { return nil }
                for _ in 0..<n { out.append(out[out.count - back]) }
            }
        }
        return out
    }
}
