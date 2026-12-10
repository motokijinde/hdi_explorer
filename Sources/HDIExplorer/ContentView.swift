import AppKit
import HDIKit
import SwiftUI

struct ContentView: View {
    @ObservedObject var model: ExplorerModel

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy/MM/dd HH:mm"
        return f
    }()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(model.pathText).font(.system(.body, design: .monospaced))
                if let label = model.volume?.volumeLabel {
                    Label(label, systemImage: "tag").foregroundStyle(.secondary)
                }
                Spacer()
                Text(model.freeText).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            Divider()
            fileTable
        }
        .frame(minWidth: 640, minHeight: 400)
        .toolbar { toolbar }
        .dropDestination(for: URL.self) { urls, _ in
            model.handleDrop(urls)
            return true
        }
    }

    private var fileTable: some View {
        Table(of: DirEntry.self, selection: $model.selection) {
            TableColumn(L("名前", "Name")) { e in
                Label(e.name, systemImage: e.isDirectory ? "folder" : "doc")
                    // 隠し・システムは薄く表示
                    .foregroundStyle(e.isHidden || e.isSystem ? .secondary : .primary)
            }
            TableColumn(L("属性", "Attributes")) { e in
                Text(e.attrText).font(.system(.body, design: .monospaced))
            }
            .width(80)		// 英語の「Attributes」が切れない幅
            TableColumn(L("サイズ", "Size")) { e in
                Text(e.isDirectory ? "" : e.size.formatted())
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(100)
            TableColumn(L("更新日時", "Modified")) { e in
                Text(e.date.map { Self.dateFormatter.string(from: $0) } ?? "")
            }
            .width(140)
        } rows: {
            ForEach(model.entries) { e in
                // ドラッグで持ち出す（Finder にドロップすると書き出し、別のディスクの窓にドロップすると追加）
                TableRow(e).itemProvider { model.dragProvider(for: e) }
            }
        }
        .contextMenu(forSelectionType: DirEntry.ID.self) { ids in
            if ids.isEmpty {
                // 何もないところを右クリックしたとき
                Button(L("新規フォルダ…", "New Folder…")) { model.newFolder() }
                Button(L("追加…", "Add…")) { model.addPanel() }
            } else {
                Button(L("書き出す…", "Export…")) { model.export(ids) }
                Button(L("名前を変更…", "Rename…")) { model.rename(ids) }
                    .disabled(ids.count != 1)
                Button(L("属性…", "Attributes…")) { model.editAttributes(ids) }
                Button(L("削除…", "Delete…")) { model.delete(ids) }
            }
        } primaryAction: { ids in
            if ids.count == 1, let id = ids.first { model.enter(id) }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup {
            Button { NSDocumentController.shared.openDocument(nil) } label: { Label(L("開く", "Open"), systemImage: "folder") }
            Button { model.goUp() } label: { Label(L("上へ", "Up"), systemImage: "arrow.up") }
                .disabled(model.path.isEmpty)
            if model.partitions.count > 1, let current = model.volume?.partition {
                Picker(L("区画", "Partition"), selection: Binding(get: { current }, set: { model.selectPartition($0) })) {
                    ForEach(model.partitions) { Text($0.name).tag($0) }
                }
            }
            Button { model.newFolder() } label: { Label(L("新規フォルダ", "New Folder"), systemImage: "folder.badge.plus") }
            Button { model.addPanel() } label: { Label(L("追加", "Add"), systemImage: "plus") }
            Button { model.export(model.selection) } label: { Label(L("書き出す", "Export"), systemImage: "square.and.arrow.up") }
                .disabled(model.selection.isEmpty)
            Button { model.delete(model.selection) } label: { Label(L("削除", "Delete"), systemImage: "trash") }
                .disabled(model.selection.isEmpty)
        }
    }
}
