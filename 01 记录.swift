import Foundation
import SwiftUI

struct StudySpan: Codable {
    var start: Date
    var end: Date
}

struct PlanItem: Identifiable, Codable {
    var id = UUID()
    var text = ""
    var done = false
}

enum Period { case week, month }

enum PanelColor: String, CaseIterable, Codable {
    case slate = "雾蓝灰", cream = "暖白", sage = "浅绿", sky = "浅蓝", rose = "浅粉", ink = "深灰"
    var value: Color {
        switch self {
        case .slate: return Color(red: 0.19, green: 0.28, blue: 0.43)
        case .cream: return Color(red: 0.98, green: 0.98, blue: 0.94)
        case .sage: return Color(red: 0.66, green: 0.83, blue: 0.72)
        case .sky: return Color(red: 0.67, green: 0.82, blue: 0.94)
        case .rose: return Color(red: 0.95, green: 0.75, blue: 0.78)
        case .ink: return Color(red: 0.12, green: 0.16, blue: 0.18)
        }
    }
}

struct StudyData: Codable {
    var spans: [StudySpan] = []
    var runningFrom: Date?
    var checkpoint: Date?
    var sessionSeconds: TimeInterval = 0
    var schedule: [String: [String: String]] = [:]
    var plans: [String: [PlanItem]] = [:]
    var tint = PanelColor.slate
    var opacity = 0.63
    var lightText = true
    var appearanceVersion: Int? = 2

    mutating func updatePanelPreferences() -> Bool {
        var changed = false
        if appearanceVersion == nil {
            if tint == .cream && opacity == 0.10 {
                tint = .slate
                opacity = 0.63
            }
            lightText = true
            appearanceVersion = 2
            changed = true
        }
        for day in Array(schedule.keys) {
            guard let previous = schedule[day]?.removeValue(forKey: "17:00–18:00") else { continue }
            let key = "17:00–17:30"
            let current = schedule[day]?[key] ?? ""
            if current.isEmpty {
                schedule[day]?[key] = previous
            } else if !previous.isEmpty && current != previous {
                schedule[day]?[key] = current + "\n" + previous
            }
            changed = true
        }
        return changed
    }

    mutating func pause(at date: Date) {
        guard let start = runningFrom else { return }
        if date > start {
            spans.append(StudySpan(start: start, end: date))
            sessionSeconds += date.timeIntervalSince(start)
        }
        runningFrom = nil
        checkpoint = nil
    }
    func duration(in period: DateInterval, now: Date) -> TimeInterval {
        func overlap(_ start: Date, _ end: Date) -> TimeInterval {
            max(0, min(end, period.end).timeIntervalSince(max(start, period.start)))
        }
        let finished = spans.reduce(0.0) { $0 + overlap($1.start, $1.end) }
        return finished + (runningFrom.map { overlap($0, now) } ?? 0)
    }
}

enum Dates {
    static var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        c.firstWeekday = 2
        return c
    }
    static func key(_ d: Date) -> String {
        let c = cal.dateComponents([.year,.month,.day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    static func day(_ date: Date) -> DateInterval { cal.dateInterval(of: .day, for: date)! }
    static func period(_ p: Period, _ date: Date) -> DateInterval {
        cal.dateInterval(of: p == .week ? .weekOfYear : .month, for: date)!
    }
    static func planKey(_ p: Period, _ d: Date) -> String {
        (p == .week ? "W" : "M") + key(period(p,d).start)
    }
    static func monthWeeks(_ d: Date) -> [DateInterval] {
        let month = period(.month,d)
        var start = month.start
        var result: [DateInterval] = []
        while start < month.end {
            let end = min(period(.week,start).end,month.end)
            result.append(DateInterval(start: start,end: end))
            start = end
        }
        return result
    }
    static func short(_ d: Date) -> String {
        "\(cal.component(.month, from:d))/\(cal.component(.day, from:d))"
    }
}

final class StudyStore: ObservableObject {
    @Published private(set) var data: StudyData
    @Published private(set) var problem: String?
    private let file: URL
    private var readable = true
    init(file: URL) {
        self.file = file
        self.data = StudyData()
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: file.path) {
                self.data = try JSONDecoder().decode(StudyData.self, from: Data(contentsOf: file))
                var changed = data.updatePanelPreferences()
                if data.runningFrom != nil {
                    data.pause(at: data.checkpoint ?? data.runningFrom!)
                    changed = true
                }
                if changed { save() }
            }
        } catch {
            readable = false
            problem = "无法读取学习记录，请检查文件后重新打开应用。"
        }
    }
    private func save() {
        guard readable else { return }
        do {
            try JSONEncoder().encode(data).write(to: file, options: .atomic)
            if problem != nil { problem = nil }
        } catch { problem = "保存失败，请检查磁盘空间。记录暂存于本次运行中。" }
    }
    func edit(_ change: (inout StudyData) -> Void) {
        guard readable else { return }
        change(&data)
        save()
    }
    func toggle(at date: Date) {
        edit {
            if $0.runningFrom == nil { $0.runningFrom = date; $0.checkpoint = date }
            else { $0.pause(at: date) }
        }
    }
    func pause(at date: Date) {
        guard data.runningFrom != nil else { return }
        edit { $0.pause(at: date) }
    }
    func finish(at date: Date) {
        edit { $0.pause(at: date); $0.sessionSeconds = 0 }
    }
    func checkpoint(at date: Date) {
        guard let last = data.checkpoint, date.timeIntervalSince(last) >= 10 else { return }
        edit { $0.checkpoint = date }
    }
    func setSlot(day: String, slot: String, text: String) {
        edit { $0.schedule[day,default: [:]][slot] = text.isEmpty ? nil : text }
    }
}

func timeText(_ seconds: TimeInterval, clock: Bool = false) -> String {
    let s = max(0,Int(seconds))
    if clock { return String(format:"%02d:%02d:%02d",s/3600,(s/60)%60,s%60) }
    if s < 60 && s > 0 { return "\(s) 秒" }
    return s < 3600 ? "\(s/60) 分钟" : "\(s/3600) 小时 \((s/60)%60) 分钟"
}
