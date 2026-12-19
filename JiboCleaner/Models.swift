import Foundation

// MARK: - 分类

enum ItemKind: String, CaseIterable, Identifiable, Hashable {
    case ipa      = "IPA 安装包"
    case deb      = "DEB 插件包"
    case appCache = "App 缓存"
    case sysCache = "系统缓存"
    case log      = "日志 / 崩溃"
    case temp     = "临时文件"
    case junk     = "垃圾文件"
    case dup      = "重复文件"
    case empty    = "空文件"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .ipa:      return "shippingbox.fill"
        case .deb:      return "puzzlepiece.extension.fill"
        case .appCache: return "internaldrive.fill"
        case .sysCache: return "gearshape.2.fill"
        case .log:      return "doc.text.fill"
        case .temp:     return "clock.arrow.circlepath"
        case .junk:     return "trash.fill"
        case .dup:      return "doc.on.doc.fill"
        case .empty:    return "square.dashed"
        }
    }

    var tint: String {
        switch self {
        case .ipa:      return "3B82F6"
        case .deb:      return "A855F7"
        case .appCache: return "F59E0B"
        case .sysCache: return "0EA5E9"
        case .log:      return "EF4444"
        case .temp:     return "14B8A6"
        case .junk:     return "6B7280"
        case .dup:      return "EC4899"
        case .empty:    return "9CA3AF"
        }
    }

    /// 默认勾选（ipa/deb 与缓存类默认不勾，保护成品包）
    var defaultSelected: Bool {
        switch self {
        case .ipa, .deb: return false
        case .appCache, .sysCache: return false
        case .log, .temp, .junk, .empty: return true
        case .dup: return false
        }
    }

    var note: String {
        switch self {
        case .ipa:      return "装好的 App 安装包，删了要重新找。只列不选。"
        case .deb:      return "已装/备用的插件包，删了要从源重下。只列不选。"
        case .appCache: return "App 的 Library/Caches，删了 App 会自己重建。"
        case .sysCache: return "系统缓存目录，重启后重建。"
        case .log:      return "日志、崩溃报告 .ips/.crash，纯记录。"
        case .temp:     return "tmp/ 下的临时文件，进程退出即失效。"
        case .junk:     return ".DS_Store、.pyc、.o、.orig 等编译与编辑器残留。"
        case .dup:      return "内容完全相同的多份副本，只留一份。"
        case .empty:    return "0 字节文件。"
        }
    }
}

// MARK: - 单条记录

struct ScanItem: Identifiable, Hashable {
    let id = UUID()
    let path: String
    let size: Int64
    let kind: ItemKind
    let mtime: Date
    var groupKey: String = ""
    var displayName: String = ""
    var subtitle: String = ""
    var selected: Bool = false

    var url: URL { URL(fileURLWithPath: path) }

    static func == (a: ScanItem, b: ScanItem) -> Bool { a.path == b.path && a.size == b.size }
    func hash(into h: inout Hasher) { h.combine(path); h.combine(size) }
}

// MARK: - 一组（同包多版本）

struct ItemGroup: Identifiable, Hashable {
    let id = UUID()
    let kind: ItemKind
    let key: String
    var title: String
    var items: [ScanItem]

    var totalSize: Int64 { items.reduce(Int64(0)) { $0 + $1.size } }
    var newest: ScanItem? { items.max { $0.mtime < $1.mtime } }
    var olderItems: [ScanItem] {
        guard let n = newest else { return [] }
        return items.filter { $0.path != n.path }.sorted { $0.mtime > $1.mtime }
    }

    static func == (a: ItemGroup, b: ItemGroup) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

// MARK: - 扫描配置

struct ScanConfig {
    var roots: [String]
    var kinds: Set<ItemKind>
    var minSize: Int64 = 0
    var maxDepth: Int = 12
    var detectDuplicates: Bool = false

    static var `default`: ScanConfig {
        let roots = [
            "/var/mobile/Containers/Data/Application",
            "/var/mobile/Library/Caches",
            "/var/mobile/Library/Logs",
            "/var/mobile/Library/Saved Application State",
            "/var/mobile/Media/Downloads",
            "/var/mobile/Documents",
            "/tmp",
            "/var/tmp",
            "/var/minis/shared",
            "/var/minis/workspace",
            "/var/minis/attachments",
            "/var/minis/offloads",
        ]
        return ScanConfig(roots: roots, kinds: Set(ItemKind.allCases))
    }
}

// MARK: - 扫描结果

struct ScanResult {
    var groups: [ItemGroup] = []
    var items: [ScanItem] = []
    var byKind: [ItemKind: [ScanItem]] = [:]
    var totalSize: Int64 = 0

    func items(for kind: ItemKind) -> [ScanItem] { byKind[kind] ?? [] }
    func size(for kind: ItemKind) -> Int64 { items(for: kind).reduce(Int64(0)) { $0 + $1.size } }
}

// MARK: - 进度

struct ScanProgress {
    var phase: String = ""
    var scanned: Int = 0
    var currentPath: String = ""
    var foundBytes: Int64 = 0
}