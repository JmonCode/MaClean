import AppKit
import Darwin
import Foundation

enum ItemKind: String, Sendable {
    case junk, process, application
}

struct CleanupItem: Identifiable, Hashable, Sendable {
    let id: String
    let kind: ItemKind
    let name: String
    let detail: String
    let size: Int64?
    let url: URL?
    let processIdentifier: pid_t?
    let memoryBytes: Int64?
    let symbol: String
}

struct ScanResult: Sendable {
    let junk: [CleanupItem]
    let applications: [CleanupItem]
    let applicationCacheSizes: [String: Int64]
    let errors: [ItemKind: String]
    let needsFullDiskAccess: Bool
}

struct ProcessUsage: Sendable {
    let cpuPercent: Double
    let memoryBytes: Int64
}

struct CPUTicks: Sendable {
    let used: UInt64
    let total: UInt64
}

struct SystemUsage: Sendable {
    let cpuPercent: Double
    let memoryBytes: Int64
    let totalMemoryBytes: Int64
    let activeMemoryBytes: Int64
    let wiredMemoryBytes: Int64
    let compressedMemoryBytes: Int64
    let availableMemoryBytes: Int64
}

enum Scanner {
    static let junkLocations: [(String, String, Bool)] = [
        ("Library/Caches", "사용자 캐시", true),
        ("Library/Logs", "로그 파일", true),
        (".Trash", "휴지통", false)
    ]

    static func scanDisk(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> ScanResult {
        var errors: [ItemKind: String] = [:]
        var needsFullDiskAccess = false
        func record(_ message: String, for kind: ItemKind) {
            errors[kind] = errors[kind].map { "\($0) · \(message)" } ?? message
        }
        func record(_ error: Error, label: String, for kind: ItemKind) {
            if Cleaner.isFilePermissionError(error) {
                needsFullDiskAccess = true
                guard errors[kind]?.contains(Cleaner.protectedFileMessage) != true else { return }
                record("\(label): \(Cleaner.protectedFileMessage)", for: kind)
            } else {
                record("\(label): \(error.localizedDescription)", for: kind)
            }
        }
        var junk: [CleanupItem] = []
        for (relative, name, isRoutine) in junkLocations {
            let url = home.appendingPathComponent(relative, isDirectory: true)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            do {
                junk.append(CleanupItem(
                    id: "junk:\(url.path)", kind: .junk, name: name,
                    detail: isRoutine ? "앱이 다시 만들 수 있는 파일" : "Finder 휴지통의 모든 항목",
                    size: try directorySize(at: url), url: url, processIdentifier: nil, memoryBytes: nil,
                    symbol: isRoutine ? "doc.badge.clock" : "trash"
                ))
            } catch {
                record(error, label: name, for: .junk)
            }
        }

        let applicationRoots = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            home.appendingPathComponent("Applications", isDirectory: true)
        ]
        var applicationURLs: [URL] = []
        for root in applicationRoots where FileManager.default.fileExists(atPath: root.path) {
            do {
                let urls = try FileManager.default.contentsOfDirectory(
                    at: root,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles]
                )
                applicationURLs += urls.filter { $0.pathExtension == "app" }
            } catch {
                record(error, label: root.path, for: .application)
            }
        }
        let vendorCaches = vendorCacheDirectories(home: home)
        let relatedFiles = Dictionary(uniqueKeysWithValues: applicationURLs.map {
            ($0.standardizedFileURL.path, relatedApplicationFiles(for: $0, home: home, vendorCaches: vendorCaches))
        })
        let recreatableFiles = Dictionary(uniqueKeysWithValues: applicationURLs.map {
            ($0.standardizedFileURL.path, recreatableApplicationFiles(for: $0, home: home, vendorCaches: vendorCaches))
        })
        var applicationSizes: [String: Int64] = [:]
        do {
            applicationSizes = try directorySizes(at: applicationURLs, timeout: 20)
        } catch {
            record(error, label: "앱 크기", for: .application)
        }
        do {
            let relatedSizes = try directorySizes(at: relatedFiles.values.flatMap { $0 }, timeout: 10)
            applicationSizes.merge(relatedSizes) { _, related in related }
        } catch {
            record(error, label: "관련 파일 크기", for: .application)
        }
        var applications = applicationURLs.map { url in
            let files = [url] + (relatedFiles[url.standardizedFileURL.path] ?? [])
            let sizes = files.compactMap { applicationSizes[$0.standardizedFileURL.path] }
            return CleanupItem(
                id: "app:\(url.path)", kind: .application,
                name: url.deletingPathExtension().lastPathComponent,
                detail: url.deletingLastPathComponent().path,
                size: sizes.count == files.count ? sizes.reduce(0, +) : nil, url: url,
                processIdentifier: nil, memoryBytes: nil, symbol: "app"
            )
        }
        applications.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let applicationCacheSizes = recreatableFiles.reduce(into: [String: Int64]()) { result, entry in
            let sizes = entry.value.compactMap { applicationSizes[$0.standardizedFileURL.path] }
            if sizes.count == entry.value.count { result[entry.key] = sizes.reduce(0, +) }
        }

