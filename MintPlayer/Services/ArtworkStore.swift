import Foundation
import AppKit
import CryptoKit
import ImageIO
import Observation
import UniformTypeIdentifiers

// Every image decoder, encoder, and backdrop renderer shares this actor for serialized execution.
actor ArtworkStorageActor {
    private let rootURL: URL?
    private var libraryPaths = Set<String>()
    private var currentArtworkPath: String?
    private var activeWork = Set<UUID>()
    private var cleanupAllowed = false
    private var cleanupQueued = false
    private var needsCleanup = true

    init(rootURL: URL?) {
        self.rootURL = rootURL
    }

    func performImageWork<T: Sendable>(_ work: @Sendable () -> T) -> T {
        autoreleasepool(invoking: work)
    }

    func beginLibraryWork() -> UUID {
        let id = UUID()
        activeWork.insert(id)
        return id
    }

    func endLibraryWork(_ id: UUID) {
        activeWork.remove(id)
        needsCleanup = true
    }

    func updateLibraryReferences(_ paths: Set<String>, allowCleanup: Bool) {
        let normalizedPaths = Set(paths.map { URL(fileURLWithPath: $0).standardizedFileURL.path })
        if libraryPaths != normalizedPaths || cleanupAllowed != allowCleanup {
            needsCleanup = true
        }
        libraryPaths = normalizedPaths
        cleanupAllowed = allowCleanup
    }

    func setCurrentArtworkPath(_ path: String?) {
        let normalizedPath = path.map { URL(fileURLWithPath: $0).standardizedFileURL.path }
        guard currentArtworkPath != normalizedPath else { return }
        currentArtworkPath = normalizedPath
        needsCleanup = true
        scheduleCleanup()
    }

    func cacheEmbeddedArtwork(_ data: Data) throws -> String {
        try autoreleasepool { try writeArtwork(data) }
    }

    func migrateLegacyArtwork(at path: String) -> String? {
        autoreleasepool {
            guard let rootURL, isDirectory(rootURL),
                  isLegacyArtworkPath(path), isRegularFile(URL(fileURLWithPath: path)) else { return nil }
            do {
                let data = try Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe)
                return try writeArtwork(data)
            } catch {
                print("Error migrating artwork: \(error)")
                return nil
            }
        }
    }

    func scheduleCleanup() {
        guard cleanupAllowed, activeWork.isEmpty, needsCleanup, !cleanupQueued else { return }
        cleanupQueued = true
        Task(priority: .background) { [weak self] in
            await self?.runScheduledCleanup()
        }
    }

    func collectUnusedArtwork() {
        removeUnusedArtwork()
    }

    private func runScheduledCleanup() {
        cleanupQueued = false
        removeUnusedArtwork()
    }

    private func isLegacyArtworkPath(_ path: String) -> Bool {
        guard let rootURL else { return false }
        let url = URL(fileURLWithPath: path).standardizedFileURL
        return url.deletingLastPathComponent() == rootURL.standardizedFileURL && isLegacyFileName(url.lastPathComponent)
    }

    private func writeArtwork(_ data: Data) throws -> String {
        guard let rootURL else { throw CocoaError(.fileWriteUnknown) }
        let directory = rootURL.appendingPathComponent("v2", isDirectory: true)
        try createDirectory(rootURL)
        try createDirectory(directory)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        for fileExtension in ["jpg", "png"] {
            let candidate = directory.appendingPathComponent(digest).appendingPathExtension(fileExtension)
            if isRegularFile(candidate), isValidArtwork(candidate) { return candidate.path }
        }

        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
              let height = properties[kCGImagePropertyPixelHeight] as? NSNumber,
              width.intValue > 0, height.intValue > 0 else { throw CocoaError(.fileReadCorruptFile) }
        let size = min(1024, max(width.intValue, height.intValue))
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: size
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let hasAlpha = [CGImageAlphaInfo.first, .last, .premultipliedFirst, .premultipliedLast, .alphaOnly].contains(image.alphaInfo)
        let type = hasAlpha ? UTType.png : UTType.jpeg
        let fileURL = directory.appendingPathComponent(digest).appendingPathExtension(hasAlpha ? "png" : "jpg")
        let encodedData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(encodedData as CFMutableData, type.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        // Atomic replacement also avoids modifying a file linked elsewhere by the user.
        try (encodedData as Data).write(to: fileURL, options: .atomic)
        guard isValidArtwork(fileURL) else { throw CocoaError(.fileReadCorruptFile) }
        return fileURL.path
    }

    private func isValidArtwork(_ url: URL) -> Bool {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
              let height = properties[kCGImagePropertyPixelHeight] as? NSNumber,
              (1...1024).contains(width.intValue), (1...1024).contains(height.intValue) else { return false }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 64
        ] as CFDictionary) != nil
    }

    private func createDirectory(_ url: URL) throws {
        if FileManager.default.fileExists(atPath: url.path) {
            guard isDirectory(url) else { throw CocoaError(.fileWriteNoPermission) }
        } else {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        }
    }

    private func isDirectory(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeDirectory
    }

    private func isRegularFile(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeRegular
    }

    private func isLegacyFileName(_ name: String) -> Bool {
        let url = URL(fileURLWithPath: name)
        let stem = url.deletingPathExtension().lastPathComponent
        return url.pathExtension == "jpg" && !stem.isEmpty && stem.utf8.allSatisfy { (48...57).contains($0) }
    }

    private func isCacheFileName(_ name: String) -> Bool {
        let url = URL(fileURLWithPath: name)
        let stem = url.deletingPathExtension().lastPathComponent
        return ["jpg", "png"].contains(url.pathExtension) && stem.count == 64 && stem.utf8.allSatisfy {
            (48...57).contains($0) || (97...102).contains($0)
        }
    }

    private func removeUnusedArtwork() {
        guard cleanupAllowed, activeWork.isEmpty, needsCleanup else { return }
        needsCleanup = false
        guard let rootURL, isDirectory(rootURL) else { return }
        let cacheURL = rootURL.appendingPathComponent("v2", isDirectory: true)
        let legacyFiles = (try? FileManager.default.contentsOfDirectory(at: rootURL, includingPropertiesForKeys: nil)) ?? []
        let cacheFiles = isDirectory(cacheURL)
            ? (try? FileManager.default.contentsOfDirectory(at: cacheURL, includingPropertiesForKeys: nil)) ?? [] : []
        let candidates = legacyFiles.filter { isLegacyFileName($0.lastPathComponent) }
            + cacheFiles.filter { isCacheFileName($0.lastPathComponent) }
        for url in candidates {
            let path = url.standardizedFileURL.path
            guard cleanupAllowed, activeWork.isEmpty, !libraryPaths.contains(path), currentArtworkPath != path,
                  isDirectory(rootURL), isDirectory(url.deletingLastPathComponent()), isRegularFile(url) else {
                continue
            }
            do { try FileManager.default.removeItem(at: url) }
            catch { print("Error removing unused artwork: \(error)") }
        }
    }
}

