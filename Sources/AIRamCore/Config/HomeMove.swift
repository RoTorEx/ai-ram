import Darwin
import Foundation

/// The data folder was `~/.ai-board` while the app was called AI Board. It becomes `~/.ai-ram` in one step, in place.
///
/// Running MCP servers hold the database open and reopen it by its old path, so the files are not copied:
/// the folder and a link swap names in a single system call. Every process stays on the same files, and there is never a second copy.
public struct HomeMove {
    public enum Outcome: String { case moved, alreadyMoved = "already_moved", movedBack = "moved_back", nothingToMove = "nothing_to_move" }
    private enum Entry { case missing, folder, link(String), other }

    static let name = ".ai-ram", oldName = ".ai-board"
    let userHome: URL

    public init(userHome: URL = FileManager.default.homeDirectoryForCurrentUser) { self.userHome = userHome.standardizedFileURL }

    private var new: URL { userHome.appending(path: Self.name, directoryHint: .isDirectory) }
    private var old: URL { userHome.appending(path: Self.oldName, directoryHint: .isDirectory) }

    /// The folder in use. Until the move this is the old one, so that no empty second board appears beside it.
    public var home: URL {
        if case .folder = entry(new) { return new }
        if case .folder = entry(old) { return old }
        return new
    }

    /// A saved path into the old folder, once the folder has moved.
    public func current(_ path: String) -> String {
        guard case .folder = entry(new), path.hasPrefix(old.path + "/") else { return path }
        return new.path + path.dropFirst(old.path.count)
    }

    /// Safe to repeat. The old name stays as a link for programs that started before the move.
    public func move() throws -> Outcome {
        switch (entry(old), entry(new)) {
        case (.folder, .missing): try link(at: new, to: Self.name)
        case (.folder, .link(Self.name)): break // A move that stopped halfway: the link is there, the swap is not.
        case (.missing, .folder), (.link(Self.name), .folder): return .alreadyMoved
        case (.missing, .missing): return .nothingToMove
        default: throw conflict
        }
        do { try swapNames() } catch {
            unlink(new.path)
            throw error
        }
        return .moved
    }

    public func moveBack() throws -> Outcome {
        switch (entry(new), entry(old)) {
        case (.folder, .link(Self.name)): break
        case (.folder, .missing): try link(at: old, to: Self.name)
        case (.link(Self.name), .folder): break
        case (.missing, .folder), (.missing, .missing): return .nothingToMove
        default: throw conflict
        }
        if case .folder = entry(new) { try swapNames() }
        guard unlink(new.path) == 0 else { throw failure("remove the link \(new.path)") }
        return .movedBack
    }

    private var conflict: BoardError {
        BoardError(message: "\(old.path) and \(new.path) both exist, or one of them is not a plain folder. Nothing was changed. Decide which one is the real board first.")
    }

    private func entry(_ url: URL) -> Entry {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return errno == ENOENT ? .missing : .other }
        switch info.st_mode & S_IFMT {
        case S_IFDIR: return .folder
        case S_IFLNK: return .link((try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) ?? "")
        default: return .other
        }
    }

    private func link(at url: URL, to target: String) throws {
        guard symlink(target, url.path) == 0 else { throw failure("create the link \(url.path)") }
    }

    private func swapNames() throws {
        guard renamex_np(old.path, new.path, UInt32(RENAME_SWAP)) == 0 else { throw failure("move \(old.path) to \(new.path)") }
    }

    private func failure(_ what: String) -> BoardError {
        BoardError(message: "Could not \(what): \(String(cString: strerror(errno))).")
    }
}
