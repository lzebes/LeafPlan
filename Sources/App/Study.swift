import AppKit
import SwiftUI

/// Study sessions: work for a set time, rest your eyes, repeat.
@MainActor
final class Study: ObservableObject {
    static let shared = Study()
    enum Phase { case idle, studying, paused, resting, rested }

    @Published private(set) var phase = Phase.idle
    @Published private(set) var remaining: Double = 0
    @Published var studyMinutes: Int { didSet { LP.defaults.set(studyMinutes, forKey: "studyMinutes") } }
    @Published var restMinutes: Int { didSet { LP.defaults.set(restMinutes, forKey: "restMinutes") } }

    /// Go straight into the next study session after each break, until ended.
    @Published var repeats: Bool { didSet { LP.defaults.set(repeats, forKey: "studyRepeats") } }

    private var total: Double = 1
    private var endsAt = Date()
    private var timer: Timer?
    /// The notification comes first; the break window follows.
    private let windowDelay: Double = 3

    var isActive: Bool { phase != .idle }
    /// How full the leaf is, 0 to 1. Studying drains it and resting recharges it.
    var charge: Double {
        switch phase {
        case .idle, .rested: return 1
        case .studying, .paused: return remaining / total
        case .resting: return 1 - remaining / total
        }
    }

    private init() {
        let d = LP.defaults
        repeats = d.bool(forKey: "studyRepeats")
        studyMinutes = d.object(forKey: "studyMinutes") == nil ? 60 : d.integer(forKey: "studyMinutes")
        restMinutes = d.object(forKey: "restMinutes") == nil ? 5 : d.integer(forKey: "restMinutes")
    }

    private func begin(_ next: Phase, seconds: Double, total: Double, delay: Double = 0) {
        phase = next
        self.total = total
        remaining = seconds
        endsAt = Date().addingTimeInterval(seconds + delay)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func start() {
        Notifier.shared.requestAccess()
        Panels.shared.closeBreak()
        begin(.studying, seconds: Double(studyMinutes * 60), total: Double(studyMinutes * 60))
    }

    func pause() {
        guard phase == .studying else { return }
        timer?.invalidate()
        phase = .paused
    }

    func resume() {
        guard phase == .paused else { return }
        begin(.studying, seconds: remaining, total: total)
    }

    func stop() {
        timer?.invalidate()
        phase = .idle
        Panels.shared.closeBreak()
    }

    private func tick() {
        guard phase == .studying || phase == .resting else { return }
        let left = endsAt.timeIntervalSinceNow
        remaining = min(max(left, 0), total)
        guard left <= 0 else { return }
        // The Mac slept through the end, so the user has been away: don't carry on without them.
        if left < -300 { stop(); return }
        if phase == .studying {
            rest()
        } else {
            NSSound(named: "Glass")?.play()
            endBreak()
            if repeats { Notifier.shared.post(title: "Rest your eyes", body: "Next break in \(Fmt.span(Double(studyMinutes * 60)))") }
        }
    }

    /// Called when a break runs out or is skipped.
    func endBreak() {
        if repeats { start(); return }
        timer?.invalidate()
        phase = .rested
        Panels.shared.showBreak()
    }

    private func rest() {
        let seconds = Double(restMinutes * 60)
        Notifier.shared.post(title: "Time to rest your eyes", body: "\(Fmt.span(seconds)) break")
        begin(.resting, seconds: seconds, total: seconds, delay: windowDelay)
        Task {
            try? await Task.sleep(nanoseconds: UInt64(windowDelay * 1_000_000_000))
            if phase == .resting { Panels.shared.showBreak() }
        }
    }
}

struct StudyView: View {
    @EnvironmentObject var study: Study

    var body: some View {
        VStack(spacing: 30) {
            LeafGauge(fraction: study.charge).frame(width: 230, height: 230)
            if study.phase == .idle { setup } else { running }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    private var setup: some View {
        VStack(spacing: 28) {
            Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 14) {
                GridRow {
                    Text("Study").foregroundStyle(Theme.muted)
                    LengthControl(label: "Study", minutes: $study.studyMinutes, range: 1...240)
                }
                GridRow {
                    Text("Rest eyes").foregroundStyle(Theme.muted)
                    LengthControl(label: "Rest eyes", minutes: $study.restMinutes, range: 1...60)
                }
                GridRow {
                    Text("Repeat").foregroundStyle(Theme.muted)
                    repeatSwitch.gridColumnAlignment(.center)
                }
            }
            .font(.title3)
            Button("Start") { study.start() }
                .buttonStyle(PrimaryButton())
                .keyboardShortcut(.defaultAction)
        }
    }

    private var running: some View {
        VStack(spacing: 24) {
            VStack(spacing: 4) {
                if study.phase != .rested {
                    Text(Fmt.clock(study.remaining))
                        .font(.system(size: 52, weight: .light).monospacedDigit())
                        .foregroundStyle(Theme.ink)
                }
                Text(caption).foregroundStyle(Theme.muted)
            }
            HStack(spacing: 10) {
                switch study.phase {
                case .studying: Button("Pause") { study.pause() }.buttonStyle(SoftButton())
                case .paused: Button("Resume") { study.resume() }.buttonStyle(PrimaryButton())
                case .resting: Button("Skip break") { study.endBreak() }.buttonStyle(SoftButton())
                case .rested: Button("Keep studying") { study.start() }.buttonStyle(PrimaryButton())
                case .idle: EmptyView()
                }
                Button("End") { study.stop() }.buttonStyle(SoftButton())
            }
            HStack(spacing: 10) {
                Text("Repeat").foregroundStyle(Theme.muted)
                repeatSwitch
            }
        }
    }

    private var repeatSwitch: some View {
        Toggle("Repeat", isOn: $study.repeats).toggleStyle(.switch).labelsHidden()
    }

    private var caption: String {
        switch study.phase {
        case .paused: return "Paused"
        case .resting: return "Rest your eyes"
        case .rested: return "Rest your eyes"
        default: return "until your eye break"
        }
    }
}

/// Contents of the floating break window.
struct BreakView: View {
    @EnvironmentObject var study: Study

    var body: some View {
        VStack(spacing: 20) {
            LeafGauge(fraction: study.charge).frame(width: 170, height: 170)
            if study.phase == .rested {
                Text("Rest your eyes").font(.title2.weight(.medium)).foregroundStyle(Theme.ink)
                HStack(spacing: 10) {
                    Button("Finish") { study.stop() }.buttonStyle(SoftButton())
                    Button("Keep studying") { study.start() }.buttonStyle(PrimaryButton())
                }
            } else {
                VStack(spacing: 4) {
                    Text("Rest your eyes").font(.title3).foregroundStyle(Theme.muted)
                    Text(Fmt.clock(study.remaining))
                        .font(.system(size: 56, weight: .light).monospacedDigit())
                        .foregroundStyle(Theme.ink)
                }
                Button("Skip") { study.endBreak() }.buttonStyle(SoftButton())
            }
        }
        .frame(width: 380, height: 420)
        .background(Theme.page)
        .tint(Theme.leaf)
    }
}
