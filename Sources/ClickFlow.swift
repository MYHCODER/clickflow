import SwiftUI
import AppKit
import ApplicationServices
import Carbon

// MARK: - Preferences

enum IntervalUnit: String, Codable, CaseIterable, Identifiable {
    case milliseconds = "ms"
    case seconds = "sec"
    case minutes = "min"
    case hours = "hr"

    var id: String { rawValue }
    var multiplier: Double {
        switch self {
        case .milliseconds: return 0.001
        case .seconds: return 1
        case .minutes: return 60
        case .hours: return 3600
        }
    }
}

enum MouseButtonChoice: String, Codable, CaseIterable, Identifiable {
    case left = "Left"
    case right = "Right"
    case middle = "Middle"
    var id: String { rawValue }

    var cgButton: CGMouseButton {
        switch self {
        case .left: return .left
        case .right: return .right
        case .middle: return .center
        }
    }

    var downEvent: CGEventType {
        switch self {
        case .left: return .leftMouseDown
        case .right: return .rightMouseDown
        case .middle: return .otherMouseDown
        }
    }

    var upEvent: CGEventType {
        switch self {
        case .left: return .leftMouseUp
        case .right: return .rightMouseUp
        case .middle: return .otherMouseUp
        }
    }
}

enum PositionMode: String, Codable, CaseIterable, Identifiable {
    case cursor = "Follow cursor"
    case fixed = "Fixed point"
    var id: String { rawValue }
}

enum RepeatMode: String, Codable, CaseIterable, Identifiable {
    case endless = "Until stopped"
    case limited = "Set number"
    var id: String { rawValue }
}