        return ScanResult(
            junk: junk,
            applications: applications,
            applicationCacheSizes: applicationCacheSizes,
            errors: errors,
            needsFullDiskAccess: needsFullDiskAccess
        )
    }

    @MainActor
    static func runningApplications(
        applicationCacheSizes: [String: Int64] = [:],
        usage: [pid_t: ProcessUsage]
    ) -> [CleanupItem] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != ownPID }
            .map { app in
                let metrics = usage[app.processIdentifier]
                let detail = metrics.map {
                    "CPU \(String(format: "%.0f%%", $0.cpuPercent))·RAM \($0.memoryBytes.fileSize)"
                } ?? "사용량 확인 불가"
                return CleanupItem(
                    id: "process:\(app.processIdentifier)", kind: .process,
                    name: app.localizedName ?? "이름 없는 앱",
                    detail: detail,
                    size: app.bundleURL.flatMap { applicationCacheSizes[$0.standardizedFileURL.path] },
                    url: app.bundleURL, processIdentifier: app.processIdentifier,
                    memoryBytes: metrics?.memoryBytes,
                    symbol: "waveform.path.ecg"
                )
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func processUsageByPID() -> [pid_t: ProcessUsage] {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-axo", "pid=,%cpu=,rss="]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return [:]
        }

        let text = String(data: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return text.split(separator: "\n").reduce(into: [:]) { result, line in
            let fields = line.split(whereSeparator: \.isWhitespace)
            guard fields.count == 3,
                  let pid = pid_t(fields[0]),
                  let cpu = Double(fields[1]),
                  let residentKilobytes = Int64(fields[2]) else { return }
            result[pid] = ProcessUsage(cpuPercent: cpu, memoryBytes: residentKilobytes * 1024)
        }
    }

    static func relatedApplicationFiles(
        for application: URL,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        vendorCaches: [String: URL]? = nil
    ) -> [URL] {
        let fileManager = FileManager.default
        let library = home.appendingPathComponent("Library", isDirectory: true)
        let appName = application.deletingPathExtension().lastPathComponent
        let bundleIdentifier = Bundle(url: application)?.bundleIdentifier
        var candidates = [
            library.appendingPathComponent("Application Support/\(appName)"),
            library.appendingPathComponent("Caches/\(appName)"),
            library.appendingPathComponent("Logs/\(appName)")
        ]
        if let bundleIdentifier, !bundleIdentifier.isEmpty {
            candidates += [
                library.appendingPathComponent("Application Support/\(bundleIdentifier)"),
                library.appendingPathComponent("Caches/\(bundleIdentifier)"),
                library.appendingPathComponent("Containers/\(bundleIdentifier)"),
                library.appendingPathComponent("HTTPStorages/\(bundleIdentifier)"),
                library.appendingPathComponent("WebKit/\(bundleIdentifier)"),
                library.appendingPathComponent("Saved Application State/\(bundleIdentifier).savedState"),
                library.appendingPathComponent("Preferences/\(bundleIdentifier).plist"),
                library.appendingPathComponent("Cookies/\(bundleIdentifier).binarycookies"),
                library.appendingPathComponent("Logs/\(bundleIdentifier)"),
                library.appendingPathComponent("Application Scripts/\(bundleIdentifier)")
            ]
            let byHost = library.appendingPathComponent("Preferences/ByHost", isDirectory: true)
            if let files = try? fileManager.contentsOfDirectory(at: byHost, includingPropertiesForKeys: nil) {
                candidates += files.filter {
                    $0.lastPathComponent.hasPrefix("\(bundleIdentifier).") && $0.pathExtension == "plist"
                }
            }
        }
        if let vendorCache = vendorCacheURL(for: application, home: home, vendorCaches: vendorCaches) {
            candidates.append(vendorCache)
        }
        let libraryPrefix = library.standardizedFileURL.path + "/"
        return Array(Dictionary(grouping: candidates, by: \.standardizedFileURL.path).values.compactMap(\.first))
            .filter { $0.standardizedFileURL.path.hasPrefix(libraryPrefix) && fileManager.fileExists(atPath: $0.path) }
    }

    static func recreatableApplicationFiles(
        for application: URL,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        vendorCaches: [String: URL]? = nil
    ) -> [URL] {
        let fileManager = FileManager.default
        let library = home.appendingPathComponent("Library", isDirectory: true)
        let appName = application.deletingPathExtension().lastPathComponent
        var candidates = [library.appendingPathComponent("Caches/\(appName)")]
        if let bundleIdentifier = Bundle(url: application)?.bundleIdentifier, !bundleIdentifier.isEmpty {
            candidates.append(library.appendingPathComponent("Caches/\(bundleIdentifier)"))
        }
        if let vendorCache = vendorCacheURL(for: application, home: home, vendorCaches: vendorCaches) {
            candidates.append(vendorCache)
        }
        let libraryPrefix = library.standardizedFileURL.path + "/"
        return Array(Dictionary(grouping: candidates, by: \.standardizedFileURL.path).values.compactMap(\.first))
            .filter { $0.standardizedFileURL.path.hasPrefix(libraryPrefix) && fileManager.fileExists(atPath: $0.path) }
    }

    private static func vendorCacheDirectories(home: URL) -> [String: URL] {
        let cacheRoot = home.appendingPathComponent("Library/Caches", isDirectory: true)
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: cacheRoot,
            includingPropertiesForKeys: nil
        )) ?? []
        return urls.reduce(into: [:]) { result, url in
            let key = url.lastPathComponent.folding(options: .caseInsensitive, locale: nil)
            if result[key] == nil { result[key] = url }
        }
    }

    private static func vendorCacheURL(
        for application: URL,
        home: URL,
        vendorCaches: [String: URL]? = nil
    ) -> URL? {
        guard let bundle = Bundle(url: application),
              let bundleIdentifier = bundle.bundleIdentifier,
              let bundleName = bundle.object(forInfoDictionaryKey: "CFBundleName") as? String else { return nil }
        let identifiers = bundleIdentifier.split(separator: ".")
        guard identifiers.count >= 3,
              !bundleName.isEmpty,
              bundleName == URL(fileURLWithPath: bundleName).lastPathComponent else { return nil }
        let vendorName = String(identifiers[identifiers.count - 2])
        let key = vendorName.folding(options: .caseInsensitive, locale: nil)
        guard let vendor = (vendorCaches ?? vendorCacheDirectories(home: home))[key] else { return nil }
        let candidate = vendor.appendingPathComponent(bundleName, isDirectory: true)
        guard candidate.standardizedFileURL.deletingLastPathComponent() == vendor.standardizedFileURL else { return nil }
        return FileManager.default.fileExists(atPath: candidate.path) ? candidate : nil
    }

    static func cpuTicks() -> CPUTicks? {
        var processorCount: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var cpuInfoCount: mach_msg_type_number_t = 0
        guard host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &processorCount,
            &cpuInfo,
            &cpuInfoCount
        ) == KERN_SUCCESS, let cpuInfo else { return nil }
        defer {
            vm_deallocate(
                mach_task_self_,
                vm_address_t(bitPattern: cpuInfo),
                vm_size_t(cpuInfoCount) * vm_size_t(MemoryLayout<integer_t>.stride)
            )
        }

        let values = UnsafeBufferPointer(start: cpuInfo, count: Int(cpuInfoCount))
        var used: UInt64 = 0
        var total: UInt64 = 0
        for cpu in 0..<Int(processorCount) {
            let offset = cpu * Int(CPU_STATE_MAX)
            let user = UInt64(values[offset + Int(CPU_STATE_USER)])
            let system = UInt64(values[offset + Int(CPU_STATE_SYSTEM)])
            let idle = UInt64(values[offset + Int(CPU_STATE_IDLE)])
            let nice = UInt64(values[offset + Int(CPU_STATE_NICE)])
            used += user + system + nice
            total += user + system + idle + nice
        }
        return CPUTicks(used: used, total: total)
    }

    static func systemUsage(previousCPU: CPUTicks?) -> (usage: SystemUsage, cpuTicks: CPUTicks?) {
        let currentCPU = cpuTicks()
        let cpuPercent: Double
        if let previousCPU, let currentCPU,
           currentCPU.total > previousCPU.total,
           currentCPU.used >= previousCPU.used {
            cpuPercent = min(100, 100 * Double(currentCPU.used - previousCPU.used) / Double(currentCPU.total - previousCPU.total))
        } else {
            cpuPercent = 0
        }

        let totalMemory = Int64(ProcessInfo.processInfo.physicalMemory)
        var statistics = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &statistics) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        let activeMemoryBytes: Int64
        let wiredMemoryBytes: Int64
        let compressedMemoryBytes: Int64
        let memoryBytes: Int64
        if result == KERN_SUCCESS {
            activeMemoryBytes = Int64(statistics.active_count) * Int64(vm_kernel_page_size)
            wiredMemoryBytes = Int64(statistics.wire_count) * Int64(vm_kernel_page_size)
            compressedMemoryBytes = Int64(statistics.compressor_page_count) * Int64(vm_kernel_page_size)
            memoryBytes = min(totalMemory, activeMemoryBytes + wiredMemoryBytes + compressedMemoryBytes)
        } else {
            activeMemoryBytes = 0
            wiredMemoryBytes = 0
            compressedMemoryBytes = 0
            memoryBytes = 0
        }
        return (
            SystemUsage(
                cpuPercent: cpuPercent,
                memoryBytes: memoryBytes,
                totalMemoryBytes: totalMemory,
                activeMemoryBytes: activeMemoryBytes,
                wiredMemoryBytes: wiredMemoryBytes,
                compressedMemoryBytes: compressedMemoryBytes,
                availableMemoryBytes: max(0, totalMemory - memoryBytes)
            ),
            currentCPU
        )
    }

    static func directorySize(at url: URL) throws -> Int64 {
        guard let size = try directorySizes(at: [url], timeout: 10)[url.standardizedFileURL.path] else {
            throw CocoaError(.fileReadUnknown)
        }
        return size
    }

    static func directorySizes(at urls: [URL], timeout: TimeInterval) throws -> [String: Int64] {
        guard !urls.isEmpty else { return [:] }
        let process = Process()
        let output = Pipe()
        let errorOutput = Pipe()
        let errorLock = NSLock()
        var errorData = Data()
        let finished = DispatchSemaphore(value: 0)
        process.executableURL = URL(fileURLWithPath: "/usr/bin/du")
        process.arguments = ["-sk"] + urls.map(\.standardizedFileURL.path)
        var environment = ProcessInfo.processInfo.environment
        environment["LC_ALL"] = "C"
        process.environment = environment
        process.standardOutput = output
        process.standardError = errorOutput
        errorOutput.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            errorLock.lock()
            errorData.append(data)
            errorLock.unlock()
        }
        process.terminationHandler = { _ in finished.signal() }
        try process.run()

        guard finished.wait(timeout: .now() + timeout) == .success else {
            process.terminate()
            kill(process.processIdentifier, SIGKILL)
            errorOutput.fileHandleForReading.readabilityHandler = nil
            throw NSError(
                domain: "MaClean.Scan",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "폴더 크기 계산 시간이 초과되었습니다"]
            )
        }

        let data = output.fileHandleForReading.readDataToEndOfFile()
        errorOutput.fileHandleForReading.readabilityHandler = nil
        errorLock.lock()
        errorData.append(errorOutput.fileHandleForReading.readDataToEndOfFile())
        let errorText = String(data: errorData, encoding: .utf8) ?? ""
        errorLock.unlock()
        guard process.terminationStatus == 0 else {
            if errorText.contains("Operation not permitted") || errorText.contains("Permission denied") {
                throw CocoaError(.fileReadNoPermission)
            }
            throw CocoaError(.fileReadUnknown)
        }
        let text = String(data: data, encoding: .utf8) ?? ""
        var sizes: [String: Int64] = [:]
        for line in text.split(separator: "\n") {
            let fields = line.split(separator: "\t", maxSplits: 1)
            guard fields.count == 2,
                  let kilobytes = Int64(fields[0].trimmingCharacters(in: .whitespaces)) else { continue }
            sizes[String(fields[1])] = kilobytes * 1024
        }
        if sizes.isEmpty {
            throw CocoaError(.fileReadUnknown)
        }
        return sizes
    }
}

