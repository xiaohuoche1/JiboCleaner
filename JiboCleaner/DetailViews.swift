import SwiftUI

// MARK: - 某分类下的全部文件
struct ItemListView: View {
    let kind: ItemKind
    let items: [ScanItem]
    @ObservedObject var vm: ScanViewModel

    @State private var query = ""
    @State private var sortBySize = true

    private var filtered: [ScanItem] {
        var list = items
        if !query.isEmpty {
            let q = query.lowercased()
            list = list.filter {
                $0.path.lowercased().contains(q)
                    || $0.displayName.lowercased().contains(q)
            }
        }
        return list.sorted {
            sortBySize ? $0.size > $1.size : $0.mtime > $1.mtime
        }
    }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            List {
                Section {
                    HStack {
                        Text("\(items.count) 项")
                        Spacer()
                        Text(ByteFmt.string(items.reduce(Int64(0)) { $0 + $1.size }))
                            .foregroundStyle(Theme.accent)
                    }
                    .font(.subheadline.weight(.medium))
                    .listRowBackground(Theme.card)

                    if !kind.note.isEmpty {
                        Text(kind.note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .listRowBackground(Theme.card)
                    }
                }

                Section {
                    ForEach(filtered) { item in
                        ItemRow(item: item,
                                selected: vm.isSelected(item),
                                toggle: { vm.toggle(item) },
                                reveal: { vm.reveal(item) })
                            .listRowBackground(Theme.card)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .searchable(text: $query, prompt: "搜路径或包名")
            .navigationTitle(kind.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            sortBySize.toggle()
                        } label: {
                            Label(sortBySize ? "按时间排" : "按体积排",
                                  systemImage: sortBySize ? "clock" : "arrow.up.arrow.down")
                        }
                        Button("全选") { vm.select(filtered) }
                        Button("全不选") { vm.deselect(filtered) }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
    }
}

// MARK: - 单行
struct ItemRow: View {
    let item: ScanItem
    let selected: Bool
    let toggle: () -> Void
    let reveal: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: toggle) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? Theme.accent : Color.secondary)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.displayName)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                if !item.subtitle.isEmpty {
                    Text(item.subtitle)
                        .font(.caption2)
                        .foregroundStyle(Theme.accent)
                }
                Text(item.path)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 6)

            VStack(alignment: .trailing, spacing: 3) {
                Text(ByteFmt.string(item.size))
                    .font(.caption.weight(.semibold))
                Text(item.mtime, format: .dateTime.month().day())
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
            }

            Button(action: reveal) {
                Image(systemName: "doc.on.doc")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }
}

// MARK: - 同包多版本
struct GroupView: View {
    let group: ItemGroup
    @ObservedObject var vm: ScanViewModel

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            List {
                Section {
                    if let n = group.newest {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("最新版本", systemImage: "star.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.yellow)
                            Text(n.subtitle)
                                .font(.subheadline)
                            Text(n.path)
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        .listRowBackground(Theme.card)
                    }
                }

                Section {
                    ForEach(group.olderItems) { item in
                        ItemRow(item: item,
                                selected: vm.isSelected(item),
                                toggle: { vm.toggle(item) },
                                reveal: { vm.reveal(item) })
                            .listRowBackground(Theme.card)
                    }
                } header: {
                    Text("旧版本 \(group.olderItems.count) 个")
                } footer: {
                    Text("只勾选确定要删的旧版本。点右上角「全选旧版」只影响下面这一组。")
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle(group.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("全选旧版") {
                        vm.select(group.olderItems)
                    }
                    .font(.caption)
                }
            }
        }
    }
}