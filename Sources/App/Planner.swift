import Foundation

/// Where LeafPlan keeps its files for this user.
enum Store {
    static let folder: URL = {
        let url = LP.testRoot.map { URL(fileURLWithPath: $0 + "/user") }
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("LeafPlan")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()
}

struct TaskType: Codable, Identifiable, Hashable {
    var id = UUID().uuidString
    var name: String
    var hex: String
}

struct PlanTask: Codable, Identifiable, Hashable {
    var id = UUID().uuidString
    var title = ""
    var typeID: String
    /// First (or only) day, as yyyy-MM-dd.
    var day: String
    /// Minutes after midnight.
    var start: Int
    var length = 60
    /// Weekdays it repeats on, 1 = Sunday. Empty means it happens once.
    var repeatDays: [Int] = []
    /// Minutes of notice before it starts; nil for none.
    var remind: Int? = 10
    var skipped: [String] = []
    var done: [String] = []
}

/// One task on one day.
struct Occurrence: Identifiable, Hashable {
    var task: PlanTask
    var day: Date
    var start: Date
    var end: Date
    var key: String { Day.key(day) }
    var id: String { task.id + "|" + key }
    var isDone: Bool { task.done.contains(key) }
}

enum Day {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    static func key(_ date: Date) -> String { formatter.string(from: date) }
    static func date(_ key: String) -> Date { Calendar.current.startOfDay(for: formatter.date(from: key) ?? Date()) }
    static func add(_ days: Int, to date: Date) -> Date { Calendar.current.date(byAdding: .day, value: days, to: date)! }
    static func at(_ minutes: Int, on day: Date) -> Date {
        Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day)
            ?? day.addingTimeInterval(Double(minutes * 60))
    }
    static func minutes(_ date: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
}

@MainActor
final class Planner: ObservableObject {
    static let shared = Planner()

    private struct File: Codable {
        var types: [TaskType]
        var tasks: [PlanTask]
    }

    @Published private(set) var types: [TaskType] = []
    @Published private(set) var tasks: [PlanTask] = []

    private let file = Store.folder.appendingPathComponent("plan.json")
    private var timer: Timer?
    private var lastTick = Date()
    private var scheduledOn = ""

    private init() {
        if let data = try? Data(contentsOf: file) {
            if let saved = try? JSONDecoder().decode(File.self, from: data) {
                types = saved.types
                tasks = saved.tasks
            } else {
                // Keep an unreadable plan instead of writing over it.
                let aside = Store.folder.appendingPathComponent("plan-unreadable-\(Int(Date().timeIntervalSince1970)).json")
                try? FileManager.default.moveItem(at: file, to: aside)
            }
        }
        if types.isEmpty {
            types = [TaskType(name: "Study", hex: "3F8F57"), TaskType(name: "Class", hex: "3C7FB8"),
                     TaskType(name: "Exercise", hex: "D9822B"), TaskType(name: "Personal", hex: "9A62B5")]
        }
    }

    func run() {
        Notifier.shared.schedule(upcoming())
        scheduledOn = Day.key(Date())
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    private func tick() {
        let now = Date()
        defer { lastTick = now }
        if Day.key(now) != scheduledOn {
            scheduledOn = Day.key(now)
            Notifier.shared.schedule(upcoming())
        }
        // After sleep, a start from a while ago is no longer worth asking about.
        let since = max(lastTick, now.addingTimeInterval(-600))
        let started = [Day.add(-1, to: now), now].flatMap { occurrences(on: $0) }
            .filter { $0.start > since && $0.start <= now && $0.end > now && !$0.isDone }
        if let latest = started.max(by: { $0.start < $1.start }) { Panels.shared.askToLock(for: latest) }
    }

    private func changed() {
        do {
            try JSONEncoder().encode(File(types: types, tasks: tasks)).write(to: file, options: .atomic)
        } catch {
            AppModel.shared.errorMessage = "Your plan could not be saved. \(error.localizedDescription)"
        }
        Notifier.shared.schedule(upcoming())
    }

    // MARK: Reading

    func type(_ id: String) -> TaskType { types.first { $0.id == id } ?? types[0] }

    func occurrences(on date: Date) -> [Occurrence] {
        let day = Calendar.current.startOfDay(for: date), key = Day.key(day)
        let weekday = Calendar.current.component(.weekday, from: day)
        return tasks.compactMap { task in
            let happens = task.repeatDays.isEmpty ? task.day == key : task.day <= key && task.repeatDays.contains(weekday)
            guard happens, !task.skipped.contains(key) else { return nil }
            let start = Day.at(task.start, on: day)
            return Occurrence(task: task, day: day, start: start, end: start.addingTimeInterval(Double(task.length * 60)))
        }
        .sorted { $0.start < $1.start }
    }

    func occurrence(id: String) -> Occurrence? {
        guard let key = id.split(separator: "|").last else { return nil }
        return occurrences(on: Day.date(String(key))).first { $0.id == id }
    }

    /// The next two weeks, for scheduling reminders.
    func upcoming() -> [Occurrence] {
        (0..<14).flatMap { occurrences(on: Day.add($0, to: Date())) }.filter { $0.start > Date() && !$0.isDone }
    }

    // MARK: Editing

    func save(_ task: PlanTask) {
        if let i = tasks.firstIndex(where: { $0.id == task.id }) {
            guard tasks[i] != task else { return }
            tasks[i] = task
        } else {
            tasks.append(task)
        }
        changed()
    }

    func delete(_ id: String) {
        tasks.removeAll { $0.id == id }
        changed()
    }

    func skip(_ o: Occurrence) {
        guard let i = tasks.firstIndex(where: { $0.id == o.task.id }) else { return }
        tasks[i].skipped.append(o.key)
        changed()
    }

    func toggleDone(_ o: Occurrence) {
        guard let i = tasks.firstIndex(where: { $0.id == o.task.id }) else { return }
        if o.isDone { tasks[i].done.removeAll { $0 == o.key } } else { tasks[i].done.append(o.key) }
        changed()
    }

    func save(types new: [TaskType]) {
        guard !new.isEmpty, new != types else { return }
        types = new
        // Tasks of a removed type move to the first one.
        for i in tasks.indices where !new.contains(where: { $0.id == tasks[i].typeID }) { tasks[i].typeID = new[0].id }
        changed()
    }
}
