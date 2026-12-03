import AppKit
import HDIKit
import SwiftUI

/// ディスクイメージ 1 つ分の書類。1 つの書類につき 1 つの窓を開く
///
/// ファイルへの書き込みは ExplorerModel が操作のたびに行うため、
/// NSDocument の保存の仕組みは使わない（「変更されています」の確認も出さない）
@objc(DiskDocument)
final class DiskDocument: NSDocument {
    private var model: ExplorerModel?

    override class var autosavesInPlace: Bool { false }

    override func read(from url: URL, ofType typeName: String) throws {
        // np2 の「新しいディスク」で作ったままのディスクなら、フォーマットするか聞く
        if let format = DiskImage.unformattedFloppy(at: url) {
            try askFormat(url, kind: L(format.name, "a \(format.name) floppy disk"), note: "")
            try DiskImage.formatFloppy(at: url, as: format)
        } else if let g = DiskImage.unformattedHDD(at: url) {
            let mb = g.partitionBytes >> 20
            try askFormat(url, kind: L("\(mb)MB のハードディスク", "a \(mb)MB hard disk"),
                          note: mb > 64 ? L("64MB を超えるため、MS-DOS 5.0 以降でないと読めません。",
                                            "Because it is larger than 64MB, only MS-DOS 5.0 or later can read it. ") : "")
            try DiskImage.formatHDD(at: url)
        }
        let image = try DiskImage(url: url)
        let volume = try FATVolume(image: image, partition: image.partitions[0])
        model = MainActor.assumeIsolated { ExplorerModel(volume: volume) }
    }

    /// 「フォーマットしますか？」と聞いて、やめたら開くのをやめる
    private func askFormat(_ url: URL, kind: String, note: String) throws {
        let alert = NSAlert()
        alert.icon = NSImage(systemSymbolName: "externaldrive.badge.plus", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 48, weight: .regular))
        alert.messageText = L("「\(url.lastPathComponent)」はまだフォーマットされていません。\(kind)としてフォーマットしますか？",
                              "\"\(url.lastPathComponent)\" is not formatted yet. Format it as \(kind)?")
        alert.informativeText = note + L("MS-DOS のデータ用ディスクになります（起動ディスクにはなりません）。起動ディスクにしたいときは、エミュレーターの中で FORMAT /S を使ってください",
                                         "It will become an MS-DOS data disk (not a boot disk). To make a boot disk, use FORMAT /S inside the emulator.")
        alert.addButton(withTitle: L("フォーマット", "Format"))
        alert.addButton(withTitle: L("キャンセル", "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { throw CocoaError(.userCancelled) }
    }

    override func makeWindowControllers() {
        guard let model else { return }
        let host = NSHostingController(rootView: ContentView(model: model))
        host.sceneBridgingOptions = [.toolbars]
        let window = NSWindow(contentViewController: host)
        window.setContentSize(NSSize(width: 760, height: 480))
        window.toolbarStyle = .unified
        addWindowController(NSWindowController(window: window))
    }
}
