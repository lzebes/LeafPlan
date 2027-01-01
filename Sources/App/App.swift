import AppKit
import ServiceManagement
import SwiftUI

enum Tab: String, CaseIterable {
    case plan = "Plan", study = "Study", block = "Block"
}

/// Which screen is showing, and how to bring the window back once it has been closed.
@MainActor
final class Navigator: ObservableObject {
    static let shared = Navigator()
    @Published var tab = Tab.plan
    var openMain: (() -> Void)?

    func show(_ tab: Tab) {
        self.tab = tab
        openMain?()
        NSApp.activate(ignoringOtherApps: true)
    }
}

@main
struct LeafPlanApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Window("LeafPlan", id: "main") {
            RootView()
                .environmentObject(AppModel.shared)
                .environmentObject(Planner.shared)
                .environmentObject(Study.shared)
                .environmentObject(Navigator.shared)
                .environmentObject(Notifier.shared)
                .frame(minWidth: 860, minHeight: 620)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1040, height: 740)
        .commands { CommandGroup(replacing: .newItem) {} }

        MenuBarExtra {
            MenuContent().environmentObject(Study.shared)
        } label: {
            MenuIcon()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var activity: NSObjectProtocol?

    // LeafPlan stays in the menu bar so that reminders and breaks keep working.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Without this, macOS slows the timers of an app whose windows are hidden.
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Reminders and breaks")
        Task { @MainActor in
            ClickAway.install()
            Notifier.shared.setUp()
            Planner.shared.run()
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

// MARK: - Menu bar

private struct MenuIcon: View {
    @Environment(\.openWindow) private var openWindow

    private static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { rect in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            let box = rect.insetBy(dx: 0.5, dy: 0.5)
            c.setLineWidth(1.4)
            c.setLineCap(.round)
            c.addPath(Leaf.stem(in: box).cgPath)
            c.strokePath()
            c.addPath(Leaf.blade(in: box).cgPath)
            c.fillPath()
            c.setBlendMode(.clear)
            c.addPath(Leaf.rib(in: box, width: 0.09).cgPath)
            c.fillPath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "LeafPlan"
        return image
    }()

    var body: some View {
        Image(nsImage: Self.image)
            .onAppear { Navigator.shared.openMain = { openWindow(id: "main") } }
    }
}

private struct MenuContent: View {
    @EnvironmentObject var study: Study
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if study.isActive {
            Button("End study session") { study.stop() }
        } else {
            Button("Start studying") { study.start() }
        }
        Divider()
        Button("Open LeafPlan") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button("Quit") { NSApp.terminate(nil) }
    }
}

// MARK: - Main window

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var nav: Navigator
    @Environment(\.openWindow) private var openWindow
    @State private var showSettings = false

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack(spacing: 4) {
                    ForEach(Tab.allCases, id: \.self, content: tabButton)
                }
                HStack {
                    Spacer()
                    IconButton(symbol: "gearshape", label: "Settings") { showSettings = true }
                        .popover(isPresented: $showSettings, arrowEdge: .bottom) { SettingsView() }
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 52)

            switch nav.tab {
            case .plan: PlanView()
            case .study: StudyView()
            case .block:
                if !model.isLocked { BlockView() } else if model.showChallenge { ChallengeView() } else { LockedView() }
            }
        }
        .ignoresSafeArea(edges: .top)
        .background(Theme.page.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
        .tint(Theme.leaf)
        .onAppear { nav.openMain = { openWindow(id: "main") } }
        .alert("LeafPlan", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private func tabButton(_ tab: Tab) -> some View {
        let selected = nav.tab == tab
        return Button { nav.tab = tab } label: {
            HStack(spacing: 5) {
                Text(tab.rawValue)
                if tab == .block && model.isLocked { Image(systemName: "lock.fill").font(.system(size: 10)) }
            }
            .font(.body.weight(selected ? .semibold : .regular))
            .foregroundStyle(selected ? Theme.leaf : Theme.muted)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Theme.soft : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(Character("\(Tab.allCases.firstIndex(of: tab)! + 1)")), modifiers: .command)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var notifier: Notifier
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle("Open at login", isOn: $openAtLogin)
                .onChange(of: openAtLogin) { on in
                    guard on != (SMAppService.mainApp.status == .enabled) else { return }
                    do {
                        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                    } catch {
                        openAtLogin = !on
                        model.errorMessage = error.localizedDescription
                    }
                }
            if notifier.denied { Button("Turn on notifications…") { notifier.openSettings() } }
            if model.helper == .ready {
                Button("Remove lock helper…") { model.uninstallHelper() }.disabled(model.isLocked || model.busy)
            }
        }
        .padding(18)
        .onAppear { notifier.refresh() }
    }
}
