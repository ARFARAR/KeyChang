import Foundation
import os
import Security

/// Puts a release in the place of the installed app (D17): downloads its image, copies the app out of it,
/// checks the copy and swaps the two. Any refusal comes before the swap and leaves the installed app as it was.
public struct UpdateInstaller: Sendable {
    private static let hdiutil = URL(fileURLWithPath: "/usr/bin/hdiutil")
    private static let appExtension = "app"
    /// Where a bundle keeps its facts, and the two that are read there.
    private static let infoFile = "Contents/Info.plist"
    private static let versionKey = "CFBundleShortVersionString"
    private static let minimumSystemKey = "LSMinimumSystemVersion"
    /// The whole bundle, with every architecture and what is nested in it, by the strictest rules.
    private static let wholeBundle = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
    /// The app's log, under its bundle id that `make log` filters on.
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName, category: "update")

    private let target: URL
    private let requirement: String
    private let current: AppVersion

    /// `target` is the installed app, `requirement` what a new one has to meet (`OwnSignature`).
    public init(target: URL, requirement: String, current: AppVersion) {
        self.target = target
        self.requirement = requirement
        self.current = current
    }

    public func install(_ release: Release) async throws -> UpdateSwap {
        let files = FileManager.default
        guard files.isWritableFile(atPath: target.deletingLastPathComponent().path) else { throw UpdateError.folderNotWritable }

        let scratch = files.temporaryDirectory.appendingPathComponent("KeyChangUpdate-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: scratch, withIntermediateDirectories: false)
        defer { Self.remove(scratch) }
        let image = scratch.appendingPathComponent("image.dmg")
        try await ReleaseFeed.download(release.image, to: image)

        // On the target's own volume, as the swap demands.
        let replacement = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true)
        defer { Self.remove(replacement) }
        let copy = replacement.appendingPathComponent(target.lastPathComponent, isDirectory: true)
        try await copyApp(from: image, mountedAt: scratch.appendingPathComponent("image", isDirectory: true), to: copy)

        // The copy, not the app on the image: what is checked is what gets installed.
        try checkSignature(of: copy)
        try checkVersions(of: copy)
        return try swap(with: copy)
    }

    /// The image is mounted out of the Finder's sight and detached whatever happens.
    private func copyApp(from image: URL, mountedAt mount: URL, to copy: URL) async throws {
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: false)
        let attached = try await Self.runHdiutil(["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path, image.path])
        guard attached == EXIT_SUCCESS else { throw UpdateError.imageNotMounted(attached) }
        let copied = Result { try FileManager.default.copyItem(at: Self.onlyApp(in: mount), to: copy) }
        try await Self.detach(mount)
        try copied.get()
    }

    /// The image's top may hold more, a link to Applications and a text (D8), but one app, and no link in its place.
    private static func onlyApp(in folder: URL) throws -> URL {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        let apps = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))
            .filter { $0.pathExtension == appExtension }
        guard apps.count == 1, let app = apps.first else { throw UpdateError.notOneApp }
        let values = try app.resourceValues(forKeys: keys)
        guard values.isDirectory == true, values.isSymbolicLink == false else { throw UpdateError.notOneApp }
        return app
    }

    /// Something may still read the fresh volume, Spotlight for one: the second try does not wait for it.
    private static func detach(_ mount: URL) async throws {
        guard try await runHdiutil(["detach", mount.path]) != EXIT_SUCCESS else { return }
        let forced = try await runHdiutil(["detach", "-force", mount.path])
        guard forced == EXIT_SUCCESS else { throw UpdateError.imageNotDetached(forced) }
    }

    /// The exit code of `hdiutil`; no thread waits for it.
    private static func runHdiutil(_ arguments: [String]) async throws -> Int32 {
        let process = Process()
        process.executableURL = hdiutil
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        return try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    private func checkSignature(of app: URL) throws {
        var rule: SecRequirement?
        let compiled = SecRequirementCreateWithString(requirement as CFString, [], &rule)
        // Without the rule the check below would accept any whole app.
        guard compiled == errSecSuccess, let rule else { throw UpdateError.noOwnRequirement(compiled) }
        var code: SecStaticCode?
        let found = SecStaticCodeCreateWithPath(app as CFURL, [], &code)
        guard found == errSecSuccess, let code else { throw UpdateError.notOurs(found) }
        let valid = SecStaticCodeCheckValidityWithErrors(code, Self.wholeBundle, rule, nil)
        guard valid == errSecSuccess else { throw UpdateError.notOurs(valid) }
    }

    /// Read from the signed app, whatever the release calls itself.
    private func checkVersions(of app: URL) throws {
        let data = try Data(contentsOf: app.appendingPathComponent(Self.infoFile))
        let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        guard let version = (info?[Self.versionKey] as? String).flatMap(AppVersion.init) else { throw UpdateError.noVersionInApp }
        guard version > current else { throw UpdateError.notNewer }
        guard let minimum = (info?[Self.minimumSystemKey] as? String).flatMap(AppVersion.init) else { throw UpdateError.noMinimumSystemInApp }
        let system = ProcessInfo.processInfo.operatingSystemVersion
        guard let running = AppVersion("\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)"), minimum <= running else {
            throw UpdateError.needsNewerSystem
        }
    }

    private func swap(with copy: URL) throws -> UpdateSwap {
        let files = FileManager.default
        let swap = UpdateSwap(target: target)
        // An update that was interrupted left it.
        if files.fileExists(atPath: swap.backup.path) { try swap.discardOld() }
        do {
            _ = try files.replaceItemAt(target, withItemAt: copy, backupItemName: swap.backupName, options: .withoutDeletingBackupItem)
        } catch {
            // Stopped halfway, the installed app may be there under the backup's name only.
            if !files.fileExists(atPath: target.path), files.fileExists(atPath: swap.backup.path) {
                try files.moveItem(at: swap.backup, to: target)
            }
            throw error
        }
        return swap
    }

    /// A folder that stays behind does not change what became of the update: the log says so.
    private static func remove(_ folder: URL) {
        do {
            try FileManager.default.removeItem(at: folder)
        } catch {
            log.error("a temporary folder of the update was not removed: \(String(describing: error), privacy: .public)")
        }
    }
}
