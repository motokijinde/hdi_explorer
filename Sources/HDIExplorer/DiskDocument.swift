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
            try askFormat(url, kind: format.name, note: "")
            try DiskImage.formatFloppy(at: url, as: format)
        } else if let g = DiskImage.unformattedHDD(at: url) {
            let mb = g.partitionBytes >> 20
            try askFormat(url, kind: "\(mb)MB のハードディスク",
                          note: mb > 64 ? "64MB を超えるため、MS-DOS 5.0 以降でないと読めません。" : "")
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
        alert.messageText = "「\(url.lastPathComponent)」はまだフォーマットされていません。\(kind)としてフォーマットしますか？"
        alert.informativeText = note + "MS-DOS のデータ用ディスクになります（起動ディスクにはなりません）。起動ディスクにしたいときは、エミュレーターの中で FORMAT /S を使ってください"
        alert.addButton(withTitle: "フォーマット")
        alert.addButton(withTitle: "キャンセル")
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