enum Cleaner {
    static let protectedFileMessage = "전체 디스크 접근 권한이 필요할 수 있습니다"

    static func isFilePermissionError(_ error: Error) -> Bool {
        let cocoaError = error as NSError
        return cocoaError.domain == NSCocoaErrorDomain
            && (cocoaError.code == CocoaError.Code.fileReadNoPermission.rawValue
                || cocoaError.code == CocoaError.Code.fileWriteNoPermission.rawValue)
    }

    static func cleanupFailure(for itemName: String, error: Error) -> String {
        if isFilePermissionError(error) {
            return "\(itemName): \(protectedFileMessage)"
        }
        return "\(itemName): \(error.localizedDescription)"
    }

    static func cleanApplicationStorage(
        for item: CleanupItem,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        trash: (URL) throws -> Void = { url in
            var trashed: NSURL?
            try FileManager.default.trashItem(at: url, resultingItemURL: &trashed)
        }
    ) -> [String] {
        guard item.kind == .process, let application = item.url, application.pathExtension == "app" else {
            return ["\(item.name): 실행 앱이 아닙니다"]
        }
        if let pid = item.processIdentifier,
           let runningApplication = NSRunningApplication(processIdentifier: pid),
           !runningApplication.terminate() {
            return ["\(item.name): 종료 요청을 보내지 못했습니다"]
        }
        var errors: [String] = []
        for candidate in Scanner.recreatableApplicationFiles(for: application, home: home) {
            do { try trash(candidate) }
            catch { errors.append(cleanupFailure(for: item.name, error: error)) }
        }
        return Array(Set(errors)).sorted()
    }

