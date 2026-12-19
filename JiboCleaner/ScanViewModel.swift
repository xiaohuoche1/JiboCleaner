import SwiftUI
import Foundation
import UIKit

// MARK: - 扫描状态机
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

    // MARK: 计算属性
    var selectedCount: Int { selectedPaths.count }

    var selectedSize: Int64 {
        guard let r = result else { return 0 }
        return r.items.filter { selectedPaths.contains($0.path) }
                      .reduce(Int64(0)) { $0 + $1.size }
    }

    var selectedItems: [ScanItem] {
        guard let r = result else { return [] }
        return r.items.filter { selectedPaths.contains($0.path) }
    }

    // MARK: 扫描
    func scan() {
        guard !scanning else { return }
        scanning = true
        errorText = nil
        result = nil
        selectedPaths = []

        task = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            let sc = Scanner()
            do {
                let r = try sc.scan(config: .default) { p in
                    Task { @MainActor [weak self] in
                        self?.progress = p
                    }
                }
                if Task.isCancelled { return }
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.result = r
                    self.scanning = false
                    self.selectDefaults()
                }
            } catch {
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.errorText = "扫描失败：" + error.localizedDescription
                    self.scanning = false
                }
            }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        scanning = false
    }

    func rescan() {
        cancel()
        scan()
    }

    // MARK: 选择
    func selectDefaults() {
        guard let r = result else { return }
        selectedPaths = Set(r.items.filter { $0.kind.defaultSelected }.map { $0.path })
    }

    func isSelected(_ item: ScanItem) -> Bool { selectedPaths.contains(item.path) }

    func toggle(_ item: ScanItem) {
        if selectedPaths.contains(item.path) {
            selectedPaths.remove(item.path)
        } else {
            selectedPaths.insert(item.path)
        }
    }

    func kindFullySelected(_ kind: ItemKind) -> Bool {
        guard let r = result else { return false }
        let items = r.items(for: kind)
        guard !items.isEmpty else { return false }
        return items.allSatisfy { selectedPaths.contains($0.path) }
    }

    func toggleKind(_ kind: ItemKind) {
        guard let r = result else { return }
        let items = r.items(for: kind)
        if kindFullySelected(kind) {
            items.forEach { selectedPaths.remove($0.path) }
        } else {
            items.forEach { selectedPaths.insert($0.path) }
        }
    }

    func select(_ items: [ScanItem]) {
        items.forEach { selectedPaths.insert($0.path) }
    }

    func deselect(_ items: [ScanItem]) {
        items.forEach { selectedPaths.remove($0.path) }
    }

    // MARK: 删除
    func deleteSelected() {
        let victims = selectedItems
        guard !victims.isEmpty else { return }
        let fm = FileManager.default
        var freed: Int64 = 0
        var done = 0
        var failed: [String] = []

        for it in victims {
            do {
                try fm.removeItem(atPath: it.path)
                freed += it.size
                done += 1
            } catch {
                failed.append(it.url.lastPathComponent)
            }
        }

        lastFreed = freed
        if failed.isEmpty {
            toast = "已删除 \(done) 项，释放 \(ByteFmt.string(freed))"
        } else {
            toast = "已删 \(done) 项，\(failed.count) 项失败"
        }

        if let r = result {
            let gone = Set(victims.map { $0.path })
            let still = r.items.filter { !gone.contains($0.path) }
            var nr = ScanResult()
            nr.items = still
            nr.byKind = Dictionary(grouping: still, by: { $0.kind })
            nr.totalSize = still.reduce(Int64(0)) { $0 + $1.size }
            nr.groups = r.groups.compactMap { g -> ItemGroup? in
                let remain = g.items.filter { !gone.contains($0.path) }
                guard remain.count > 1 else { return nil }
                var ng = g
                ng.items = remain
                return ng
            }
            result = nr
        }
        selectedPaths = []

        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            self?.toast = nil
        }
    }

    // MARK: 复制路径
    func reveal(_ item: ScanItem) {
        UIPasteboard.general.string = item.path
        toast = "路径已复制"
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            self?.toast = nil
        }
    }
}