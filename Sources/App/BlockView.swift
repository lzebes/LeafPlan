import AppKit
import SwiftUI

// MARK: - Shared pieces

struct RemoveButton: View {
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.muted)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Remove")
        .accessibilityLabel("Remove")
    }
}

struct Pill: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.soft))
    }
}

struct SiteError: View {
    var body: some View {
        Text("Enter an address like youtube.com").font(.callout).foregroundStyle(Theme.alert)
    }
}

struct SheetStyle: ViewModifier {
    func body(content: Content) -> some View {
        content.background(Theme.page).foregroundStyle(Theme.ink).tint(Theme.leaf)
    }
}

// MARK: - Choosing what to lock

struct BlockView: View {
    @EnvironmentObject var model: AppModel
    @State private var showPicker = false
    @State private var showConfirm = false
    @State private var newSite = ""
    @State private var siteInvalid = false

    var body: some View {
        VStack(spacing: 0) {
            if model.helper == .missing || model.helper == .outdated { helperSetup }
            HStack(alignment: .top, spacing: 48) {
                appsColumn
                sitesColumn
            }
            .padding(.horizontal, 40)
            .padding(.top, 20)
            .frame(maxWidth: 960, maxHeight: .infinity)
            Rectangle().fill(Theme.line).frame(height: 1)
            lockBar
        }
        .sheet(isPresented: $showPicker) { AppPicker().environmentObject(model) }
        .alert("Lock for \(length)?", isPresented: $showConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Lock") { model.startLock(seconds: Double(model.lockMinutes * 60)) }
        } message: {
            Text("Open apps on the list will close, so save your work. Quitting or restarting won’t end the lock. Unlocking early takes \(Fmt.number(model.challengeWords)) typed words.")
        }
    }

    private var length: String { Fmt.span(Double(model.lockMinutes * 60)) }

    private var helperSetup: some View {
        HStack(spacing: 16) {
            Text(model.helper == .missing ? "Locking needs a small helper. Your Mac will ask for your password once." : "The lock helper needs an update.")
            Spacer()
            Button(model.helper == .missing ? "Install" : "Update") { model.installHelper() }
                .buttonStyle(PrimaryButton())
                .disabled(model.busy)
        }
        .padding(.leading, 18)
        .padding(.trailing, 10)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.soft))
        .padding(.horizontal, 40)
        .padding(.top, 12)
        .frame(maxWidth: 960)
    }

    private func row<Icon: View>(_ name: String, @ViewBuilder icon: () -> Icon, remove: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            icon()
            Text(name).lineLimit(1)
            Spacer()
            RemoveButton(action: remove)
        }
        .frame(height: 38)
    }

    private var appsColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Apps").font(.title3.weight(.semibold))
                Spacer()
                Button("Choose") { showPicker = true }.buttonStyle(SoftButton())
            }
            .frame(height: 34)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.apps) { app in
                        row(app.name) {
                            Image(nsImage: AppCatalog.icon(for: app)).resizable().frame(width: 26, height: 26)
                        } remove: { model.toggle(app) }
                    }
                }
            }
        }
    }

    private var sitesColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text("Websites").font(.title3.weight(.semibold))
                TextField("youtube.com", text: $newSite)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.raised))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(siteInvalid ? Theme.alert : Theme.line))
                    .onSubmit(addSite)
                    .onChange(of: newSite) { _ in siteInvalid = false }
                Button("Add", action: addSite)
                    .buttonStyle(SoftButton())
                    .disabled(newSite.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .frame(height: 34)
            if siteInvalid { SiteError() }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.sites, id: \.self) { site in
                        row(site) {
                            SiteIcon(site: site, size: 24).padding(1)
                        } remove: { model.sites.removeAll { $0 == site } }
                    }
                }
            }
        }
    }

    private func addSite() {
        guard !newSite.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        if model.addSite(newSite) { newSite = "" } else { siteInvalid = true }
    }

    private var lockBar: some View {
        HStack(spacing: 14) {
            Text("Lock for").foregroundStyle(Theme.muted)
            LengthControl(label: "Lock for", minutes: $model.lockMinutes, range: 5...10_080)
            Spacer()
            HStack(spacing: 8) {
                Text("Early unlock").foregroundStyle(Theme.muted)
                NumberField(label: "Words to type for an early unlock", value: $model.challengeWords, range: 10...100_000)
                    .frame(width: 58)
                    .padding(.horizontal, 8)
                    .frame(height: 30)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.raised))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line))
                Text("words").foregroundStyle(Theme.muted)
            }
            .help("How many words you must type to end a lock early")
            Spacer()
            Button("Lock") { showConfirm = true }
                .buttonStyle(PrimaryButton())
                .disabled(!model.canLock)
        }
        .padding(.horizontal, 40)
        .padding(.vertical, 16)
        .frame(maxWidth: 960)
    }
}

