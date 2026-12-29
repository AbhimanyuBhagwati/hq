// ─────────────────────────────────────────────────────────────────────────────
//  hq, the app: click it, pick a project, and the whole place opens
//
//  It is the door to the command `hq` (hq.zsh), so that no terminal is needed first:
//  picking a project runs `hq FOLDER`, which opens cmux (Claude, Git, files, a shell) and Zed.
//  After that the app is gone again. Nothing of it stays running.
//
//    click a project, or Return     open it
//    Carry on, or Cmd+Return        open it, and Claude carries on with the folder's last chat
//    type                           find a project
//    drop a folder on the icon      open that folder
//
//  The list comes from bin/hq-projects (build.sh puts a copy inside the app), the marks at the right
//  from `claude agents`. Rebuild after editing:  app/build.sh
//
//  For testing:  HQ_DRY=FILE writes down what would be run, instead of running it
//                hq --snapshot OUT.png [--list FILE.json] [--query WORDS] [--pick N] [--live] [--opening | --failed TEXT]
//                hq --do "down click:200,340 type:cube return cmd-return esc" [--list FILE.json]   (in a window nobody sees)
//  Checks: tests/app.zsh, part of  tests/run
// ─────────────────────────────────────────────────────────────────────────────
import AppKit
import SwiftUI

let home = NSHomeDirectory()

func color(_ hex: Int, _ alpha: Double = 1) -> Color {
    Color(.sRGB, red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255, opacity: alpha)
}
let ink = color(0xf4f4fa), dim = color(0x9092aa), faint = color(0x62647a), line = color(0x20202e), blue = color(0x4a6eff)

// MARK: Running things

/// Runs a program and hands back what it said and how it ended. Never waits for input.
func run(_ path: String, _ words: [String], then: @escaping (Int32, String) -> Void) {
    DispatchQueue.global().async {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = words
        p.currentDirectoryURL = URL(fileURLWithPath: home)
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { DispatchQueue.main.async { then(127, "") }; return }
        let said = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        DispatchQueue.main.async { then(p.terminationStatus, said) }
    }
}

// MARK: A project

struct Project: Identifiable, Decodable, Equatable {
    let path, name, parent, chat, about: String
    let last: Double                                                    // milliseconds since 1970, 0 when unknown
    let carry: Bool                                                     // there is a chat to carry on with

    var id: String { path }
    /// What helps you remember it: the last chat, else its README, else where it is.
    var says: String { !chat.isEmpty ? chat : !about.isEmpty ? about : path.replacingOccurrences(of: home, with: "~") }

    /// Two letters for its tile: sales_force_prep is SF, CubeTree is CT.
    var letters: String {
        var words: [String] = [], word = "", before: Character = " "
        for c in name {
            if !c.isLetter && !c.isNumber { words.append(word); word = "" }
            else if c.isUppercase && before.isLowercase { words.append(word); word = String(c) }
            else { word.append(c) }
            before = c
        }
        words = (words + [word]).filter { !$0.isEmpty }
        let two = words.count > 1 ? words.prefix(2).compactMap(\.first).map(String.init).joined() : String((words.first ?? "?").prefix(2))
        return two.uppercased()
    }
    var tint: Color {
        let all = [0xbd93f9, 0x8be9fd, 0x50fa7b, 0xffb86c, 0xff79c6, 0xf1fa8c, 0x6bb4f0, 0xff9580]
        return color(all[name.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) & 0xffff } % all.count])
    }
    var when: String {
        guard last > 0 else { return "" }
        let day = Date(timeIntervalSince1970: last / 1000), c = Calendar.current
        let ago = c.dateComponents([.day], from: c.startOfDay(for: day), to: c.startOfDay(for: Date())).day ?? 0
        if ago <= 0 { return "today" }
        if ago == 1 { return "yesterday" }
        if ago < 7 { return "\(ago) days ago" }
        let f = DateFormatter()
        f.dateFormat = c.isDate(day, equalTo: Date(), toGranularity: .year) ? "d MMM" : "MMM yyyy"
        return f.string(from: day)
    }
}

// MARK: What the window knows

enum Stage: Equatable { case list, opening(String), failed(String) }

