import SwiftUI
import UIKit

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
    private var connection: RunnerClient?
    private var task: Task<Void,Never>?
    private var generation = UUID()
    private enum Failure: Error { case changed, missing }
    private func check(_ id: UUID) throws {
        try Task.checkCancellation()
        guard generation == id else { throw Failure.changed }
    }

    func pair() {
        guard !busy else { return }
        busy = true
        photo = nil
        let key = UUID()
        generation = key
        let link = RunnerClient()
        connection = link
        status = "Verbindung prüfen …"
        task = Task {
            defer { if generation == key { code = ""; busy = false } }
            do {
                try check(key)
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
                    status = "Keine Freigabe. Runner v2 und Mitteilungszentrale prüfen."
                }
            }
        }
    }

    func hit(_ i: Int) { counts[i] += 1 }

    private func image(_ link: RunnerClient, _ key: UUID, _ bundle: String, _ size: CGSize) async throws -> (String,UIImage) {
        try check(key)
        let data = try await link.invoke("lab_screen", ["bundle_id":bundle])
        try check(key)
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
        busy = true; photo = nil
        status = "Lokales Testbild über die iCTRL-Mitteilung bestätigen."
        task = Task {
            defer { if generation == key { busy = false } }
            do {
                try await Task.sleep(for:.milliseconds(350))
                let (id,preview) = try await image(link,key,bundle,bounds.size)
                if let target, let box {
                    guard bounds.contains(box), !box.isEmpty else { throw Failure.changed }
                    let before = counts
                    let x = (box.midX - bounds.minX)/bounds.width
                    let y = (box.midY - bounds.minY)/bounds.height
                    guard (0.08...0.92).contains(x), (0.2...0.88).contains(y) else { throw Failure.changed }
                    try check(key)
                    let reply = try await link.invoke("lab_touch", ["bundle_id":bundle,"frame_id":id,
                                                        "x":Double(x),"y":Double(y)])
                    try check(key)
                    guard reply["tapped"] as? Bool == true else { throw Failure.missing }
                    try await Task.sleep(for:.milliseconds(180))
                    var expected = before
                    expected[target] += 1
                    guard counts == expected else { throw Failure.missing }
                    let (next,after) = try await image(link,key,bundle,bounds.size)
                    guard next != id, counts == expected else { throw Failure.changed }
                    photo = after
                    status = "Tastendruck und neues Testbild bestätigt."
                } else {
                    photo = preview
                    status = "Lokales Testbild empfangen. Keine Übertragung ins Netz."
                }
            } catch {
                if generation == key { status = "Kein vollständiger Nachweis. Keine automatische Wiederholung." }
            }
        }
    }
    func stop() {
        generation = UUID()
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
                        Text("TouchLab").font(.title.bold())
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
                    Text("Gerätetest ohne KI. Ein Ziel wählen und das Bild, den Tipp und das Folgebild einzeln in der iCTRL-Mitteilung bestätigen.")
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
                    Button("Letztes Bild ansehen") { showImage = true }
                        .disabled(probe.photo == nil || probe.busy)
                    Spacer()
                }.frame(maxWidth:680).padding(.horizontal,32).padding(.vertical,44)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                    .onPreferenceChange(Regions.self) { frames = $0 }
                    .onChange(of:geo.size) { _,_ in if probe.busy { probe.stop() } }
            }.ignoresSafeArea()
            .onChange(of:phase) { _, mode in if mode == .background { showImage = false; probe.stop() } }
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
