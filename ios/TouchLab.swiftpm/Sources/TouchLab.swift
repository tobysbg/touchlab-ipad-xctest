import SwiftUI

@main
struct TouchLab: App {
    @StateObject private var session = Session()
    @Environment(\.scenePhase) private var scene

    var body: some Scene {
        WindowGroup {
            TestView(session: session)
                .onChange(of: scene) { _, next in
                    if next == .background && session.phase != .idle ||
                       next == .inactive && [.checking, .running].contains(session.phase) {
                        session.stop()
                    }
                }
        }
    }
}

struct TestView: View {
    @ObservedObject var session: Session
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var missingRunner = false
    @State private var confirmForget = false
    private var idle: Bool { session.phase == .idle }
    private var running: Bool { session.phase == .running }
    private var accent: Color { Color(red: 0.06, green: 0.49, blue: 0.46) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Label("LOKALER TEST", systemImage: "ipad")
                            .font(.caption.bold()).tracking(1.2)
                        Spacer()
                        Label(session.paired ? "Gekoppelt" : "Ohne Kopplung",
                              systemImage: session.paired ? "link" : "link.badge.plus")
                            .font(.subheadline)
                    }.foregroundStyle(.secondary)
                    Text("Drei Berührungen").font(.largeTitle.bold())
                    Text("Nur die drei Testfelder sind freigegeben. Keine KI, keine Bildschirm- oder Audioübertragung.")
                        .foregroundStyle(.secondary)
                    HStack(spacing: 12) {
                        ForEach(Target.allCases) { item in tile(item) }
                    }
                    ProgressView(value: Double(session.completed.count), total: 3)
                        .accessibilityLabel("Empfangene Berührungen")
                    HStack {
                        if !idle && !running && session.fingerprint.isEmpty { ProgressView() }
                        Text(session.message).font(.headline).fixedSize(horizontal: false, vertical: true)
                    }.frame(minHeight: 44, alignment: .leading)
                    if !session.fingerprint.isEmpty { approval }
                    if idle { controls }
                    if session.firstMS != nil {
                        HStack(spacing: 14) {
                            metric("Erster Treffer", session.firstMS)
                            metric("Bis zum dritten Treffer", session.elapsedMS)
                        }
                    }
                    if idle && session.paired {
                        Toggle("Vergleich mit ursprünglichen Wartezeiten", isOn: $session.referencePacing)
                            .font(.subheadline)
                    }
                    Divider()
                    Text("Diese Sitzung").font(.title3.bold())
                    if session.history.isEmpty {
                        Text("Öffne zuerst den Runner und kehre hierher zurück. Nach dem Koppeln kannst du den Test starten.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(Array(session.history.enumerated()), id: \.offset) { _, entry in
                        Text(entry).font(.callout.monospacedDigit())
                    }
                    if idle && session.paired {
                        Button("Kopplung lokal entfernen", role: .destructive) { confirmForget = true }
                            .confirmationDialog("Lokalen Schlüssel entfernen?", isPresented: $confirmForget) {
                                Button("Entfernen", role: .destructive) { session.forget() }
                                Button("Abbrechen", role: .cancel) {}
                            } message: { Text("Danach musst du erneut koppeln. Stopp beendet auch den Runner.") }
                    }
                }.frame(maxWidth: 680, alignment: .leading).padding(24).frame(maxWidth: .infinity)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("TouchLab")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 14) {
                    Button { session.run() } label: {
                        Label("Test starten", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }.disabled(!idle || !session.paired)
                    Button(role: .destructive) { session.stop() } label: {
                        Label("Stopp", systemImage: "stop.fill").frame(maxWidth: .infinity)
                    }.tint(.red).keyboardShortcut(.cancelAction)
                }.buttonStyle(.borderedProminent).controlSize(.large).frame(maxWidth: 680)
                    .padding().frame(maxWidth: .infinity).background(.bar)
            }
            .alert("Runner fehlt", isPresented: $missingRunner) {
                Button("OK", role: .cancel) {}
            } message: { Text("Die Testversion des iCTRL-Runners ist nicht erreichbar.") }
        }.tint(accent)
    }

    private var controls: some View {
        HStack {
            Button(session.paired ? "Prüfen" : "Koppeln") { session.connect() }
                .buttonStyle(.borderedProminent)
            Spacer()
            Button("Runner öffnen") {
                openURL(URL(string: "ictrl://start")!) { accepted in missingRunner = !accepted }
            }.buttonStyle(.bordered)
        }
    }

    private var approval: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(session.fingerprint).font(.largeTitle.monospaced().bold()).minimumScaleFactor(0.65)
                Spacer()
                if let end = session.pairUntil {
                    Text(timerInterval: min(Date(), end)...end, countsDown: true)
                        .monospacedDigit().frame(width: 72)
                }
            }
            Text("Nichts eintippen. Die iCTRL-Mitteilung gedrückt halten. Nur bei gleichem Code erlauben.")
            Text("Kein Banner? Oben mittig nach unten wischen und die Mitteilungen im Fokus öffnen.")
                .font(.callout).foregroundStyle(.secondary)
        }.padding().background(.background, in: RoundedRectangle(cornerRadius: 18))
    }

    private func metric(_ title: String, _ value: Int?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value.map { "\($0) ms" } ?? "–").font(.title2.monospacedDigit().bold())
        }.padding().frame(maxWidth: .infinity, alignment: .leading)
            .background(.background, in: RoundedRectangle(cornerRadius: 18))
    }

    private func tile(_ item: Target) -> some View {
        let done = session.completed.contains(item)
        let active = session.armed == item
        return Button { session.hit(item) } label: {
            VStack(spacing: 8) {
                Image(systemName: done ? "checkmark.circle.fill" : "hand.tap")
                    .font(.title).foregroundStyle(active || done ? accent : .secondary)
                Text(item.name).font(.headline)
                Text(session.tapMS[item].map { "\($0) ms" } ?? "–").font(.callout.monospacedDigit())
                Text(session.searchMS[item].map { "Suche \($0) ms" } ?? " ").font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }.lineLimit(1).minimumScaleFactor(0.65)
                .frame(maxWidth: .infinity, minHeight: 142)
                .background(.background, in: RoundedRectangle(cornerRadius: 22))
                .overlay(RoundedRectangle(cornerRadius: 22).stroke(accent.opacity(active ? 1 : (done ? 0.3 : 0)), lineWidth: 3))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: done)
        }.buttonStyle(.plain)
            .accessibilityLabel(item.name)
            .accessibilityIdentifier(item.id)
            .disabled(!active)
    }
}