final class Model: ObservableObject {
    @Published var all: [Project] = []
    @Published var loaded = false
    @Published var query = "" { didSet { if query != oldValue { picked = shown.first?.id } } }
    @Published var picked: String?
    @Published var agents: [String: String] = [:]                       // folder: "needs you", "working" or "open"
    @Published var stage = Stage.list
    @Published var zed = !UserDefaults.standard.bool(forKey: "withoutZed") { didSet { UserDefaults.standard.set(!zed, forKey: "withoutZed") } }

    /// The projects that have every typed word. A name that starts with it comes first, then names, then the rest.
    var shown: [Project] {
        func flat(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let words = flat(query).split(whereSeparator: { $0 == " " }).map(String.init)
        guard let first = words.first else { return all }
        let hits = all.filter { p in let text = flat([p.name, p.parent, p.chat, p.about].joined(separator: " ")); return words.allSatisfy(text.contains) }
        func rank(_ p: Project) -> Int { flat(p.name).hasPrefix(first) ? 0 : flat(p.name).contains(first) ? 1 : 2 }
        return hits.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }

    func take(_ json: Data) {
        all = (try? JSONDecoder().decode([Project].self, from: json)) ?? []
        loaded = true
        picked = shown.first?.id
    }
    func load() {
        run("/usr/bin/python3", ["-I", Bundle.main.path(forResource: "hq-projects", ofType: nil) ?? "", "--json"]) { _, said in self.take(Data(said.utf8)) }
        let places = ["/.local/bin/claude", "/.claude/local/claude"].map { home + $0 } + ["/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
        guard let claude = places.first(where: FileManager.default.isExecutableFile) else { return }      // then the list has no marks
        run(claude, ["agents", "--json"]) { _, said in
            guard let list = (try? JSONSerialization.jsonObject(with: Data(said.utf8))) as? [[String: Any]] else { return }
            var found: [String: String] = [:]
            for a in list {
                guard let folder = a["cwd"] as? String else { continue }
                let status = a["status"] as? String ?? "", state = a["state"] as? String ?? ""
                let now = status == "waiting" || state == "blocked" ? "needs you" : status == "busy" ? "working" : "open"
                let order = ["open": 0, "working": 1, "needs you": 2]
                if order[now]! >= order[found[folder] ?? "open"]! { found[folder] = now }
            }
            self.agents = found
        }
    }
    /// What an agent in this project is doing, if there is one.
    func agent(in p: Project) -> String? {
        let here = agents.filter { $0.key == p.path || $0.key.hasPrefix(p.path + "/") }.values
        return ["needs you", "working", "open"].first(where: here.contains)
    }

    func move(_ by: Int) {
        let list = shown
        guard !list.isEmpty else { return }
        let at = list.firstIndex { $0.id == picked } ?? -1
        picked = list[min(max(at + by, 0), list.count - 1)].id
    }
    func openPicked(carryOn: Bool) {
        if let p = shown.first(where: { $0.id == picked }) { open(p.path, carryOn: carryOn && p.carry) }
    }

    /// The same as typing `hq FOLDER` in a terminal: your own shell runs it, with everything your terminals have.
    func open(_ folder: String, carryOn: Bool = false) {
        if case .opening = stage { return }
        stage = .opening((folder as NSString).lastPathComponent)
        let words = ["-lic", "hq \"$@\"", "hq"] + (carryOn ? ["-c"] : []) + (zed ? [] : ["-t"]) + [folder]
        if let note = ProcessInfo.processInfo.environment["HQ_DRY"] {
            try? (["/bin/zsh"] + words).joined(separator: "\t").write(toFile: note, atomically: true, encoding: .utf8)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { NSApp.terminate(nil) }
            return
        }
        run("/bin/zsh", words) { status, said in
            if status == 0 { NSApp.terminate(nil); return }
            let why = said.split(separator: "\n").map(String.init).last { $0.hasPrefix("hq: ") }.map { String($0.dropFirst(4)) }
            self.stage = .failed(why ?? "The hq command did not answer. Type hq in a terminal to see what is wrong.")
        }
    }
    func otherFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = URL(fileURLWithPath: home)
        panel.message = "Pick the folder to work in, or make a new one."
        panel.prompt = "Open"
        if panel.runModal() == .OK, let url = panel.url { open(url.path) }
    }
}

// MARK: How it looks

struct Tile: View {
    let p: Project
    var body: some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous).fill(p.tint.gradient)
            .frame(width: 36, height: 36)
            .overlay(Text(p.letters).font(.system(size: 13, weight: .heavy, design: .rounded)).foregroundStyle(color(0x12121c)))
    }
}