// MARK: - App picker

/// Searchable list of installed apps with a check mark per row.
/// Apps in `locked` are shown as already locked and cannot be toggled.
struct AppList: View {
    var search: String
    var locked: Set<String> = []
    var isSelected: (BlockedApp) -> Bool
    var toggle: (BlockedApp) -> Void
    @State private var installed: [InstalledApp] = []
    @State private var loading = true

    private var filtered: [InstalledApp] {
        search.isEmpty ? installed : installed.filter { $0.app.name.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        Group {
            if loading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(filtered) { item in
                    let isLocked = locked.contains(item.app.bundleID)
                    let selected = isSelected(item.app)
                    Button {
                        toggle(item.app)
                    } label: {
                        HStack(spacing: 10) {
                            Image(nsImage: item.icon).resizable().frame(width: 26, height: 26)
                            Text(item.app.name)
                            Spacer()
                            if isLocked {
                                Label("Locked", systemImage: "lock.fill")
                                    .font(.callout)
                                    .foregroundStyle(Theme.muted)
                            } else {
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selected ? Theme.leaf : Theme.muted.opacity(0.5))
                                    .font(.title3)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isLocked)
                    .accessibilityLabel(item.app.name)
                    .accessibilityValue(isLocked ? "Locked" : (selected ? "Selected" : "Not selected"))
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }
        }
        .task {
            let apps = await Task.detached { AppCatalog.scan() }.value
            installed = apps
            loading = false
        }
    }
}

struct AppPicker: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Choose apps to lock").font(.headline)
                Spacer()
                TextField("Search", text: $search)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)
            }
            .padding(16)
            Divider()
            AppList(search: search,
                    isSelected: { app in model.apps.contains { $0.bundleID == app.bundleID } },
                    toggle: { model.toggle($0) })
            Divider()
            HStack {
                Text("\(model.apps.count) selected").foregroundStyle(Theme.muted)
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(PrimaryButton())
                    .keyboardShortcut(.defaultAction)
            }
            .padding(14)
        }
        .frame(width: 480, height: 540)
        .modifier(SheetStyle())
    }
}

/// Shown from the locked screen: adds more apps and websites to the running lock.
/// Nothing is sent until the user confirms, because additions cannot be undone.
struct AddToLockSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var apps: [BlockedApp] = []
    @State private var sites: [String] = []
    @State private var newSite = ""
    @State private var siteInvalid = false

    private var lockedApps: Set<String> { Set((model.status?.apps ?? []).map(\.bundleID)) }
    private var lockedSites: [String] { model.status?.sites ?? [] }
    private var count: Int { apps.count + sites.count }
    private var hasPendingSite: Bool { !newSite.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Add to this lock").font(.headline)
                Spacer()
                TextField("Search apps", text: $search)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)
            }
            .padding(16)
            Divider()
            AppList(search: search, locked: lockedApps,
                    isSelected: { app in apps.contains { $0.bundleID == app.bundleID } },
                    toggle: { app in
                        if let i = apps.firstIndex(where: { $0.bundleID == app.bundleID }) {
                            apps.remove(at: i)
                        } else {
                            apps.append(app)
                        }
                    })
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    TextField("Website, such as youtube.com", text: $newSite)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(addSite)
                        .onChange(of: newSite) { _ in siteInvalid = false }
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(siteInvalid ? Theme.alert : Color.clear))
                    Button("Add", action: addSite).disabled(!hasPendingSite)
                }
                if siteInvalid { SiteError() }
                if !sites.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(sites, id: \.self) { site in
                                HStack(spacing: 5) {
                                    SiteIcon(site: site, size: 18)
                                    Text(site)
                                    RemoveButton { sites.removeAll { $0 == site } }
                                }
                                .modifier(Pill())
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            Divider()
            HStack(spacing: 10) {
                Text("Open apps you add will close.")
                    .font(.callout)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(SoftButton())
                    .keyboardShortcut(.cancelAction)
                Button(count == 0 ? "Add to Lock" : "Add \(count) to Lock", action: confirm)
                    .buttonStyle(PrimaryButton())
                    .disabled(count == 0 && !hasPendingSite)
            }
            .padding(14)
        }
        .frame(width: 500, height: 600)
        .modifier(SheetStyle())
    }

    private func addSite() {
        guard hasPendingSite else { return }
        guard let site = Sites.normalize(newSite) else {
            siteInvalid = true
            return
        }
        if !sites.contains(site) && !lockedSites.contains(site) { sites.append(site) }
        newSite = ""
        siteInvalid = false
    }

    private func confirm() {
        // Include a website that was typed but not yet added.
        addSite()
        guard !siteInvalid, count > 0 else { return }
        model.addToLock(apps: apps, sites: sites)
        dismiss()
    }
}

