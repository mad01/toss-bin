import Foundation

/// The checks behind `toss-bin doctor`. They only read: no directory is
/// created and nothing is moved.
public enum Doctor {

    public enum Outcome: Equatable {
        /// The check passed. The text says what it saw, an absent optional
        /// thing included.
        case ok(String)
        case failed(String)
    }

    public struct Check: Equatable {
        public let name: String
        public let outcome: Outcome

        public var failed: Bool {
            if case .failed = outcome { return true }
            return false
        }

        /// One output line: `ok <name> (<what it saw>)` or `FAIL <name>: <cause>`.
        public var line: String {
            switch outcome {
            case .ok(let seen):
                return "ok \(name) (\(seen))"
            case .failed(let cause):
                return "FAIL \(name): \(cause)"
            }
        }
    }

    /// Every check, for the config file at `configPath` and the trash under
    /// `home` on `date` (YYYY-MM-DD).
    public static func run(configPath: String, home: String, date: String) -> [Check] {
        let config = Result { try ConfigLoader.load(path: configPath) }
        return [
            Check(name: "config", outcome: checkConfig(config, path: configPath)),
            Check(name: "protected-paths", outcome: checkProtectedPaths(config)),
            Check(name: "trash", outcome: checkTrash(home: home, date: date)),
        ]
    }

    private static func checkConfig(_ config: Result<TossConfig?, Error>, path: String) -> Outcome {
        switch config {
        case .failure(let error):
            return .failed("\(path) is ignored, only the built-in list protects: \(error)")
        case .success(nil):
            return .ok("no file at \(path), the built-in list applies")
        case .success(.some):
            return .ok(path)
        }
    }

    /// Asks the deny-list about each config entry, so an entry that can never
    /// match (a relative path, one behind a symlinked folder) is a failure.
    /// One that does not exist now, such as an unmounted volume, is not.
    private static func checkProtectedPaths(_ config: Result<TossConfig?, Error>) -> Outcome {
        guard case .success(let loaded) = config else {
            return .ok("built-in list only, the config did not load")
        }
        let extra = loaded.map(ConfigLoader.extraProtections(from:)) ?? .none
        let entries = extra.exactPaths.union(extra.treePaths).sorted()
        let relative = entries.filter { !$0.hasPrefix("/") }
        guard relative.isEmpty else {
            return .failed("not an absolute path, protects nothing: \(relative.joined(separator: ", "))")
        }
        let unprotected = entries.filter { PathSafety.validate(path: $0, extra: extra) == nil }
        guard unprotected.isEmpty else {
            return .failed(
                "protects nothing, write the path with its symlinks resolved: "
                    + unprotected.joined(separator: ", ")
            )
        }
        let missing = entries.filter { fileType($0) == nil }
        let seen = "built-in list, entries from the config: \(entries.count)"
        return .ok(missing.isEmpty ? seen : seen + "; not there now: " + missing.joined(separator: ", "))
    }

    /// Whether a run can put files in `<home>/.Trash/my-trash/<date>`. What is
    /// missing gets created by the first run that trashes something, so it is
    /// enough that the nearest existing directory takes new entries.
    private static func checkTrash(home: String, date: String) -> Outcome {
        var nearest = home
        var missing = false
        walk: for name in TempOnlyMove.trashComponents(date: date) {
            let next = nearest + "/" + name
            switch fileType(next) {
            case nil:
                missing = true
                break walk
            case FileAttributeType.typeDirectory:
                nearest = next
            case FileAttributeType.typeSymbolicLink:
                return .failed("\(next) is a symlink, which --temp-only refuses; replace it with a real directory")
            default:
                return .failed("\(next) is not a directory")
            }
        }
        guard access(nearest, W_OK | X_OK) == 0 else {
            return .failed("cannot write to \(nearest): \(String(cString: strerror(errno)))")
        }
        let target = ([home] + TempOnlyMove.trashComponents(date: date)).joined(separator: "/")
        return .ok(missing ? "\(target), created on first use" : target)
    }

    /// The type of the entry itself, a final symlink not followed; nil when
    /// nothing is there.
    private static func fileType(_ path: String) -> FileAttributeType? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.type] as? FileAttributeType
    }
}
