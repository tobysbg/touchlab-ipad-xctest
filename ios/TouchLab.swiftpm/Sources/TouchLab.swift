import SwiftUI
import UIKit
import CryptoKit

@MainActor protocol LabRPC: AnyObject {
    func invoke(_ method: String, _ parameters: [String:Any]) async throws -> [String:Any]
    func revoke()
}

@MainActor final class Probe: ObservableObject {
    @Published private(set) var status = "Runner v2 öffnen und hier koppeln."
    @Published private(set) var busy = false
    @Published private(set) var verified = false
    @Published private(set) var photo: UIImage?
    @Published private(set) var code = ""
    @Published private(set) var counts = [0,0,0]
    @Published private(set) var stage = ""
    @Published private(set) var marker = "touchlab.idle"
    @Published private(set) var timings = ""
    private var acceptingHit = false
    private var connection: RunnerClient?
    private var task: Task<Void,Never>?
    private var generation = UUID()
    private enum Failure: Error { case changed, missing, remote(String) }
    private func check(_ id: UUID) throws {
        try Task.checkCancellation()
        guard generation == id else { throw Failure.changed }
    }

    func pair() {
        guard !busy else { return }
        busy = true
        stage = "Koppeln"
        photo = nil
        let key = UUID()
        generation = key
        let link = RunnerClient()
        connection = link
        status = "Verbindung prüfen …"
        task = Task {
            defer { if generation == key { code = ""; busy = false; stage = "" } }
            do {
                try check(key)
                if link.isPaired {
                    do { try await link.verify() }
                    catch RunnerClient.Failure.keyRejected { link.forget() }
                    try check(key)
                }
                if !link.isPaired {
                    try await link.pair { fingerprint in
                        self.code = fingerprint
                        self.status = "Neue Mitteilung gedrückt halten. Nur bei gleichem Code erlauben."
                    }
                }
                try check(key)
                try await link.verify()
                try check(key)
                verified = true
                status = "Gekoppelt. Nur das eigene Testfenster ist ausgewählt."
            } catch {
                if generation == key {
                    verified = false
                    switch error {
                    case RunnerClient.Failure.pairDenied: status = "Nicht bestätigt. Neue Mitteilung lange drücken, dann Erlauben wählen."
                    case RunnerClient.Failure.pairUnavailable(let delay, _): status = "Bitte in \(delay) Sekunden wieder koppeln."
                    case RunnerClient.Failure.keyRejected: status = "Alte Kopplung abgelaufen. Bitte erneut koppeln."
                    default: status = "Verbindung fehlgeschlagen. Zuerst Runner v2 öffnen."
                    }
                }
            }
        }
    }

    func hit(_ i: Int) {
        guard acceptingHit else { return }
        counts[i] += 1
        acceptingHit = false
    }

    private func checkResult(_ result: [String:Any]) throws {
        if let message = result["lab_failure"] as? String {
            let reasons = ["timeout":"Freigabe nach 40 Sekunden abgelaufen.",
                           "denied":"Keine ausdrückliche Freigabe erhalten.",
                           "start":"Systemdialog oder Gerätesperre.",
                           "foreground":"TouchLab ist nicht im Vordergrund.",
                           "process":"Vordergrundprozess nicht bestätigt.",
                           "windows":"Genau ein sichtbares Fenster erforderlich.",
                           "bounds":"Bitte TouchLab im Vollbild öffnen.",
                           "marker":"Prüfmarke fehlt im Testfenster.",
                           "recheck":"Fenster oder Vordergrund hat sich geändert.",
                           "screenshot":"Fensterbild oder Seitenverhältnis ungültig.",
                           "jpeg":"Bild zu groß oder Fenster nicht mehr gültig.",
                           "changed":"Bild vor dem Tipp verändert.",
                           "target":"Kein eindeutiges Testziel gefunden.",
                           "hittable":"Ziel nicht erreichbar.",
                           "tap":"XCTest meldete einen Fehler beim Tipp."]
            throw Failure.remote(reasons[message] ?? "Runner hat die Aktion gestoppt.")
        }
    }

