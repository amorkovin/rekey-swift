import Foundation
import os

/// JSON-file implementation of `SettingsStoring`. Spec 01 §1.
@MainActor
final class SettingsStore: SettingsStoring {
    private static let log = Logger.rekey("settings")

    private let fileURL: URL
    private let electronConfigURL: URL
    private let observers = ObserverList<AppSettings>()
    private(set) var settings: AppSettings = .defaults()

    /// - Parameters:
    ///   - directory: where `settings.json` lives; default `~/Library/Application Support/Rekey`.
    ///   - electronConfigURL: the Electron config to import from (read-only); default the real one.
    init(directory: URL? = nil, electronConfigURL: URL = ElectronConfigImporter.defaultConfigURL) {
        let dir = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Rekey", isDirectory: true)
        self.fileURL = dir.appendingPathComponent("settings.json")
        self.electronConfigURL = electronConfigURL
    }

    @discardableResult
    func load() -> SettingsLoadOutcome {
        if FileManager.default.fileExists(atPath: fileURL.path) {
            do {
                let data = try Data(contentsOf: fileURL)
                var loaded = try JSONDecoder().decode(AppSettings.self, from: data)
                loaded.schemaVersion = max(loaded.schemaVersion, AppSettings.currentSchemaVersion)
                settings = SettingsNormalizer.normalize(loaded)
                return .loaded
            } catch {
                Self.log.error("Settings file unreadable: \(error.localizedDescription, privacy: .public)")
                let backup = moveCorruptFileAside()
                settings = .defaults()
                persistQuietly()
                return .recoveredFromCorruptFile(backupPath: backup)
            }
        }

        if let imported = ElectronConfigImporter.read(from: electronConfigURL) {
            settings = imported
            persistQuietly()
            Self.log.info("Imported settings from the Electron config")
            return .importedFromElectron
        }
        settings = .defaults()
        persistQuietly()
        return .createdDefaults
    }

    func save(_ newSettings: AppSettings) throws {
        let normalized = SettingsNormalizer.normalize(newSettings)
        settings = normalized
        defer { observers.notify(normalized) }
        try write(normalized)
    }

    func update(_ change: (inout AppSettings) -> Void) throws {
        var copy = settings
        change(&copy)
        try save(copy)
    }

    func observe(_ handler: @escaping @MainActor (AppSettings) -> Void) -> ObservationToken {
        observers.add(handler)
    }

    func importFromElectron() throws -> Bool {
        guard let imported = ElectronConfigImporter.read(from: electronConfigURL) else { return false }
        var next = settings
        next.general = imported.general
        next.actions = imported.actions
        next.translator = imported.translator
        try save(next)
        return true
    }

    // MARK: - Files

    private func write(_ value: AppSettings) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(value)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }

    private func persistQuietly() {
        do { try write(settings) } catch {
            Self.log.error("Can't write settings: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func moveCorruptFileAside() -> String {
        let stamp = Int(Date().timeIntervalSince1970)
        let backup = fileURL.deletingLastPathComponent().appendingPathComponent("settings.json.corrupt-\(stamp)")
        do {
            try? FileManager.default.removeItem(at: backup)
            try FileManager.default.moveItem(at: fileURL, to: backup)
        } catch {
            Self.log.error("Can't move the corrupt file aside: \(error.localizedDescription, privacy: .public)")
        }
        return backup.path
    }
}
