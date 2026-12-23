import Foundation

/// Central path resolution shared identically by `AI RAM.app`, `ai-ram` CLI, and `ai-ram mcp`.
/// Mirrors the Voxray single-home standard (`~/.ai-ram/`, overridable via `AI_RAM_HOME`).
public struct AIRamPaths: Sendable, Equatable {
    public let home: URL
    public let boardDBOverride: URL?
    public let tacticalDBOverride: URL?

    public init(
        home: URL? = nil,
        boardDBOverride: URL? = nil,
        tasksDBOverride: URL? = nil,
        tacticalDBOverride: URL? = nil
    ) {
        if let home {
            self.home = home.standardizedFileURL
        } else if let envHome = Self.setting("HOME") {
            self.home = URL(fileURLWithPath: (envHome as NSString).expandingTildeInPath, isDirectory: true).standardizedFileURL
        } else {
            self.home = Self.defaultHome
        }
        self.boardDBOverride = (boardDBOverride ?? tasksDBOverride)?.standardizedFileURL
        self.tacticalDBOverride = tacticalDBOverride?.standardizedFileURL
    }

    /// Primary AI RAM database (`~/.ai-ram/board.db`).
    public var boardDB: URL {
        if let boardDBOverride { return boardDBOverride }
        if let raw = Self.boardDBSetting() { return Self.standardize(raw) }
        return home.appending(path: "board.db")
    }

    /// Backwards-compatible property alias pointing to `boardDB`.
    public var tasksDB: URL { boardDB }

    /// Legacy terminal tactical board database (`~/.ai-ram/tactical.db`).
    public var tacticalDB: URL {
        if let tacticalDBOverride { return tacticalDBOverride }
        if let raw = Self.setting("TACTICAL_DB") { return Self.standardize(raw) }
        return home.appending(path: "tactical.db")
    }

    public var configFile: URL { home.appending(path: "config.json") }

    /// `AI_RAM_<name>`. The app was called AI Board before, and a script that still says `AI_BOARD_HOME=/tmp/test`
    /// must never land on the real board, so the old names keep working.
    public static func setting(_ name: String, environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        for key in ["AI_RAM_\(name)", "AI_BOARD_\(name)"] {
            if let raw = environment[key]?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty { return raw }
        }
        return nil
    }

    static func boardDBSetting(environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        ["DB", "FLOW_DB", "TASKS_DB", "PIPE_DB"].lazy.compactMap { setting($0, environment: environment) }.first
    }

    public static var defaultHome: URL { HomeMove().home }

    public static var legacyToolbeltHome: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: ".toolbelt/ai-board", directoryHint: .isDirectory).standardizedFileURL
    }

    public static var legacyXDGHome: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: ".local/state/ai-board", directoryHint: .isDirectory).standardizedFileURL
    }

    public static func standardize(_ rawPath: String) -> URL {
        URL(fileURLWithPath: (rawPath as NSString).expandingTildeInPath).standardizedFileURL
    }

    /// The window opens behind the others and does not take the keyboard.
    public static func opensInBackground(_ arguments: [String] = CommandLine.arguments) -> Bool { arguments.contains("--background") }

    public static func explicitTasksDBFromArguments(_ arguments: [String] = CommandLine.arguments) -> URL? {
        if let idx = arguments.firstIndex(of: "--db"), idx + 1 < arguments.count {
            return standardize(arguments[idx + 1])
        }
        if let idx = arguments.firstIndex(of: "--board-db"), idx + 1 < arguments.count {
            return standardize(arguments[idx + 1])
        }
        return boardDBSetting().map(standardize)
    }

    /// Resolves the canonical bundled `ai-ram` executable path inside `AI RAM.app`.
    public static func bundledCLIExecutable() -> URL? {
        let fm = FileManager.default
        if let bundleExec = Bundle.main.bundleURL
            .appending(path: "Contents/MacOS/ai-ram").standardizedFileURL as URL?,
           Bundle.main.bundleURL.pathExtension == "app",
           fm.isExecutableFile(atPath: bundleExec.path) {
            return bundleExec
        }
        for appDir in ["/Applications/AI RAM.app", "\(NSHomeDirectory())/Applications/AI RAM.app"] {
            let candidate = URL(fileURLWithPath: appDir).appending(path: "Contents/MacOS/ai-ram")
            if fm.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    /// Standard CLI symlink target on PATH (`~/.local/bin/ai-ram`).
    public static var standardCLILinkURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: ".local/bin/ai-ram").standardizedFileURL
    }
}
