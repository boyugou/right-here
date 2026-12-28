import Compression
import Foundation

/// The objects of a repository read from its files, for the store edition: its sandbox can start no git (docs/decisions/0055).
///
/// Only commits and trees are read, never the contents of a file. A repository can come from anyone, so every offset and size in it is checked before it is
/// used, and what is too large or refers to itself is refused.
struct GitObjects {
    enum Kind: Equatable { case commit, tree, other }

    struct Damaged: Error {}

    /// A commit or a folder larger than this is none that a person works in.
    static let largestObject = 64 << 20
    /// git writes chains of 50 and reads up to 4095.
    static let longestChain = 4095

    /// 20 bytes for SHA-1 and 32 for SHA-256.
    let idLength: Int
    private let folder: URL
    private let packs: [Pack]

    init(folder: URL, idLength: Int) {
        self.folder = folder
        self.idLength = idLength
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.appending(path: "pack").path)) ?? []
        packs = names.filter { $0.hasSuffix(".idx") }.sorted().compactMap { Pack(index: folder.appending(path: "pack/" + $0), idLength: idLength) }
    }

    /// `nil` when the repository does not have the object, as in a shallow clone.
    func object(_ id: String) throws -> (kind: Kind, bytes: [UInt8])? {
        guard let raw = Self.bytes(ofHex: id), raw.count == idLength else { throw Damaged() }
        return try object(raw, chain: 0)
    }

    private func object(_ id: [UInt8], chain: Int) throws -> (kind: Kind, bytes: [UInt8])? {
        guard chain <= Self.longestChain else { throw Damaged() }
        for pack in packs {
            guard let offset = pack.offset(of: id) else { continue }
            return try pack.object(at: offset, chain: chain) { base, depth in try object(base, chain: depth) }
        }
        let hex = Self.hex(id)
        let file = folder.appending(path: hex.prefix(2) + "/" + hex.dropFirst(2))
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return nil }
        return try Self.loose(data)
    }

    /// `commit 251\0…`, compressed as a whole.
    private static func loose(_ data: Data) throws -> (kind: Kind, bytes: [UInt8]) {
        let head = try inflate(data, from: 0, size: 64, exactly: false)
        guard let end = head.firstIndex(of: 0) else { throw Damaged() }
        let words = String(decoding: head[..<end], as: UTF8.self).split(separator: " ")
        guard words.count == 2, let size = Int(words[1]), (0...largestObject).contains(size) else { throw Damaged() }
        let kind: Kind = switch words[0] {
        case "commit": .commit
        case "tree": .tree
        default: .other
        }
        guard kind != .other else { return (.other, []) }
        return (kind, Array(try inflate(data, from: 0, size: end + 1 + size).dropFirst(end + 1)))
    }

    /// The zlib stream that starts at `start`: two bytes of header, then what the system's decoder reads.
    fileprivate static func inflate(_ data: Data, from start: Int, size: Int, exactly: Bool = true) throws -> [UInt8] {
        guard start >= 0, data.count - start > 2, (0...largestObject + 64).contains(size) else { throw Damaged() }
        guard size > 0 else { return [] }
        var written = 0
        let bytes = [UInt8](unsafeUninitializedCapacity: size) { buffer, count in
            data.withUnsafeBytes { source in
                guard let from = source.bindMemory(to: UInt8.self).baseAddress, let to = buffer.baseAddress else { return }
                written = compression_decode_buffer(to, size, from + start + 2, source.count - start - 2, nil, COMPRESSION_ZLIB)
            }
            count = written
        }
        guard exactly ? written == size : written > 0 else { throw Damaged() }
        return bytes
    }

    static func bytes(ofHex text: String) -> [UInt8]? {
        let digits = text.utf8.map { byte -> UInt8? in
            switch byte {
            case 0x30...0x39: byte - 0x30
            case 0x61...0x66: byte - 0x61 + 10
            default: nil
            }
        }
        guard digits.count.isMultiple(of: 2), !digits.contains(nil) else { return nil }
        return stride(from: 0, to: digits.count, by: 2).map { (digits[$0] ?? 0) << 4 | (digits[$0 + 1] ?? 0) }
    }

    static func hex(_ bytes: some Sequence<UInt8>) -> String {
        bytes.map { ($0 < 16 ? "0" : "") + String($0, radix: 16) }.joined()
    }
}

/// One pack and its index of version 2, which git has written since 2007.
private struct Pack {
    private let index: Data
    private let data: Data
    private let idLength: Int
    private let count: Int

    init?(index url: URL, idLength: Int) {
        guard let index = try? Data(contentsOf: url, options: .mappedIfSafe),
              let data = try? Data(contentsOf: url.deletingPathExtension().appendingPathExtension("pack"), options: .mappedIfSafe),
              index.number(at: 0) == 0xFF74_4F63, index.number(at: 4) == 2, let count = index.number(at: 8 + 255 * 4) else { return nil }
        // The names, a checksum and an offset for each object.
        guard index.count >= 8 + 1024 + count * (idLength + 8) else { return nil }
        self.index = index
        self.data = data
        self.idLength = idLength
        self.count = count
    }

