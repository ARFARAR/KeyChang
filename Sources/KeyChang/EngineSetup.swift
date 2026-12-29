import Foundation
import KeyChangCore
import KeyChangMac
import os

/// Builds the tap's word engine at every tap start (P8): the enabled layouts (D2), the frequency
/// lists the bundle carries (D11), the glossary from its three sources (D4) and the system spell
/// checker.
@MainActor
enum EngineSetup {
    /// `make app` copies `Data/frequency/<language>_50k.txt` into Resources under its own name; the
    /// Makefile's FREQUENCY_LIST_SUFFIX holds the same suffix.
    nonisolated static let listSuffix = "_50k.txt"
    /// `make app` copies `Data/glossary.txt` into Resources under this name.
    static let shippedGlossaryName = "glossary.txt"
    /// D4: the owner's file, in `~/Library/Application Support/<CFBundleName>/`.
    static let ownerGlossaryName = "glossary.txt"
    /// The self-test's own glossary lives in a fresh temporary folder named with this prefix.
    static let selfTestFolderPrefix = "KeyChang-selftest-"
    /// What a new owner's file says about itself; Glossary(text:) skips these comment lines.
    static let ownerGlossaryHeader = """
        # KeyChang: your glossary (architecture D4).
        # One term per line. A word typed as one of these is never corrected; lines starting with "#" are skipped.
        # Undoing a correction with the double right Option key adds the word here.
        # Words you convert with that key are counted in a last section KeyChang keeps; at \(LearnedConversions.solidifyCount) the conversion is a rule.

        """
    /// A login shell slower than this blocks the launch too long; the process PATH is used then.
    static let loginShellTimeout = DispatchTimeInterval.seconds(5)
    /// The environment variable the process PATH comes from.
    private static let pathVariable = "PATH"
    /// D4: a rare typed pair converts into a two-letter term («ды» → ls); the launch log counts the
    /// PATH's commands of this length, never naming one (I1).
    private static let twoLetterCommandLength = 2

