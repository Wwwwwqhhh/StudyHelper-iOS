import SwiftUI
import WidgetKit
import AppIntents


private enum WeekSelection {
    static func kind(_ startsNext: Bool) -> String {
        startsNext ? "StudyHelperNextWeekSchedule" : "StudyHelperSchedule"
    }
    static func key(_ startsNext: Bool, _ slot: Int) -> String {
        slot == 0 ? kind(startsNext) : "StudyHelperCustomSchedule.\(slot)"
    }
    static func read(_ startsNext: Bool, _ slot: Int) -> Bool {
        UserDefaults.standard.object(forKey: key(startsNext, slot)) as? Bool ?? startsNext
    }
}

@available(iOSApplicationExtension 17.0, *)
struct UpdateScheduleIntent: AppIntent {
    static var title: LocalizedStringResource = "更新课表组件"
    static var isDiscoverable: Bool { false }
    @Parameter(title: "下周组件") var startsNext: Bool
    @Parameter(title: "切换周次") var toggle: Bool
    @Parameter(title: "组件编号") var slot: Int
    @Parameter(title: "目标页") var page: Int
    init() {}
    init(startsNext: Bool, toggle: Bool, slot: Int, page: Int = -1) {
        self.startsNext = startsNext
        self.toggle = toggle
        self.slot = slot
        self.page = page
    }
    func perform() async throws -> some IntentResult {
        let kind = slot == 0 ? WeekSelection.kind(startsNext) : "StudyHelperCustomSchedule"
        let key = WeekSelection.key(startsNext, slot)
        let defaults = UserDefaults.standard
        if toggle {
            defaults.set(!WeekSelection.read(startsNext, slot), forKey: key)
            defaults.removeObject(forKey: key + ".page")
        } else if page >= 0 {
            defaults.set(page, forKey: key + ".page")
        } else {
            defaults.set((defaults.integer(forKey: key + ".refresh") + 1) % 360, forKey: key + ".refresh")
        }
        WidgetCenter.shared.reloadTimelines(ofKind: kind)
        return .result()
    }
}

private struct Period: Decodable {
    let section: Int
    let startTime: String
    let endTime: String
}
private struct CourseBlock: Decodable {
    let day: Int
    let first: Int
    let last: Int
    let title: String
    let room: String
    let more: Int
    let fill: String
    let ink: String
    let details: String?

