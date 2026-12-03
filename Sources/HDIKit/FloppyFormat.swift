import Foundation

/// PC-98 の MS-DOS フロッピーの種類（D88 の種類のバイトと、MS-DOS の FORMAT と同じ BPB）
public enum FloppyFormat: CaseIterable {
    case fd2DD, fd2HD, fd144

    public var name: String {
        switch self {
        case .fd2DD: return L("2DD（640KB）", "2DD (640KB)")
        case .fd2HD: return L("2HD（1.25MB）", "2HD (1.25MB)")
        case .fd144: return "1.44MB"
        }
    }

    var d88Type: UInt8 { [0x10, 0x20, 0x21][index] }
    var sectorSize: Int { [512, 1024, 512][index] }
    var sectorsPerTrack: Int { [8, 8, 18][index] }
    var cylinders: Int { [80, 77, 80][index] }
    var sectorsPerCluster: Int { [2, 1, 1][index] }
    var sectorsPerFAT: Int { [2, 2, 9][index] }
    var rootEntries: Int { [112, 192, 224][index] }
    var media: UInt8 { [0xFB, 0xFE, 0xF0][index] }
    private var index: Int { Self.allCases.firstIndex(of: self)! }

    init?(d88Type: UInt8) {
        guard let f = Self.allCases.first(where: { $0.d88Type == d88Type }) else { return nil }
        self = f
    }
}

extension DiskImage {
    /// トラックが 1 つもない（np2 の「新しいディスク」で作ったままの）D88 なら、その種類を返す
    public static func unformattedFloppy(at url: URL) -> FloppyFormat? {
        guard ["d88", "d98", "88d", "98d"].contains(url.pathExtension.lowercased()),
              let f = try? [UInt8](Data(contentsOf: url)), f.count >= 0x2B0,
              (0..<164).allSatisfy({ f.u32(0x20 + $0 * 4) == 0 })
        else { return nil }
        return FloppyFormat(d88Type: f[0x1B])
    }

    /// D88 を MS-DOS のデータ用ディスクとしてフォーマットする（起動はできない）
    ///
    /// ヘッダーの名前と書き込み禁止の印はそのまま残す
    public static func formatFloppy(at url: URL, as format: FloppyFormat) throws {
        let old = [UInt8](try Data(contentsOf: url))
        guard old.count >= 0x2B0 else { throw HDIError.invalidFormat(L("D88ヘッダーを読み取れません", "Cannot read the D88 header")) }
        let ss = format.sectorSize, spt = format.sectorsPerTrack
        let trackBytes = spt * (16 + ss)
        let tracks = format.cylinders * 2
        var f = Array(old[0..<0x2B0])
        f[0x1B] = format.d88Type
        f.put32(0x1C, 0x2B0 + tracks * trackBytes)
        for t in 0..<164 { f.put32(0x20 + t * 4, t < tracks ? 0x2B0 + t * trackBytes : 0) }

        // 論理セクタの順（シリンダ → 面 → セクタ）にデータを作る
        var data = [UInt8](repeating: 0, count: tracks * spt * ss)
        writeBootSector(&data, format: format)
        for k in 0..<2 {
            let o = (1 + k * format.sectorsPerFAT) * ss
            data[o] = format.media
            data[o + 1] = 0xFF
            data[o + 2] = 0xFF
        }

        let n = UInt8(ss.trailingZeroBitCount - 7)  // 128 << N
        for t in 0..<tracks {
            for r in 1...spt {
                var h = [UInt8](repeating: 0, count: 16)
                h[0] = UInt8(t / 2)
                h[1] = UInt8(t % 2)
                h[2] = UInt8(r)
                h[3] = n
                h.put16(4, spt)
                h.put16(14, ss)
                let s = (t * spt + r - 1) * ss
                f += h
                f += data[s..<s + ss]
            }
        }
        try Data(f).write(to: url, options: .atomic)
    }

    /// 起動しようとしたら「起動できません」と表示して止まるだけのプログラム（どこに置いても動く）
    ///
    /// 左の番号は、このプログラムの先頭からの位置
    static let haltCode: [UInt8] = [
        0xFC,                                // 00: cld
        0xE8, 0x00, 0x00,                    // 01: call 04
        0x5E,                                // 04: pop si
        0x83, 0xC6, 0x20,                    // 05: add si, 20h      → si = メッセージ（24）
        0xB8, 0x00, 0xA0,                    // 08: mov ax, A000h    （テキスト画面）
        0x8E, 0xC0,                          // 0B: mov es, ax
        0x31, 0xFF,                          // 0D: xor di, di
        0x2E, 0xAC,                          // 0F: cs lodsb
        0x08, 0xC0,                          // 11: or al, al
        0x74, 0x0B,                          // 13: jz 20
        0x30, 0xE4,                          // 15: xor ah, ah
        0xAB,                                // 17: stosw
        0x26, 0xC6, 0x85, 0xFE, 0x1F, 0xE1,  // 18: mov byte es:[di+1FFEh], E1h（白い文字）
        0xEB, 0xEF,                          // 1E: jmp 0F
        0xFA,                                // 20: cli
        0xF4,                                // 21: hlt
        0xEB, 0xFC,                          // 22: jmp 20
    ] + Array("This disk is not bootable.".utf8) + [0]

    /// BPB と、起動できないことを表示するプログラム
    private static func writeBootSector(_ d: inout [UInt8], format: FloppyFormat) {
        let code: [UInt8] = [0xEB, 0x1C, 0x90]   // jmp 1E
            + Array("NEC 2.00".utf8) + [UInt8](repeating: 0, count: 19) + haltCode
        d.replaceSubrange(0..<code.count, with: code)
        let total = format.cylinders * 2 * format.sectorsPerTrack
        d.put16(11, format.sectorSize)
        d[13] = UInt8(format.sectorsPerCluster)
        d.put16(14, 1)                           // 予約セクタ
        d[16] = 2                                // FAT の数
        d.put16(17, format.rootEntries)
        d.put16(19, total)
        d[21] = format.media
        d.put16(22, format.sectorsPerFAT)
        d.put16(24, format.sectorsPerTrack)
        d.put16(26, 2)                           // 面の数
    }
}
