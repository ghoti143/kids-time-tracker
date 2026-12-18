import Foundation
import CryptoKit
import Combine

// MARK: - Persisted models

struct Kid: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var dailyMinutes: Int
}

/// Admin configuration. Deleting this file resets everything (including the PIN).
struct AppConfig: Codable {
    var kids: [Kid] = []
    var pinSalt: String = ""
    var pinHash: String = ""   // empty => no PIN set yet (first run / reset)
}

/// Per-day usage. Discarded automatically when the date changes.
struct DailyUsage: Codable {
    var day: String = Store.todayKey()
    var usedSeconds: [UUID: Double] = [:]
    var bonusSeconds: [UUID: Double] = [:]
}

// MARK: - Store

/// Single source of truth. All mutations happen on the main thread.
final class Store: ObservableObject {
    static let shared = Store()

    static let directory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("KidsTimeTracker", isDirectory: true)
    }()
    static var configURL: URL { directory.appendingPathComponent("config.json") }
    static var usageURL: URL { directory.appendingPathComponent("usage.json") }

    @Published private(set) var config: AppConfig
    @Published private(set) var usage: DailyUsage

    private init() {
        try? FileManager.default.createDirectory(at: Store.directory, withIntermediateDirectories: true)
        config = Store.load(AppConfig.self, from: Store.configURL) ?? AppConfig()
        usage = Store.load(DailyUsage.self, from: Store.usageURL) ?? DailyUsage()
        rollOverIfNewDay()
    }

    // MARK: PIN

    var hasPIN: Bool { !config.pinHash.isEmpty }

    func setPIN(_ pin: String) {
        let salt = UUID().uuidString
        config.pinSalt = salt
        config.pinHash = Store.hash(pin, salt: salt)
        saveConfig()
    }

    func verifyPIN(_ pin: String) -> Bool {
        hasPIN && Store.hash(pin, salt: config.pinSalt) == config.pinHash
    }

    private static func hash(_ pin: String, salt: String) -> String {
        let digest = SHA256.hash(data: Data((salt + pin).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Kids

    var kids: [Kid] { config.kids }

    func kid(_ id: UUID) -> Kid? { config.kids.first { $0.id == id } }

    func addKid(name: String, dailyMinutes: Int) {
        config.kids.append(Kid(name: name, dailyMinutes: max(0, dailyMinutes)))
        saveConfig()
    }

    func updateKid(_ kid: Kid) {
        guard let i = config.kids.firstIndex(where: { $0.id == kid.id }) else { return }
        var k = kid
        k.dailyMinutes = max(0, k.dailyMinutes)
        config.kids[i] = k
        saveConfig()
    }

    func removeKid(_ id: UUID) {
        config.kids.removeAll { $0.id == id }
        usage.usedSeconds[id] = nil
        usage.bonusSeconds[id] = nil
        saveConfig()
        saveUsage()
    }

    // MARK: Time accounting

    /// Today's allowance in seconds, including any bonus the adult granted today.
    func allowanceSeconds(for id: UUID) -> Double {
        rollOverIfNewDay()
        let base = Double((kid(id)?.dailyMinutes ?? 0) * 60)
        return base + (usage.bonusSeconds[id] ?? 0)
    }

    func usedSeconds(for id: UUID) -> Double {
        rollOverIfNewDay()
        return usage.usedSeconds[id] ?? 0
    }

    func remainingSeconds(for id: UUID) -> Double {
        max(0, allowanceSeconds(for: id) - usedSeconds(for: id))
    }

    /// Called by the timer loop. Does not write to disk; call `saveUsage()` periodically.
    func addUsage(_ seconds: Double, for id: UUID) {
        rollOverIfNewDay()
        usage.usedSeconds[id, default: 0] += seconds
    }

    /// Adult override: grant extra minutes for today.
    func grantBonus(minutes: Int, for id: UUID) {
        rollOverIfNewDay()
        usage.bonusSeconds[id, default: 0] += Double(minutes * 60)
        saveUsage()
    }

    /// Adult override: clear today's usage and bonus for a kid.
    func resetToday(for id: UUID) {
        rollOverIfNewDay()
        usage.usedSeconds[id] = 0
        usage.bonusSeconds[id] = 0
        saveUsage()
    }

    // MARK: Persistence

    static func todayKey(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    private func rollOverIfNewDay() {
        let today = Store.todayKey()
        if usage.day != today {
            usage = DailyUsage(day: today)
            saveUsage()
        }
    }

    func saveConfig() { Store.write(config, to: Store.configURL) }
    func saveUsage() { Store.write(usage, to: Store.usageURL) }

    private static func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private static func write<T: Encodable>(_ value: T, to url: URL) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

// MARK: - Controller interface used by the views

/// Implemented by AppController. Views call these; they never manage windows themselves.
protocol AppActions: AnyObject {
    /// A kid picked their name on the picker screen. Starts their session (or shows the
    /// expired screen if they have no time left).
    func startSession(kidID: UUID)
    /// The kid is done; stop the timer and go back to the picker.
    func endSession()
    /// Show a small PIN prompt window (used by the floating timer's gear button);
    /// on correct PIN the controller opens the admin window.
    func showAdminLogin()
    /// Open the admin window. Callers must already have verified the PIN.
    func openAdmin()
    /// Close the admin window.
    func closeAdmin()
    /// From the expired screen after PIN entry: add minutes to the active kid and resume.
    func grantAndResume(minutes: Int)
    /// Admin chose "Quit app" (exits cleanly; not relaunched until next login).
    func quitApp()
}

/// Observable UI state owned by AppController, shared with views.
final class SessionState: ObservableObject {
    @Published var activeKidID: UUID? = nil
    @Published var remainingSeconds: Double = 0
}
