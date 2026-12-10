// HDIKit の動作確認。使い方: hdikit-selftest <HDIのコピー>
// 渡したファイルは書き換えられるので、必ずコピーを渡すこと
import Foundation
@testable import HDIKit

func check(_ ok: Bool, _ what: String) {
    print(ok ? "OK  \(what)" : "NG  \(what)")
    if !ok { exit(1) }
}

// hdikit-selftest --format <作業フォルダ> <本物の2HDのD88> <本物の512バイトセクタのHDI> <np2で作った空のNHD>
//                 [<MS-DOS 3.3 で FORMAT した 256 バイトセクタの HDI> <np2で作った空の 256 バイトセクタの HDI>]
// フロッピーと HDD のフォーマットを確かめる
if [6, 8].contains(CommandLine.arguments.count), CommandLine.arguments[1] == "--format" {
    let dir = URL(fileURLWithPath: CommandLine.arguments[2])
    let real = [UInt8](try! Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[3])))
    let realHDI = [UInt8](try! Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[4])))
    let np2NHD = [UInt8](try! Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[5])))

    /// NHD を作る（IPL は np2 が作ったものを使う）
    func makeNHD(cylinders: Int, heads: Int, spt: Int) -> [UInt8] {
        var f = Array(np2NHD[0..<512 + 512])
        f.put32(0x114, cylinders)
        f.put16(0x118, heads)
        f.put16(0x11A, spt)
        return f + [UInt8](repeating: 0, count: cylinders * heads * spt * 512 - 512)
    }

    func checkHDD(_ name: String, _ file: [UInt8], fat12: Bool, ext: String = "nhd") throws -> [UInt8] {
        let url = dir.appendingPathComponent("\(name).\(ext)")
        try Data(file).write(to: url)
        let g = DiskImage.unformattedHDD(at: url)
        check(g != nil, "\(name): 未フォーマットと判定")
        try DiskImage.formatHDD(at: url)
        check(DiskImage.unformattedHDD(at: url) == nil, "\(name): フォーマット後は未フォーマットではない")
        let image = try DiskImage(url: url)
        check(image.partitions.count == 1 && image.partitions[0].name == "MS-DOS", "\(name): 区画が1つ見える")
        let v = try FATVolume(image: image, partition: image.partitions[0])
        check(v.list(.root).isEmpty && v.fatCopiesConsistent && v.isFAT12 == fat12,
              "\(name): 空のFAT\(fat12 ? 12 : 16)として開ける（空き \(v.freeBytes) バイト）")
        let data = Data((0..<100_000).map { UInt8(truncatingIfNeeded: $0 &* 7) })
        try v.addFile(name: "A.BIN", data: data, date: Date(), to: .root)
        try image.save()
        let v2 = try FATVolume(image: DiskImage(url: url), partition: image.partitions[0])
        check(try v2.readFile(v2.entry(named: "A.BIN", in: .root)!) == data, "\(name): 書き込んで読み戻し")
        return [UInt8](try Data(contentsOf: url))
    }

    do {
        // 本物の 12MB の HDI（MS-DOS 5.0 で FORMAT）と同じ形で作って比べる
        let hg = HDDGeometry(file: realHDI)!
        let mine = try checkHDD("hdd12m", makeNHD(cylinders: hg.cylinders, heads: hg.heads, spt: hg.sectorsPerTrack), fat12: true)
        let rt = hg.headerSize + 512, mt = 1024
        check(mine[mt..<mt + 16] == realHDI[rt..<rt + 16], "12MB: 区画情報が本物と同じ")
        let rp = hg.headerSize + hg.heads * hg.sectorsPerTrack * 512, mp = 512 + hg.heads * hg.sectorsPerTrack * 512
        check(mine[mp + 11..<mp + 36] == realHDI[rp + 11..<rp + 36], "12MB: BPBが本物と同じ")
        check(DiskImage.unformattedHDD(at: URL(fileURLWithPath: CommandLine.arguments[4])) == nil, "フォーマット済みのHDIは対象外")

        // MS-DOS 6.20 で FORMAT した 542MB の NHD と同じ大きさの区画
        let l = HDDLayout(partitionBytes: 1107968 * 512)!
        check([l.bytesPerSector, l.sectorsPerCluster, l.reserved, l.rootEntries, l.sectorsPerFAT, l.totalSectors]
              == [512, 32, 2, 3072, 136, 1107968] && !l.isFAT12, "542MB: BPBの値が本物と同じ")

        // np2 で作ったままの 41MB の NHD
        let np2URL = dir.appendingPathComponent("np2-41m.nhd")
        try Data(np2NHD).write(to: np2URL)
        check(DiskImage.unformattedHDD(at: np2URL) != nil, "np2の空のNHDを未フォーマットと判定")
        _ = try checkHDD("np2-41m", np2NHD, fat12: false)
        // 64MB を超える（512 バイトの論理セクタ・32 ビットの総セクタ数）
        _ = try checkHDD("hdd136m", makeNHD(cylinders: 2000, heads: 8, spt: 17), fat12: false)

        if CommandLine.arguments.count == 8 {
            // 256 バイトセクタ（SASI）: np2 で作ったままの 20MB の HDI を、MS-DOS 3.3 で FORMAT したものと比べる
            let realSASI = [UInt8](try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[6])))
            let np2HDI = [UInt8](try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[7])))
            let sg = HDDGeometry(file: np2HDI)!
            let mine = try checkHDD("sasi20m", np2HDI, fat12: true, ext: "hdi")
            let t = sg.headerSize + 256
            check(mine[t..<t + 14] == realSASI[t..<t + 14], "SASI 20MB: 区画情報が本物と同じ（終わりのシリンダ以外）")
            let p = sg.headerSize + sg.heads * sg.sectorsPerTrack * 256
            check(mine[p + 11..<p + 19] == realSASI[p + 11..<p + 19] && mine[p + 21..<p + 24] == realSASI[p + 21..<p + 24],
                  "SASI 20MB: BPBが本物と同じ（総セクタ数以外）")
            let fat = p + 1024
            check(mine[fat..<fat + 3] == realSASI[fat..<fat + 3], "SASI 20MB: FATの先頭が本物と同じ")
            check(DiskImage.unformattedHDD(at: URL(fileURLWithPath: CommandLine.arguments[6])) == nil,
                  "フォーマット済みの256バイトセクタのHDIは対象外")
            // np2 の「新しいディスク」で選べる SASI の大きさ全部（fdd/sxsihdd.c の表）
            for (heads, cyls, mb) in [(4, 153, 5), (4, 310, 10), (6, 310, 15), (6, 615, 30), (8, 615, 40)] {
                var f = Array(np2HDI[0..<sg.headerSize + 256])
                f.put32(0x0C, cyls * heads * 33 * 256)  // データの大きさ
                f.put32(0x18, heads)
                f.put32(0x1C, cyls)
                f += [UInt8](repeating: 0, count: cyls * heads * 33 * 256 - 256)
                _ = try checkHDD("sasi\(mb)m", f, fat12: true, ext: "hdi")
            }
        }
    } catch {
        print("NG  エラー: \(error.localizedDescription)")
        exit(1)
    }

    let expectedFree: [FloppyFormat: Int] = [.fd2DD: 1280 - 1 - 4 - 7, .fd2HD: 1232 - 1 - 4 - 6, .fd144: 2880 - 1 - 18 - 14]
    do {
        for format in FloppyFormat.allCases {
            // np2 の「新しいディスク」と同じ、ヘッダーだけの D88
            var head = [UInt8](repeating: 0, count: 0x2B0)
            head.replaceSubrange(0..<5, with: Array("LABEL".utf8))
            head[0x1B] = format.d88Type
            head.put32(0x1C, 0x2B0)
            let url = dir.appendingPathComponent("fmt-\(format.d88Type).d88")
            try Data(head).write(to: url)
            check(DiskImage.unformattedFloppy(at: url) == format, "\(format.name): 未フォーマットと判定")
            try DiskImage.formatFloppy(at: url, as: format)
            check(DiskImage.unformattedFloppy(at: url) == nil, "\(format.name): フォーマット後は未フォーマットではない")
            let image = try DiskImage(url: url)
            check(image.partitions.first?.name == "LABEL", "\(format.name): ヘッダーの名前が残る")
            let v = try FATVolume(image: image, partition: image.partitions[0])
            check(v.list(.root).isEmpty && v.fatCopiesConsistent, "\(format.name): 空のディスクとして開ける")
            check(v.freeBytes == expectedFree[format]! * format.sectorSize, "\(format.name): 空き容量 \(v.freeBytes)")
            let data = Data((0..<5000).map { UInt8(truncatingIfNeeded: $0) })
            try v.addFile(name: "A.BIN", data: data, date: Date(), to: .root)
            try image.save()
            let v2 = try FATVolume(image: DiskImage(url: url), partition: image.partitions[0])
            check(try v2.readFile(v2.entry(named: "A.BIN", in: .root)!) == data, "\(format.name): 書き込んで読み戻し")
            if format == .fd2HD {
                let mine = [UInt8](try Data(contentsOf: url))
                check(mine.count == real.count && mine[0x1B...0x1F] == real[0x1B...0x1F]
                      && mine[0x20..<0x2B0] == real[0x20..<0x2B0], "2HD: D88のトラック配置が本物と同じ")
                let bpb = 0x2B0 + 16
                check(mine[bpb + 11..<bpb + 30] == real[bpb + 11..<bpb + 30], "2HD: BPBが本物と同じ")
                var sameHeaders = true
                for t in 0..<154 {
                    var p = mine.u32(0x20 + t * 4)
                    for _ in 0..<8 { sameHeaders = sameHeaders && mine[p..<p + 16] == real[p..<p + 16]; p += 16 + 1024 }
                }
                check(sameHeaders, "2HD: セクタの見出しが本物と同じ")
            }
        }
        print("すべて成功")
        exit(0)
    } catch {
        print("NG  エラー: \(error.localizedDescription)")
        exit(1)
    }
}

