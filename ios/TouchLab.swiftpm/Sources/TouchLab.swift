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
                       next == .inactive && session.phase == .running {
                        session.stop()
                    }
                }
        }
    }
}

struct TestView: View {
    @ObservedObject var session: Session
    @Environment(\.openURL) private var openURL
    @State private var missingRunner = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Label("LOKALER GERÄTETEST", systemImage: "ipad")
                        .font(.caption.bold()).tracking(1.1).foregroundStyle(.secondary)
                    Text("Drei Berührungen").font(.largeTitle.bold())
                    Text("Nur die drei Felder unten sind Testziele. Keine Skydive-Sitzung, keine Bildschirmübertragung.")
                        .foregroundStyle(.secondary)
                    HStack(spacing: 12) {
                        ForEach(Target.allCases) { item in
                            let done = session.completed.contains(item)
                            let active = session.armed == item
                            Button {
                                session.hit(item)
                            } label: {
                                VStack(spacing: 12) {
                                    Image(systemName: done ? "checkmark.circle.fill" : "hand.tap")
                                        .font(.title)
                                    Text(item.name).font(.headline).minimumScaleFactor(0.7)
                                }
                                .frame(maxWidth: .infinity, minHeight: 116)
                                .background((done ? Color.green : Color.accentColor)
                                    .opacity(active || done ? 0.19 : 0.06),
                                    in: RoundedRectangle(cornerRadius: 22))
                                .overlay {
                                    if active {
                                        RoundedRectangle(cornerRadius: 22)
                                            .stroke(Color.accentColor, lineWidth: 3)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(item.name)
                            .accessibilityIdentifier(item.id)
                            .disabled(!active)
                        }
                    }
                    .animation(.easeOut(duration: 0.15), value: session.completed)
                    ProgressView(value: Double(session.completed.count), total: 3)
                        .accessibilityLabel("Empfangene Berührungen")
                    Text(session.message).font(.headline).frame(minHeight: 48, alignment: .leading)
                    if !session.fingerprint.isEmpty {
                        Text(session.fingerprint).font(.largeTitle.monospaced().bold())
                    }
                    if session.phase == .idle {
                        HStack {
                            Button(session.paired ? "Prüfen" : "Koppeln") { session.connect() }
                            Spacer()
                            Button("Runner öffnen") {
                                openURL(URL(string: "ictrl://start")!) { accepted in
                                    missingRunner = !accepted
                                }
                            }
                        }.buttonStyle(.bordered)
                        if session.paired {
                            Button("Kopplung lokal entfernen", role: .destructive) { session.forget() }
                                .font(.footnote)
                        }
                    }
                    Divider()
                    Text("Diese Sitzung").font(.title3.bold())
                    if session.history.isEmpty {
                        Text("Öffne zuerst den vorbereiteten iCTRL-Runner und kehre hierher zurück.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(Array(session.history.enumerated()), id: \.offset) { _, entry in
                        Text(entry).font(.callout.monospacedDigit())
                    }
                }
                .frame(maxWidth: 640, alignment: .leading)
                .padding(24).frame(maxWidth: .infinity)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("TouchLab")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 12) {
                    Button { session.run() } label: {
                        Label("Test starten", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }
                    .disabled(session.phase != .idle || !session.paired)
                    Button(role: .destructive) { session.stop() } label: {
                        Label("Stopp", systemImage: "stop.fill").frame(maxWidth: .infinity)
                    }
                    .tint(.red).keyboardShortcut(.cancelAction)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .frame(maxWidth: 640).padding().frame(maxWidth: .infinity).background(.bar)
            }
            .alert("Runner fehlt", isPresented: $missingRunner) {
                Button("OK", role: .cancel) {}
            } message: { Text("Die Testversion des iCTRL-Runners ist nicht erreichbar.") }
        }
    }
}
