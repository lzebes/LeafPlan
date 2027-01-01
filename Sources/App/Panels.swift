import AppKit
import SwiftUI

/// Small floating windows that appear over other apps.
@MainActor
final class Panels {
    static let shared = Panels()
    private var breakPanel: NSPanel?
    private var prompt: NSPanel?

    private func show<V: View>(_ view: V, title: String) -> NSPanel {
        let host = NSHostingController(rootView: view.ignoresSafeArea())
        // The hidden title bar would otherwise add its height to the window.
        if #available(macOS 13.3, *) { host.safeAreaRegions = [] }
        host.sizingOptions = .preferredContentSize
        let panel = NSPanel(contentViewController: host)
        panel.styleMask = [.titled, .fullSizeContentView, .nonactivatingPanel]
        panel.title = title
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.setContentSize(host.view.fittingSize)
        panel.center()
        panel.orderFrontRegardless()
        return panel
    }

    func showBreak() {
        guard breakPanel == nil else { return }
        breakPanel = show(BreakView().environmentObject(Study.shared), title: "Eye break")
        if let other = prompt?.frame, let breakPanel {
            breakPanel.setFrameOrigin(NSPoint(x: other.minX - 16 - breakPanel.frame.width, y: other.maxY - breakPanel.frame.height))
        }
    }

    func closeBreak() {
        breakPanel?.close()
        breakPanel = nil
    }

    func askToLock(for o: Occurrence) {
        guard !AppModel.shared.isLocked else { return }
        closePrompt()
        prompt = show(LockPrompt(occurrence: o).environmentObject(AppModel.shared), title: o.task.title)
        // Keep clear of a break that is on screen at the same moment.
        if let other = breakPanel?.frame, let prompt {
            prompt.setFrameOrigin(NSPoint(x: other.maxX + 16, y: other.maxY - prompt.frame.height))
        }
    }

    func closePrompt() {
        prompt?.close()
        prompt = nil
    }
}

/// Asked when a task begins.
struct LockPrompt: View {
    @EnvironmentObject var model: AppModel
    var occurrence: Occurrence

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Circle().fill(Color(hex: Planner.shared.type(occurrence.task.typeID).hex)).frame(width: 10, height: 10)
                    Text(occurrence.task.title).font(.title3.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                }
                Text(model.canLock ? "Lock \(model.selectionSummary) until \(Fmt.time(occurrence.end))?" : "Lock distractions until \(Fmt.time(occurrence.end))?")
                    .foregroundStyle(Theme.ink)
                if model.canLock {
                    Text("Open apps on the list will close. Unlocking early takes \(Fmt.number(model.challengeWords)) typed words.")
                        .font(.callout)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if model.canLock {
                HStack(spacing: 10) {
                    ForEach(model.apps.prefix(6)) { app in
                        Image(nsImage: AppCatalog.icon(for: app)).resizable().frame(width: 24, height: 24)
                    }
                    ForEach(model.sites.prefix(6), id: \.self) { SiteIcon(site: $0, size: 22) }
                }
            }
            HStack(spacing: 10) {
                Spacer()
                Button("Not now") { Panels.shared.closePrompt() }.buttonStyle(SoftButton())
                if model.canLock {
                    Button("Lock") {
                        model.startLock(seconds: occurrence.end.timeIntervalSinceNow)
                        Panels.shared.closePrompt()
                    }
                    .buttonStyle(PrimaryButton())
                } else {
                    Button("Choose what to lock") {
                        Panels.shared.closePrompt()
                        Navigator.shared.show(.block)
                    }
                    .buttonStyle(PrimaryButton())
                }
            }
        }
        .padding(22)
        .frame(width: 400)
        .background(Theme.page)
        .tint(Theme.leaf)
    }
}