    static func clean(
        _ items: [CleanupItem],
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        trash: (URL) throws -> Void = { url in
            var trashed: NSURL?
            try FileManager.default.trashItem(at: url, resultingItemURL: &trashed)
        }
    ) -> [String] {
        let allowedJunkRoots = Set(Scanner.junkLocations.map {
            home.appendingPathComponent($0.0, isDirectory: true).standardizedFileURL.path
        })
        var errors: [String] = []

        for item in items {
            do {
                switch item.kind {
                case .junk:
                    guard let url = item.url, allowedJunkRoots.contains(url.standardizedFileURL.path) else {
                        errors.append("\(item.name): 안전 경로가 아닙니다")
                        continue
                    }
                    for child in try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) {
                        do { try FileManager.default.removeItem(at: child) }
                        catch { errors.append(cleanupFailure(for: item.name, error: error)) }
                    }
                case .application:
                    guard let url = item.url, url.pathExtension == "app" else {
                        errors.append("\(item.name): 응용 프로그램 폴더 밖의 항목입니다")
                        continue
                    }
                    let applicationPath = url.standardizedFileURL.path
                    let userApplicationsPath = home.appendingPathComponent("Applications").standardizedFileURL.path + "/"
                    guard applicationPath.hasPrefix("/Applications/") || applicationPath.hasPrefix(userApplicationsPath) else {
                        errors.append("\(item.name): 응용 프로그램 폴더 밖의 항목입니다")
                        continue
                    }
                    let relatedFiles = Scanner.relatedApplicationFiles(for: url, home: home)
                    if let bundleIdentifier = Bundle(url: url)?.bundleIdentifier {
                        NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).forEach { $0.terminate() }
                    }
                    do { try trash(url) }
                    catch {
                        errors.append(cleanupFailure(for: item.name, error: error))
                        continue
                    }
                    for candidate in relatedFiles {
                        do { try trash(candidate) }
                        catch { errors.append(cleanupFailure(for: item.name, error: error)) }
                    }
                case .process:
                    guard let pid = item.processIdentifier,
                          let app = NSRunningApplication(processIdentifier: pid), app.terminate() else {
                        errors.append("\(item.name): 종료 요청을 보내지 못했습니다")
                        continue
                    }
                }
            } catch {
                errors.append(cleanupFailure(for: item.name, error: error))
            }
        }
        return Array(Set(errors)).sorted()
    }
}

