import SwiftUI

/// The calendar. Click or drag on an empty time to add a task; drag a task to move it.
struct PlanView: View {
    @EnvironmentObject var planner: Planner
    @EnvironmentObject var notifier: Notifier
    @AppStorage("planShowsDay", store: LP.defaults) private var dayOnly = false
    @State private var anchor = Calendar.current.startOfDay(for: Date())
    @State private var draft: Draft?
    @State private var showTypes = false

    static let hourHeight: CGFloat = 52
    static let gutter: CGFloat = 60

    private var days: [Date] {
        if dayOnly { return [anchor] }
        let week = Calendar.current.dateInterval(of: .weekOfYear, for: anchor)?.start ?? anchor
        return (0..<7).map { Day.add($0, to: week) }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if notifier.denied {
                HStack {
                    Text("Reminders need notifications.")
                    Button("Turn on…") { notifier.openSettings() }.buttonStyle(.link)
                    Spacer()
                }
                .font(.callout)
                .padding(.horizontal, 24)
                .padding(.bottom, 10)
            }
            dayNames
            Rectangle().fill(Theme.line).frame(height: 1)
            ScrollViewReader { proxy in
                ScrollView {
                    WeekGrid(days: days, draft: $draft)
                        .frame(height: Self.hourHeight * 24)
                        .background(alignment: .top) {
                            VStack(spacing: 0) {
                                ForEach(0..<24, id: \.self) { Color.clear.frame(height: Self.hourHeight).id($0) }
                            }
                        }
                }
                .task {
                    // The grid needs a moment to be laid out before it can scroll to the current time.
                    for _ in 0..<2 {
                        proxy.scrollTo(max(0, min(Day.minutes(Date()) / 60 - 2, 14)), anchor: .top)
                        try? await Task.sleep(nanoseconds: 150_000_000)
                    }
                }
                .onChange(of: draft?.task.id) { _ in
                    if let draft, draft.fromButton { proxy.scrollTo(max(0, draft.task.start / 60 - 2), anchor: .top) }
                }
            }
        }
        .sheet(isPresented: $showTypes) { TypesView(types: planner.types) }
        .onAppear { notifier.refresh() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(anchor.formatted(dayOnly ? .dateTime.month(.wide).day().year() : .dateTime.month(.wide).year()))
                .font(.system(size: 24, weight: .semibold))
            IconButton(symbol: "chevron.left", label: "Earlier") { move(-1) }
            Button("Today") { anchor = Calendar.current.startOfDay(for: Date()) }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.leaf)
            IconButton(symbol: "chevron.right", label: "Later") { move(1) }
            Spacer()
            Picker("View", selection: $dayOnly) {
                Text("Day").tag(true)
                Text("Week").tag(false)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Button("Types") { showTypes = true }.buttonStyle(SoftButton())
            Button("New task", action: addFromButton)
                .buttonStyle(PrimaryButton())
                .keyboardShortcut("n")
        }
        .padding(.horizontal, 24)
        .padding(.top, 6)
        .padding(.bottom, 16)
    }

    private var dayNames: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: Self.gutter, height: 1)
            ForEach(days, id: \.self) { day in
                let today = Calendar.current.isDateInToday(day)
                Button {
                    anchor = day
                    dayOnly.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Text(day.formatted(.dateTime.weekday(.abbreviated))).foregroundStyle(Theme.muted)
                        Text(day.formatted(.dateTime.day()))
                            .fontWeight(.semibold)
                            .foregroundStyle(today ? Theme.onLeaf : Theme.ink)
                            .frame(minWidth: 24, minHeight: 24)
                            .background(Circle().fill(today ? Theme.leaf : .clear))
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
            }
        }
        .padding(.trailing, 16)
        .padding(.bottom, 8)
    }

    private func move(_ direction: Int) { anchor = Day.add(direction * (dayOnly ? 1 : 7), to: anchor) }

    private func addFromButton() {
        let today = Calendar.current.startOfDay(for: Date())
        let day = days.contains(today) ? today : days[0]
        let start = day == today ? min((Day.minutes(Date()) / 60 + 1) * 60, 23 * 60) : 9 * 60
        draft = Draft(task: PlanTask(typeID: planner.types[0].id, day: Day.key(day), start: start), day: day, isNew: true, fromButton: true)
    }
}

/// A task being added or edited.
struct Draft: Equatable {
    var task: PlanTask
    var day: Date
    var isNew: Bool
    var fromButton = false
}

