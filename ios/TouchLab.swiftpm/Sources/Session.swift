import Foundation
import SwiftUI

enum Target: String, CaseIterable, Identifiable {
    case alpha, beta, gamma
    var id: String { "touchlab." + rawValue }
    var name: String { rawValue.capitalized }
}

@MainActor
final class Session: ObservableObject {
    enum Phase { case idle, pairing, checking, running, stopping }
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var message = "Noch keine Verbindung geprüft."
    @Published private(set) var completed: [Target] = []
    @Published private(set) var fingerprint = ""
    @Published private(set) var history: [String] = []
    @Published private(set) var paired = false
    @Published private(set) var armed: Target?
    @Published private(set) var pairUntil: Date?
    @Published private(set) var firstMS: Int?
    @Published private(set) var elapsedMS: Int?
    @Published private(set) var searchMS: [Target: Int] = [:]
    @Published private(set) var tapMS: [Target: Int] = [:]
    @Published var referencePacing = false
    private var started: TimeInterval = 0
    private let client = RunnerClient()
    private var work: Task<Void, Never>?
    private var generation = UUID()
    private var sentAt: TimeInterval = 0

    init() { paired = client.isPaired }

    private func log(_ text: String) {
        message = text
        history.insert(text, at: 0)
        history = Array(history.prefix(8))
    }

    private func validate(_ token: UUID) throws {
        try Task.checkCancellation()
        guard token == generation else { throw CancellationError() }
    }

    func connect() {
        guard phase == .idle else { return }
        let token = UUID()
        generation = token
        phase = paired ? .checking : .pairing
        message = "Prüfe lokalen Runner …"
        work = Task {
            do {
                if !client.isPaired {
                    try await client.pair { code in
                        self.fingerprint = code
                        self.pairUntil = Date().addingTimeInterval(60)
                        self.message = "Code mit der neuen iCTRL-Anfrage vergleichen."
                    }
                }
                try validate(token)
                fingerprint = ""
                pairUntil = nil
                phase = .checking
                message = "Prüfe die Verbindung …"
                try await client.verify()
                try validate(token)
                finish("Lokaler Runner hat geantwortet.")
            } catch { failed(error, token) }
        }
    }

    func run() {
        guard phase == .idle, paired else { return }
        completed.removeAll()
        firstMS = nil
        elapsedMS = nil
        searchMS.removeAll()
        tapMS.removeAll()
        started = ProcessInfo.processInfo.systemUptime
        let reference = referencePacing
        let token = UUID()
        generation = token
        phase = .checking
        message = "Prüfe die Verbindung …"
        work = Task {
            do {
                try await client.verify()
                try validate(token)
                phase = .running
                message = "Test läuft. Bitte die drei Felder nicht berühren."
                if reference { try await Task.sleep(for: .milliseconds(500)) }
                for target in Target.allCases {
                    try validate(token)
                    armed = target
                    // Let SwiftUI publish enabled state before the authenticated lookup.
                    try await Task.sleep(for: .milliseconds(reference ? 200 : 50))
                    try validate(token)
                    let lookup = ProcessInfo.processInfo.systemUptime
                    try await client.press(target) {
                        try self.validate(token)
                        guard self.armed == target, self.phase == .running else {
                            throw CancellationError()
                        }
                        self.sentAt = ProcessInfo.processInfo.systemUptime
                        self.searchMS[target] = Int(((self.sentAt - lookup) * 1000).rounded())
                    }
                    try validate(token)
                    // The button callback and the HTTP reply can arrive in either order.
                    for _ in 0..<100 {
                        if completed.last == target { break }
                        try await Task.sleep(for: .milliseconds(10))
                    }
                    try validate(token)
                    guard completed.last == target else { throw RunnerClient.Failure.server("Callback") }
                }
                finish("3 von 3 Tastendrücken lokal registriert.")
            } catch { failed(error, token) }
        }
    }

    func hit(_ target: Target) {
        guard phase == .running, target == armed, sentAt > 0 else { return }
        let duration = (ProcessInfo.processInfo.systemUptime - sentAt) * 1000
        let total = Int(((ProcessInfo.processInfo.systemUptime - started) * 1000).rounded())
        if completed.isEmpty { firstMS = total }
        if target == .gamma { elapsedMS = total }
        tapMS[target] = Int(duration.rounded())
        completed.append(target)
        armed = nil
        sentAt = 0
        log("\(target.name) · \(Int(duration.rounded())) ms bis zum Tastendruck")
    }

    private func failed(_ error: Error, _ token: UUID) {
        guard generation == token else { return }
        switch error {
        case RunnerClient.Failure.keyRejected, RunnerClient.Failure.notPaired:
            finish("Schlüssel ungültig. Bitte neu koppeln.")
        case RunnerClient.Failure.pairDenied:
            finish("Kopplung nicht bestätigt. Nach 15 Sekunden erneut versuchen. Bei Fokus die Mitteilungszentrale öffnen.")
        case RunnerClient.Failure.pairUnavailable(let wait, let busy):
            finish(busy ? "Eine Anfrage ist noch offen. Nach \(wait) s erneut koppeln." : "Bitte vor der nächsten Kopplung \(wait) s warten.")
        case RunnerClient.Failure.server("Callback"):
            finish("Test abgebrochen. Keine Rückmeldung der Taste. Kein automatischer zweiter Tipp.")
        case RunnerClient.Failure.server("Profile"):
            finish("Falscher Runner. Nur die geprüfte TouchLab-Version verwenden.")
        case is URLError, RunnerClient.Failure.notRunning:
            finish("Runner nicht erreichbar. Entwicklerabbild und Runner prüfen.")
        default:
            finish("Test abgebrochen. Profil, Kopplung und sichtbare Felder prüfen.")
        }
    }

    private func finish(_ summary: String) {
        phase = .idle
        armed = nil
        sentAt = 0
        fingerprint = ""
        pairUntil = nil
        paired = client.isPaired
        work = nil
        log(summary)
    }

    func stop() {
        guard phase != .stopping else { return }
        generation = UUID()
        work?.cancel()
        armed = nil
        sentAt = 0
        fingerprint = ""
        pairUntil = nil
        phase = .stopping
        message = "Lokal gestoppt. Beende Runner …"
        guard client.isPaired else {
            finish("Lokal gestoppt. Offene Kopplungsanfrage ablehnen.")
            return
        }
        work = Task {
            do {
                try await client.shutdown()
                finish("Stopp bestätigt. Kopplung entfernt.")
            } catch {
                finish("Lokal gestoppt. Runner über die Benachrichtigung beenden.")
            }
        }
    }

    func forget() {
        guard phase == .idle else { return }
        client.forget()
        paired = false
        log("Schlüssel lokal entfernt. Runner separat beenden.")
    }
}