// MARK: - Locked

struct LockedView: View {
    @EnvironmentObject var model: AppModel
    @State private var showAdd = false

    var body: some View {
        let s = model.status ?? Response(ok: true)
        VStack(spacing: 24) {
            Spacer(minLength: 0)
            LeafGauge(fraction: s.total > 0 ? 1 - s.remaining / s.total : 0).frame(width: 190, height: 190)
            VStack(spacing: 4) {
                Text(Fmt.clock(s.remaining)).font(.system(size: 52, weight: .light).monospacedDigit())
                Text("Locked until \(Fmt.time(Date().addingTimeInterval(s.remaining)))").foregroundStyle(Theme.muted)
            }
            ScrollView {
                FlowLayout(spacing: 8) {
                    ForEach(s.apps) { app in
                        HStack(spacing: 7) {
                            Image(nsImage: AppCatalog.icon(for: app)).resizable().frame(width: 20, height: 20)
                            Text(app.name)
                        }
                        .modifier(Pill())
                    }
                    ForEach(s.sites, id: \.self) { site in
                        HStack(spacing: 7) {
                            SiteIcon(site: site, size: 18).padding(1)
                            Text(site)
                        }
                        .modifier(Pill())
                    }
                }
            }
            .frame(maxWidth: 620, maxHeight: 120)
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                Menu("Add time") {
                    Button("15 minutes") { model.addTime(minutes: 15) }
                    Button("30 minutes") { model.addTime(minutes: 30) }
                    Button("1 hour") { model.addTime(minutes: 60) }
                }
                .menuStyle(.button)
                .buttonStyle(SoftButton())
                .fixedSize()
                Button("Add apps or sites") { showAdd = true }.buttonStyle(SoftButton())
                Button("Unlock early") { model.showChallenge = true }.buttonStyle(SoftButton())
            }
            .padding(.bottom, 28)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $showAdd) { AddToLockSheet().environmentObject(model) }
    }
}

/// Wraps children onto as many rows as needed.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var centered = true

    private func rows(_ subviews: Subviews, width: CGFloat) -> [[(Int, CGSize)]] {
        var rows: [[(Int, CGSize)]] = [[]]
        var x: CGFloat = 0
        for (i, view) in subviews.enumerated() {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > width, !rows[rows.count - 1].isEmpty {
                rows.append([])
                x = 0
            }
            rows[rows.count - 1].append((i, size))
            x += size.width + spacing
        }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 600
        let all = rows(subviews, width: width)
        let height = all.reduce(CGFloat(0)) { $0 + ($1.map(\.1.height).max() ?? 0) } + spacing * CGFloat(max(0, all.count - 1))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, width: bounds.width) {
            let rowWidth = row.reduce(CGFloat(0)) { $0 + $1.1.width } + spacing * CGFloat(max(0, row.count - 1))
            let rowHeight = row.map(\.1.height).max() ?? 0
            var x = bounds.minX + (centered ? (bounds.width - rowWidth) / 2 : 0)
            for (i, size) in row {
                subviews[i].place(at: CGPoint(x: x, y: y + (rowHeight - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += rowHeight + spacing
        }
    }
}