    var courseDetails: String {
        let value = details?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !value.isEmpty { return value }
        let basic = [title, room].filter { !$0.isEmpty }.joined(separator: "\n")
        return more > 0 ? basic + "\n另有\(more)门课程" : basic
    }
    var courseTitles: String {
        let names = (details ?? "").components(separatedBy: "\n\n").compactMap { value -> String? in
            let title = value.components(separatedBy: "\n").first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return title.isEmpty ? nil : title
        }
        return names.isEmpty ? title : names.joined(separator: " / ")
    }
}
private struct CourseWeek: Decodable { let week: Int; let blocks: [CourseBlock] }
private struct Snapshot: Decodable {
    let version: Int
    let startDate: String
    let term: String
    let periods: [Period]
    let weeks: [CourseWeek]
    let firstWeek: Int?
    let lastWeek: Int?
    var valid: Bool {
        version == 1 && periods.count <= 30 && weeks.count <= 60 && weeks.allSatisfy { week in
            (1...60).contains(week.week) && week.blocks.count <= 1000 && week.blocks.allSatisfy { block in
                (0..<7).contains(block.day) && (1...30).contains(block.first) &&
                    (block.first...30).contains(block.last) && block.more >= 0
            }
        }
    }
}
struct ScheduleEntry: TimelineEntry {
    let date: Date
    fileprivate let snapshot: Snapshot?
    let nextWeek: Bool
    let startsNext: Bool
    let slot: Int
    let syncedAt: Date?
    let refresh: Int
    private let requestedPage: Int
    fileprivate init(date: Date, snapshot: Snapshot?, nextWeek: Bool = false, startsNext: Bool = false,
                     slot: Int = 0, syncedAt: Date? = nil) {
        self.slot = slot
        self.syncedAt = syncedAt
        let key = WeekSelection.key(startsNext, slot)
        requestedPage = UserDefaults.standard.integer(forKey: key + ".page")
        refresh = UserDefaults.standard.integer(forKey: key + ".refresh")
        self.startsNext = startsNext
        self.date = date; self.snapshot = snapshot; self.nextWeek = nextWeek
    }
    fileprivate var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        value.firstWeekday = 2
        return value
    }
    var focusDate: Date { nextWeek ? calendar.date(byAdding: .day, value: 7, to: date) ?? date : date }
    var week: Int {
        guard let snapshot else { return 0 }
        let format = DateFormatter()
        format.calendar = calendar; format.timeZone = calendar.timeZone
        format.locale = Locale(identifier: "en_US_POSIX"); format.dateFormat = "yyyy-MM-dd"
        guard let start = format.date(from: snapshot.startDate) else { return 0 }
        let today = calendar.startOfDay(for: focusDate)
        let days = calendar.dateComponents([.day], from: start, to: today).day ?? -1
        if days < 0 { return 0 }
        let weekday = (calendar.component(.weekday, from: start) + 5) % 7
        return (days + weekday) / 7 + 1
    }
    var day: Int { (calendar.component(.weekday, from: date) + 5) % 7 }
    fileprivate var blocks: [CourseBlock] { snapshot?.weeks.first(where: { $0.week == week })?.blocks ?? [] }

    var rows: Int { max(8, blocks.map(\.last).max() ?? 8) }
    var pageCount: Int {
        if #available(iOSApplicationExtension 17.0, *) { return (rows + 7) / 8 }
        return 1
    }
    var page: Int { min(max(requestedPage, 0), pageCount - 1) }
    var firstRow: Int { page * 8 + 1 }
    var lastRow: Int { pageCount == 1 ? rows : min(rows, firstRow + 7) }
    var expired: Bool {
        guard let first = snapshot?.firstWeek, let last = snapshot?.lastWeek else { return false }
        return week < first || week > last
    }
    var needsSync: Bool {
        guard let syncedAt else { return true }
        return expired || date.timeIntervalSince(syncedAt) >= 86400
    }
    func dayLabel(_ day: Int) -> String {
        guard let monday = calendar.date(byAdding: .day, value: -self.day, to: focusDate),
              let value = calendar.date(byAdding: .day, value: day, to: monday) else { return "" }
        let format = DateFormatter(); format.timeZone = calendar.timeZone
        format.calendar = calendar; format.locale = Locale(identifier: "en_US_POSIX"); format.dateFormat = "MM/dd"
        return format.string(from: value)
    }
    func startTime(_ section: Int) -> String { snapshot?.periods.first(where: { $0.section == section })?.startTime ?? "" }
    func endTime(_ section: Int) -> String { snapshot?.periods.first(where: { $0.section == section })?.endTime ?? "" }
    var message: String {
        if expired { return "请打开课间学伴同步本周课表" }
        if snapshot == nil { return "打开学伴同步课表" }
        if snapshot?.startDate.isEmpty == true { return "打开学伴导入课表" }
        if week == 0 { return "尚未开学" }
        if blocks.isEmpty { return nextWeek ? "下周暂无课程" : "本周暂无课程" }
        return nextWeek ? "下周当天没有课程" : "今天没有课程"
    }
}
struct ScheduleProvider: TimelineProvider {
    let startsNext: Bool
    let slot: Int
    init(nextWeek: Bool = false, slot: Int = 0) { self.startsNext = nextWeek; self.slot = slot }
    func placeholder(in context: Context) -> ScheduleEntry { ScheduleEntry(date: Date(), snapshot: nil, nextWeek: startsNext, startsNext: startsNext, slot: slot) }
    func read(_ date: Date) -> ScheduleEntry {
        let nextWeek = WeekSelection.read(startsNext, slot)
        let group = Bundle.main.object(forInfoDictionaryKey: "StudyHelperAppGroup") as? String ?? ""
        guard let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group),
              let attributes = try? FileManager.default.attributesOfItem(atPath: root.appendingPathComponent("schedule-widget.json").path),
              let size = attributes[.size] as? NSNumber, size.intValue <= 4 * 1024 * 1024,
              let bytes = try? Data(contentsOf: root.appendingPathComponent("schedule-widget.json")),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: bytes), snapshot.valid
        else { return ScheduleEntry(date: date, snapshot: nil, nextWeek: nextWeek, startsNext: startsNext, slot: slot) }
        return ScheduleEntry(date: date, snapshot: snapshot, nextWeek: nextWeek, startsNext: startsNext,
                             slot: slot, syncedAt: attributes[.modificationDate] as? Date)
    }
    func getSnapshot(in context: Context, completion: @escaping (ScheduleEntry) -> Void) { completion(read(Date())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<ScheduleEntry>) -> Void) {
        completion(timeline())
    }
    func timeline() -> Timeline<ScheduleEntry> {
        let now = Date()
        let current = read(now)

        let entries = [current] + (1...7).compactMap { offset -> ScheduleEntry? in
            guard let date = current.calendar.date(byAdding: .day, value: offset, to: current.calendar.startOfDay(for: now)) else { return nil }
            return ScheduleEntry(date: date, snapshot: current.snapshot, nextWeek: current.nextWeek, startsNext: startsNext,
                                 slot: slot, syncedAt: current.syncedAt)
        }
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(3600)))
    }
}
private extension Color {
    init(courseHex: String) {
        let value = UInt32(courseHex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0xDEEAD6
        self.init(red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255)
    }
}
struct ScheduleWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ScheduleEntry
    private let names = ["一", "二", "三", "四", "五", "六", "日"]
    private let gridLine = Color(courseHex: "#829B8B")
    private let gridBorder = Color(courseHex: "#607D6A")
    private let axisInk = Color(courseHex: "#244738")
    var body: some View {
        if #available(iOS 17.0, *) {
            content.containerBackground(for: .widget) { Color(courseHex: "#F6F5EF") }
        } else {
            content.background(Color(courseHex: "#F6F5EF"))
        }
    }
    private var content: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                Text(entry.nextWeek ? "下周课表" : "本周课表")
                    .font(family == .systemSmall ? .caption.bold() : .headline).lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                if entry.week > 0 && family != .systemSmall { Text("第\(entry.week)周").font(.caption) }
                if #available(iOSApplicationExtension 17.0, *) {
                    if family == .systemLarge && entry.pageCount > 1 {
                        Button(intent: UpdateScheduleIntent(startsNext: entry.startsNext, toggle: false,
                            slot: entry.slot, page: (entry.page + 1) % entry.pageCount)) {
                            Text("\(entry.page + 1)/\(entry.pageCount) ↕").font(.caption).frame(height: 28)
                        }.buttonStyle(.plain).accessibilityLabel("切换节次，当前第\(entry.firstRow)至\(entry.lastRow)节")
                    }
                    Button(intent: UpdateScheduleIntent(startsNext: entry.startsNext, toggle: true, slot: entry.slot)) {
                        if family == .systemSmall {
                            Image(systemName: entry.nextWeek ? "chevron.left" : "chevron.right").frame(width: 26, height: 28)
                        } else {
                            Text(entry.nextWeek ? "返回本周" : "查看下周").font(.caption).frame(height: 28)
                        }
                    }.buttonStyle(.plain).accessibilityLabel(entry.nextWeek ? "返回本周" : "查看下周")
                    Button(intent: UpdateScheduleIntent(startsNext: entry.startsNext, toggle: false, slot: entry.slot)) {
                        Image(systemName: "arrow.clockwise").frame(width: 26, height: 28)
                            .rotationEffect(.degrees(Double(entry.refresh) * 360))
                            .animation(.linear(duration: 0.65), value: entry.refresh)
                    }.buttonStyle(.plain).accessibilityLabel("重新读取课表缓存")
                }
            }.foregroundColor(Color(courseHex: "#244B40"))
            if family == .systemLarge {
                HStack(spacing: 4) {
                    Text(entry.snapshot?.term ?? "").lineLimit(1)
                    Spacer(minLength: 0)
                    if entry.needsSync {
                        Text("点课表打开应用同步").foregroundColor(Color(courseHex: "#864530"))
                    } else if let date = entry.syncedAt {
                        Text("上次同步 \(date, style: .time)")
                    }
                }.font(.caption2).foregroundColor(.secondary)
            }
            if family == .systemLarge && !entry.blocks.isEmpty { weekly }
            else { today }
        }
        .padding(widgetPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(URL(string: entry.nextWeek ? "studyhelper://schedule/next" : "studyhelper://schedule"))
    }
    private var widgetPadding: CGFloat {
        if #available(iOSApplicationExtension 17.0, *) { return 0 }
        return 12
    }
    private var today: some View {
        GeometryReader { geometry in
            let blocks = entry.blocks.filter { $0.day == entry.day }.sorted { $0.first < $1.first }

            let count = max(1, min(family == .systemSmall ? 2 : 3, Int(max(0, geometry.size.height - 34) / 40)))
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Text("\(entry.dayLabel(entry.day)) 周\(names[entry.day])")
                    if entry.needsSync && entry.snapshot != nil {
                        Text("待同步").foregroundColor(Color(courseHex: "#864530"))
                    } else if family == .systemSmall && entry.week > 0 {
                        Text("第\(entry.week)周")
                    }
                }.font(.caption2).foregroundColor(.secondary).lineLimit(1).minimumScaleFactor(0.75)
                if blocks.isEmpty { Text(entry.message).font(.subheadline).foregroundColor(.secondary).lineLimit(2) }
                ForEach(Array(blocks.prefix(count).enumerated()), id: \.offset) { _, block in
                    HStack(alignment: .top, spacing: 6) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(block.first)—\(block.last)节").font(.system(size: 11, weight: .semibold)).lineLimit(1)
                            Text(clockRange(block)).font(.system(size: 10, weight: .medium, design: .monospaced)).lineLimit(1)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(block.courseTitles).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                            Text([block.room, block.more > 0 ? "共\(block.more + 1)门课程" : ""].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.system(size: 10)).lineLimit(1)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.padding(5).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(courseHex: block.fill)).foregroundColor(Color(courseHex: block.ink)).cornerRadius(6)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(courseHex: block.ink).opacity(0.28), lineWidth: 0.75))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(entry.dayLabel(entry.day))，\(entry.startTime(block.first))至\(entry.endTime(block.last))，\(block.courseDetails)")
                }
                if blocks.count > count { Text("还有\(blocks.count - count)个课程时段，点击查看").font(.caption2).lineLimit(1) }
                Spacer(minLength: 0)
            }
        }
    }
    private func clockRange(_ block: CourseBlock) -> String {
        let start = entry.startTime(block.first)
        let end = entry.endTime(block.last)
        if start.isEmpty && end.isEmpty { return "时间未设置" }
        return [start, end].filter { !$0.isEmpty }.joined(separator: "–")
    }
    private var weekly: some View {
        GeometryReader { geometry in
            let rows = entry.lastRow - entry.firstRow + 1
            let headerHeight: CGFloat = 36
            let height = max(1, (geometry.size.height - headerHeight) / CGFloat(rows))
            HStack(alignment: .top, spacing: 0) {
                VStack(spacing: 0) {
                    VStack(spacing: 2) {
                        Text("节次").font(.system(size: 11, weight: .bold))
                        Text("开始 / 结束").font(.system(size: 8.5, weight: .medium))
                    }.frame(maxWidth: .infinity).frame(height: headerHeight)
                        .overlay(alignment: .bottom) { gridLine.frame(height: 1) }
                    ForEach(entry.firstRow...entry.lastRow, id: \.self) { section in
                        HStack(spacing: 3) {
                            Text("\(section)").font(.system(size: 12, weight: .bold, design: .rounded))
                                .frame(width: 15)
                            VStack(alignment: .trailing, spacing: 1) {
                                Text(entry.startTime(section).isEmpty ? "—" : entry.startTime(section))
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                Text(entry.endTime(section).isEmpty ? "—" : entry.endTime(section))
                                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                            }.lineLimit(1)
                        }.frame(maxWidth: .infinity).frame(height: height).clipped()
                            .overlay(alignment: .bottom) {
                                gridLine.frame(height: section.isMultiple(of: 2) ? 1 : 0.5)
                            }
                            .accessibilityLabel("第\(section)节，\(entry.startTime(section))至\(entry.endTime(section))")
                    }
                }.frame(width: 52).foregroundColor(axisInk)
                    .background(Color(courseHex: "#E3ECE3"))
                ForEach(0..<7) { day in
                    VStack(spacing: 0) {
                        VStack(spacing: 1) {
                            Text("周\(names[day])").font(.system(size: 11, weight: .semibold))
                            Text(entry.dayLabel(day)).font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        }.frame(maxWidth: .infinity).frame(height: headerHeight).foregroundColor(axisInk)
                            .background(Color(courseHex: "#EAF0E8"))
                            .overlay(alignment: .bottom) { gridLine.frame(height: 1) }
                        ZStack(alignment: .top) {
                            VStack(spacing: 0) {
                                ForEach(entry.firstRow...entry.lastRow, id: \.self) { section in
                                    Color.clear.frame(height: height)
                                        .overlay(alignment: .bottom) {
                                            gridLine.frame(height: section.isMultiple(of: 2) ? 1 : 0.5)
                                        }
                                }
                            }
                            courseCells(day: day, height: height)
                        }.frame(height: CGFloat(rows) * height)
                    }.frame(maxWidth: .infinity)
                        .background(!entry.nextWeek && day == entry.day ? Color(courseHex: "#EAF0DF") : Color.clear)
                        .overlay(alignment: .leading) { gridLine.frame(width: 0.75) }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(gridBorder, lineWidth: 1.25))
        }
    }
    private func courseCells(day: Int, height: CGFloat) -> some View {
        let visible = entry.blocks.filter { $0.day == day && $0.last >= entry.firstRow && $0.first <= entry.lastRow }
        return ForEach(Array(visible.enumerated()), id: \.offset) { _, block in
            let first = max(entry.firstRow, block.first)
            let last = min(entry.lastRow, block.last)
            Text(block.courseDetails).font(.system(size: 10.5, weight: .medium)).minimumScaleFactor(0.9)
                .lineSpacing(1).lineLimit(max(2, Int((CGFloat(last - first + 1) * height - 8) / 13)))
                .padding(3).frame(maxWidth: .infinity, alignment: .topLeading)
                .frame(height: max(1, CGFloat(last - first + 1) * height - 4), alignment: .topLeading)
                .background(Color(courseHex: block.fill)).foregroundColor(Color(courseHex: block.ink))
                .cornerRadius(4)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color(courseHex: block.ink).opacity(0.28), lineWidth: 0.75))
                .padding(.horizontal, 2).clipped().offset(y: CGFloat(first - entry.firstRow) * height + 2)
                .accessibilityLabel("星期\(names[day])，\(entry.dayLabel(day))，\(entry.startTime(block.first))至\(entry.endTime(block.last))，\(block.courseDetails)")
        }
    }
}
struct StudyHelperScheduleWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "StudyHelperSchedule", provider: ScheduleProvider()) { entry in ScheduleWidgetView(entry: entry) }
            .configurationDisplayName("课间学伴·本周课表").description("查看当前周课表和今天的课程。")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct StudyHelperNextWeekScheduleWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "StudyHelperNextWeekSchedule", provider: ScheduleProvider(nextWeek: true)) { entry in
            ScheduleWidgetView(entry: entry)
        }.configurationDisplayName("课间学伴·下周课表").description("提前查看下周课程安排。")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@available(iOSApplicationExtension 17.0, *)