struct KeyCombination: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32

    static let defaultToggle = KeyCombination(
        keyCode: UInt32(kVK_ANSI_C),
        modifiers: UInt32(controlKey) | UInt32(optionKey)
    )
    static let defaultStop = KeyCombination(
        keyCode: UInt32(kVK_ANSI_X),
        modifiers: UInt32(controlKey) | UInt32(optionKey)
    )

    init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    init(event: NSEvent) {
        keyCode = UInt32(event.keyCode)
        var result: UInt32 = 0
        let flags = event.modifierFlags
        if flags.contains(.control) { result |= UInt32(controlKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        modifiers = result
    }

    var isAllowed: Bool {
        if modifiers != 0 { return true }
        // Function keys can be used without a modifier. Other bare keys are disallowed
        // to avoid interfering with normal typing.
        return [122, 120, 99, 118, 96, 97, 98, 100, 101, 109,
                103, 111, 105, 107, 113, 106, 64, 79, 80, 90].contains(Int(keyCode))
    }

    var label: String {
        var text = ""
        if modifiers & UInt32(controlKey) != 0 { text += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { text += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { text += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { text += "⌘" }
        return text + KeyCombination.keyName(for: keyCode)
    }

    private static func keyName(for code: UInt32) -> String {
        let names: [UInt32: String] = [
            0:"A", 1:"S", 2:"D", 3:"F", 4:"H", 5:"G", 6:"Z", 7:"X", 8:"C", 9:"V",
            11:"B", 12:"Q", 13:"W", 14:"E", 15:"R", 16:"Y", 17:"T", 18:"1", 19:"2",
            20:"3", 21:"4", 22:"6", 23:"5", 24:"=", 25:"9", 26:"7", 27:"-", 28:"8",
            29:"0", 30:"]", 31:"O", 32:"U", 33:"[", 34:"I", 35:"P", 37:"L", 38:"J",
            39:"'", 40:"K", 41:";", 42:"\\", 43:",", 44:"/", 45:"N", 46:"M", 47:".",
            49:"Space", 36:"Return", 48:"Tab", 51:"Delete", 53:"Esc",
            123:"←", 124:"→", 125:"↓", 126:"↑",
            122:"F1", 120:"F2", 99:"F3", 118:"F4", 96:"F5", 97:"F6", 98:"F7",
            100:"F8", 101:"F9", 109:"F10", 103:"F11", 111:"F12", 105:"F13",
            107:"F14", 113:"F15", 106:"F16", 64:"F17", 79:"F18", 80:"F19", 90:"F20"
        ]
        return names[code] ?? "Key \(code)"
    }
}

struct ClickSettings: Codable {
    var intervalAmount: Double = 0.1
    var intervalUnit: IntervalUnit = .seconds
    var button: MouseButtonChoice = .left
    var doubleClick: Bool = false
    var positionMode: PositionMode = .cursor
    var fixedX: Double = 500
    var fixedY: Double = 350
    var repeatMode: RepeatMode = .endless
    var repeatCount: Int = 100
    var delaySeconds: Double = 0
    var jitterPercent: Double = 0
    var pressDurationMs: Double = 8
    var doubleClickGapMs: Double = 55
    var toggleHotkey: KeyCombination = .defaultToggle
    var stopHotkey: KeyCombination = .defaultStop
    var alwaysOnTop: Bool = false

    var intervalSeconds: Double {
        // 10 ms floor avoids accidental CPU saturation; 24 h max.
        min(86400, max(0.01, intervalAmount * intervalUnit.multiplier))
    }
}

// MARK: - Native global hotkeys (Carbon; no keyboard polling)

final class GlobalHotkeys {
    static let shared = GlobalHotkeys()
    var onToggle: (() -> Void)?
    var onStop: (() -> Void)?
    var suspended = false
    private var handlerRef: EventHandlerRef?
    private var toggleRef: EventHotKeyRef?
    private var stopRef: EventHotKeyRef?

    private init() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let eventHandler: EventHandlerUPP = { _, event, _ -> OSStatus in
            guard let event = event else { return noErr }
            var hotkeyID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotkeyID
            )
            if status == noErr {
                let identifier = hotkeyID.id
                DispatchQueue.main.async {
                    GlobalHotkeys.shared.activate(identifier)
                }
            }
            return noErr
        }
        InstallEventHandler(
            GetApplicationEventTarget(), eventHandler, 1, &eventType, nil, &handlerRef
        )
    }

    private func activate(_ identifier: UInt32) {
        guard !suspended else { return }
        if identifier == 1 { onToggle?() }
        else if identifier == 2 { onStop?() }
    }

    @discardableResult
    func configure(toggle: KeyCombination, stop: KeyCombination) -> String? {
        if let ref = toggleRef { UnregisterEventHotKey(ref); toggleRef = nil }
        if let ref = stopRef { UnregisterEventHotKey(ref); stopRef = nil }

        let signature: OSType = 0x43464C57 // "CFLW"
        let toggleStatus = RegisterEventHotKey(
            toggle.keyCode, toggle.modifiers,
            EventHotKeyID(signature: signature, id: 1),
            GetApplicationEventTarget(), 0, &toggleRef
        )
        let stopStatus = RegisterEventHotKey(
            stop.keyCode, stop.modifiers,
            EventHotKeyID(signature: signature, id: 2),
            GetApplicationEventTarget(), 0, &stopRef
        )

        if toggleStatus != noErr || stopStatus != noErr {
            return "A shortcut is reserved by macOS or another app. Record different hotkeys."
        }
        return nil
    }
}

// MARK: - Click injection

enum MouseInjector {
    static func click(
        at point: CGPoint,
        button: MouseButtonChoice,
        clickNumber: Int64,
        pressDurationMs: Double,
        source: CGEventSource?
    ) {
        if let down = CGEvent(
            mouseEventSource: source,
            mouseType: button.downEvent,
            mouseCursorPosition: point,
            mouseButton: button.cgButton
        ) {
            down.setIntegerValueField(.mouseEventClickState, value: clickNumber)
            down.post(tap: .cghidEventTap)
        }
        // A short down/up gap makes the click work in more standard apps.
        let holdMicroseconds = UInt32(min(500_000, max(0, pressDurationMs * 1_000)))
        if holdMicroseconds > 0 { usleep(holdMicroseconds) }
        if let up = CGEvent(
            mouseEventSource: source,
            mouseType: button.upEvent,
            mouseCursorPosition: point,
            mouseButton: button.cgButton
        ) {
            up.setIntegerValueField(.mouseEventClickState, value: clickNumber)
            up.post(tap: .cghidEventTap)
        }
    }
}

// MARK: - Controller

enum ShortcutTarget { case toggle, stop }

@MainActor
final class ClickController: ObservableObject {
    static let shared = ClickController()

    @Published var settings: ClickSettings {
        didSet {
            guard !isLoading else { return }
            persist()
            if oldValue.toggleHotkey != settings.toggleHotkey ||
               oldValue.stopHotkey != settings.stopHotkey {
                hotkeyError = GlobalHotkeys.shared.configure(
                    toggle: settings.toggleHotkey, stop: settings.stopHotkey
                )
            }
            if oldValue.alwaysOnTop != settings.alwaysOnTop { applyWindowLevel() }
        }
    }

    @Published private(set) var isRunning = false
    @Published private(set) var completedActions = 0
    @Published private(set) var accessibilityGranted = AXIsProcessTrusted()
    @Published var notice = ""
    @Published var hotkeyError: String?
    @Published private(set) var recording: ShortcutTarget?
    @Published private(set) var captureCountdown = 0

    private var isLoading = true
    private var clickTask: Task<Void, Never>?
    private var captureTask: Task<Void, Never>?
    private var runID = UUID()
    private var keyMonitor: Any?
    private let defaultsKey = "ClickFlow.settings.v1"

    private init() {
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let stored = try? JSONDecoder().decode(ClickSettings.self, from: data) {
            settings = stored
        } else {
            settings = ClickSettings()
        }
        isLoading = false
        GlobalHotkeys.shared.onToggle = { [weak self] in
            Task { @MainActor [weak self] in self?.toggle() }
        }
        GlobalHotkeys.shared.onStop = { [weak self] in
            Task { @MainActor [weak self] in self?.stop() }
        }
        hotkeyError = GlobalHotkeys.shared.configure(
            toggle: settings.toggleHotkey, stop: settings.stopHotkey
        )
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }

    func checkAccessibility() {
        let allowed = AXIsProcessTrusted()
        if allowed != accessibilityGranted { accessibilityGranted = allowed }
    }

    func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
        checkAccessibility()
        if !accessibilityGranted {
            notice = "Allow ClickFlow in System Settings → Privacy & Security → Accessibility."
        }
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func toggle() {
        if isRunning { stop() } else { start() }
    }

    func start() {
        guard !isRunning else { return }
        guard AXIsProcessTrusted() else {
            accessibilityGranted = false
            requestAccessibility()
            return
        }
        let snapshot = settings
        guard snapshot.intervalAmount.isFinite, snapshot.intervalAmount > 0 else {
            notice = "Enter an interval greater than zero."
            return
        }
        guard snapshot.delaySeconds.isFinite, snapshot.delaySeconds >= 0 else {
            notice = "Enter a valid start delay."
            return
        }
        guard snapshot.pressDurationMs.isFinite, snapshot.pressDurationMs >= 0,
              snapshot.doubleClickGapMs.isFinite, snapshot.doubleClickGapMs >= 0 else {
            notice = "Enter valid advanced timing values."
            return
        }
        guard snapshot.repeatMode == .endless || snapshot.repeatCount > 0 else {
            notice = "The repeat count must be at least 1."
            return
        }
        if snapshot.positionMode == .fixed &&
            (!snapshot.fixedX.isFinite || !snapshot.fixedY.isFinite) {
            notice = "Enter valid fixed-point coordinates."
            return
        }

        cancelRecording()
        cancelCapture()
        notice = ""
        completedActions = 0
        isRunning = true
        runID = UUID()
        let thisID = runID

        clickTask = Task.detached(priority: .userInitiated) { [weak self] in
            let source = CGEventSource(stateID: .hidSystemState)
            if snapshot.delaySeconds > 0 {
                do {
                    let delay = UInt64(min(3600, snapshot.delaySeconds) * 1_000_000_000)
                    try await Task.sleep(nanoseconds: delay)
                } catch {
                    return
                }
            }

            var count = 0
            var previousUpdate = DispatchTime.now().uptimeNanoseconds
            while !Task.isCancelled {
                let actionStarted = DispatchTime.now().uptimeNanoseconds
                let point: CGPoint
                if snapshot.positionMode == .fixed {
                    point = CGPoint(x: snapshot.fixedX, y: snapshot.fixedY)
                } else {
                    point = CGEvent(source: nil)?.location ?? CGPoint.zero
                }

                MouseInjector.click(at: point, button: snapshot.button, clickNumber: 1,
                                    pressDurationMs: snapshot.pressDurationMs, source: source)
                if snapshot.doubleClick && !Task.isCancelled {
                    do {
                        try await Task.sleep(nanoseconds: UInt64(min(500, max(10, snapshot.doubleClickGapMs)) * 1_000_000))
                    } catch { break }
                    if Task.isCancelled { break }
                    MouseInjector.click(at: point, button: snapshot.button, clickNumber: 2,
                                        pressDurationMs: snapshot.pressDurationMs, source: source)
                }

                count += 1
                let now = DispatchTime.now().uptimeNanoseconds
                if now - previousUpdate >= 100_000_000 || count == 1 {
                    let publishedCount = count
                    await MainActor.run { [weak self] in
                        if self?.runID == thisID { self?.completedActions = publishedCount }
                    }
                    previousUpdate = now
                }

                if snapshot.repeatMode == .limited && count >= snapshot.repeatCount { break }

                let jitter = min(50, max(0, snapshot.jitterPercent)) / 100
                let variation = jitter > 0 ? Double.random(in: -jitter...jitter) : 0
                let waitTime = max(0.01, snapshot.intervalSeconds * (1 + variation))
                let desiredCycleNs = UInt64(waitTime * 1_000_000_000)
                let elapsedNs = DispatchTime.now().uptimeNanoseconds - actionStarted
                if desiredCycleNs > elapsedNs {
                    do { try await Task.sleep(nanoseconds: desiredCycleNs - elapsedNs) }
                    catch { break }
                }
            }
            let finalCount = count
            await MainActor.run { [weak self] in
                self?.finish(runID: thisID, count: finalCount)
            }
        }
    }

    func stop() {
        guard isRunning else { return }
        // Change ID first so a cancelled older run cannot overwrite a new run.
        runID = UUID()
        clickTask?.cancel()
        clickTask = nil
        isRunning = false
        notice = "Stopped"
    }

    private func finish(runID finishedID: UUID, count: Int) {
        guard runID == finishedID else { return }
        isRunning = false
        clickTask = nil
        completedActions = count
        notice = "Completed \(count) click \(count == 1 ? "action" : "actions")"
    }

    func beginRecording(_ target: ShortcutTarget) {
        cancelRecording()
        recording = target
        notice = "Press a shortcut (use a modifier key, or a function key). Esc cancels."
        GlobalHotkeys.shared.suspended = true
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self else { return event }
            if event.keyCode == UInt16(kVK_Escape) {
                self.cancelRecording()
                self.notice = "Hotkey recording cancelled"
                return nil
            }
            let combo = KeyCombination(event: event)
            if !combo.isAllowed {
                self.notice = "Hold ⌃, ⌥, ⇧, or ⌘ with a key (or press F1–F20)."
                return nil
            }
            if target == .toggle && combo == self.settings.stopHotkey ||
               target == .stop && combo == self.settings.toggleHotkey {
                self.notice = "Start/stop and emergency stop need different shortcuts."
                return nil
            }
            self.cancelRecording()
            switch target {
            case .toggle: self.settings.toggleHotkey = combo
            case .stop: self.settings.stopHotkey = combo
            }
            self.notice = "Saved shortcut: \(combo.label)"
            return nil
        }
    }

    func cancelRecording() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        recording = nil
        GlobalHotkeys.shared.suspended = false
    }

    func capturePoint() {
        cancelCapture()
        settings.positionMode = .fixed
        notice = "Move your mouse to the target; capturing in 3 seconds."
        captureTask = Task { [weak self] in
            for seconds in [3, 2, 1] {
                if Task.isCancelled { return }
                self?.captureCountdown = seconds
                do { try await Task.sleep(nanoseconds: 1_000_000_000) }
                catch { return }
            }
            guard !Task.isCancelled, let self = self else { return }
            let point = CGEvent(source: nil)?.location ?? CGPoint.zero
            self.settings.fixedX = Double(point.x)
            self.settings.fixedY = Double(point.y)
            self.captureCountdown = 0
            self.notice = "Captured point: \(Int(point.x)), \(Int(point.y))"
            self.captureTask = nil
        }
    }

    func cancelCapture() {
        captureTask?.cancel()
        captureTask = nil
        captureCountdown = 0
    }

    func applyWindowLevel() {
        for window in NSApplication.shared.windows where window.title == "ClickFlow" {
            window.level = settings.alwaysOnTop ? .floating : .normal
        }
    }

    func resetDefaults() {
        stop()
        cancelRecording()
        cancelCapture()
        settings = ClickSettings()
        notice = "Defaults restored"
    }
}

