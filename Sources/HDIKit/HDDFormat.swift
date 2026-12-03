import Foundation

/// ハードディスクイメージの形（HDI・NHD のヘッダーから読む）
public struct HDDGeometry: Equatable {
    public let headerSize: Int
    public let sectorSize: Int
    public let sectorsPerTrack: Int
    public let heads: Int
    public let cylinders: Int

    /// シリンダ 0 は IPL と区画情報に使うので、区画はシリンダ 1 から最後まで
    public var partitionBytes: Int { (cylinders - 1) * heads * sectorsPerTrack * sectorSize }

    init?(file f: [UInt8]) {
        if f.starts(with: Array("T98HDDIMAGE.R0".utf8)) {
            guard f.count >= 0x120 else { return nil }
            headerSize = f.u32(0x110)
            cylinders = f.u32(0x114)
            heads = f.u16(0x118)
            sectorsPerTrack = f.u16(0x11A)
            sectorSize = f.u16(0x11C)
        } else {
            guard f.count >= 32 else { return nil }
            headerSize = f.u32(0x08)
            sectorSize = f.u32(0x10)
            sectorsPerTrack = f.u32(0x14)
            heads = f.u32(0x18)
            cylinders = f.u32(0x1C)
        }
    }
}

/// MS-DOS の FORMAT と同じ決め方で選んだ、区画の BPB の値
struct HDDLayout: Equatable {
    var bytesPerSector: Int
    var sectorsPerCluster: Int
    var reserved: Int
    var rootEntries: Int
    var sectorsPerFAT: Int
    var totalSectors: Int
    var isFAT12: Bool

    /// 本物の MS-DOS で FORMAT したディスクと同じになるように決める
    /// - 64MB まで: 1024 バイトの論理セクタ（MS-DOS 3.3 でも読める）
    /// - それより大きい: 512 バイトの論理セクタで、総セクタ数は 32 ビット（MS-DOS 5.0 以降）
    /// - クラスタが 4KB 以下で済むなら FAT12、そうでなければ FAT16 で、クラスタはできるだけ小さく
    ///
    /// 256 バイトセクタ（SASI）の HDD は、本物の MS-DOS 3.3 で FORMAT したディスクと同じにする
    /// （1024 バイトの論理セクタ、ルート 1280 個、FAT12 でクラスタはできるだけ小さく）
    init?(partitionBytes: Int, physicalSectorSize: Int = 512) {
        let sasi = physicalSectorSize == 256
        let bytesPerSector = sasi || partitionBytes / 1024 <= 0xFFFF ? 1024 : 512
        let totalSectors = partitionBytes / bytesPerSector
        guard !sasi || totalSectors <= 0xFFFF else { return nil }
        let reserved = 1024 / bytesPerSector
        let rootEntries = sasi ? 1280 : bytesPerSector == 1024 ? 1024 : 3072
        let rootSectors = rootEntries * 32 / bytesPerSector
        self.bytesPerSector = bytesPerSector
        self.totalSectors = totalSectors
        self.reserved = reserved
        self.rootEntries = rootEntries
        func fit(spc: Int, fat12: Bool) -> Int? {
            var spf = 1
            while true {
                let clusters = (totalSectors - reserved - 2 * spf - rootSectors) / spc
                guard clusters > 0 else { return nil }
                let need = fat12 ? ((clusters + 2) * 3 + 1) / 2 : (clusters + 2) * 2
                let needSectors = (need + bytesPerSector - 1) / bytesPerSector
                if needSectors <= spf { return clusters < (fat12 ? 4085 : 65525) ? spf : nil }
                spf = needSectors
            }
        }
        var chosen: (Int, Int, Bool)?
        for spc in [1, 2, 4, 8, 16, 32] where spc * bytesPerSector <= (sasi ? 32768 : 4096) {
            if let spf = fit(spc: spc, fat12: true) { chosen = (spc, spf, true); break }
        }
        if chosen == nil && !sasi {
            var spc = 1
            while spc * bytesPerSector <= 32768 {
                if let spf = fit(spc: spc, fat12: false) { chosen = (spc, spf, false); break }
                spc *= 2
            }
        }
        guard let (spc, spf, fat12) = chosen else { return nil }
        sectorsPerCluster = spc
        sectorsPerFAT = spf
        isFAT12 = fat12
    }
}