struct ScheduleOptions: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "独立课表"
    @Parameter(title: "组件编号（不同正整数可独立切周）", default: 1) var number: Int
    @Parameter(title: "默认显示下周", default: false) var nextWeek: Bool
}

@available(iOSApplicationExtension 17.0, *)
struct ConfiguredScheduleProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ScheduleEntry {
        ScheduleEntry(date: Date(), snapshot: nil, slot: 1)
    }
    private func provider(_ options: ScheduleOptions) -> ScheduleProvider {
        ScheduleProvider(nextWeek: options.nextWeek, slot: max(1, options.number))
    }
    func snapshot(for configuration: ScheduleOptions, in context: Context) async -> ScheduleEntry {
        provider(configuration).read(Date())
    }
    func timeline(for configuration: ScheduleOptions, in context: Context) async -> Timeline<ScheduleEntry> {
        provider(configuration).timeline()
    }
}

@available(iOSApplicationExtension 17.0, *)
struct IndependentScheduleWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "StudyHelperCustomSchedule", intent: ScheduleOptions.self,
                               provider: ConfiguredScheduleProvider()) { entry in
            ScheduleWidgetView(entry: entry)
        }.configurationDisplayName("课间学伴·独立课表")
            .description("编辑组件时设置不同编号，即可独立切周和翻页。")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct StudyHelperWidgets: WidgetBundle {
    var body: some Widget {
        StudyHelperScheduleWidget()
        StudyHelperNextWeekScheduleWidget()
        if #available(iOSApplicationExtension 17.0, *) {
            IndependentScheduleWidget()
        }
    }
}