/// The visible part of an occurrence on one day. Tasks can run past midnight.
private struct Piece: Identifiable {
    var occurrence: Occurrence
    var from: Int
    var to: Int
    var continued: Bool
    var column = 0
    var columns = 1
    var id: String { occurrence.id + (continued ? "+" : "") }
}

private struct WeekGrid: View {
    @EnvironmentObject var planner: Planner
    var days: [Date]
    @Binding var draft: Draft?
    /// An empty stretch being dragged out: day index, first and last minute.
    @State private var sweep: (day: Int, from: Int, to: Int)?

    private let hour = PlanView.hourHeight
    private let gutter = PlanView.gutter

    var body: some View {
        GeometryReader { geo in
            let width = max(1, (geo.size.width - gutter - 16) / CGFloat(days.count))
            ZStack(alignment: .topLeading) {
                lines(width: width)
                Color.clear
                    .contentShape(Rectangle())
                    .frame(width: width * CGFloat(days.count))
                    .gesture(adding(width: width))
                    .offset(x: gutter)
                ForEach(Array(days.enumerated()), id: \.element) { index, day in
                    ForEach(pieces(on: day)) { piece in
                        let slot = (width - 5) / CGFloat(piece.columns)
                        TaskBlock(piece: piece, dayWidth: width, narrow: slot < 90, draft: $draft)
                            .frame(width: max(8, slot - 2), height: height(piece.from, piece.to))
                            .offset(x: gutter + CGFloat(index) * width + 2 + CGFloat(piece.column) * slot, y: y(piece.from))
                    }
                }
                if let sweep {
                    ghost(sweep.from, sweep.to, width)
                        .offset(x: gutter + CGFloat(sweep.day) * width + 2, y: y(sweep.from))
                }
                if let draft, draft.isNew, let index = days.firstIndex(of: Day.date(draft.task.day)) {
                    ghost(draft.task.start, min(1440, draft.task.start + draft.task.length), width)
                        .popover(isPresented: Binding(get: { self.draft?.isNew == true }, set: { if !$0 { self.draft = nil } }), arrowEdge: .trailing) {
                            TaskEditor(draft: $draft, initial: draft)
                        }
                        .offset(x: gutter + CGFloat(index) * width + 2, y: y(draft.task.start))
                }
                now(width: width)
            }
        }
    }

    private func y(_ minute: Int) -> CGFloat { CGFloat(minute) / 60 * hour }
    private func height(_ from: Int, _ to: Int) -> CGFloat { max(18, y(to - from) - 2) }

    private func lines(width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Canvas { context, size in
                var path = Path()
                for h in 1..<24 {
                    path.move(to: CGPoint(x: gutter, y: CGFloat(h) * hour))
                    path.addLine(to: CGPoint(x: size.width, y: CGFloat(h) * hour))
                }
                for d in days.indices {
                    path.move(to: CGPoint(x: gutter + CGFloat(d) * width, y: 0))
                    path.addLine(to: CGPoint(x: gutter + CGFloat(d) * width, y: size.height))
                }
                context.stroke(path, with: .color(Theme.line), lineWidth: 1)
            }
            ForEach(1..<24, id: \.self) { h in
                Text(Day.at(h * 60, on: days[0]).formatted(.dateTime.hour()))
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
                    .frame(width: gutter - 10, height: 14, alignment: .trailing)
                    .offset(y: CGFloat(h) * hour - 7)
            }
        }
        .accessibilityHidden(true)
    }

    private func now(width: CGFloat) -> some View {
        TimelineView(.everyMinute) { context in
            if let index = days.firstIndex(where: { Calendar.current.isDate($0, inSameDayAs: context.date) }) {
                HStack(spacing: 0) {
                    Circle().frame(width: 7, height: 7)
                    Rectangle().frame(height: 1.5)
                }
                .foregroundStyle(Theme.leaf)
                .frame(width: width + 3, height: 7)
                .offset(x: gutter + CGFloat(index) * width - 3, y: y(Day.minutes(context.date)) - 3.5)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func ghost(_ from: Int, _ to: Int, _ width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(Theme.leaf.opacity(0.25))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.leaf, lineWidth: 1))
            .frame(width: width - 5, height: height(from, to))
            .allowsHitTesting(false)
    }

    private func adding(width: CGFloat) -> some Gesture {
        func minute(_ y: CGFloat) -> Int { min(max(Int(y / hour * 60), 0), 1439) }
        func range(_ v: DragGesture.Value) -> (day: Int, from: Int, to: Int) {
            let day = min(max(Int(v.startLocation.x / width), 0), days.count - 1)
            if abs(v.translation.height) < 6 {
                let from = min(minute(v.startLocation.y) / 30 * 30, 23 * 60)
                return (day, from, from + 60)
            }
            let low = minute(min(v.startLocation.y, v.location.y)) / 15 * 15
            let high = min((minute(max(v.startLocation.y, v.location.y)) / 15 + 1) * 15, 1440)
            return (day, low, high)
        }
        return DragGesture(minimumDistance: 0)
            .onChanged { sweep = range($0) }
            .onEnded { value in
                let r = range(value)
                sweep = nil
                draft = Draft(task: PlanTask(typeID: planner.types[0].id, day: Day.key(days[r.day]), start: r.from, length: r.to - r.from),
                              day: days[r.day], isNew: true)
            }
    }

    private func pieces(on day: Date) -> [Piece] {
        var out = planner.occurrences(on: Day.add(-1, to: day)).filter { $0.task.start + $0.task.length > 1440 }
            .map { Piece(occurrence: $0, from: 0, to: $0.task.start + $0.task.length - 1440, continued: true) }
        out += planner.occurrences(on: day)
            .map { Piece(occurrence: $0, from: $0.task.start, to: min(1440, $0.task.start + $0.task.length), continued: false) }

        // Tasks that overlap share the width of the day.
        var group: [Int] = [], columnEnds: [Int] = [], groupEnd = 0
        func close() {
            for i in group { out[i].columns = columnEnds.count }
            group = []
            columnEnds = []
        }
        for i in out.indices {
            if out[i].from >= groupEnd { close() }
            let column = columnEnds.firstIndex { $0 <= out[i].from } ?? columnEnds.count
            if column == columnEnds.count { columnEnds.append(0) }
            columnEnds[column] = out[i].to
            out[i].column = column
            group.append(i)
            groupEnd = max(groupEnd, out[i].to)
        }
        close()
        return out
    }
}

