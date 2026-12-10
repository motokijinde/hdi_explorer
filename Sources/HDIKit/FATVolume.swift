import Foundation

public enum DirRef: Hashable {
    case root
    case cluster(Int)
}

public struct DirEntry: Identifiable, Hashable {
    /// イメージ内での 32 バイトのディレクトリエントリの位置
    public let id: Int
    public let rawName: [UInt8]
    public let name: String
    public let isDirectory: Bool
    public let size: Int
    public let date: Date?
    public let firstCluster: Int
    /// MS-DOS の属性バイト（R=0x01 H=0x02 S=0x04 D=0x10 A=0x20）
    public let attributes: UInt8

    public var isReadOnly: Bool { attributes & 0x01 != 0 }
    public var isHidden: Bool { attributes & 0x02 != 0 }
    public var isSystem: Bool { attributes & 0x04 != 0 }
    public var isArchive: Bool { attributes & 0x20 != 0 }
    /// ATTRIB 風の表示（例: "R-S-"）
    public var attrText: String {
        zip([0x01, 0x02, 0x04, 0x20] as [UInt8], "RHSA").map { attributes & $0 != 0 ? String($1) : "-" }.joined()
    }
}

/// 利用者が変えられる属性ビット（R・H・S・A）
public let changeableAttributes: UInt8 = 0x27

/// FAT12 / FAT16 の区画
public final class FATVolume {
    public let image: DiskImage
    public let partition: Partition
    let bytesPerSector: Int
    let sectorsPerCluster: Int
    let numFATs: Int
    let sectorsPerFAT: Int
    let rootEntries: Int
    let fatOffset: Int
    let rootOffset: Int
    let dataOffset: Int
    let clusterCount: Int
    public let isFAT12: Bool

    public var clusterBytes: Int { bytesPerSector * sectorsPerCluster }

    public init(image: DiskImage, partition: Partition) throws {
        self.image = image
        self.partition = partition
        let b = image.bytes
        let o = partition.offset
        guard o + 64 <= b.count else { throw HDIError.invalidFormat(L("区画がファイルの外にあります", "The partition is outside the file")) }
        bytesPerSector = b.u16(o + 11)
        sectorsPerCluster = Int(b[o + 13])
        let reserved = b.u16(o + 14)
        numFATs = Int(b[o + 16])
        rootEntries = b.u16(o + 17)
        sectorsPerFAT = b.u16(o + 22)
        let total = b.u16(o + 19) != 0 ? b.u16(o + 19) : b.u32(o + 32)
        guard [256, 512, 1024, 2048, 4096].contains(bytesPerSector),
              sectorsPerCluster > 0, sectorsPerCluster.nonzeroBitCount == 1,
              reserved > 0, numFATs > 0, rootEntries > 0, sectorsPerFAT > 0
        else { throw HDIError.invalidFormat(L("FATの情報を読み取れません", "Cannot read the FAT information")) }

        let rootSectors = (rootEntries * 32 + bytesPerSector - 1) / bytesPerSector
        fatOffset = o + reserved * bytesPerSector
        rootOffset = fatOffset + numFATs * sectorsPerFAT * bytesPerSector
        dataOffset = rootOffset + rootSectors * bytesPerSector
        let dataSectors = total - (reserved + numFATs * sectorsPerFAT + rootSectors)
        guard dataSectors > 0 else { throw HDIError.invalidFormat(L("FATの情報を読み取れません", "Cannot read the FAT information")) }
        clusterCount = dataSectors / sectorsPerCluster
        guard clusterCount < 65525 else { throw HDIError.invalidFormat(L("FAT32には対応していません", "FAT32 is not supported")) }
        isFAT12 = clusterCount < 4085
        guard dataOffset <= b.count else {
            throw HDIError.invalidFormat(L("区画がファイルの外にはみ出しています", "The partition extends past the end of the file"))
        }
        // 区画がファイルの終わりを越えている場合は、ファイルに収まるクラスタだけを使う
        usableClusters = min(clusterCount, (b.count - dataOffset) / (bytesPerSector * sectorsPerCluster))
    }

    // MARK: - FAT

    private let usableClusters: Int
    private var eoc: Int { isFAT12 ? 0xFFF : 0xFFFF }
    private var clusterRange: Range<Int> { 2..<usableClusters + 2 }

