import Foundation

enum ItemKind: String, CaseIterable, Identifiable, Hashable {
    case ipa = "IPA / TIPA 安装包", deb = "DEB 插件包", appCache = "App 缓存", sysCache = "用户缓存", log = "日志 / 崩溃", temp = "临时文件", junk = "垃圾文件", dup = "重复文件", empty = "空文件"
    var id: String { rawValue }
    var icon: String { switch self { case .ipa: return "shippingbox.fill"; case .deb: return "puzzlepiece.extension.fill"; case .appCache: return "internaldrive.fill"; case .sysCache: return "gearshape.2.fill"; case .log: return "doc.text.fill"; case .temp: return "clock.arrow.circlepath"; case .junk: return "trash.fill"; case .dup: return "doc.on.doc.fill"; case .empty: return "square.dashed" } }
    var tint: String { switch self { case .ipa: return "3B82F6"; case .deb: return "A855F7"; case .appCache: return "F59E0B"; case .sysCache: return "0EA5E9"; case .log: return "EF4444"; case .temp: return "14B8A6"; case .junk: return "6B7280"; case .dup: return "EC4899"; case .empty: return "9CA3AF" } }
    var defaultSelected: Bool { switch self { case .ipa, .deb, .appCache, .sysCache, .dup: return false; case .log, .temp, .junk, .empty: return true } }
    var note: String { switch self { case .ipa: return "IPA/TIPA 安装包，删除后需要重新下载。默认不勾选。"; case .deb: return "DEB 插件包，删除后需要重新下载。默认不勾选。"; case .appCache: return "App 缓存，App 会自动重建。"; case .sysCache: return "用户缓存，可安全清理。"; case .log: return "日志和崩溃记录。"; case .temp: return "用户临时文件。"; case .junk: return "编译或编辑器残留。"; case .dup: return "重复文件。"; case .empty: return "0 字节文件。" } }
}
struct ScanItem: Identifiable, Hashable { let id = UUID(); let path: String; let size: Int64; let kind: ItemKind; let mtime: Date; var groupKey: String = ""; var displayName: String = ""; var subtitle: String = ""; var selected: Bool = false; var url: URL { URL(fileURLWithPath: path) }; static func == (a: ScanItem, b: ScanItem) -> Bool { a.path == b.path && a.size == b.size }; func hash(into h: inout Hasher) { h.combine(path); h.combine(size) } }
struct ItemGroup: Identifiable, Hashable { let id = UUID(); let kind: ItemKind; let key: String; var title: String; var items: [ScanItem]; var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }; var newest: ScanItem? { items.max { $0.mtime < $1.mtime } }; var olderItems: [ScanItem] { guard let n = newest else { return [] }; return items.filter { $0.path != n.path }.sorted { $0.mtime > $1.mtime } } }
struct ScanConfig { var roots: [String]; var kinds: Set<ItemKind>; var minSize: Int64 = 0; var maxDepth: Int = 24; var detectDuplicates: Bool = false; var includeJailbreakRoots: Bool = true
    static var `default`: ScanConfig {
        // 只扫描用户可写区域；不遍历 /System、/usr、/Applications 或 /var/jb。
        let roots = ["/var/mobile", "/private/var/mobile", "/var/jb/var/mobile"]
        return ScanConfig(roots: roots, kinds: Set(ItemKind.allCases), maxDepth: 24)
    }
}
struct ScanResult { var groups: [ItemGroup] = []; var items: [ScanItem] = []; var byKind: [ItemKind: [ScanItem]] = [:]; var totalSize: Int64 = 0; func items(for k: ItemKind) -> [ScanItem] { byKind[k] ?? [] }; func size(for k: ItemKind) -> Int64 { items(for: k).reduce(0) { $0 + $1.size } } }
struct ScanProgress { var phase: String = ""; var scanned: Int = 0; var currentPath: String = ""; var foundBytes: Int64 = 0 }