// MARK: - UI

private enum Palette {
    static let background = Color(red: 0.055, green: 0.068, blue: 0.105)
    static let panel = Color(red: 0.100, green: 0.115, blue: 0.163)
    static let accent = Color(red: 0.49, green: 0.46, blue: 1.0)
    static let mint = Color(red: 0.35, green: 0.92, blue: 0.76)
    static let muted = Color(red: 0.61, green: 0.66, blue: 0.76)
}

struct Panel<Content: View>: View {
    let heading: String
    let detail: String
    let content: Content

    init(_ heading: String, detail: String = "", @ViewBuilder content: () -> Content) {
        self.heading = heading
        self.detail = detail
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(heading).font(.system(size: 15, weight: .bold))
                if !detail.isEmpty {
                    Text(detail).font(.system(size: 12)).foregroundStyle(Palette.muted)
                }
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 17).fill(Palette.panel))
        .overlay(RoundedRectangle(cornerRadius: 17).stroke(Color.white.opacity(0.065)))
    }
}

struct ThinRule: View {
    var body: some View {
        Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
    }
}

struct ControlCaption: View {
    let title: String
    let detail: String
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 13, weight: .semibold))
            if !detail.isEmpty {
                Text(detail).font(.system(size: 11)).foregroundStyle(Palette.muted)
            }
        }
    }
}