private struct TaskBlock: View {
    @EnvironmentObject var planner: Planner
    var piece: Piece
    var dayWidth: CGFloat
    /// Too slim for the check circle and time; the right-click menu still marks it done.
    var narrow: Bool
    @Environment(\.colorScheme) private var scheme
    @Binding var draft: Draft?
    @State private var shift = CGSize.zero
    @State private var stretch: CGFloat = 0
    @State private var editing = false

    private var o: Occurrence { piece.occurrence }
    private var minutes: Int { piece.to - piece.from }

    private func snapped(_ points: CGFloat) -> Int { Int((points / PlanView.hourHeight * 4).rounded()) * 15 }

    var body: some View {
        let color = Color(hex: planner.type(o.task.typeID).hex)
        HStack(alignment: .top, spacing: 5) {
            if !piece.continued && !narrow {
                Button { planner.toggleDone(o) } label: {
                    Image(systemName: o.isDone ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 12))
                        .foregroundStyle(color)
                        // Clickable a little beyond the circle itself.
                        .padding(6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(-6)
                .accessibilityLabel(o.isDone ? "Mark not done" : "Mark done")
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(o.task.title).fontWeight(.medium).strikethrough(o.isDone).lineLimit(minutes >= 75 ? 2 : 1)
                if minutes >= 45, !piece.continued, !narrow { Text(Fmt.time(o.start, dated: false)).foregroundStyle(Theme.muted).lineLimit(1) }
            }
            Spacer(minLength: 0)
        }
        .font(.callout)
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 6)
        .padding(.vertical, minutes < 30 ? 0 : 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frame(height: max(18, CGFloat(minutes) / 60 * PlanView.hourHeight - 2 + stretch), alignment: .top)
        .background(RoundedRectangle(cornerRadius: 6).fill(color.opacity(scheme == .dark ? 0.45 : 0.26)).background(RoundedRectangle(cornerRadius: 6).fill(Theme.page)))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(alignment: .bottom) { if !piece.continued && o.task.start + o.task.length <= 1440 { handle } }
        .opacity(o.isDone ? 0.55 : 1)
        .contentShape(Rectangle())
        .onTapGesture { open() }
        .gesture(moving)
        .contextMenu {
            Button(o.isDone ? "Mark not done" : "Mark done") { planner.toggleDone(o) }
        }
        .popover(isPresented: $editing, arrowEdge: .trailing) {
            TaskEditor(draft: .constant(nil), initial: Draft(task: o.task, day: o.day, isNew: false))
        }
        .offset(shift)
        .zIndex(shift == .zero ? 0 : 1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(o.task.title), \(Fmt.time(o.start))")
        .accessibilityAction { open() }
    }

    private func open() {
        draft = nil
        editing = true
    }

    private var moving: some Gesture {
        // Measured in the window: the task's own coordinates move along with it.
        DragGesture(minimumDistance: 5, coordinateSpace: .global)
            .onChanged { v in
                guard !piece.continued else { return }
                // A repeating task keeps its weekdays, so it only moves up and down.
                let days = o.task.repeatDays.isEmpty ? (v.translation.width / dayWidth).rounded() : 0
                shift = CGSize(width: days * dayWidth, height: CGFloat(snapped(v.translation.height)) / 60 * PlanView.hourHeight)
            }
            .onEnded { _ in
                guard !piece.continued else { return }
                var task = o.task
                task.start = min(max(task.start + snapped(shift.height), 0), 1425)
                if task.repeatDays.isEmpty { task.day = Day.key(Day.add(Int((shift.width / dayWidth).rounded()), to: o.day)) }
                shift = .zero
                planner.save(task)
            }
    }

    private var handle: some View {
        Color.clear
            .frame(height: 7)
            .contentShape(Rectangle())
            .onHover { $0 ? NSCursor.resizeUpDown.push() : NSCursor.pop() }
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .global)
                    .onChanged { stretch = CGFloat(max(snapped($0.translation.height), 15 - o.task.length)) / 60 * PlanView.hourHeight }
                    .onEnded { _ in
                        var task = o.task
                        task.length = min(max(15, task.length + snapped(stretch)), 1440 - task.start)
                        stretch = 0
                        planner.save(task)
                    }
            )
            .accessibilityHidden(true)
    }
}