extension Int64 {
    var fileSize: String {
        ByteCountFormatter.string(fromByteCount: self, countStyle: .file)
    }
}

enum SelfCheck {
    static func run() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let cache = home.appendingPathComponent("Library/Caches", isDirectory: true)
        let application = home.appendingPathComponent("Applications/Sample.app", isDirectory: true)
        let contents = application.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        try Data(repeating: 1, count: 4096).write(to: cache.appendingPathComponent("sample.bin"))
        try Data(repeating: 1, count: 8192).write(to: application.appendingPathComponent("Sample"))
        let plist = try PropertyListSerialization.data(
            fromPropertyList: [
                "CFBundleIdentifier": "com.example.Sample",
                "CFBundleName": "Sample"
            ],
            format: .xml,
            options: 0
        )
        try plist.write(to: contents.appendingPathComponent("Info.plist"))
        defer { try? FileManager.default.removeItem(at: home) }

        let result = Scanner.scanDisk(home: home)
        let item = result.junk.first { $0.url == cache }
        let applicationPath = application.standardizedFileURL.path
        let applicationItem = result.applications.first { $0.url?.standardizedFileURL.path == applicationPath }
        guard let item, (item.size ?? 0) > 0, (applicationItem?.size ?? 0) > 0,
              Cleaner.clean([item], home: home).isEmpty,
              try FileManager.default.contentsOfDirectory(atPath: cache.path).isEmpty else {
            throw NSError(domain: "MaCleanSelfCheck", code: 1)
        }