struct Small: ButtonStyle {
    var strong = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 12, weight: .semibold)).foregroundStyle(ink)
            .padding(.horizontal, 11).padding(.vertical, 5)
            .background(Capsule().fill(strong ? Color.white.opacity(0.22) : Color.white.opacity(0.10)))
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Capsule())
    }
}

struct ProjectRow: View {
    @ObservedObject var m: Model
    let p: Project
    var picked: Bool { m.picked == p.id }

    var body: some View {
        Button { m.open(p.path) } label: { label }                      // the whole row is one button, with the two small ones on top of it
            .buttonStyle(.plain)
            .overlay(alignment: .trailing) { if picked { choices.padding(.trailing, 10) } }
            .onHover { if $0 { m.picked = p.id } }
            .help(p.path.replacingOccurrences(of: home, with: "~"))
            .accessibilityLabel(p.name)
    }
    var choices: some View {
        HStack(spacing: 8) {
            if p.carry { Button("Carry on") { m.open(p.path, carryOn: true) }.buttonStyle(Small()).help("Claude carries on with the last chat of this folder (⌘⏎)") }
            Button("Open") { m.open(p.path) }.buttonStyle(Small(strong: true)).help("Open it with a new chat (⏎)")
        }
        .fixedSize()
    }
    var label: some View {
        HStack(spacing: 12) {
            Tile(p: p)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(p.name).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(ink)
                    if !p.parent.isEmpty { Text(p.parent).font(.system(size: 11.5)).foregroundStyle(picked ? ink.opacity(0.65) : faint) }
                }
                Text(p.says).font(.system(size: 12)).foregroundStyle(picked ? ink.opacity(0.8) : dim)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            if let now = m.agent(in: p) {                                // stays on the picked row: two agents in one folder can undo each other's work
                HStack(spacing: 5) {
                    Circle().fill(now == "working" ? color(0xffb86c) : now == "needs you" ? color(picked ? 0xffffff : 0x6cb6ff) : color(picked ? 0xc4cbff : 0x6272a4)).frame(width: 7, height: 7)
                    Text(now == "open" ? "agent open" : now == "working" ? "agent working" : "agent needs you").font(.system(size: 11.5)).foregroundStyle(picked ? ink : dim)
                }
                .fixedSize()
            } else if !picked {
                Text(p.when).font(.system(size: 11.5)).foregroundStyle(faint).fixedSize()
            }
            if picked { choices.hidden() }                               // keeps their place free
        }
        .padding(.horizontal, 10).frame(height: 54)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(picked ? blue : .clear))
        .contentShape(Rectangle())
    }
}

struct Glow: View {
    var body: some View {
        ZStack {
            color(0x0b0b13)
            RadialGradient(colors: [color(0x4a3fd0, 0.75), .clear], center: .init(x: 0.1, y: 0), startRadius: 0, endRadius: 330)
            RadialGradient(colors: [color(0x0f6f8f, 0.6), .clear], center: .init(x: 0.55, y: -0.1), startRadius: 0, endRadius: 270)
            RadialGradient(colors: [color(0x8a2c6b, 0.65), .clear], center: .init(x: 1, y: 0), startRadius: 0, endRadius: 280)
        }
    }
}

struct Place: View {
    @ObservedObject var m: Model
    @FocusState var typing: Bool
    var body: some View {
        ZStack(alignment: .top) {
            Glow().ignoresSafeArea()
            switch m.stage {
            case .list: list
            case .opening(let name): opening(name)
            case .failed(let why): failed(why)
            }
        }
        .preferredColorScheme(.dark)
    }

