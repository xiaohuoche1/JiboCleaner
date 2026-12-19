import Foundation

final class Scanner {
    private static let junkNames: Set<String> = [".DS_Store", "Thumbs.db", "desktop.ini", ".localized", "._.DS_Store"]
    private static let junkExts: Set<String> = ["pyc", "pyo", "o", "obj", "d", "lo", "gcno", "gcda", "orig", "rej", "bak", "swp", "swo", "tmp", "temp", "part", "partial", "crdownload", "download", "log", "log.0", "log.1", "core", "dump", "ips", "crash", "diag"]
    private static let cacheDirNames: Set<String> = ["Caches", "cache", "caches", "tmp", "Temp", "temp", "CodeCache", "GPUCache", "ShaderCache", "CachedData", "image_cache", "ImageCache", "SDWebImageCache", "Kingfisher", "YYCache", "AFNetworking"]
    private static let protectSegments = ["/jibo_repo/live", "/live-files/", "/jibo_repo/pending/"]
    private let fm = FileManager.default

    func scan(config: ScanConfig, progress: @escaping (ScanProgress) -> Void) throws -> ScanResult {
        var result = ScanResult(); var seen = Set<String>(); var found: [ScanItem] = []
        for root in config.roots {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: root, isDirectory: &isDir), isDir.boolValue else { continue }
            progress(ScanProgress(phase: "扫描 \(shortName(root))", scanned: 0, currentPath: root, foundBytes: Int64(found.reduce(0) { $0 + $1.size })))
            walk(root: root, depth: 0, config: config, seen: &seen, found: &found, progress: progress)
        }
        progress(ScanProgress(phase: "归组", scanned: found.count, currentPath: "", foundBytes: found.reduce(0) { $0 + $1.size }))
        result.items = found.sorted { $0.size > $1.size }; result.byKind = Dictionary(grouping: found, by: { $0.kind }); result.totalSize = found.reduce(0) { $0 + $1.size }
        var groups: [ItemGroup] = []
        for kind in [ItemKind.ipa, .deb] {
            let items = result.byKind[kind] ?? []; let g = Dictionary(grouping: items, by: { $0.groupKey.isEmpty ? $0.path : $0.groupKey })
            for (key, list) in g where list.count > 1 { groups.append(ItemGroup(kind: kind, key: key, title: list.first?.displayName ?? key, items: list.sorted { $0.mtime > $1.mtime })) }
        }
        result.groups = groups.sorted { $0.totalSize > $1.totalSize }; return result
    }

    private func walk(root: String, depth: Int, config: ScanConfig, seen: inout Set<String>, found: inout [ScanItem], progress: (ScanProgress) -> Void) {
        guard depth <= config.maxDepth, let entries = try? fm.contentsOfDirectory(atPath: root) else { return }
        for name in entries {
            let path = root == "/" ? "/\(name)" : "\(root)/\(name)"
            guard !seen.contains(path) else { continue }; seen.insert(path)
            let lowPath = path.lowercased()
            if Self.protectSegments.contains(where: { lowPath.contains($0) }) { continue }
            if let attrs = try? fm.attributesOfItem(atPath: path), attrs[.type] as? FileAttributeType == .typeSymbolicLink { continue }
            var isDir: ObjCBool = false; guard fm.fileExists(atPath: path, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                if Self.cacheDirNames.contains(name), let item = makeCacheItem(path: path, name: name), config.kinds.contains(item.kind) { found.append(item); continue }
                walk(root: path, depth: depth + 1, config: config, seen: &seen, found: &found, progress: progress)
            } else if let item = classify(path: path, name: name, depth: depth), config.kinds.contains(item.kind), item.size >= config.minSize {
                found.append(item)
                if found.count % 200 == 0 { progress(ScanProgress(phase: "扫描中", scanned: found.count, currentPath: path, foundBytes: found.reduce(0) { $0 + $1.size })) }
            }
        }
    }

    private func classify(path: String, name: String, depth: Int) -> ScanItem? {
        guard let attrs = try? fm.attributesOfItem(atPath: path) else { return nil }
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0; let mtime = (attrs[.modificationDate] as? Date) ?? Date(); let low = name.lowercased(); let ext = (low as NSString).pathExtension
        if low.hasSuffix(".ipa") || low.hasSuffix(".tipa") {
            var bid: String?, ver: String?; if let r = IPAParser.parse(URL(fileURLWithPath: path)) { bid = r.bundleId; ver = r.version }
            return ScanItem(path: path, size: size, kind: .ipa, mtime: mtime, groupKey: "\(bid ?? path)@\(ver ?? "?")", displayName: bid ?? (name as NSString).deletingPathExtension, subtitle: "v\(ver ?? "?")", selected: false)
        }
        if low.hasSuffix(".deb") {
            var pkg: String?, ver: String?, arch: String?; if let r = DEBParser.control(URL(fileURLWithPath: path)) { pkg = r.package; ver = r.version; arch = r.arch }; if pkg == nil { let r = DEBParser.fromFilename(name); pkg = r.0; ver = r.1; arch = r.2 }
            let scheme = (low.contains("roothide") || path.contains("隐根")) ? "roothide" : "rootless"; let a = arch ?? (low.contains("arm64e") ? "iphoneos-arm64e" : "iphoneos-arm64")
            return ScanItem(path: path, size: size, kind: .deb, mtime: mtime, groupKey: "\(pkg ?? path)|\(scheme)|\(a)", displayName: pkg ?? (name as NSString).deletingPathExtension, subtitle: "v\(ver ?? "?") · \(scheme)", selected: false)
        }
        if ["ips", "crash", "diag", "log", "stackshot"].contains(ext) { return ScanItem(path: path, size: size, kind: .log, mtime: mtime, displayName: name, subtitle: ext.uppercased()) }
        if Self.junkNames.contains(name) { return ScanItem(path: path, size: size, kind: .junk, mtime: mtime, displayName: name, subtitle: "系统垃圾") }
        if Self.junkExts.contains(ext) { let kind: ItemKind = ["o", "obj", "d", "lo", "gcno", "gcda", "pyc", "pyo"].contains(ext) ? .junk : .temp; return ScanItem(path: path, size: size, kind: kind, mtime: mtime, displayName: name, subtitle: ".\(ext)") }
        if name.hasSuffix("~") || low.hasSuffix(".tmp") { return ScanItem(path: path, size: size, kind: .temp, mtime: mtime, displayName: name, subtitle: "临时") }
        if size == 0 { return ScanItem(path: path, size: 0, kind: .empty, mtime: mtime, displayName: name, subtitle: "0 字节") }
        if name == "core" || low.hasPrefix("core.") { return ScanItem(path: path, size: size, kind: .log, mtime: mtime, displayName: name, subtitle: "core dump") }
        return nil
    }

    // 扫描允许进入越狱系统目录，但系统文件不能删除。
    static func isDeletionProtected(_ path: String) -> Bool {
        let p = path.replacingOccurrences(of: "//", with: "/").lowercased()
        let prefixes = ["/system", "/usr", "/bin", "/sbin", "/applications", "/library/mobilesubstrate", "/var/jb", "/var/mobile/containers/bundle/application", "/var/mobile/containers/shared/appgroup", "/jibo_repo/live", "/jibo_repo/pending", "/live-files"]
        return prefixes.contains { p == $0 || p.hasPrefix($0 + "/") }
    }

    private func makeCacheItem(path: String, name: String) -> ScanItem? {
        guard let size = dirSize(path), size > 0, let attrs = try? fm.attributesOfItem(atPath: path) else { return nil }
        let mtime = (attrs[.modificationDate] as? Date) ?? Date(); let low = path.lowercased(); let isSys = low.contains("/var/mobile/library/caches") || low.contains("/var/mobile/library/logs") || low.contains("/var/mobile/library/saved application state") || low.hasPrefix("/tmp") || low.hasPrefix("/var/tmp")
        let kind: ItemKind = isSys ? .sysCache : .appCache; var owner = ""
        if let r = path.range(of: "/Containers/Data/Application/"), let slash = path[r.upperBound...].firstIndex(of: "/") { let uuid = String(path[r.upperBound..<slash]); owner = appName(forContainer: uuid) ?? String(uuid.prefix(8)) }
        return ScanItem(path: path, size: size, kind: kind, mtime: mtime, displayName: owner.isEmpty ? name : "\(owner) / \(name)", subtitle: isSys ? "系统缓存" : "App 缓存")
    }
    private func dirSize(_ path: String) -> Int64? {
        guard let e = fm.enumerator(at: URL(fileURLWithPath: path), includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey], options: [.skipsHiddenFiles], errorHandler: nil) else { return nil }
        var total: Int64 = 0; var n = 0
        for case let f as URL in e { n += 1; if n > 8000 { break }; if let v = try? f.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), v.isRegularFile == true, let sz = v.fileSize { total += Int64(sz) } }
        return total
    }
    private func appName(forContainer uuid: String) -> String? {
        let meta = "/var/mobile/Containers/Data/Application/\(uuid)/.com.apple.mobile_container_manager.metadata.plist"
        guard let d = try? Data(contentsOf: URL(fileURLWithPath: meta)), let pl = try? PropertyListSerialization.propertyList(from: d, options: [], format: nil) as? [String: Any], let bid = pl["MCMMetadataIdentifier"] as? String else { return nil }
        return bid.split(separator: ".").last.map(String.init)
    }
    private func shortName(_ p: String) -> String { p.components(separatedBy: "/").filter { !$0.isEmpty }.suffix(2).joined(separator: "/") }
}
