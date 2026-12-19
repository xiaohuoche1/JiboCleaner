import SwiftUI
import Foundation
import UIKit

@MainActor
final class ScanViewModel: ObservableObject {
    @Published var scanning = false
    @Published var progress = ScanProgress()
    @Published var result: ScanResult?
    @Published var errorText: String?
    @Published var lastFreed: Int64 = 0
    @Published var toast: String?
    @Published private(set) var selectedPaths: Set<String> = []
    @Published var openKind: ItemKind?
    @Published var openGroup: ItemGroup?

    private var task: Task<Void, Never>?
    private let scanner = Scanner()
    var selectedCount: Int { selectedPaths.count }
    var selectedSize: Int64 { guard let r = result else { return 0 }; return r.items.filter { selectedPaths.contains($0.path) }.reduce(0) { $0 + $1.size } }
    var selectedItems: [ScanItem] { guard let r = result else { return [] }; return r.items.filter { selectedPaths.contains($0.path) } }

    func scan() {
        guard !scanning else { return }
        scanning = true; errorText = nil; result = nil; selectedPaths = []
        task = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            do {
                let r = try Scanner().scan(config: .default) { p in
                    Task { @MainActor [weak self] in self?.progress = p }
                }
                if Task.isCancelled { return }
                await MainActor.run { self.result = r; self.scanning = false; self.selectDefaults() }
            } catch {
                await MainActor.run { self.errorText = "扫描失败：\(error.localizedDescription)"; self.scanning = false }
            }
        }
    }
    func cancel() { task?.cancel(); task = nil; scanning = false }
    func rescan() { cancel(); scan() }
    func selectDefaults() {
        guard let r = result else { return }
        selectedPaths = Set(r.items.filter { $0.kind.defaultSelected && !Scanner.isDeletionProtected($0.path) }.map { $0.path })
    }
    func isSelected(_ item: ScanItem) -> Bool { selectedPaths.contains(item.path) }
    func toggle(_ item: ScanItem) {
        guard !Scanner.isDeletionProtected(item.path) else { toast = "系统路径受保护，不能删除"; return }
        if selectedPaths.contains(item.path) { selectedPaths.remove(item.path) } else { selectedPaths.insert(item.path) }
    }
    func kindFullySelected(_ kind: ItemKind) -> Bool {
        guard let r = result else { return false }
        let items = r.items(for: kind); guard !items.isEmpty else { return false }
        return items.allSatisfy { selectedPaths.contains($0.path) }
    }
    func toggleKind(_ kind: ItemKind) {
        guard let r = result else { return }
        let items = r.items(for: kind)
        if kindFullySelected(kind) { items.forEach { selectedPaths.remove($0.path) } }
        else { items.filter { !Scanner.isDeletionProtected($0.path) }.forEach { selectedPaths.insert($0.path) } }
    }
    func select(_ items: [ScanItem]) { items.filter { !Scanner.isDeletionProtected($0.path) }.forEach { selectedPaths.insert($0.path) } }
    func deselect(_ items: [ScanItem]) { items.forEach { selectedPaths.remove($0.path) } }

    func deleteSelected() {
        let victims = selectedItems.filter { !Scanner.isDeletionProtected($0.path) }
        guard !victims.isEmpty else { toast = "没有可删除的项目"; return }
        let fm = FileManager.default; var freed: Int64 = 0; var failed: [String] = []
        for it in victims { do { try fm.removeItem(atPath: it.path); freed += it.size } catch { failed.append(it.url.lastPathComponent) } }
        lastFreed = freed
        toast = failed.isEmpty ? "已删除 \(victims.count) 项，释放 \(ByteFmt.string(freed))" : "已删 \(victims.count - failed.count) 项，\(failed.count) 项失败"
        if let r = result {
            let still = r.items.filter { !victims.contains($0) }
            var nr = ScanResult(); nr.items = still; nr.byKind = Dictionary(grouping: still, by: { $0.kind }); nr.totalSize = still.reduce(0) { $0 + $1.size }
            nr.groups = r.groups.compactMap { g in let remain = g.items.filter { !victims.contains($0) }; guard remain.count > 1 else { return nil }; var ng = g; ng.items = remain; return ng }
            result = nr
        }
        selectedPaths = []
        Task { @MainActor in try? await Task.sleep(nanoseconds: 3_000_000_000); toast = nil }
    }
    func reveal(_ item: ScanItem) {
        UIPasteboard.general.string = item.path; toast = "路径已复制"
        Task { @MainActor in try? await Task.sleep(nanoseconds: 2_000_000_000); toast = nil }
    }
}