// MARK: - Editor

private struct TaskEditor: View {
    @EnvironmentObject var planner: Planner
    @Environment(\.dismiss) private var dismiss
    @Binding var draft: Draft?
    let initial: Draft

    @State private var task: PlanTask
    @State private var date: Date
    @State private var from: Date
    @State private var to: Date
    @State private var discarded = false
    @FocusState private var titleFocused: Bool

    init(draft: Binding<Draft?>, initial: Draft) {
        _draft = draft
        self.initial = initial
        _task = State(initialValue: initial.task)
        _date = State(initialValue: initial.day)
        let start = Day.at(initial.task.start, on: initial.day)
        _from = State(initialValue: start)
        _to = State(initialValue: start.addingTimeInterval(Double(initial.task.length * 60)))
    }

    private var title: String { task.title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            TextField("Task", text: $task.title)
                .textFieldStyle(.plain)
                .font(.title3.weight(.medium))
                .focused($titleFocused)
                .limited($task.title, to: 80)
                .onSubmit { if !title.isEmpty { finish() } }

            FlowLayout(spacing: 6, centered: false) {
                ForEach(planner.types) { type in
                    let selected = planner.type(task.typeID).id == type.id
                    Button { task.typeID = type.id } label: {
                        HStack(spacing: 6) {
                            Circle().fill(Color(hex: type.hex)).frame(width: 9, height: 9)
                            Text(type.name).lineLimit(1)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(selected ? Color(hex: type.hex).opacity(0.26) : .clear))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                if task.repeatDays.isEmpty { DatePicker("Date", selection: $date, displayedComponents: .date).labelsHidden() }
                HStack(spacing: 8) {
                    DatePicker("Starts", selection: $from, displayedComponents: .hourAndMinute)
                    Text("to").foregroundStyle(Theme.muted)
                    DatePicker("Ends", selection: $to, displayedComponents: .hourAndMinute)
                }
                .labelsHidden()
                .onChange(of: from) { [from] new in to = to.addingTimeInterval(new.timeIntervalSince(from)) }
                if Day.minutes(to) <= Day.minutes(from) {
                    Text(Day.minutes(to) == Day.minutes(from) ? "The end must differ from the start" : "Ends the next day")
                        .font(.callout)
                        .foregroundStyle(Day.minutes(to) == Day.minutes(from) ? Theme.alert : Theme.muted)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Toggle("Repeat", isOn: Binding(
                    get: { !task.repeatDays.isEmpty },
                    set: { task.repeatDays = $0 ? [Calendar.current.component(.weekday, from: date)] : [] }))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                if !task.repeatDays.isEmpty { weekdays }
            }

            Picker("Remind me", selection: $task.remind) {
                Text("At start only").tag(Int?.none)
                ForEach([5, 10, 15, 30, 60], id: \.self) { Text("\(Fmt.span(Double($0 * 60))) before").tag(Int?.some($0)) }
            }

            HStack {
                if !initial.isNew {
                    if initial.task.repeatDays.isEmpty {
                        Button("Delete") { discard { planner.delete(task.id) } }.buttonStyle(.plain).foregroundStyle(Theme.alert)
                    } else {
                        Menu("Delete") {
                            Button("This day") { discard { planner.skip(Occurrence(task: initial.task, day: initial.day, start: from, end: to)) } }
                            Button("Every day") { discard { planner.delete(task.id) } }
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                }
                Spacer()
                Button(initial.isNew ? "Add" : "Done", action: finish)
                    .buttonStyle(PrimaryButton())
                    .disabled(title.isEmpty || Day.minutes(to) == Day.minutes(from))
            }
        }
        .padding(18)
        .frame(width: 300)
        .foregroundStyle(Theme.ink)
        .tint(Theme.leaf)
        .onAppear { titleFocused = initial.isNew }
        // Closing the editor keeps the work, as in Calendar. An untitled new task is dropped.
        .onDisappear(perform: commit)
    }

    private var weekdays: some View {
        let first = Calendar.current.firstWeekday
        return HStack(spacing: 5) {
            ForEach((0..<7).map { ($0 + first - 1) % 7 + 1 }, id: \.self) { day in
                let on = task.repeatDays.contains(day)
                Button {
                    if !on { task.repeatDays.append(day) } else if task.repeatDays.count > 1 { task.repeatDays.removeAll { $0 == day } }
                } label: {
                    Text(Calendar.current.veryShortStandaloneWeekdaySymbols[day - 1])
                        .font(.callout.weight(.medium))
                        .frame(width: 30, height: 30)
                        .foregroundStyle(on ? Theme.onLeaf : Theme.muted)
                        .background(Circle().fill(on ? Theme.leaf : Theme.soft))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Calendar.current.weekdaySymbols[day - 1])
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private func discard(_ action: () -> Void) {
        discarded = true
        action()
        dismiss()
    }

    private func finish() {
        commit()
        discard {}
    }

    private func commit() {
        guard !discarded, !title.isEmpty else { return }
        var result = task
        result.title = title
        result.start = Day.minutes(from)
        let length = (Day.minutes(to) - result.start + 1440) % 1440
        // Closed while start and end matched: keep the length it had.
        result.length = length == 0 ? initial.task.length : length
        // A repeating task keeps the day its series began on.
        if result.repeatDays.isEmpty || initial.task.repeatDays.isEmpty { result.day = Day.key(date) }
        planner.save(result)
        if initial.isNew { Notifier.shared.requestAccess() }
    }
}

// MARK: - Task types

private struct TypesView: View {
    @EnvironmentObject var planner: Planner
    @Environment(\.dismiss) private var dismiss
    @State var types: [TaskType]
    private var names: [String] { types.map { $0.name.trimmingCharacters(in: .whitespaces) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Task types").font(.title3.weight(.semibold))
            ScrollView {
                VStack(spacing: 8) {
                    ForEach($types) { $type in
                        HStack(spacing: 10) {
                            ColorButton(label: "Color for \(type.name)", hex: $type.hex)
                            TextField("Name", text: $type.name).textFieldStyle(.roundedBorder).limited($type.name, to: 24)
                            IconButton(symbol: "xmark", label: "Remove") { types.removeAll { $0.id == type.id } }
                                .disabled(types.count == 1)
                        }
                    }
                }
            }
            .frame(height: 230)
            if names.contains("") || Set(names.map { $0.lowercased() }).count < names.count {
                Text(names.contains("") ? "Every type needs a name" : "Two types have the same name").font(.callout).foregroundStyle(Theme.alert)
            }
            HStack {
                Button("Add type") { types.append(TaskType(name: "", hex: ColorWheel.swatches[types.count % ColorWheel.swatches.count])) }
                    .buttonStyle(SoftButton())
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(SoftButton()).keyboardShortcut(.cancelAction)
                Button("Save") {
                    planner.save(types: types.map { TaskType(id: $0.id, name: $0.name.trimmingCharacters(in: .whitespaces), hex: $0.hex) })
                    dismiss()
                }
                .buttonStyle(PrimaryButton())
                .keyboardShortcut(.defaultAction)
                .disabled(names.contains("") || Set(names.map { $0.lowercased() }).count < names.count)
            }
        }
        .padding(22)
        .frame(width: 400)
        .background(Theme.page)
        .foregroundStyle(Theme.ink)
        .tint(Theme.leaf)
    }
}