    /// The owner's glossary file (D4).
    static func ownerGlossaryFile() throws -> GlossaryFile {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: false
        )
        guard let name = Bundle.main.object(forInfoDictionaryKey: kCFBundleNameKey as String) as? String else {
            throw LaunchError.missingInfo(kCFBundleNameKey as String)
        }
        return GlossaryFile(url: support.appendingPathComponent(name, isDirectory: true).appendingPathComponent(ownerGlossaryName))
    }

    /// A glossary file of the self-test's own, so it never writes the owner's.
    static func selfTestGlossaryFile() -> GlossaryFile {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent(selfTestFolderPrefix + UUID().uuidString, isDirectory: true)
        return GlossaryFile(url: folder.appendingPathComponent(ownerGlossaryName))
    }

    /// The engine from the bundle's resources and the owner's login-shell PATH.
    static func engine(glossaryFile: GlossaryFile, log: Logger) throws -> WordEngine {
        guard let resources = Bundle.main.resourceURL else { throw LaunchError.noResources }
        return try engine(resources: resources, glossaryFile: glossaryFile, log: log) { pathCommands(log: log) }
    }

    /// The engine, given the terms of the shipped list in `resources` and `pathCommands` apart from
    /// the owner's (D4): those stay while the app runs, his are replaced by every reload of his file.
    /// His file does not stop the build (`ownerGlossary`).
    static func engine(
        resources: URL,
        glossaryFile: GlossaryFile,
        log: Logger,
        pathCommands: () -> Glossary
    ) throws -> WordEngine {
        let started = ContinuousClock.now
        let layouts = try SystemLayouts.enabled()
        let lists = try frequencyLists(in: resources)
        let shipped = Glossary(text: try String(
            contentsOf: resources.appendingPathComponent(shippedGlossaryName),
            encoding: .utf8
        ))
        let owner = ownerGlossary(of: glossaryFile, log: log)
        let engine = Self.engine(layouts: layouts, lists: lists, shipped: shipped, pathCommands: pathCommands(), owner: owner,
                                 learned: ownerConversions(of: glossaryFile, log: log))
        let elapsed = (ContinuousClock.now - started) / .milliseconds(1)
        log.notice("""
            engine built layouts=\(layouts.count) lists=\(lists.count) \
            languages=\(engine.languages.map(\.code).joined(separator: ","), privacy: .public) ms=\(Int(elapsed))
            """)
        return engine
    }

    /// D4: the shipped and PATH terms reach the engine as one glossary and the owner's apart from
    /// them, so his always protect; his manual conversions (P15) come from the same file.
    static func engine(
        layouts: [any LayoutTable],
        lists: [Language: String],
        shipped: Glossary,
        pathCommands: Glossary,
        owner: Glossary,
        learned: LearnedConversions = LearnedConversions(text: "")
    ) -> WordEngine {
        WordEngine(layouts: layouts, lists: lists, spelling: SpellCheckerWords(),
                   glossary: shipped.merged(with: pathCommands), ownerGlossary: owner, learned: learned)
    }

    /// The owner's terms at a tap start (D4), his file created with its header when missing. A file that
    /// cannot be read or is no UTF-8 gives no terms and is logged, as a failed reload is.
    static func ownerGlossary(of glossaryFile: GlossaryFile, log: Logger) -> Glossary {
        do {
            return try glossaryFile.load(creatingWith: ownerGlossaryHeader)
        } catch {
            log.error("the owner's glossary was not read; no terms of his: \(String(describing: error), privacy: .public)")
            return Glossary(text: "")
        }
    }

    /// The owner's manual conversions at a tap start (D4, P15), from the file `ownerGlossary` read;
    /// a file that cannot be read gives none and is logged.
    static func ownerConversions(of glossaryFile: GlossaryFile, log: Logger) -> LearnedConversions {
        do {
            return try glossaryFile.loadConversions()
        } catch {
            log.error("the owner's conversions were not read; none of his: \(String(describing: error), privacy: .public)")
            return LearnedConversions(text: "")
        }
    }

    /// Every `<language>_50k.txt` in `folder`, by language; throws when there is none.
    static func frequencyLists(in folder: URL) throws -> [Language: String] {
        var lists: [Language: String] = [:]
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            let name = file.lastPathComponent
            guard name.hasSuffix(listSuffix) else { continue }
            lists[Language(String(name.dropLast(listSuffix.count)))] = try String(contentsOf: file, encoding: .utf8)
        }
        guard !lists.isEmpty else { throw LaunchError.noFrequencyLists(folder.path) }
        return lists
    }

    /// The command names of the owner's PATH (D4): the login shell's, else this process's.
    private static func pathCommands(log: Logger) -> Glossary {
        let path: String
        do {
            guard let shell = LoginShellPath.ownersShell() else { throw LaunchError.noLoginShell }
            path = try LoginShellPath.read(shell: shell, timeout: loginShellTimeout)
        } catch {
            log.error("login shell PATH not read (\(String(describing: error), privacy: .public)); using the process PATH")
            path = ProcessInfo.processInfo.environment[pathVariable] ?? ""
        }
        let directories = LoginShellPath.directories(of: path)
        let commands = Glossary.commands(inDirectories: directories)
        log.notice("\(pathLine(directories: directories.count, commands: commands), privacy: .public)")
        return commands.glossary
    }

    /// The PATH's launch line (D4): counts only, never a command's name (I1).
    static func pathLine(directories: Int, commands: (glossary: Glossary, skipped: Int)) -> String {
        """
        PATH directories=\(directories) skipped=\(commands.skipped) \
        twoLetterCommands=\(commands.glossary.termCount(ofLength: twoLetterCommandLength))
        """
    }
}

enum LaunchError: Error, CustomStringConvertible {
    case noResources
    case noFrequencyLists(String)
    case missingInfo(String)
    case noLoginShell

    var description: String {
        switch self {
        case .noResources:
            "the bundle has no Resources folder (`make app` builds it)"
        case let .noFrequencyLists(folder):
            "no frequency list (*\(EngineSetup.listSuffix)) in \(folder) (`make app` copies them)"
        case let .missingInfo(key):
            "Info.plist has no \(key)"
        case .noLoginShell:
            "neither $SHELL nor the user database names a login shell"
        }
    }
}
