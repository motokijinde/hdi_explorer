import Foundation

public enum HDIError: LocalizedError {
    case invalidFormat(String)
    case invalidName(String)
    case alreadyExists(String)
    case diskFull
    case directoryFull

    public var errorDescription: String? {
        switch self {
        case .invalidFormat(let s):
            return L("ディスクイメージの形式が正しくありません（\(s)）", "The disk image format is not valid (\(s))")
        case .invalidName(let s):
            return L("「\(s)」はMS-DOSのファイル名（8文字＋拡張子3文字）にできません",
                     "\"\(s)\" cannot be made into an MS-DOS file name (8 characters + 3-character extension)")
        case .alreadyExists(let s): return L("「\(s)」は既に存在します", "\"\(s)\" already exists")
        case .diskFull: return L("ディスクの空き容量が足りません", "Not enough free space on the disk")
        case .directoryFull: return L("このフォルダにはこれ以上ファイルを追加できません", "No more files can be added to this folder")
        }
    }

    /// ディスクイメージを開けなかったとき、macOS は「開けませんでした」の下にこの文を理由として出す
    /// （これがないと理由が表示されない）
    public var failureReason: String? { errorDescription }
}

extension Array where Element == UInt8 {
    func u16(_ o: Int) -> Int { Int(self[o]) | Int(self[o + 1]) << 8 }
    func u32(_ o: Int) -> Int { u16(o) | u16(o + 2) << 16 }
    mutating func put16(_ o: Int, _ v: Int) {
        self[o] = UInt8(v & 0xFF)
        self[o + 1] = UInt8((v >> 8) & 0xFF)
    }
    mutating func put32(_ o: Int, _ v: Int) {
        put16(o, v & 0xFFFF)
        put16(o + 2, (v >> 16) & 0xFFFF)
    }
}

/// PC-98 の区画（パーティション）。フロッピーはディスク全体を 1 つの区画として扱う
public struct Partition: Identifiable, Hashable {
    public let id: Int
    public let name: String
    public let offset: Int
}

public enum DiskFormat {
    case hdi, nhd, d88, hdm, fdi
}

/// ディスクイメージ（ファイル全体をメモリに読み込んで扱う）
///
/// `bytes` はディスクの中身を先頭から順に並べたもの。
/// HDI・NHD・HDM・FDI はファイルそのもの、D88 はセクタのデータだけをトラック・セクタ番号の順に並べたもの。
public final class DiskImage {
    public let url: URL
    public let format: DiskFormat
    var bytes: [UInt8]
    public private(set) var partitions: [Partition] = []
    /// D88 のファイル全体と、`bytes` の各セクタがファイルのどこにあるか
    private var d88File: [UInt8] = []
    private var d88Sectors: [(offset: Int, size: Int)] = []

    private static let nhdSignature = Array("T98HDDIMAGE.R0".utf8)
    private static let unformatted = L("未フォーマットのディスクは、エミュレーター上でFORMATしてから開いてください",
                                        "For an unformatted disk, run FORMAT in the emulator before opening it")

    public init(url: URL) throws {
        self.url = url
        let file = [UInt8](try Data(contentsOf: url))
        if file.starts(with: Self.nhdSignature) {
            format = .nhd
            bytes = file
            guard file.count >= 0x120 else { throw HDIError.invalidFormat(L("NHDヘッダーを読み取れません", "Cannot read the NHD header")) }
            try findHDDPartitions(dataStart: file.u32(0x110), sectorSize: file.u16(0x11C),
                                  sectorsPerTrack: file.u16(0x11A), heads: file.u16(0x118))
        } else if ["d88", "d98", "88d", "98d"].contains(url.pathExtension.lowercased()) {
            format = .d88
            bytes = []
            d88File = file
            try loadD88()
        } else if url.pathExtension.lowercased() == "hdm" {
            // HDM: ヘッダーのないフロッピー（セクタのデータをそのまま並べたもの）
            format = .hdm
            bytes = file
            let p = Partition(id: 0, name: L("フロッピー", "Floppy"), offset: 0)
            guard (try? FATVolume(image: self, partition: p)) != nil else {
                throw HDIError.invalidFormat(L("MS-DOSのディスクではありません。", "Not an MS-DOS disk. ") + Self.unformatted)
            }
            partitions = [p]
        } else if url.pathExtension.lowercased() == "fdi" {
            // FDI: ヘッダーのあとに、フロッピーのセクタのデータをそのまま並べたもの
            format = .fdi
            bytes = file
            guard file.count >= 32 else { throw HDIError.invalidFormat(L("ファイルが小さすぎます", "The file is too small")) }
            let headerSize = file.u32(0x08), sectorSize = file.u32(0x10)
            guard headerSize >= 32, [128, 256, 512, 1024].contains(sectorSize),
                  headerSize + sectorSize * file.u32(0x14) * file.u32(0x18) * file.u32(0x1C) == file.count
            else { throw HDIError.invalidFormat(L("FDIヘッダーを読み取れません", "Cannot read the FDI header")) }
            let p = Partition(id: 0, name: L("フロッピー", "Floppy"), offset: headerSize)
            guard (try? FATVolume(image: self, partition: p)) != nil else {
                throw HDIError.invalidFormat(L("MS-DOSのディスクではありません。", "Not an MS-DOS disk. ") + Self.unformatted)
            }
            partitions = [p]
        } else {
            format = .hdi
            bytes = file
            guard file.count >= 32 else { throw HDIError.invalidFormat(L("ファイルが小さすぎます", "The file is too small")) }
            let headerSize = file.u32(0x08)
            guard headerSize >= 32, headerSize + file.u32(0x0C) <= file.count else {
                throw HDIError.invalidFormat(L("HDIヘッダーを読み取れません", "Cannot read the HDI header"))
            }
            try findHDDPartitions(dataStart: headerSize, sectorSize: file.u32(0x10),
                                  sectorsPerTrack: file.u32(0x14), heads: file.u32(0x18))
        }
    }