struct ContentView: View {
    @ObservedObject var controller: ClickController
    @State private var showResetConfirmation = false

    private var niceInterval: String {
        let seconds = controller.settings.intervalSeconds
        if seconds < 1 { return "\(Int((seconds * 1000).rounded())) ms" }
        if seconds < 60 { return String(format: "%.2f sec", seconds) }
        if seconds < 3600 { return String(format: "%.2f min", seconds / 60) }
        return String(format: "%.2f hr", seconds / 3600)
    }

    var body: some View {
        ZStack {
            Palette.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    heading
                    hero
                    HStack(spacing: 16) {
                        Panel("Click timing", detail: "Control speed and natural variation") { timingContent }
                        Panel("Mouse button", detail: "Choose how each action clicks") { buttonContent }
                    }
                    Panel("Click position", detail: "Follow your pointer or click one exact spot") { positionContent }
                    HStack(spacing: 16) {
                        Panel("Repetition", detail: "Stop automatically or run continuously") { repeatContent }
                        Panel("Start delay", detail: "Time to switch to another application") { delayContent }
                    }
                    Panel("Global hotkeys", detail: "Work even while another app or game is focused") { hotkeysContent }
                    if !controller.accessibilityGranted {
                        permissionsContent
                    }
                    footer
                }
                .padding(26)
                .frame(maxWidth: 820)
                .frame(maxWidth: .infinity)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { controller.checkAccessibility(); controller.applyWindowLevel() }
        .onReceive(Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()) { _ in
            controller.checkAccessibility()
        }
        .alert("Restore defaults?", isPresented: $showResetConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Restore", role: .destructive) { controller.resetDefaults() }
        } message: {
            Text("This resets timing, click behavior, positions, and hotkeys.")
        }
    }