    func fatGet(_ n: Int) -> Int {
        let b = image.bytes
        if isFAT12 {
            let v = b.u16(fatOffset + n * 3 / 2)
            return n & 1 == 1 ? v >> 4 : v & 0xFFF
        }
        return b.u16(fatOffset + n * 2)
    }

    func fatSet(_ n: Int, _ v: Int) {
        for k in 0..<numFATs {
            let o = fatOffset + k * sectorsPerFAT * bytesPerSector
            if isFAT12 {
                let i = o + n * 3 / 2
                if n & 1 == 1 {
                    image.bytes[i] = (image.bytes[i] & 0x0F) | UInt8((v << 4) & 0xF0)
                    image.bytes[i + 1] = UInt8((v >> 4) & 0xFF)
                } else {
                    image.bytes[i] = UInt8(v & 0xFF)
                    image.bytes[i + 1] = (image.bytes[i + 1] & 0xF0) | UInt8((v >> 8) & 0x0F)
                }
            } else {
                image.bytes.put16(o + n * 2, v)
            }
        }
    }

    func chain(_ start: Int) -> [Int] {
        var result: [Int] = []
        var c = start
        while clusterRange.contains(c), result.count < clusterCount {
            result.append(c)
            c = fatGet(c)
        }
        return result
    }

    func clusterOffset(_ c: Int) -> Int { dataOffset + (c - 2) * clusterBytes }

    /// 空きクラスタを n 個確保してつなげる
    func allocate(_ n: Int) throws -> [Int] {
        var found: [Int] = []
        for c in clusterRange where found.count < n && fatGet(c) == 0 { found.append(c) }
        guard found.count == n else { throw HDIError.diskFull }
        for (i, c) in found.enumerated() { fatSet(c, i + 1 < n ? found[i + 1] : eoc) }
        return found
    }

    public var freeBytes: Int { clusterRange.filter { fatGet($0) == 0 }.count * clusterBytes }

    /// FAT の複製がすべて同じ内容か
    public var fatCopiesConsistent: Bool {
        let size = sectorsPerFAT * bytesPerSector
        let first = image.bytes[fatOffset..<fatOffset + size]
        return (1..<numFATs).allSatisfy { k in
            let o = fatOffset + k * size
            return image.bytes[o..<o + size] == first
        }
    }

    // MARK: - ディレクトリ

    func slots(_ dir: DirRef) -> [Int] {
        switch dir {
        case .root:
            return (0..<rootEntries).map { rootOffset + $0 * 32 }
        case .cluster(let c):
            return chain(c).flatMap { stride(from: clusterOffset($0), to: clusterOffset($0) + clusterBytes, by: 32) }
        }
    }

    public func list(_ dir: DirRef) -> [DirEntry] {
        let b = image.bytes
        var result: [DirEntry] = []
        for s in slots(dir) {
            if b[s] == 0 { break }
            if b[s] == 0xE5 { continue }
            let attr = b[s + 11]
            if attr == 0x0F || attr & 0x08 != 0 { continue }
            var raw = Array(b[s..<s + 11])
            if raw[0] == 0x2E { continue }  // "." と ".."
            if raw[0] == 0x05 { raw[0] = 0xE5 }
            result.append(DirEntry(
                id: s, rawName: raw, name: Self.decodeName(raw),
                isDirectory: attr & 0x10 != 0, size: b.u32(s + 28),
                date: Self.decodeDate(time: b.u16(s + 22), date: b.u16(s + 24)),
                firstCluster: b.u16(s + 26), attributes: attr))
        }
        return result
    }

    /// ルートディレクトリにあるボリュームラベル（なければ nil）
    public var volumeLabel: String? {
        let b = image.bytes
        for s in slots(.root) {
            if b[s] == 0 { break }
            if b[s] == 0xE5 || b[s + 11] == 0x0F || b[s + 11] & 0x08 == 0 { continue }
            var a = Array(b[s..<s + 11])
            while a.last == 0x20 { a.removeLast() }
            let label = String(data: Data(a), encoding: .shiftJIS) ?? String(decoding: a, as: UTF8.self)
            return label.isEmpty ? nil : label
        }
        return nil
    }