    /// ハードディスクの区画情報（1 セクタ目に 32 バイト × 最大 16 個）を読む
    private func findHDDPartitions(dataStart: Int, sectorSize: Int, sectorsPerTrack: Int, heads: Int) throws {
        guard [256, 512, 1024].contains(sectorSize), sectorsPerTrack > 0, heads > 0 else {
            throw HDIError.invalidFormat(L("ディスクの情報を読み取れません", "Cannot read the disk information"))
        }
        let table = dataStart + sectorSize
        guard table + 16 * 32 <= bytes.count else { throw HDIError.invalidFormat(L("区画情報がありません", "No partition information")) }
        for i in 0..<16 {
            let e = table + i * 32
            if bytes[e..<e + 32].allSatisfy({ $0 == 0 }) { continue }
            let sector = Int(bytes[e + 8]), head = Int(bytes[e + 9]), cyl = bytes.u16(e + 10)
            let offset = dataStart + ((cyl * heads + head) * sectorsPerTrack + sector) * sectorSize
            let p = Partition(id: i, name: Self.decodeLabel(bytes[e + 16..<e + 32]) ?? L("区画\(i + 1)", "Partition \(i + 1)"), offset: offset)
            if (try? FATVolume(image: self, partition: p)) != nil { partitions.append(p) }
        }
        if partitions.isEmpty { throw HDIError.invalidFormat(L("MS-DOSの区画が見つかりません。", "No MS-DOS partition found. ") + Self.unformatted) }
    }

    /// D88 のセクタを並べ直して `bytes` を作る
    private func loadD88() throws {
        let f = d88File
        guard f.count >= 0x2B0 else { throw HDIError.invalidFormat(L("D88ヘッダーを読み取れません", "Cannot read the D88 header")) }
        var sectorSize = 0
        var trackEnded = false
        for t in 0..<164 {
            let track = f.u32(0x20 + t * 4)
            if track == 0 { trackEnded = true; continue }
            guard !trackEnded, track + 16 <= f.count else {
                throw HDIError.invalidFormat(L("トラックの並びが正しくありません", "The track order is not valid"))
            }
            var list: [(r: Int, offset: Int, size: Int)] = []
            var p = track
            for _ in 0..<f.u16(track + 4) {
                guard p + 16 <= f.count else { throw HDIError.invalidFormat(L("セクタ情報が壊れています", "The sector information is corrupted")) }
                let size = f.u16(p + 14)
                guard p + 16 + size <= f.count else { throw HDIError.invalidFormat(L("セクタ情報が壊れています", "The sector information is corrupted")) }
                list.append((Int(f[p + 2]), p + 16, size))
                p += 16 + size
            }
            for s in list.sorted(by: { $0.r < $1.r }) {
                if sectorSize == 0 { sectorSize = s.size }
                guard s.size == sectorSize else {
                    throw HDIError.invalidFormat(L("セクタの大きさがそろっていないため、MS-DOSのディスクとして読めません",
                                                   "Cannot be read as an MS-DOS disk because the sector sizes are not uniform"))
                }
                d88Sectors.append((s.offset, s.size))
                bytes.append(contentsOf: f[s.offset..<s.offset + s.size])
            }
        }
        guard !d88Sectors.isEmpty else { throw HDIError.invalidFormat(L("トラックがありません。", "No tracks found. ") + Self.unformatted) }
        let p = Partition(id: 0, name: Self.decodeLabel(f[0..<17]) ?? L("フロッピー", "Floppy"), offset: 0)
        guard (try? FATVolume(image: self, partition: p)) != nil else {
            throw HDIError.invalidFormat(L("MS-DOSのディスクではありません。", "Not an MS-DOS disk. ") + Self.unformatted)
        }
        partitions = [p]
    }

    private static func decodeLabel(_ raw: ArraySlice<UInt8>) -> String? {
        var a = Array(raw)
        if let nul = a.firstIndex(of: 0) { a.removeSubrange(nul...) }
        while a.last == 0x20 { a.removeLast() }
        guard !a.isEmpty else { return nil }
        return String(data: Data(a), encoding: .shiftJIS)
    }

    /// ファイルに書き戻す
    public func save() throws {
        if format == .d88 {
            var pos = 0
            for s in d88Sectors {
                d88File.replaceSubrange(s.offset..<s.offset + s.size, with: bytes[pos..<pos + s.size])
                pos += s.size
            }
            try Data(d88File).write(to: url, options: .atomic)
        } else {
            try Data(bytes).write(to: url, options: .atomic)
        }
    }
}