    private var heading: some View {
        HStack(alignment: .center) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13)
                        .fill(LinearGradient(colors: [Palette.accent, Color(red:0.30, green:0.39, blue:0.91)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 47, height: 47)
                    Image(systemName: "cursorarrow.click.2")
                        .font(.system(size: 22, weight: .medium))
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("ClickFlow").font(.system(size: 25, weight: .bold, design: .rounded))
                    Text("A better way to auto-click on Mac")
                        .font(.system(size: 12)).foregroundStyle(Palette.muted)
                }
            }
            Spacer()
            Text("NATIVE macOS")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .tracking(1)
                .foregroundStyle(Palette.muted)
                .padding(.horizontal, 11).padding(.vertical, 7)
                .background(Capsule().fill(Color.white.opacity(0.055)))
        }
        .padding(.bottom, 3)
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                HStack(spacing: 8) {
                    Circle()
                        .fill(controller.isRunning ? Palette.mint : Palette.muted)
                        .frame(width: 8, height: 8)
                    Text(controller.isRunning ? "CLICKING ACTIVE" : "READY TO CLICK")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .tracking(1)
                        .foregroundStyle(controller.isRunning ? Palette.mint : Palette.muted)
                }
                Spacer()
                Text(controller.settings.toggleHotkey.label + " to toggle")
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(Palette.muted)
            }
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 9) {
                        Text("\(controller.completedActions)")
                            .font(.system(size: 43, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text("actions").font(.system(size: 13)).foregroundStyle(Palette.muted)
                    }
                    Text("\(controller.settings.doubleClick ? "Double" : "Single") \(controller.settings.button.rawValue.lowercased()) click  ·  \(niceInterval)")
                        .font(.system(size: 12)).foregroundStyle(Palette.muted)
                }
                Spacer()
                Button(action: { controller.toggle() }) {
                    HStack(spacing: 9) {
                        Image(systemName: controller.isRunning ? "stop.fill" : "play.fill")
                        Text(controller.isRunning ? "Stop Clicking" : "Start Clicking")
                    }
                    .font(.system(size: 14, weight: .bold))
                    .frame(minWidth: 176)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 15)
                    .foregroundStyle(Color.white)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(controller.isRunning ? Color(red:0.85,green:0.27,blue:0.39) : Palette.accent)
                    )
                }
                .buttonStyle(.plain)
            }
            if !controller.notice.isEmpty {
                Text(controller.notice)
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
                    .lineLimit(3)
            }
        }
        .padding(23)
        .background(
            RoundedRectangle(cornerRadius: 18)
                .fill(LinearGradient(colors: [Color(red:0.17, green:0.17, blue:0.31), Palette.panel], startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Palette.accent.opacity(0.28)))
    }

    private var timingContent: some View {
        VStack(alignment: .leading, spacing: 15) {
            ControlCaption(title: "Interval", detail: "Time between click actions")
            HStack(spacing: 8) {
                TextField("0.1", value: $controller.settings.intervalAmount, format: .number)
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 70)
                Picker("", selection: $controller.settings.intervalUnit) {
                    ForEach(IntervalUnit.allCases) { item in Text(item.rawValue).tag(item) }
                }
                .labelsHidden().frame(width: 90)
            }
            ThinRule()
            HStack {
                ControlCaption(title: "Timing jitter", detail: "Randomize ± interval")
                Spacer()
                Text("\(Int(controller.settings.jitterPercent))%")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(Palette.mint)
            }
            Slider(value: $controller.settings.jitterPercent, in: 0...50, step: 1)
                .tint(Palette.accent)
            DisclosureGroup("Advanced timing") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Mouse press duration").font(.system(size: 11)).foregroundStyle(Palette.muted)
                        Spacer()
                        TextField("8", value: $controller.settings.pressDurationMs, format: .number)
                            .textFieldStyle(.roundedBorder).frame(width: 63)
                        Text("ms").font(.system(size: 11)).foregroundStyle(Palette.muted)
                    }
                    HStack {
                        Text("Double-click separation").font(.system(size: 11)).foregroundStyle(Palette.muted)
                        Spacer()
                        TextField("55", value: $controller.settings.doubleClickGapMs, format: .number)
                            .textFieldStyle(.roundedBorder).frame(width: 63)
                        Text("ms").font(.system(size: 11)).foregroundStyle(Palette.muted)
                    }
                }.padding(.top, 8)
            }
            .font(.system(size: 11, weight: .medium))
        }
    }

    private var buttonContent: some View {
        VStack(alignment: .leading, spacing: 15) {
            ControlCaption(title: "Button", detail: "Select which mouse button")
            Picker("", selection: $controller.settings.button) {
                ForEach(MouseButtonChoice.allCases) { item in Text(item.rawValue).tag(item) }
            }
            .labelsHidden().pickerStyle(.segmented)
            ThinRule()
            Toggle(isOn: $controller.settings.doubleClick) {
                ControlCaption(title: "Double-click", detail: "Two clicks per action")
            }
            .toggleStyle(.switch).tint(Palette.accent)
            Spacer(minLength: 5)
        }
    }

    private var positionContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("", selection: $controller.settings.positionMode) {
                ForEach(PositionMode.allCases) { item in Text(item.rawValue).tag(item) }
            }
            .pickerStyle(.segmented).labelsHidden()
            if controller.settings.positionMode == .cursor {
                Label("Clicks wherever your pointer currently is — move it freely while running.", systemImage: "cursorarrow.motionlines")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
            } else {
                HStack(spacing: 12) {
                    Text("X").foregroundStyle(Palette.muted)
                    TextField("X", value: $controller.settings.fixedX, format: .number)
                        .textFieldStyle(.roundedBorder).frame(width: 90)
                    Text("Y").foregroundStyle(Palette.muted)
                    TextField("Y", value: $controller.settings.fixedY, format: .number)
                        .textFieldStyle(.roundedBorder).frame(width: 90)
                    Spacer()
                    Button(action: { controller.capturePoint() }) {
                        Label(controller.captureCountdown > 0 ? "Capturing in \(controller.captureCountdown)…" : "Pick a Point", systemImage: "scope")
                    }
                    .disabled(controller.captureCountdown > 0)
                }
                Text("For Pick a Point, move your pointer to the target before the countdown finishes. Coordinates use the macOS screen coordinate system, including multiple monitors.")
                    .font(.system(size: 11)).foregroundStyle(Palette.muted)
            }
        }
    }

    private var repeatContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("", selection: $controller.settings.repeatMode) {
                ForEach(RepeatMode.allCases) { item in Text(item.rawValue).tag(item) }
            }
            .pickerStyle(.segmented).labelsHidden()
            if controller.settings.repeatMode == .limited {
                HStack {
                    Text("Click actions").font(.system(size: 12)).foregroundStyle(Palette.muted)
                    Spacer()
                    TextField("100", value: $controller.settings.repeatCount, format: .number)
                        .textFieldStyle(.roundedBorder).frame(width: 95)
                }
            } else {
                Text("Use your toggle or emergency-stop hotkey to stop.")
                    .font(.system(size: 11)).foregroundStyle(Palette.muted)
            }
        }
    }

    private var delayContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                TextField("0", value: $controller.settings.delaySeconds, format: .number)
                    .textFieldStyle(.roundedBorder).frame(width: 95)
                Text("seconds").font(.system(size: 12)).foregroundStyle(Palette.muted)
                Spacer()
            }
            Text("Set 0 for immediate clicking, or add a delay to move to your target app.")
                .font(.system(size: 11)).foregroundStyle(Palette.muted)
        }
    }

    private var hotkeysContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            shortcutRow("Start / stop", detail: "Toggle clicking from any app", target: .toggle, combo: controller.settings.toggleHotkey)
            ThinRule()
            shortcutRow("Emergency stop", detail: "Immediately stop the click loop", target: .stop, combo: controller.settings.stopHotkey)
            if let error = controller.hotkeyError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.orange)
            }
            if controller.recording != nil {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Recording: press your shortcut now, or Esc to cancel.")
                        .font(.system(size: 12)).foregroundStyle(Palette.mint)
                    Spacer()
                    Button("Cancel") { controller.cancelRecording() }
                }
            }
        }
    }

    private func shortcutRow(_ title: String, detail: String, target: ShortcutTarget, combo: KeyCombination) -> some View {
        HStack {
            ControlCaption(title: title, detail: detail)
            Spacer()
            Text(combo.label)
                .font(.system(size: 14, weight: .bold, design: .monospaced))
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.065)))
            Button(controller.recording == target ? "Press keys…" : "Record") {
                controller.beginRecording(target)
            }
            .disabled(controller.recording != nil && controller.recording != target)
            .frame(width: 92)
        }
    }

    private var permissionsContent: some View {
        Panel("Accessibility permission required", detail: "macOS requires permission to send mouse events to other applications") {
            HStack {
                Label("ClickFlow needs Accessibility access before it can click.", systemImage: "hand.raised.fill")
                    .font(.system(size: 12)).foregroundStyle(Palette.muted)
                Spacer()
                Button("Request Access") { controller.requestAccessibility() }
                Button("Open Settings") { controller.openAccessibilitySettings() }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Label("Runs locally — no accounts or network", systemImage: "lock.shield")
                .font(.system(size: 11)).foregroundStyle(Palette.muted)
            Spacer()
            Toggle("Float window", isOn: $controller.settings.alwaysOnTop)
                .toggleStyle(.checkbox)
                .font(.system(size: 11))
            Button("Reset defaults") { showResetConfirmation = true }
                .font(.system(size: 11))
                .buttonStyle(.link)
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 9)
    }
}

struct MenuBarControls: View {
    @ObservedObject var controller: ClickController
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(controller.isRunning ? "● ClickFlow is running" : "ClickFlow is idle")
        Button(controller.isRunning ? "Stop Clicking" : "Start Clicking") {
            controller.toggle()
        }
        Text("Toggle: \(controller.settings.toggleHotkey.label)")
        Text("Stop: \(controller.settings.stopHotkey.label)")
        Divider()
        Button("Open ClickFlow") {
            openWindow(id: "main")
            NSApplication.shared.activate(ignoringOtherApps: true)
        }
        Divider()
        Button("Quit ClickFlow") {
            controller.stop()
            NSApplication.shared.terminate(nil)
        }
    }
}

@main
struct ClickFlowApp: App {
    @StateObject private var controller = ClickController.shared

    var body: some Scene {
        WindowGroup("ClickFlow", id: "main") {
            ContentView(controller: controller)
                .frame(minWidth: 700, minHeight: 650)
        }
        .defaultSize(width: 760, height: 870)

        MenuBarExtra("ClickFlow", systemImage: "cursorarrow.click.2") {
            MenuBarControls(controller: controller)
        }
    }
}