    private func operation(_ link: RunnerClient, _ key: UUID, _ method: String,
                           _ target: String, _ arguments: [String:Any]) async throws -> [String:Any] {
        try check(key)
        guard verified, let owner = link.sessionID else { throw Failure.missing }
        let nonce = UUID().uuidString
        let digest = SHA256.hash(data: Data((owner+"|"+nonce+"|"+target).utf8))
        marker = "touchlab.local." + Data(digest).base64EncodedString()
        var fields = arguments
        fields["fixture"] = nonce
        fields["fixture_target"] = target
        // Let SwiftUI publish this one-operation identifier before XCTest checks it.
        try await Task.sleep(for:.milliseconds(110))
        try check(key)
        let result = try await link.invoke(method,fields)
        try check(key)
        marker = "touchlab.idle"
        return result
    }

    private func image(_ link: RunnerClient, _ key: UUID, _ bundle: String, _ size: CGSize) async throws -> (String,UIImage) {
        try check(key)
        let data = try await operation(link,key,"lab_screen","picture", ["bundle_id":bundle])
        try check(key)
        try checkResult(data)
        guard let id = data["frame_id"] as? String, UUID(uuidString:id) != nil,
              let w = data["width"] as? Int, let h = data["height"] as? Int,
              w == Int(size.width), h == Int(size.height),
              let b = data["jpeg"] as? String, b.utf8.count <= 1200000,
              let bytes = Data(base64Encoded:b), let ui = UIImage(data:bytes),
              ui.cgImage?.width == w, ui.cgImage?.height == h else { throw Failure.changed }
        return (id,ui)
    }

    func observe(_ bounds: CGRect, target: Int?, box: CGRect?) {
        guard !busy, verified, let link = connection, let bundle = Bundle.main.bundleIdentifier,
              bounds.width > 0, bounds.height > 0 else { return }
        let key = generation
        busy = true; photo = nil; timings = ""
        stage = target == nil ? "Bild" : "1/3 · Bild"
        status = "Lokaler Test läuft. Die drei Felder bitte frei lassen."
        task = Task {
            defer { if generation == key { busy = false; acceptingHit = false; stage = ""; marker = "touchlab.idle" } }
            do {
                let start = ProcessInfo.processInfo.systemUptime
                func elapsed() -> Int { Int((ProcessInfo.processInfo.systemUptime - start)*1000) }
                try await Task.sleep(for:.milliseconds(160))
                let (id,preview) = try await image(link,key,bundle,bounds.size)
                let first = elapsed()
                if let target, let box {
                    guard bounds.contains(box), !box.isEmpty else { throw Failure.changed }
                    let before = counts
                    let x = (box.midX - bounds.minX)/bounds.width
                    let y = (box.midY - bounds.minY)/bounds.height
                    guard (0.08...0.92).contains(x), (0.2...0.88).contains(y) else { throw Failure.changed }
                    try check(key)
                    stage = "2/3 · Tipp"
                    acceptingHit = true
                    let reply = try await operation(link,key,"lab_touch",["alpha","beta","gamma"][target], ["bundle_id":bundle,"frame_id":id,
                                                        "x":Double(x),"y":Double(y)])
                    try check(key)
                    try checkResult(reply)
                    guard reply["tapped"] as? Bool == true else { throw Failure.missing }
                    try await Task.sleep(for:.milliseconds(180))
                    var expected = before
                    expected[target] += 1
                    guard counts == expected else { throw Failure.missing }
                    let tapped = elapsed()
                    stage = "3/3 · Folgebild"
                    let (next,after) = try await image(link,key,bundle,bounds.size)
                    guard next != id, counts == expected else { throw Failure.changed }
                    timings = "Bild \(first) · Tipp \(tapped-first) · Folgebild \(elapsed()-tapped) ms"
                    photo = after
                    status = "Tastendruck und neues Testbild bestätigt."
                } else {
                    timings = "Bild \(first) ms"
                    photo = preview
                    status = "Lokales Testbild empfangen. Keine Übertragung ins Netz."
                }
            } catch {
                if generation == key {
                    let detail: String
                    switch error {
                    case Failure.remote(let why): detail = why
                    case Failure.changed: detail = "Bildmaße, Ziel oder Bildkennung ungültig."
                    case Failure.missing: detail = "Genau ein Treffer am Ziel konnte nicht bestätigt werden."
                    case RunnerClient.Failure.keyRejected: verified = false; detail = "Bitte neu koppeln."
                    case RunnerClient.Failure.notRunning: verified = false; detail = "Runner nicht erreichbar."
                    default: detail = "Keine gültige Antwort. Freigabe und Verbindung prüfen."
                    }
                    status = "Abbruch · " + stage + " · " + detail
                }
            }
        }
    }
    func background() {
        // Pairing grants no image or input. Preserve only a pending human decision.
        if busy && !verified && !code.isEmpty { return }
        stop()
    }

