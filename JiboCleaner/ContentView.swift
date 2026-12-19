import SwiftUI

// MARK: - 主视图
struct ContentView: View {
    @StateObject private var vm = ScanViewModel()
    @State private var showDeleteConfirm = false

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.bg.ignoresSafeArea()

                if vm.scanning {
                    scanningView
                } else if vm.result == nil {
                    idleView
                } else {
                    resultView
                }
            }
            .navigationTitle("季伯清道夫")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if vm.result != nil && !vm.scanning {
                        Button {
                            vm.rescan()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                }
            }
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
        .tint(Theme.accent)
        .preferredColorScheme(.dark)
        .alert("确认删除", isPresented: $showDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("删除 \(vm.selectedCount) 项", role: .destructive) {
                vm.deleteSelected()
            }
        } message: {
            Text("将永久删除 \(ByteFmt.string(vm.selectedSize)) 的文件。\n\nipa / deb 成品包除非手动勾选，否则不会动。")
        }
    }

    // MARK: 空闲态
    private var idleView: some View {
        VStack(spacing: 24) {
            Image(systemName: "wand.and.stars")
                .font(.system(size: 72, weight: .thin))
                .foregroundStyle(Theme.accent)

            VStack(spacing: 8) {
                Text("扫一遍整个设备")
                    .font(.title2.weight(.semibold))
                Text("找出 ipa、deb、App 缓存、系统缓存、日志、\n临时文件和重复副本")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            Button {
                vm.scan()
            } label: {
                Label("开始扫描", systemImage: "magnifyingglass")
                    .font(.headline)
                    .frame(maxWidth: 240)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)

            if let err = vm.errorText {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal)
            }
        }
        .padding()
    }

    // MARK: 扫描中
    private var scanningView: some View {
        VStack(spacing: 28) {
            ZStack {
                Circle()
                    .stroke(Theme.card, lineWidth: 8)
                    .frame(width: 140, height: 140)
                ProgressView()
                    .scaleEffect(1.6)
                Image(systemName: "sparkles")
                    .font(.system(size: 26))
                    .foregroundStyle(Theme.accent)
                    .offset(y: 48)
            }

            VStack(spacing: 10) {
                Text(vm.progress.phase)
                    .font(.headline)
                Text("已发现 \(vm.progress.scanned) 项 · \(ByteFmt.string(vm.progress.foundBytes))")
                    .font(.subheadline)
                    .foregroundStyle(Theme.accent)
                Text(vm.progress.currentPath)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .padding(.horizontal, 40)
            }

            Button("停止") { vm.cancel() }
                .buttonStyle(.bordered)
        }
        .padding()
    }

    // MARK: 结果
    private var resultView: some View {
        ScrollView {
            VStack(spacing: 16) {
                summaryCard
                kindSection
                if let r = vm.result, !r.groups.isEmpty {
                    versionSection(groups: r.groups)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 100)
        }
        .safeAreaInset(edge: .bottom) {
            bottomBar
        }
    }

    // MARK: 概览卡
    private var summaryCard: some View {
        VStack(spacing: 6) {
            Text(ByteFmt.string(vm.result?.totalSize ?? 0))
                .font(.system(size: 44, weight: .bold, design: .rounded))
                .foregroundStyle(
                    LinearGradient(colors: [Theme.accent, .cyan],
                                   startPoint: .leading, endPoint: .trailing))
            Text("可清理 \(vm.result?.items.count ?? 0) 项")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if vm.selectedCount > 0 {
                Text("已选 \(vm.selectedCount) 项 · \(ByteFmt.string(vm.selectedSize))")
                    .font(.caption)
                    .foregroundStyle(Theme.accent)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
    }

    // MARK: 分类列表
    private var kindSection: some View {
        VStack(spacing: 0) {
            ForEach(ItemKind.allCases) { kind in
                let list = vm.result?.items(for: kind) ?? []
                if !list.isEmpty {
                    KindRow(kind: kind,
                            count: list.count,
                            size: vm.result?.size(for: kind) ?? 0,
                            selected: vm.kindFullySelected(kind),
                            toggle: { vm.toggleKind(kind) },
                            open: { vm.openKind = kind })
                    Divider().background(Theme.line)
                }
            }
        }
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
    }

    // MARK: 多版本包
    private func versionSection(groups: [ItemGroup]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("同包多版本", systemImage: "square.stack.3d.up.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.accent)

            ForEach(groups) { g in
                Button {
                    vm.openGroup = g
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(g.title)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                            Text("\(g.items.count) 个版本 · \(g.kind.rawValue)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(ByteFmt.string(g.totalSize))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Theme.accent)
                        Image(systemName: "chevron.right")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 10)
                    .padding(.horizontal, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider().background(Theme.line)
            }
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
    }

    // MARK: 底部操作条
    private var bottomBar: some View {
        HStack(spacing: 12) {
            Button {
                vm.selectDefaults()
            } label: {
                Label("智能勾选", systemImage: "wand.and.rays")
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
            }
            .buttonStyle(.bordered)

            Button {
                showDeleteConfirm = true
            } label: {
                Label("清理", systemImage: "trash")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .disabled(vm.selectedCount == 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            if let t = vm.toast {
                Text(t)
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Theme.accent.opacity(0.9), in: Capsule())
                    .foregroundStyle(.black)
                    .offset(y: -38)
            }
        }
        .navigationDestination(item: $vm.openKind) { kind in
            ItemListView(kind: kind,
                         items: vm.result?.items(for: kind) ?? [],
                         vm: vm)
        }
        .navigationDestination(item: $vm.openGroup) { g in
            GroupView(group: g, vm: vm)
        }
    }
}

// MARK: - 分类行
struct KindRow: View {
    let kind: ItemKind
    let count: Int
    let size: Int64
    let selected: Bool
    let toggle: () -> Void
    let open: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: toggle) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? Theme.accent : Color.secondary)
            }
            .buttonStyle(.plain)

            Button(action: open) {
                HStack(spacing: 12) {
                    Image(systemName: kind.icon)
                        .font(.system(size: 15))
                        .foregroundStyle(Color(hex: kind.tint))
                        .frame(width: 30, height: 30)
                        .background(Color(hex: kind.tint).opacity(0.15),
                                    in: RoundedRectangle(cornerRadius: 8))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(kind.rawValue)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                        Text("\(count) 项")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Text(ByteFmt.string(size))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)

                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 11)
        .padding(.horizontal, 14)
    }
}

// MARK: - 主题
enum Theme {
    static let bg     = Color(red: 0.04, green: 0.09, blue: 0.15)
    static let card   = Color(red: 0.08, green: 0.14, blue: 0.21)
    static let line   = Color.white.opacity(0.06)
    static let accent = Color(red: 0.10, green: 0.65, blue: 0.58)
}

// MARK: - 字节格式化
enum ByteFmt {
    static func string(_ b: Int64) -> String {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowedUnits = [.useKB, .useMB, .useGB]
        return f.string(fromByteCount: b)
    }
}

extension Color {
    init(hex: String) {
        var h = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
        var v: UInt64 = 0
        Foundation.Scanner(string: h).scanHexInt64(&v)
        let r = Double((v >> 16) & 0xFF) / 255
        let g = Double((v >> 8) & 0xFF) / 255
        let b = Double(v & 0xFF) / 255
        self.init(red: r, green: g, blue: b)
    }
}