@MainActor
@Observable
final class ArtworkStore {
    static let shared = ArtworkStore()

    private(set) var contentRevision = 0

    @ObservationIgnored private let rootURL: URL?
    @ObservationIgnored private let storage: ArtworkStorageActor

    private init() {
        let resolvedRoot = try? AppConfiguration.applicationSupportDirectory()
            .appendingPathComponent("Artwork", isDirectory: true)
        rootURL = resolvedRoot
        storage = ArtworkStorageActor(rootURL: resolvedRoot)
    }

    func performImageWork<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await storage.performImageWork(work)
    }

    func beginLibraryWork() async -> UUID {
        await storage.beginLibraryWork()
    }

    func endLibraryWork(_ id: UUID) async {
        await storage.endLibraryWork(id)
    }

    func updateLibraryReferences(_ paths: Set<String>, allowCleanup: Bool) {
        Task {
            await storage.updateLibraryReferences(paths, allowCleanup: allowCleanup)
        }
    }

    func setCurrentArtworkPath(_ path: String?) {
        Task {
            await storage.setCurrentArtworkPath(path)
        }
    }

    func refreshImages() {
        contentRevision += 1
    }

    func cacheEmbeddedArtwork(_ data: Data) async throws -> String {
        try await storage.cacheEmbeddedArtwork(data)
    }

    func migrateLegacyArtwork(at path: String) async -> String? {
        await storage.migrateLegacyArtwork(at: path)
    }

    func isLegacyArtworkPath(_ path: String) -> Bool {
        guard let rootURL else { return false }
        let url = URL(fileURLWithPath: path).standardizedFileURL
        guard url.deletingLastPathComponent() == rootURL.standardizedFileURL else { return false }
        let stem = url.deletingPathExtension().lastPathComponent
        return url.pathExtension == "jpg" && !stem.isEmpty && stem.utf8.allSatisfy { (48...57).contains($0) }
    }

    func scheduleCleanup() {
        Task {
            await storage.scheduleCleanup()
        }
    }

    func collectUnusedArtwork() async {
        await storage.collectUnusedArtwork()
    }
}