    var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("What are we working on?").font(.system(size: 25, weight: .bold)).foregroundStyle(ink)
                Text("Click a project. Claude, Git, its files and the editor open together.").font(.system(size: 13)).foregroundStyle(ink.opacity(0.7))
            }
            .padding(.top, 44).padding(.horizontal, 24)
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundStyle(dim)
                TextField("Find a project", text: $m.query).textFieldStyle(.plain).font(.system(size: 15)).foregroundStyle(ink).focused($typing)
                if m.loaded { Text("\(m.shown.count)").font(.system(size: 12)).foregroundStyle(faint) }
            }
            .padding(.horizontal, 13).frame(height: 38)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.black.opacity(0.45)))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.white.opacity(0.13)))
            .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 10)
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(m.shown) { ProjectRow(m: m, p: $0).id($0.id) }
                        if m.loaded && m.shown.isEmpty {
                            Text(m.query.isEmpty ? "No projects found yet. Pick a folder below." : "No project has that in its name or its last chat.")
                                .font(.system(size: 13)).foregroundStyle(dim).padding(.top, 50)
                        }
                    }
                    .padding(.horizontal, 14).padding(.bottom, 10)
                }
                .onChange(of: m.query) { _, _ in if let top = m.shown.first { reader.scrollTo(top.id, anchor: .top) } }
                .onReceive(NotificationCenter.default.publisher(for: .init("hq.moved"))) { _ in if let id = m.picked { reader.scrollTo(id) } }
            }
            Rectangle().fill(line).frame(height: 1)
            HStack(spacing: 14) {
                Button { m.otherFolder() } label: { Label("Another folder…", systemImage: "folder") }.buttonStyle(Small())
                Toggle("Open Zed too", isOn: $m.zed).toggleStyle(.checkbox).font(.system(size: 12)).foregroundStyle(dim)
                Spacer()
            }
            .padding(.horizontal, 20).frame(height: 50)
            .background(color(0x0b0b13))
        }
        .ignoresSafeArea()
        .onAppear { typing = true }
    }

    func opening(_ name: String) -> some View {
        VStack(spacing: 14) {
            if let p = m.all.first(where: { $0.name == name }) { Tile(p: p).scaleEffect(1.7).padding(.bottom, 14) }
            Text("Opening \(name)").font(.system(size: 22, weight: .bold)).foregroundStyle(ink)
            Text(m.zed ? "Claude, Git and the files in cmux, the code in Zed." : "Claude, Git and the files in cmux.").font(.system(size: 13)).foregroundStyle(dim)
            ProgressView().controlSize(.small).padding(.top, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    func failed(_ why: String) -> some View {
        VStack(spacing: 14) {
            Text("That did not open").font(.system(size: 22, weight: .bold)).foregroundStyle(ink)
            Text(why).font(.system(size: 13)).foregroundStyle(dim).multilineTextAlignment(.center).textSelection(.enabled)
            Button("Back to the list") { m.stage = .list }.buttonStyle(Small(strong: true)).padding(.top, 6)
        }
        .padding(40).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: The app

/// The first click counts, also when another app is in front.
final class OneClick<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class Hq: NSObject, NSApplicationDelegate {
    let m = Model()
    var window: NSWindow!
    var snapshot: String?
    var steps: [String] = []

    func applicationWillFinishLaunching(_ note: Notification) { menus() }

    /// A folder dropped on the icon, or `open -a hq FOLDER`: no list needed.
    func application(_ app: NSApplication, open urls: [URL]) {
        var isFolder: ObjCBool = false
        if let url = urls.first(where: { FileManager.default.fileExists(atPath: $0.path, isDirectory: &isFolder) && isFolder.boolValue }) { m.open(url.path) }
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 690),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "hq"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 520, height: 420)
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(srgbRed: 11 / 255, green: 11 / 255, blue: 19 / 255, alpha: 1)
        window.contentView = OneClick(rootView: Place(m: m))
        if snapshot != nil || !steps.isEmpty {                          // drawn, but nowhere you can see
            window.setFrameOrigin(NSPoint(x: -30000, y: -30000))
            window.orderBack(nil)
        }
        if let out = snapshot { picture(out); return }
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [self] e in key(e) ? nil : e }
        if !steps.isEmpty { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.act(self.steps) }; return }
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        m.load()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }

    func key(_ e: NSEvent) -> Bool {
        guard window.isKeyWindow || !steps.isEmpty else { return false }    // the folder dialog has its own keys
        if m.stage != .list { if e.keyCode == 53, case .failed = m.stage { m.stage = .list; return true }; return false }
        switch e.keyCode {
        case 125, 126: m.move(e.keyCode == 125 ? 1 : -1); NotificationCenter.default.post(name: .init("hq.moved"), object: nil)
        case 36, 76: m.openPicked(carryOn: e.modifierFlags.contains(.command))
        case 53: if m.query.isEmpty { window.performClose(nil) } else { m.query = "" }
        default: return false
        }
        return true
    }

    func menus() {
        let bar = NSMenu()
        func menu(_ title: String, _ items: [(String, Selector, String)]) {
            let top = NSMenuItem(), m = NSMenu(title: title)
            for (name, action, key) in items { m.addItem(withTitle: name, action: action, keyEquivalent: key) }
            top.submenu = m
            bar.addItem(top)
        }
        menu("hq", [("Hide hq", #selector(NSApplication.hide(_:)), "h"), ("Quit hq", #selector(NSApplication.terminate(_:)), "q")])
        menu("Edit", [("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
                      ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")])
        menu("Window", [("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"), ("Close", #selector(NSWindow.performClose(_:)), "w")])
        NSApp.mainMenu = bar
    }

    /// For testing: real key and mouse events, put in the app's own queue one after another.
    func act(_ left: [String]) {
        guard let step = left.first else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { if self.m.stage == .list { exit(3) } }                  // 3: nothing was opened
            return
        }
        let part = step.split(separator: ":", maxSplits: 1).map(String.init), now = ProcessInfo.processInfo.systemUptime, n = window.windowNumber
        func press(_ code: UInt16, _ letters: String, _ held: NSEvent.ModifierFlags = []) {
            if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: held, timestamp: now, windowNumber: n, context: nil,
                                        characters: letters, charactersIgnoringModifiers: letters, isARepeat: false, keyCode: code) { NSApp.postEvent(e, atStart: false) }
        }
        switch part[0] {
        case "down": press(125, "")
        case "up": press(126, "")
        case "return": press(36, "\r")
        case "cmd-return": press(36, "\r", .command)
        case "esc": press(53, "\u{1b}")
        case "type": m.query = part.count > 1 ? part[1] : ""
        case "click":                                                   // from the window's top left corner, as in a picture of it
            let at = (part.last ?? "").split(separator: ",").compactMap { Double($0) }
            guard at.count == 2 else { exit(4) }
            for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let e = NSEvent.mouseEvent(with: kind, location: NSPoint(x: at[0], y: window.frame.height - at[1]), modifierFlags: [], timestamp: now,
                                              windowNumber: n, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { NSApp.postEvent(e, atStart: false) }
            }
        default: exit(4)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.act(Array(left.dropFirst())) }
    }

    /// Draws the window where nobody sees it, saves a picture and quits.
    func picture(_ out: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [self] in
            let view = window.contentView!.superview!
            guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(1) }
            view.cacheDisplay(in: view.bounds, to: rep)
            exit((try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))) != nil ? 0 : 1)
        }
    }
}

let app = NSApplication.shared
let hq = Hq()
var words = Array(CommandLine.arguments.dropFirst())
while !words.isEmpty {
    let word = words.removeFirst()
    func value() -> String { words.isEmpty ? "" : words.removeFirst() }
    switch word {
    case "--snapshot": hq.snapshot = value()
    case "--list": hq.m.take(FileManager.default.contents(atPath: value()) ?? Data())
    case "--query": hq.m.query = value()
    case "--pick": hq.m.move(Int(value()) ?? 0)
    case "--opening": hq.m.stage = .opening(hq.m.shown.first { $0.id == hq.m.picked }?.name ?? "shop")
    case "--failed": hq.m.stage = .failed(value())
    case "--live": hq.m.load()
    case "--do": hq.steps = value().split(separator: " ").map(String.init)
    default: break
    }
}
app.delegate = hq
app.setActivationPolicy(hq.snapshot == nil && hq.steps.isEmpty ? .regular : .accessory)
app.run()