    private func freeSlot(in dir: DirRef) throws -> Int {
        let all = slots(dir)
        if let s = all.first(where: { image.bytes[$0] == 0 || image.bytes[$0] == 0xE5 }) { return s }
        guard case .cluster(let first) = dir else { throw HDIError.directoryFull }
        // サブディレクトリはクラスタを 1 つ足して広げる
        let c = try allocate(1)[0]
        fatSet(chain(first).last!, c)
        let o = clusterOffset(c)
        for i in o..<o + clusterBytes { image.bytes[i] = 0 }
        return o
    }

    // MARK: - ファイル操作

    public func readFile(_ entry: DirEntry) throws -> Data {
        var data = Data(capacity: entry.size)
        for c in chain(entry.firstCluster) where data.count < entry.size {
            let o = clusterOffset(c)
            data.append(contentsOf: image.bytes[o..<o + min(clusterBytes, entry.size - data.count)])
        }
        guard data.count == entry.size else { throw HDIError.invalidFormat(L("「\(entry.name)」のデータが壊れています", "The data of \"\(entry.name)\" is corrupted")) }
        return data
    }

    private var inTransaction = false

    /// まとめて行う操作。途中で失敗したらイメージを操作前の状態に戻す
    public func transaction<T>(_ body: () throws -> T) throws -> T {
        if inTransaction { return try body() }
        let snapshot = image.bytes
        inTransaction = true
        defer { inTransaction = false }
        do {
            return try body()
        } catch {
            image.bytes = snapshot
            throw error
        }
    }

    /// 名前でエントリを探す（大文字・小文字は区別しない）
    public func entry(named name: String, in dir: DirRef) -> DirEntry? {
        guard let raw = try? Self.encodeName(name) else { return nil }
        return list(dir).first { $0.rawName == raw }
    }

    private func writeEntry(at s: Int, raw: [UInt8], attr: UInt8, date: Date, cluster: Int, size: Int) {
        var stored = raw
        if stored[0] == 0xE5 { stored[0] = 0x05 }
        image.bytes.replaceSubrange(s..<s + 11, with: stored)
        image.bytes[s + 11] = attr
        for j in s + 12..<s + 22 { image.bytes[j] = 0 }
        let (t, d) = Self.encodeDate(date)
        image.bytes.put16(s + 22, t)
        image.bytes.put16(s + 24, d)
        image.bytes.put16(s + 26, cluster)
        image.bytes.put32(s + 28, size)
    }

    /// ファイルを追加する。失敗したときはイメージを元の状態に戻す
    public func addFile(name: String, data: Data, date: Date, to dir: DirRef, overwrite: Bool = false,
                        attributes: UInt8 = 0x20) throws {
        let raw = try Self.encodeName(name)
        try transaction {
            if let existing = list(dir).first(where: { $0.rawName == raw }) {
                guard overwrite, !existing.isDirectory else { throw HDIError.alreadyExists(Self.decodeName(raw)) }
                try delete(existing)
            }
            let clusters = try allocate((data.count + clusterBytes - 1) / clusterBytes)
            let src = [UInt8](data)
            for (i, c) in clusters.enumerated() {
                let o = clusterOffset(c)
                let start = i * clusterBytes
                let n = min(clusterBytes, src.count - start)
                image.bytes.replaceSubrange(o..<o + n, with: src[start..<start + n])
                for j in o + n..<o + clusterBytes { image.bytes[j] = 0 }
            }
            let s = try freeSlot(in: dir)
            writeEntry(at: s, raw: raw, attr: attributes & changeableAttributes, date: date, cluster: clusters.first ?? 0, size: data.count)
        }
    }

    /// フォルダを作る。失敗したときはイメージを元の状態に戻す
    @discardableResult
    public func createDirectory(name: String, date: Date, in dir: DirRef, attributes: UInt8 = 0) throws -> DirRef {
        let raw = try Self.encodeName(name)
        guard !list(dir).contains(where: { $0.rawName == raw }) else { throw HDIError.alreadyExists(Self.decodeName(raw)) }
        return try transaction {
            let c = try allocate(1)[0]
            let o = clusterOffset(c)
            for i in o..<o + clusterBytes { image.bytes[i] = 0 }
            var parent = 0
            if case .cluster(let p) = dir { parent = p }
            let dot: [UInt8] = [0x2E] + Array(repeating: 0x20, count: 10)
            let dotdot: [UInt8] = [0x2E, 0x2E] + Array(repeating: 0x20, count: 9)
            writeEntry(at: o, raw: dot, attr: 0x10, date: date, cluster: c, size: 0)
            writeEntry(at: o + 32, raw: dotdot, attr: 0x10, date: date, cluster: parent, size: 0)
            let s = try freeSlot(in: dir)
            writeEntry(at: s, raw: raw, attr: 0x10 | (attributes & changeableAttributes), date: date, cluster: c, size: 0)
            return .cluster(c)
        }
    }