    func offset(of id: [UInt8]) -> Int? {
        guard let first = id.first, let end = index.number(at: 8 + Int(first) * 4), end <= count else { return nil }
        var low = first == 0 ? 0 : index.number(at: 8 + (Int(first) - 1) * 4) ?? 0
        var high = end
        let names = 8 + 1024
        while low < high {
            let middle = (low + high) / 2
            let name = index[(names + middle * idLength)..<(names + (middle + 1) * idLength)]
            if name.elementsEqual(id) { return offset(number: middle) }
            if name.lexicographicallyPrecedes(id) { low = middle + 1 } else { high = middle }
        }
        return nil
    }

    private func offset(number: Int) -> Int? {
        let offsets = 8 + 1024 + count * (idLength + 4)
        guard let small = index.number(at: offsets + number * 4) else { return nil }
        guard small & 0x8000_0000 != 0 else { return small }
        // A pack of more than 2 GB keeps the large offsets in a table of their own.
        let large = offsets + count * 4 + (small & 0x7FFF_FFFF) * 8
        guard let high = index.number(at: large), high <= 0x7FFF_FFFF, let low = index.number(at: large + 4) else { return nil }
        return high << 32 | low
    }

    /// An object, or the differences to another that make it one: these are collected and then applied from the oldest.
    func object(at start: Int, chain: Int, base: ([UInt8], Int) throws -> (kind: GitObjects.Kind, bytes: [UInt8])?) throws -> (kind: GitObjects.Kind, bytes: [UInt8])? {
        var position = start
        var deltas: [[UInt8]] = []
        var result: (kind: GitObjects.Kind, bytes: [UInt8])
        while true {
            guard chain + deltas.count <= GitObjects.longestChain else { throw GitObjects.Damaged() }
            var next = position
            var byte = try self.byte(&next)
            let type = byte >> 4 & 7
            var size = Int(byte & 15)
            var shift = 4
            while byte & 0x80 != 0 {
                byte = try self.byte(&next)
                guard shift < 40 else { throw GitObjects.Damaged() }
                size |= Int(byte & 0x7F) << shift
                shift += 7
            }
            guard size <= GitObjects.largestObject else { throw GitObjects.Damaged() }
            if type == 6 {
                byte = try self.byte(&next)
                var distance = Int(byte & 0x7F)
                while byte & 0x80 != 0 {
                    byte = try self.byte(&next)
                    guard distance < 1 << 48 else { throw GitObjects.Damaged() }
                    distance = (distance + 1) << 7 | Int(byte & 0x7F)
                }
                // Always further to the front, so the chain cannot come back to where it was.
                guard distance > 0, distance < position else { throw GitObjects.Damaged() }
                deltas.append(try GitObjects.inflate(data, from: next, size: size))
                position -= distance
                continue
            }
            if type == 7 {
                guard data.count - next >= idLength else { throw GitObjects.Damaged() }
                let id = [UInt8](data[next..<next + idLength])
                deltas.append(try GitObjects.inflate(data, from: next + idLength, size: size))
                guard let found = try base(id, chain + deltas.count) else { return nil }
                result = found
            } else {
                let kind: GitObjects.Kind = type == 1 ? .commit : type == 2 ? .tree : .other
                guard kind != .other else { return (.other, []) }
                result = (kind, try GitObjects.inflate(data, from: next, size: size))
            }
            break
        }
        guard result.kind != .other else { return result }
        for delta in deltas.reversed() { result.bytes = try Self.apply(delta, to: result.bytes) }
        return result
    }

    private func byte(_ position: inout Int) throws -> UInt8 {
        guard data.indices.contains(position) else { throw GitObjects.Damaged() }
        defer { position += 1 }
        return data[position]
    }

    /// Copies pieces of `base` and inserts new bytes, as the difference says.
    private static func apply(_ delta: [UInt8], to base: [UInt8]) throws -> [UInt8] {
        var position = 0
        func byte() throws -> UInt8 {
            guard position < delta.count else { throw GitObjects.Damaged() }
            defer { position += 1 }
            return delta[position]
        }
        func size() throws -> Int {
            var value = 0
            var shift = 0
            while true {
                let next = try byte()
                guard shift < 42 else { throw GitObjects.Damaged() }
                value |= Int(next & 0x7F) << shift
                shift += 7
                if next & 0x80 == 0 { return value }
            }
        }
        let from = try size()
        let to = try size()
        guard from == base.count, to <= GitObjects.largestObject else { throw GitObjects.Damaged() }
        var result: [UInt8] = []
        result.reserveCapacity(to)
        while position < delta.count {
            let command = try byte()
            if command & 0x80 != 0 {
                var offset = 0
                var length = 0
                for bit in 0..<4 where command & 1 << bit != 0 { offset |= Int(try byte()) << (8 * bit) }
                for bit in 0..<3 where command & 16 << bit != 0 { length |= Int(try byte()) << (8 * bit) }
                if length == 0 { length = 0x10000 }
                guard offset + length <= base.count, result.count + length <= to else { throw GitObjects.Damaged() }
                result += base[offset..<offset + length]
            } else {
                let length = Int(command)
                guard length > 0, position + length <= delta.count, result.count + length <= to else { throw GitObjects.Damaged() }
                result += delta[position..<position + length]
                position += length
            }
        }
        guard result.count == to else { throw GitObjects.Damaged() }
        return result
    }
}

private extension Data {
    /// Four bytes, the most significant first.
    func number(at position: Int) -> Int? {
        guard position >= 0, count - position >= 4 else { return nil }
        return self[position..<position + 4].reduce(0) { $0 << 8 | Int($1) }
    }
}
