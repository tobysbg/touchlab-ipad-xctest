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
                        self.message = "Code vergleichen und nur die passende Anfrage von TouchLab erlauben."
                    }
                }
                try validate(token)
                try await client.verify()
                try validate(token)
                finish("Lokaler Runner hat geantwortet.")
            } catch { failed(error, token) }
        }
    }

    func run() {
        guard phase == .idle, paired else { return }
        completed.removeAll()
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
                try await Task.sleep(for: .milliseconds(500))
                for target in Target.allCases {
                    try validate(token)
                    armed = target
                    try await Task.sleep(for: .milliseconds(200))
                    try validate(token)
                    try await client.press(target) {
                        try self.validate(token)
                        guard self.armed == target, self.phase == .running else {
                            throw CancellationError()
                        }
                        self.sentAt = ProcessInfo.processInfo.systemUptime
                    }
                    try validate(token)
                    // The button callback and the HTTP reply can arrive in either order.
                    for _ in 0..<20 {
                        if completed.last == target { break }
                        try await Task.sleep(for: .milliseconds(50))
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
        case RunnerClient.Failure.pairDenied, RunnerClient.Failure.pairUnavailable(_, _):
            finish("Kopplung nicht bestätigt oder belegt. Benachrichtigung prüfen.")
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