guard CommandLine.arguments.count == 2 else {
    print("使い方: hdikit-selftest <HDIのコピー>")
    exit(2)
}
let url = URL(fileURLWithPath: CommandLine.arguments[1])

func openVolume() throws -> FATVolume {
    let image = try DiskImage(url: url)
    return try FATVolume(image: image, partition: image.partitions[0])
}

do {
    var v = try openVolume()
    print("区画:", v.image.partitions.map { "\($0.name) @\($0.offset)" })
    print("FAT\(v.isFAT12 ? 12 : 16) クラスタ \(v.clusterBytes) バイト 空き \(v.freeBytes) バイト")
    let rootBefore = v.list(.root).map(\.name)
    print("ルート:", v.list(.root).map { "\($0.name)[\($0.attrText)]" }.joined(separator: " "))
    let freeBefore = v.freeBytes
    check(v.fatCopiesConsistent, "元のFATの複製が一致")

    var readCount = 0
    func readAll(_ dir: DirRef) throws {
        for e in v.list(dir) {
            if e.isDirectory { try readAll(.cluster(e.firstCluster)) } else { _ = try v.readFile(e); readCount += 1 }
        }
    }
    try readAll(.root)
    check(true, "全ファイル \(readCount) 個を読み出し")

    let small = Data("HELLO PC-98\r\n".utf8)
    var large = Data(count: v.clusterBytes * 5 + 123)
    for i in 0..<large.count { large[i] = UInt8(truncatingIfNeeded: i &* 31 &+ 7) }

    try v.addFile(name: "test.txt", data: small, date: Date(), to: .root)
    try v.addFile(name: "テスト.bin", data: large, date: Date(), to: .root)
    try v.addFile(name: "empty", data: Data(), date: Date(), to: .root)
    try v.image.save()
    v = try openVolume()
    let root = v.list(.root)
    check(try root.first { $0.name == "TEST.TXT" }.map { try v.readFile($0) } == small, "小さいファイルを追加して読み戻し")
    check(try root.first { $0.name == "テスト.BIN" }.map { try v.readFile($0) } == large, "複数クラスタの日本語名ファイルを追加して読み戻し")
    check(root.first { $0.name == "EMPTY" }?.size == 0, "0バイトのファイルを追加")
    check(v.fatCopiesConsistent, "追加後もFATの複製が一致")

    do {
        try v.addFile(name: "TEST.TXT", data: small, date: Date(), to: .root)
        check(false, "同じ名前の追加を拒否")
    } catch HDIError.alreadyExists { check(true, "同じ名前の追加を拒否") }
    try v.addFile(name: "TEST.TXT", data: large, date: Date(), to: .root, overwrite: true)
    check(try v.list(.root).first { $0.name == "TEST.TXT" }.map { try v.readFile($0) } == large, "上書き")

    // 名前の変更
    let beforeRename = v.entry(named: "TEST.TXT", in: .root)!
    try v.rename(beforeRename, to: "renamed.txt", in: .root)
    let renamed = v.entry(named: "RENAMED.TXT", in: .root)
    check(v.entry(named: "TEST.TXT", in: .root) == nil
          && renamed.map { $0.id == beforeRename.id && $0.date == beforeRename.date
                           && $0.attributes == beforeRename.attributes && $0.size == beforeRename.size } == true,
          "名前を変更（日付・属性・大きさはそのまま）")
    check(try renamed.map { try v.readFile($0) } == large, "名前を変えても中身はそのまま")
    try v.rename(renamed!, to: "Renamed.Txt", in: .root)
    check(v.entry(named: "RENAMED.TXT", in: .root)?.id == beforeRename.id, "大文字・小文字だけ違う名前は変更なし")
    do {
        try v.rename(renamed!, to: "empty", in: .root)
        check(false, "同じ名前への変更を拒否")
    } catch HDIError.alreadyExists { check(true, "同じ名前への変更を拒否") }
    do {
        try v.rename(renamed!, to: "a b.txt", in: .root)
        check(false, "不正な名前への変更を拒否")
    } catch HDIError.invalidName { check(true, "不正な名前への変更を拒否") }
    // Shift_JIS で先頭が 0xE5 になる名前は、削除の印と区別するため 0x05 で書く
    try v.rename(renamed!, to: "乕.txt", in: .root)
    check(v.image.bytes[beforeRename.id] == 0x05 && v.entry(named: "乕.TXT", in: .root)?.id == beforeRename.id,
          "先頭が0xE5の名前に変更")
    try v.rename(v.entry(named: "乕.TXT", in: .root)!, to: "TEST.TXT", in: .root)
    try v.image.save()
    v = try openVolume()
    check(try v.entry(named: "TEST.TXT", in: .root).map { try v.readFile($0) } == large, "名前を戻して保存し、読み戻し")

    for bad in ["toolongname.txt", "a.text", "a b.txt", "a+b"] {
        do {
            try v.addFile(name: bad, data: small, date: Date(), to: .root)
            check(false, "不正な名前「\(bad)」を拒否")
        } catch HDIError.invalidName { check(true, "不正な名前「\(bad)」を拒否") }
    }

    do {
        try v.addFile(name: "HUGE.BIN", data: Data(count: freeBefore + v.clusterBytes), date: Date(), to: .root)
        check(false, "容量オーバーを拒否")
    } catch HDIError.diskFull { check(true, "容量オーバーを拒否") }

    if let sub = v.list(.root).first(where: { $0.isDirectory }) {
        let dir = DirRef.cluster(sub.firstCluster)
        let count = v.list(dir).count
        try v.addFile(name: "SUB.TXT", data: small, date: Date(), to: dir)
        check(try v.list(dir).first { $0.name == "SUB.TXT" }.map { try v.readFile($0) } == small, "フォルダ「\(sub.name)」に追加")
        try v.delete(v.list(dir).first { $0.name == "SUB.TXT" }!)
        check(v.list(dir).count == count, "フォルダ「\(sub.name)」から削除")
    }

    // フォルダの作成
    guard case .cluster(let newCluster) = try v.createDirectory(name: "newdir", date: Date(), in: .root) else { exit(1) }
    check(v.entry(named: "NEWDIR", in: .root)?.isDirectory == true, "フォルダを作成")
    guard case .cluster(let subCluster) = try v.createDirectory(name: "サブ", date: Date(), in: .cluster(newCluster)) else { exit(1) }
    check(v.list(.cluster(newCluster)).map(\.name) == ["サブ"], "フォルダの中にフォルダを作成")
    do {
        try v.createDirectory(name: "NEWDIR", date: Date(), in: .root)
        check(false, "同じ名前のフォルダ作成を拒否")
    } catch HDIError.alreadyExists { check(true, "同じ名前のフォルダ作成を拒否") }

    // 1クラスタに入りきらない数のファイルを入れてフォルダを広げる
    let entriesPerCluster = v.clusterBytes / 32
    for i in 0..<entriesPerCluster + 5 {
        try v.addFile(name: "F\(i).TXT", data: Data("\(i)".utf8), date: Date(), to: .cluster(subCluster))
    }
    check(v.chain(subCluster).count == 2, "\(entriesPerCluster + 5)個のファイルでフォルダが2クラスタに広がる")

    // まとめた操作が途中で失敗したら元に戻る
    let freeMid = v.freeBytes
    do {
        try v.transaction {
            try v.addFile(name: "X.TXT", data: large, date: Date(), to: .cluster(newCluster))
            try v.addFile(name: "toolongname.txt", data: small, date: Date(), to: .cluster(newCluster))
        }
        check(false, "途中で失敗したら元に戻る")
    } catch {
        check(v.entry(named: "X.TXT", in: .cluster(newCluster)) == nil && v.freeBytes == freeMid, "途中で失敗したら元に戻る")
    }

    try v.image.save()
    v = try openVolume()
    let sub = DirRef.cluster(subCluster)
    check(v.list(sub).count == entriesPerCluster + 5, "保存後もフォルダ内のファイル数が一致")
    let lastName = "F\(entriesPerCluster + 4).TXT"
    check(try v.entry(named: lastName, in: sub).map { try v.readFile($0) } == Data("\(entriesPerCluster + 4)".utf8), "2クラスタ目のファイルを読み戻し")
    let b = v.image.bytes
    let so = v.clusterOffset(subCluster)
    check(b[so] == 0x2E && b[so + 1] == 0x20 && b.u16(so + 26) == subCluster
          && b[so + 32] == 0x2E && b[so + 33] == 0x2E && b.u16(so + 58) == newCluster
          && b[so + 11] == 0x10 && b[so + 43] == 0x10, "「.」と「..」が正しい")
    let no = v.clusterOffset(newCluster)
    check(b.u16(no + 58) == 0, "ルート直下のフォルダの「..」は0")
    check(v.fatCopiesConsistent, "フォルダ操作後もFATの複製が一致")
    try v.rename(v.entry(named: "NEWDIR", in: .root)!, to: "RENDIR", in: .root)
    check(v.entry(named: "RENDIR", in: .root).map { $0.isDirectory && $0.firstCluster == newCluster } == true
          && v.list(.cluster(newCluster)).map(\.name) == ["サブ"], "フォルダの名前を変えても中身はそのまま")
    try v.delete(v.entry(named: "RENDIR", in: .root)!)

    // 属性
    print("ボリュームラベル:", v.volumeLabel ?? "（なし）")
    check(v.entry(named: "EMPTY", in: .root)?.attrText == "---A", "追加したファイルはアーカイブ属性")
    try v.addFile(name: "SYS.BIN", data: small, date: Date(), to: .root, attributes: 0x07 | 0x10)
    let sysEntry = v.entry(named: "SYS.BIN", in: .root)!
    check(sysEntry.attributes == 0x07 && !sysEntry.isDirectory, "属性付きで追加（フォルダの印は付かない）")
    let adir = try v.createDirectory(name: "HIDDIR", date: Date(), in: .root, attributes: 0x02)
    check(v.entry(named: "HIDDIR", in: .root)?.attributes == 0x12, "隠しフォルダを作成")
    v.setAttributes(sysEntry, 0x21)
    v.setAttributes(v.entry(named: "HIDDIR", in: .root)!, 0xFF)
    try v.image.save()
    v = try openVolume()
    check(v.entry(named: "SYS.BIN", in: .root)?.attrText == "R--A", "属性の変更を保存して読み戻し")
    check(v.entry(named: "HIDDIR", in: .root).map { $0.attributes == 0x37 && $0.isDirectory } == true,
          "フォルダの属性を変えてもフォルダのまま")
    _ = adir
    try v.delete(v.entry(named: "SYS.BIN", in: .root)!)
    try v.delete(v.entry(named: "HIDDIR", in: .root)!)

    for name in ["TEST.TXT", "テスト.BIN", "EMPTY"] {
        try v.delete(v.list(.root).first { $0.name == name }!)
    }
    try v.image.save()
    v = try openVolume()
    check(v.list(.root).map(\.name) == rootBefore, "削除後にルートが元どおり")
    check(v.freeBytes == freeBefore, "削除後に空き容量が元どおり")
    check(v.fatCopiesConsistent, "削除後もFATの複製が一致")
    print("すべて成功")
} catch {
    print("NG  エラー: \(error.localizedDescription)")
    exit(1)
}