    func stop() {
        generation = UUID()
        marker = "touchlab.idle"
        timings = ""
        stage = ""
        acceptingHit = false
        task?.cancel()
        connection?.revoke()
        connection = nil; task = nil
        photo = nil; code = ""; busy = false; verified = false
        status = "Lokal gestoppt. Bei Bedarf beide Lautstärketasten halten."
    }
}

private struct Regions: PreferenceKey {
    static let defaultValue: [Int:CGRect] = [:]
    static func reduce(value: inout [Int:CGRect], nextValue: () -> [Int:CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

@main struct TouchLab: App {
    @StateObject private var probe = Probe()
    @State private var frames = [Int:CGRect]()
    @State private var selected = 0
    @State private var showImage = false
    @Environment(\.scenePhase) private var phase
    private let names = ["Alpha","Beta","Gamma"]
    var body: some Scene {
        WindowGroup {
            GeometryReader { geo in
                VStack(spacing:16) {
                    HStack {
                        Text(probe.stage.isEmpty ? "TouchLab" : probe.stage).font(.title.bold()).lineLimit(1).minimumScaleFactor(0.6)
                            .accessibilityIdentifier(probe.marker)
                        Spacer()
                        Button("Stopp",role:.destructive) { probe.stop() }
                            .buttonStyle(.borderedProminent).tint(.red).keyboardShortcut(.cancelAction)
                    }
                    Text(probe.status).frame(height:58).multilineTextAlignment(.center)
                    if !probe.code.isEmpty {
                        Text(probe.code).font(.largeTitle.monospaced().bold())
                    }
                    Spacer()
                    HStack(spacing:12) {
                        ForEach(names.indices,id:\.self) { i in
                            Button { probe.hit(i) } label: {
                                VStack {
                                    Text(names[i]).font(.headline)
                                    Text("\(probe.counts[i])").font(.largeTitle.monospacedDigit())
                                }.frame(maxWidth:.infinity,minHeight:116)
                            }.buttonStyle(.bordered)
                                .accessibilityIdentifier("touchlab." + names[i].lowercased())
                                .background(GeometryReader { proxy in
                                    Color.clear.preference(key:Regions.self,value:[i:proxy.frame(in:.global)])
                                })
                        }
                    }
                    Picker("Ziel",selection:$selected) {
                        ForEach(names.indices,id:\.self) { i in Text(names[i]).tag(i) }
                    }.pickerStyle(.segmented).disabled(probe.busy)
                    Text("Nur TouchLab. Nach Start laufen Bild, Tipp und Folgebild lokal ohne weitere Rückfragen.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    HStack {
                        if probe.verified {
                            Button("Nur Bild") { probe.observe(geo.frame(in:.global),target:nil,box:nil) }
                            Button("Gewähltes Ziel testen") {
                                guard let box = frames[selected] else { return }
                                probe.observe(geo.frame(in:.global),target:selected,box:box)
                            }
                        } else { Button("Runner v2 koppeln") { probe.pair() } }
                    }.buttonStyle(.borderedProminent).disabled(probe.busy)
                    Text(probe.timings).font(.footnote.monospacedDigit())
                        .lineLimit(1).minimumScaleFactor(0.65).frame(height:20)
                    Button("Letztes Bild ansehen") { showImage = true }
                        .disabled(probe.photo == nil || probe.busy)
                    Spacer()
                }.frame(maxWidth:680).padding(.horizontal,32).padding(.vertical,44)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                    .onPreferenceChange(Regions.self) { frames = $0 }
                    .onChange(of:geo.size) { _,_ in if probe.busy { probe.stop() } }
            }.ignoresSafeArea()
            .onChange(of:phase) { _, mode in if mode == .background { showImage = false; probe.background() } }
            .sheet(isPresented:$showImage) {
                VStack {
                    Button("Schließen") { showImage = false }
                    if let image = probe.photo { Image(uiImage:image).resizable().scaledToFit().privacySensitive() }
                    Button("Stopp",role:.destructive) { probe.stop();showImage = false }
                }.padding()
            }
        }
    }
}