extension DiskImage {
    /// np2 の「新しいディスク」で作ったままの（IPL だけ入っていて区画が 1 つもない）HDD なら、その形を返す
    ///
    /// 512 バイトセクタ（NHD など）と 256 バイトセクタ（np2 の SASI の HDI）に対応
    public static func unformattedHDD(at url: URL) -> HDDGeometry? {
        guard !["d88", "d98", "88d", "98d", "hdm", "fdi"].contains(url.pathExtension.lowercased()),
              let f = try? [UInt8](Data(contentsOf: url)),
              let g = HDDGeometry(file: f), [256, 512].contains(g.sectorSize), g.cylinders >= 2,
              g.heads > 0, g.sectorsPerTrack > 0,
              f.count >= g.headerSize + g.cylinders * g.heads * g.sectorsPerTrack * g.sectorSize
        else { return nil }
        let s0 = g.headerSize, ss = g.sectorSize
        guard f[s0 + 4..<s0 + 8] == ArraySlice("IPL1".utf8),
              f[s0 + ss..<s0 + 1024].allSatisfy({ $0 == 0 }),
              HDDLayout(partitionBytes: g.partitionBytes, physicalSectorSize: ss) != nil
        else { return nil }
        return g
    }

    /// HDD 全体を 1 つの MS-DOS の区画にしてフォーマットする（データ用。起動はできない）
    ///
    /// シリンダ 0 の IPL（np2 が入れたもの）はそのまま使う
    public static func formatHDD(at url: URL) throws {
        var f = [UInt8](try Data(contentsOf: url))
        guard let g = HDDGeometry(file: f), [256, 512].contains(g.sectorSize),
              let layout = HDDLayout(partitionBytes: g.partitionBytes, physicalSectorSize: g.sectorSize)
        else { throw HDIError.invalidFormat(L("フォーマットできない形のディスクです", "This disk cannot be formatted because of its layout")) }
        let lastCyl = g.cylinders - 1
        let ss = g.sectorSize

        // 区画情報（セクタ 1 から 512 バイト）
        let t = g.headerSize + ss
        for i in t..<t + 512 { f[i] = 0 }
        f[t] = 0xA1                                       // 起動できる印 + MS-DOS
        f[t + 1] = layout.isFAT12 ? 0x81 : (g.partitionBytes < 32 << 20 ? 0x91 : 0xA1)  // 有効 + FAT の種類
        f.put16(t + 6, 1)                                 // IPL の位置: シリンダ 1
        f.put16(t + 10, 1)                                // 始まり: シリンダ 1
        f.put16(t + 14, lastCyl)                          // 終わり: 最後のシリンダ（ヘッド・セクタ 0 は「最後まで」）
        f.replaceSubrange(t + 16..<t + 32, with: Array("MS-DOS          ".utf8))

        // 区画の先頭: 起動セクタと BPB
        let p = g.headerSize + g.heads * g.sectorsPerTrack * ss
        let bps = layout.bytesPerSector
        let systemBytes = (layout.reserved + 2 * layout.sectorsPerFAT) * bps + layout.rootEntries * 32
        for i in p..<p + systemBytes { f[i] = 0 }
        let boot: [UInt8] = [0xEB, 0x3C, 0x90] + Array("NEC  5.0".utf8)
        f.replaceSubrange(p..<p + boot.count, with: boot)
        f.put16(p + 11, bps)
        f[p + 13] = UInt8(layout.sectorsPerCluster)
        f.put16(p + 14, layout.reserved)
        f[p + 16] = 2
        f.put16(p + 17, layout.rootEntries)
        f.put16(p + 19, layout.totalSectors <= 0xFFFF ? layout.totalSectors : 0)
        f[p + 21] = 0xF8
        f.put16(p + 22, layout.sectorsPerFAT)
        f.put16(p + 24, g.sectorsPerTrack)
        f.put16(p + 26, g.heads)
        f.put32(p + 28, g.heads * g.sectorsPerTrack)     // 区画より前の物理セクタ数
        f.put32(p + 32, layout.totalSectors <= 0xFFFF ? 0 : layout.totalSectors)
        f[p + 36] = 0x80                                  // ドライブ番号
        f[p + 38] = 0x29                                  // 拡張 BPB の印
        f.put32(p + 39, Int(UInt32.random(in: 0...UInt32.max)))  // ボリュームのシリアル番号
        f.replaceSubrange(p + 43..<p + 54, with: Array("NO NAME    ".utf8))
        f.replaceSubrange(p + 54..<p + 62, with: Array((layout.isFAT12 ? "FAT12   " : "FAT16   ").utf8))
        f.replaceSubrange(p + 62..<p + 62 + haltCode.count, with: haltCode)

        // FAT の先頭（メディアバイトと終わりの印）。MS-DOS 3.3 の SASI の HDD は FE になっている
        for k in 0..<2 {
            let o = p + (layout.reserved + k * layout.sectorsPerFAT) * bps
            f[o] = ss == 256 ? 0xFE : 0xF8
            f[o + 1] = 0xFF
            f[o + 2] = 0xFF
            if !layout.isFAT12 { f[o + 3] = 0xFF }
        }
        try Data(f).write(to: url, options: .atomic)
    }
}