    /// 属性を変える（R・H・S・A だけ。フォルダの印などはそのまま）
    public func setAttributes(_ entry: DirEntry, _ attr: UInt8) {
        let s = entry.id + 11
        image.bytes[s] = (image.bytes[s] & ~changeableAttributes) | (attr & changeableAttributes)
    }

    /// 名前を変える（MS-DOS の REN と同じく、日付・属性・中身はそのまま）
    public func rename(_ entry: DirEntry, to name: String, in dir: DirRef) throws {
        let raw = try Self.encodeName(name)
        guard raw != entry.rawName else { return }
        guard !list(dir).contains(where: { $0.rawName == raw }) else { throw HDIError.alreadyExists(Self.decodeName(raw)) }
        var stored = raw
        if stored[0] == 0xE5 { stored[0] = 0x05 }
        image.bytes.replaceSubrange(entry.id..<entry.id + 11, with: stored)
    }

    /// ファイルを削除する。フォルダなら中身ごと削除する
    public func delete(_ entry: DirEntry) throws {
        try transaction {
            if entry.isDirectory, clusterRange.contains(entry.firstCluster) {
                for child in list(.cluster(entry.firstCluster)) { try delete(child) }
            }
            for c in chain(entry.firstCluster) { fatSet(c, 0) }
            image.bytes[entry.id] = 0xE5
        }
    }

    // MARK: - 名前と日付

    static func decodeName(_ raw: [UInt8]) -> String {
        func part(_ s: ArraySlice<UInt8>) -> String {
            var a = Array(s)
            while a.last == 0x20 { a.removeLast() }
            return String(data: Data(a), encoding: .shiftJIS) ?? String(decoding: a, as: UTF8.self)
        }
        let base = part(raw[0..<8]), ext = part(raw[8..<11])
        return ext.isEmpty ? base : base + "." + ext
    }

    static func encodeName(_ name: String) throws -> [UInt8] {
        // Mac のファイル名は濁点が分かれている（NFD）ことがあるので合成してから変換する
        let n = name.precomposedStringWithCanonicalMapping
        let upper = String(n.map { $0.isASCII ? Character($0.uppercased()) : $0 })
        var base = upper, ext = ""
        if let dot = upper.lastIndex(of: "."), dot != upper.startIndex {
            base = String(upper[..<dot])
            ext = String(upper[upper.index(after: dot)...])
        }
        guard let b = base.data(using: .shiftJIS), let e = ext.data(using: .shiftJIS),
              (1...8).contains(b.count), e.count <= 3,
              isValidSJISName([UInt8](b)), isValidSJISName([UInt8](e))
        else { throw HDIError.invalidName(name) }
        return [UInt8](b) + Array(repeating: 0x20, count: 8 - b.count)
             + [UInt8](e) + Array(repeating: 0x20, count: 3 - e.count)
    }

    private static func isValidSJISName(_ b: [UInt8]) -> Bool {
        let bad = Set("\"*+,./:;<=>?[\\]| ".utf8)
        var i = 0
        while i < b.count {
            let c = b[i]
            if (0x81...0x9F).contains(c) || (0xE0...0xFC).contains(c) { i += 2; continue }  // 全角文字
            if c < 0x20 || bad.contains(c) { return false }
            i += 1
        }
        return true
    }

    static func decodeDate(time: Int, date: Int) -> Date? {
        guard date != 0 else { return nil }
        var c = DateComponents()
        c.year = 1980 + (date >> 9)
        c.month = (date >> 5) & 15
        c.day = date & 31
        c.hour = time >> 11
        c.minute = (time >> 5) & 63
        c.second = (time & 31) * 2
        return Calendar.current.date(from: c)
    }

    static func encodeDate(_ d: Date) -> (time: Int, date: Int) {
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: d)
        let y = min(max(c.year! - 1980, 0), 127)
        return ((c.hour! << 11) | (c.minute! << 5) | (c.second! / 2), (y << 9) | (c.month! << 5) | c.day!)
    }
}