        let related = home.appendingPathComponent("Library/Caches/com.example.Sample", isDirectory: true)
        let vendorCache = home.appendingPathComponent("Library/Caches/Example/Sample", isDirectory: true)
        let lookalike = home.appendingPathComponent("Library/Caches/com.example.SampleHelper", isDirectory: true)
        try FileManager.default.createDirectory(at: related, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: vendorCache, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: lookalike, withIntermediateDirectories: true)
        try Data(repeating: 1, count: 4096).write(to: related.appendingPathComponent("cache.bin"))
        try Data(repeating: 1, count: 4096).write(to: vendorCache.appendingPathComponent("cache.bin"))
        let relatedScan = Scanner.scanDisk(home: home)
        let appWithRelated = relatedScan.applications.first { $0.url?.standardizedFileURL.path == applicationPath }
        guard let appWithRelated else {
            throw NSError(domain: "MaCleanSelfCheck", code: 4)
        }
        guard relatedScan.applicationCacheSizes[applicationPath] == 8192 else {
            throw NSError(domain: "MaCleanSelfCheck", code: 12)
        }
        let foundRelated = Scanner.relatedApplicationFiles(for: application, home: home)
        guard Set(foundRelated.map(\.standardizedFileURL.path))
                == Set([related, vendorCache].map(\.standardizedFileURL.path)) else {
            throw NSError(domain: "MaCleanSelfCheck", code: 5, userInfo: [NSLocalizedDescriptionKey: foundRelated.map(\.path).joined(separator: ", ")])
        }
        guard (appWithRelated.size ?? 0) > (applicationItem?.size ?? 0) else {
            throw NSError(domain: "MaCleanSelfCheck", code: 6)
        }
        var rejectedPartialSizes = false
        do {
            _ = try Scanner.directorySizes(at: [application, home.appendingPathComponent("Missing.app")], timeout: 10)
        } catch {
            rejectedPartialSizes = true
        }
        guard rejectedPartialSizes else { throw NSError(domain: "MaCleanSelfCheck", code: 16) }
        let protectedDirectory = home.appendingPathComponent("Protected", isDirectory: true)
        try FileManager.default.createDirectory(at: protectedDirectory, withIntermediateDirectories: true)
        try Data(repeating: 1, count: 64).write(to: protectedDirectory.appendingPathComponent("secret.bin"))
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: protectedDirectory.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: protectedDirectory.path) }
        do {
            _ = try Scanner.directorySize(at: protectedDirectory)
            throw NSError(domain: "MaCleanSelfCheck", code: 17)
        } catch {
            let cocoaError = error as NSError
            guard cocoaError.domain == NSCocoaErrorDomain,
                  cocoaError.code == CocoaError.Code.fileReadNoPermission.rawValue else {
                throw NSError(
                    domain: "MaCleanSelfCheck",
                    code: 17,
                    userInfo: [NSLocalizedDescriptionKey: "permission error was \(cocoaError.domain)/\(cocoaError.code)"]
                )
            }
        }
        let appSupport = home.appendingPathComponent("Library/Application Support/com.example.Sample", isDirectory: true)
        let log = home.appendingPathComponent("Library/Logs/com.example.Sample", isDirectory: true)
        let httpStorage = home.appendingPathComponent("Library/HTTPStorages/com.example.Sample", isDirectory: true)
        let webKit = home.appendingPathComponent("Library/WebKit/com.example.Sample", isDirectory: true)
        let savedState = home.appendingPathComponent("Library/Saved Application State/com.example.Sample.savedState", isDirectory: true)
        let preference = home.appendingPathComponent("Library/Preferences/com.example.Sample.plist")
        try FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: log, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: httpStorage, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: webKit, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: savedState, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: preference.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 1, count: 1024).write(to: appSupport.appendingPathComponent("user.db"))
        try Data(repeating: 1, count: 1024).write(to: log.appendingPathComponent("debug.log"))
        try Data(repeating: 1, count: 1024).write(to: httpStorage.appendingPathComponent("Cookies.binarycookies"))
        try Data(repeating: 1, count: 1024).write(to: webKit.appendingPathComponent("LocalStorage"))
        try Data(repeating: 1, count: 1024).write(to: savedState.appendingPathComponent("windows.plist"))
        try Data(repeating: 1, count: 128).write(to: preference)
        let unsafeApplication = home.appendingPathComponent("Applications/Unsafe.app", isDirectory: true)
        let unsafeContents = unsafeApplication.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: unsafeContents, withIntermediateDirectories: true)
        let unsafePlist = try PropertyListSerialization.data(
            fromPropertyList: [
                "CFBundleIdentifier": "com.example.Unsafe",
                "CFBundleName": "../SampleHelper"
            ],
            format: .xml,
            options: 0
        )
        try unsafePlist.write(to: unsafeContents.appendingPathComponent("Info.plist"))
        guard !Scanner.recreatableApplicationFiles(for: unsafeApplication, home: home).contains(lookalike) else {
            throw NSError(domain: "MaCleanSelfCheck", code: 14)
        }
        let bundleMoveErrors = Cleaner.clean(
            [appWithRelated],
            home: home,
            trash: { url in
                if url.standardizedFileURL.path == application.standardizedFileURL.path {
                    throw CocoaError(.fileWriteNoPermission)
                }
                try FileManager.default.removeItem(at: url)
            }
        )
        guard !bundleMoveErrors.isEmpty,
              FileManager.default.fileExists(atPath: application.path),
              FileManager.default.fileExists(atPath: related.path),
              FileManager.default.fileExists(atPath: vendorCache.path),
              FileManager.default.fileExists(atPath: appSupport.path) else {
            throw NSError(
                domain: "MaCleanSelfCheck",
                code: 15,
                userInfo: [NSLocalizedDescriptionKey: [application, related, vendorCache, appSupport]
                    .map { "\($0.lastPathComponent)=\(FileManager.default.fileExists(atPath: $0.path))" }
                    .joined(separator: ", ")]
            )
        }
        let processItem = CleanupItem(
            id: "process:sample", kind: .process, name: "Sample", detail: "",
            size: nil, url: application, processIdentifier: nil, memoryBytes: 1024, symbol: "app"
        )
        let storageErrors = Cleaner.cleanApplicationStorage(
            for: processItem,
            home: home,
            trash: { try FileManager.default.removeItem(at: $0) }
        )
        guard storageErrors.isEmpty,
              !FileManager.default.fileExists(atPath: related.path),
              !FileManager.default.fileExists(atPath: vendorCache.path),
              FileManager.default.fileExists(atPath: log.path),
              FileManager.default.fileExists(atPath: httpStorage.path),
              FileManager.default.fileExists(atPath: webKit.path),
              FileManager.default.fileExists(atPath: savedState.path),
              FileManager.default.fileExists(atPath: application.path),
              FileManager.default.fileExists(atPath: appSupport.path),
              FileManager.default.fileExists(atPath: preference.path),
              FileManager.default.fileExists(atPath: lookalike.path) else {
            throw NSError(domain: "MaCleanSelfCheck", code: 9)
        }
        guard Scanner.scanDisk(home: home).applicationCacheSizes[applicationPath] == 0 else {
            throw NSError(domain: "MaCleanSelfCheck", code: 13)
        }

        let permissionMessage = Cleaner.cleanupFailure(
            for: "사용자 캐시",
            error: CocoaError(.fileWriteNoPermission)
        )
        guard permissionMessage == "사용자 캐시: 전체 디스크 접근 권한이 필요할 수 있습니다",
              !permissionMessage.contains("familycircled1") else {
            throw NSError(domain: "MaCleanSelfCheck", code: 10)
        }

        try FileManager.default.createDirectory(at: related, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: log, withIntermediateDirectories: true)
        let blockedErrors = Cleaner.cleanApplicationStorage(
            for: processItem,
            home: home,
            trash: { _ in throw CocoaError(.fileWriteNoPermission) }
        )
        guard blockedErrors.count == 1,
              blockedErrors[0] == "Sample: 전체 디스크 접근 권한이 필요할 수 있습니다" else {
            throw NSError(
                domain: "MaCleanSelfCheck",
                code: 11,
                userInfo: [NSLocalizedDescriptionKey: blockedErrors.joined(separator: ", ")]
            )
        }

        try FileManager.default.createDirectory(at: related, withIntermediateDirectories: true)
        let applicationErrors = Cleaner.clean(
            [appWithRelated],
            home: home,
            trash: { try FileManager.default.removeItem(at: $0) }
        )
        guard applicationErrors.isEmpty else {
            throw NSError(domain: "MaCleanSelfCheck", code: 7, userInfo: [NSLocalizedDescriptionKey: applicationErrors.joined(separator: ", ")])
        }
        guard !FileManager.default.fileExists(atPath: application.path),
              !FileManager.default.fileExists(atPath: related.path),
              FileManager.default.fileExists(atPath: lookalike.path) else {
            throw NSError(domain: "MaCleanSelfCheck", code: 8)
        }

        let outside = CleanupItem(
            id: "outside", kind: .junk, name: "outside", detail: "", size: 0,
            url: home, processIdentifier: nil, memoryBytes: nil, symbol: "doc"
        )
        guard !Cleaner.clean([outside], home: home).isEmpty,
              FileManager.default.fileExists(atPath: home.path) else {
            throw NSError(domain: "MaCleanSelfCheck", code: 2)
        }

        let usage = Scanner.systemUsage(previousCPU: Scanner.cpuTicks()).usage
        guard (0...100).contains(usage.cpuPercent),
              usage.totalMemoryBytes > 0,
              (0...usage.totalMemoryBytes).contains(usage.memoryBytes),
              usage.memoryBytes == usage.activeMemoryBytes + usage.wiredMemoryBytes + usage.compressedMemoryBytes,
              usage.availableMemoryBytes == usage.totalMemoryBytes - usage.memoryBytes else {
            throw NSError(domain: "MaCleanSelfCheck", code: 3)
        }
    }
}
