import Foundation

final class Scanner {
    private static let junkNames: Set<String> = [".DS_Store", "Thumbs.db", "desktop.ini", ".localized"]
    private static let junkExts: Set<String> = ["pyc", "pyo", "o", "obj", "orig", "rej", "bak", "swp", "swo", "tmp", "temp", "part", "partial", "crdownload", "download", "log", "ips", "crash", "diag"]
    private static let cacheDirNames: Set<String> = ["Caches", "cache", "caches", "tmp", "Temp", "temp", "CodeCache", "GPUCache", "ShaderCache", "CachedData", "image_cache", "ImageCache", "SDWebImageCache", "Kingfisher", "YYCache", "AFNetworking"]
    private let fm = FileManager.default

    func scan(config: ScanConfig, progress: @escaping (ScanProgress) -> Void) throws -> ScanResult {
        var found: [ScanItem] = []; var seen = Set<String>()
        for root in config.roots {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: root, isDirectory: &isDir), isDir.boolValue else { continue }
            progress(ScanProgress(phase: "扫描用户文件", scanned: found.count, currentPath: root, foundBytes: found.reduce(0) { $0 + $1.size }))
            walk(root: root, depth: 0, config: config, seen: &seen, found: &found, progress: progress)
        }
        var r = ScanResult(); r.items = found.sorted { $0.size > $1.size }; r.byKind = Dictionary(grouping: found, by: { $0.kind }); r.totalSize = found.reduce(0) { $0 + $1.size }
        var groups: [ItemGroup] = []
        for kind in [ItemKind.ipa, .deb] {
            for (key, list) in Dictionary(grouping: r.byKind[kind] ?? [], by: { $0.groupKey }) where list.count > 1 {
                groups.append(ItemGroup(kind: kind, key: key, title: list.first?.displayName ?? key, items: list.sorted { $0.mtime > $1.mtime }))
            }
        }
        r.groups = groups.sorted { $0.totalSize > $1.totalSize }
        progress(ScanProgress(phase: "完成", scanned: found.count, currentPath: "", foundBytes: r.totalSize))
        return r
    }

    private func walk(root: String, depth: Int, config: ScanConfig, seen: inout Set<String>, found: inout [ScanItem], progress: (ScanProgress) -> Void) {
        guard depth <= config.maxDepth, let entries = try? fm.contentsOfDirectory(atPath: root) else { return }
        for name in entries {
            let path = root == "/" ? "/\(name)" : "\(root)/\(name)"
            guard !seen.contains(path) else { continue }; seen.insert(path)
            if let a = try? fm.attributesOfItem(atPath: path), a[.type] as? FileAttributeType == .typeSymbolicLink { continue }
            var isDir: ObjCBool = false; guard fm.fileExists(atPath: path, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                guard Self.shouldDescend(path) else { continue }
                if Self.cacheDirNames.contains(name), Self.isSafeCachePath(path), let item = makeCacheItem(path: path, name: name), config.kinds.contains(item.kind) { found.append(item); continue }
                walk(root: path, depth: depth + 1, config: config, seen: &seen, found: &found, progress: progress)
            } else if let item = classify(path: path, name: name), config.kinds.contains(item.kind), item.size >= config.minSize {
                found.append(item)
                if found.count % 100 == 0 { progress(ScanProgress(phase: "扫描用户文件", scanned: found.count, currentPath: path, foundBytes: found.reduce(0) { $0 + $1.size })) }
            }
        }
    }

    private static func shouldDescend(_ path: String) -> Bool {
        let p = canonicalMobilePath(path)
        guard p == "/var/mobile" || p.hasPrefix("/var/mobile/") else { return false }
        let parts = p.dropFirst("/var/mobile/".count).split(separator: "/").map { $0.lowercased() }
        if parts.isEmpty { return true }
        if parts.count == 1 { return ["downloads", "documents", "media", "library", "containers", "tmp"].contains(parts[0]) }
        switch parts[0] {
        case "downloads", "documents", "tmp": return true
        case "media": return ["downloads", "documents"].contains(parts[1])
        case "library":
            if parts.count == 2 { return ["caches", "logs", "tmp", "mobile documents"].contains(parts[1]) }
            if parts[1] == "mobile documents" { return true }
            return ["caches", "logs", "tmp"].contains(parts[1])
        case "containers":
            if parts.count == 2 { return ["data", "shared"].contains(parts[1]) }
            if parts.count == 3 { return parts[1] == "data" ? parts[2] == "application" : (parts[1] == "shared" && parts[2] == "appgroup") }
            if parts.count == 4 { return (parts[1] == "data" && parts[2] == "application") || (parts[1] == "shared" && parts[2] == "appgroup") }
            if parts.count == 5 {
                if parts[1] == "data" && parts[2] == "application" { return ["documents", "library", "tmp"].contains(parts[4]) }
                if parts[1] == "shared" && parts[2] == "appgroup" { return ["documents", "library"].contains(parts[4]) }
            }
            if parts.count >= 6 {
                let scope = (parts[1] == "data" && parts[2] == "application") || (parts[1] == "shared" && parts[2] == "appgroup")
                if !scope { return false }
                if parts[4] == "documents" || parts[4] == "tmp" { return true }
                if parts[4] == "library" { return ["caches", "logs", "tmp"].contains(parts[5]) }
            }
            return false
        default: return false
        }
    }

    private static func canonicalMobilePath(_ path: String) -> String {
        var p = path.lowercased().replacingOccurrences(of: "//", with: "/")
        if p.hasPrefix("/private/var/mobile") { p = String(p.dropFirst("/private".count)) }
        if p.hasPrefix("/var/jb/var/mobile") { p = String(p.dropFirst("/var/jb".count)) }
        return p
    }

    private func classify(path: String, name: String) -> ScanItem? {
        guard let a = try? fm.attributesOfItem(atPath: path) else { return nil }
        let size = (a[.size] as? NSNumber)?.int64Value ?? 0; let date = (a[.modificationDate] as? Date) ?? Date(); let low = name.lowercased(); let ext = (low as NSString).pathExtension
        if (low.hasSuffix(".ipa") || low.hasSuffix(".tipa")) && Self.isSafePackagePath(path) {
            var bid: String?, ver: String?; if let x = IPAParser.parse(URL(fileURLWithPath: path)) { bid = x.bundleId; ver = x.version }
            return ScanItem(path: path, size: size, kind: .ipa, mtime: date, groupKey: "\(bid ?? path)@\(ver ?? "?")", displayName: bid ?? (name as NSString).deletingPathExtension, subtitle: "v\(ver ?? "?")")
        }
        if low.hasSuffix(".deb") && Self.isSafePackagePath(path) {
            var pkg: String?, ver: String?, arch: String?; if let x = DEBParser.control(URL(fileURLWithPath: path)) { pkg = x.package; ver = x.version; arch = x.arch }; if pkg == nil { let x = DEBParser.fromFilename(name); pkg = x.0; ver = x.1; arch = x.2 }
            return ScanItem(path: path, size: size, kind: .deb, mtime: date, groupKey: "\(pkg ?? path)|\(arch ?? "")", displayName: pkg ?? (name as NSString).deletingPathExtension, subtitle: "v\(ver ?? "?")")
        }
        guard Self.isSafeGarbagePath(path) else { return nil }
        if ["ips", "crash", "diag", "log", "stackshot"].contains(ext) { return ScanItem(path: path, size: size, kind: .log, mtime: date, displayName: name, subtitle: ext.uppercased()) }
        if Self.junkNames.contains(name) { return ScanItem(path: path, size: size, kind: .junk, mtime: date, displayName: name, subtitle: "垃圾文件") }
        if Self.junkExts.contains(ext) { let k: ItemKind = ["o", "obj", "pyc", "pyo", "orig", "rej"].contains(ext) ? .junk : .temp; return ScanItem(path: path, size: size, kind: k, mtime: date, displayName: name, subtitle: ".\(ext)") }
        if size == 0 { return ScanItem(path: path, size: 0, kind: .empty, mtime: date, displayName: name, subtitle: "0 字节") }
        return nil
    }

    private func makeCacheItem(path: String, name: String) -> ScanItem? {
        guard Self.isSafeCachePath(path), let size = dirSize(path), size > 0, let a = try? fm.attributesOfItem(atPath: path) else { return nil }
        let date = (a[.modificationDate] as? Date) ?? Date(); let mobileLibrary = Self.canonicalMobilePath(path).hasPrefix("/var/mobile/library/")
        return ScanItem(path: path, size: size, kind: mobileLibrary ? .sysCache : .appCache, mtime: date, displayName: name, subtitle: mobileLibrary ? "用户缓存" : "App 缓存")
    }

    private static func isSafePackagePath(_ path: String) -> Bool {
        let p = canonicalMobilePath(path)
        return p.contains("/downloads/") || p.contains("/documents/") || p.contains("/media/downloads/")
    }
    private static func hasPath(_ path: String, root: String) -> Bool { path == root || path.hasPrefix(root + "/") }
    private static func isSafeCachePath(_ path: String) -> Bool {
        let p = canonicalMobilePath(path)
        let roots = ["/var/mobile/library/caches", "/var/mobile/library/logs", "/var/mobile/tmp", "/var/tmp"]
        if roots.contains(where: { hasPath(p, root: $0) }) { return true }
        let appCache = p.contains("/containers/data/application/") && (["/library/caches", "/library/logs", "/tmp"].contains(where: { p.hasSuffix($0) || p.contains($0 + "/") }))
        let groupCache = p.contains("/containers/shared/appgroup/") && (p.hasSuffix("/library/caches") || p.contains("/library/caches/"))
        return appCache || groupCache
    }
    private static func isSafeGarbagePath(_ path: String) -> Bool { isSafeCachePath(path) || isSafePackagePath(path) }
    static func isDeletionProtected(_ path: String) -> Bool { !isSafeGarbagePath(path) }

    private func dirSize(_ path: String) -> Int64? {
        guard let e = fm.enumerator(at: URL(fileURLWithPath: path), includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey], options: [.skipsHiddenFiles], errorHandler: nil) else { return nil }
        var total: Int64 = 0; var n = 0
        for case let f as URL in e { n += 1; if n > 8000 { break }; if let v = try? f.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), v.isRegularFile == true, let s = v.fileSize { total += Int64(s) } }
        return total
    }
}
