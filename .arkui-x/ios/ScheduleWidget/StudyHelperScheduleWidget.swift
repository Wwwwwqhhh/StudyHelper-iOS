import SwiftUI
import WidgetKit
import AppIntents


private enum WeekSelection {
    static func segmentKind(_ segment: Int) -> String { "StudyHelperScheduleSegment.\(segment)" }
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
        if slot == 0 && !startsNext {
            for segment in 1...5 {
                WidgetCenter.shared.reloadTimelines(ofKind: WeekSelection.segmentKind(segment))
            }
        }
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
    let segment: Int
    private let requestedPage: Int
    fileprivate init(date: Date, snapshot: Snapshot?, nextWeek: Bool = false, startsNext: Bool = false,
                     slot: Int = 0, syncedAt: Date? = nil, segment: Int = 0) {
        self.segment = min(max(segment, 0), 5)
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

    var rows: Int {
        let configured = snapshot?.periods.map(\.section).filter { (1...30).contains($0) }.max() ?? 0
        return max(8, max(configured, blocks.map(\.last).max() ?? 0))
    }
    var segmentStart: Int { segment == 0 ? 1 : (segment - 1) * 6 + 1 }
    var hasSegmentRows: Bool { segmentStart <= rows }
    var segmentHeading: String {
        switch segment {
        case 1: return "白天课表"
        case 2: return "午后／傍晚课表"
        case 3: return "晚间课表"
        case 4, 5: return "延长时段课表"
        default: return nextWeek ? "下周课表" : "本周课表"
        }
    }
    func pageCount(_ pageSize: Int) -> Int {
        if segment > 0 { return 1 }
        if #available(iOSApplicationExtension 17.0, *) { return (rows + pageSize - 1) / pageSize }
        return 1
    }
    func page(_ pageSize: Int) -> Int { min(max(requestedPage, 0), pageCount(pageSize) - 1) }
    func firstRow(_ pageSize: Int) -> Int { segment > 0 ? segmentStart : page(pageSize) * pageSize + 1 }
    func lastRow(_ pageSize: Int) -> Int {
        if segment > 0 { return max(segmentStart, min(rows, segmentStart + 5)) }
        return pageCount(pageSize) == 1 ? rows : min(rows, firstRow(pageSize) + pageSize - 1)
    }
    var hasSegmentCourses: Bool {
        blocks.contains { $0.last >= segmentStart && $0.first <= lastRow(6) }
    }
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
    let segment: Int
    init(nextWeek: Bool = false, slot: Int = 0, segment: Int = 0) {
        self.startsNext = nextWeek; self.slot = slot; self.segment = min(max(segment, 0), 5)
    }
    func placeholder(in context: Context) -> ScheduleEntry {
        ScheduleEntry(date: Date(), snapshot: nil, nextWeek: startsNext, startsNext: startsNext, slot: slot, segment: segment)
    }
    func read(_ date: Date) -> ScheduleEntry {
        let nextWeek = WeekSelection.read(startsNext, slot)
        let group = Bundle.main.object(forInfoDictionaryKey: "StudyHelperAppGroup") as? String ?? ""
        guard let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group),
              let attributes = try? FileManager.default.attributesOfItem(atPath: root.appendingPathComponent("schedule-widget.json").path),
              let size = attributes[.size] as? NSNumber, size.intValue <= 4 * 1024 * 1024,
              let bytes = try? Data(contentsOf: root.appendingPathComponent("schedule-widget.json")),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: bytes), snapshot.valid
        else { return ScheduleEntry(date: date, snapshot: nil, nextWeek: nextWeek, startsNext: startsNext, slot: slot, segment: segment) }
        return ScheduleEntry(date: date, snapshot: snapshot, nextWeek: nextWeek, startsNext: startsNext,
                             slot: slot, syncedAt: attributes[.modificationDate] as? Date, segment: segment)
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
                                 slot: slot, syncedAt: current.syncedAt, segment: segment)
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
    private let gridLine = Color(courseHex: "#E4E6DA")
    private let axisInk = Color(courseHex: "#263C35")
    private let forest = Color(courseHex: "#244B40")
    private let muted = Color(courseHex: "#65766A")
    private var pageSize: Int { family == .systemLarge ? 6 : 2 }
    private var pageCount: Int { entry.pageCount(pageSize) }
    private var page: Int { entry.page(pageSize) }
    private var firstRow: Int { entry.firstRow(pageSize) }
    private var lastRow: Int { entry.lastRow(pageSize) }
    var body: some View {
        if #available(iOS 17.0, *) {
            content.containerBackground(for: .widget) { Color(courseHex: "#F6F5EF") }
        } else {
            content.background(Color(courseHex: "#F6F5EF"))
        }
    }
    private var content: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(entry.segmentHeading)
                    .font(.system(size: family == .systemSmall ? 12 : 16, weight: .bold))
                    .lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                if entry.week > 0 && family != .systemSmall {
                    Text((entry.segment > 0 ? (entry.nextWeek ? "下周 · " : "本周 · ") : "") + "第 \(entry.week) 周")
                        .font(.system(size: 10)).foregroundColor(muted).lineLimit(1).minimumScaleFactor(0.8)
                }
                if #available(iOSApplicationExtension 17.0, *) {
                    Button(intent: UpdateScheduleIntent(startsNext: entry.startsNext, toggle: false, slot: entry.slot)) {
                        Image(systemName: "arrow.clockwise").font(.system(size: 17)).frame(width: 26, height: 28)
                            .rotationEffect(.degrees(Double(entry.refresh) * 360))
                            .animation(.linear(duration: 0.65), value: entry.refresh)
                    }.buttonStyle(.plain).accessibilityLabel("重新读取课表缓存")
                    Button(intent: UpdateScheduleIntent(startsNext: entry.startsNext, toggle: true, slot: entry.slot)) {
                        if family == .systemSmall {
                            Image(systemName: entry.nextWeek ? "chevron.left" : "chevron.right").frame(width: 26, height: 28)
                        } else {
                            Text(entry.nextWeek ? "返回本周" : "查看下周").font(.system(size: 11))
                                .padding(.horizontal, 8).frame(height: 28)
                                .background(Color(courseHex: "#EAF0DF")).cornerRadius(8)
                        }
                    }.buttonStyle(.plain).accessibilityLabel(entry.nextWeek ? "返回本周" : "查看下周")
                }
            }.foregroundColor(forest)
            if entry.segment > 0 && entry.snapshot != nil && entry.week > 0 && !entry.expired && entry.hasSegmentRows {
                HStack(spacing: 4) {
                    Text("第 \(firstRow)–\(lastRow) 节")
                    if !entry.startTime(firstRow).isEmpty || !entry.endTime(lastRow).isEmpty {
                        Text([entry.startTime(firstRow), entry.endTime(lastRow)].filter { !$0.isEmpty }.joined(separator: "–"))
                    }
                    Spacer(minLength: 0)
                    Text(entry.hasSegmentCourses ? "叠放后上下轻扫" : "此时段暂无课程")
                }.font(.system(size: 10)).foregroundColor(muted).lineLimit(1).minimumScaleFactor(0.8)
                    .frame(height: 20)
                weekly
            } else if entry.segment == 0 && !entry.blocks.isEmpty {
                weekly
                if #available(iOSApplicationExtension 17.0, *), pageCount > 1 {
                    Button(intent: UpdateScheduleIntent(startsNext: entry.startsNext, toggle: false,
                        slot: entry.slot, page: (page + 1) % pageCount)) {
                        HStack(spacing: 4) {
                            Spacer(minLength: 0)
                            Text("第 \(firstRow)–\(lastRow) 节 · \(page + 1)/\(pageCount)")
                            Image(systemName: "chevron.down")
                        }.font(.system(size: 10)).foregroundColor(muted).frame(height: 20)
                    }.buttonStyle(.plain).accessibilityLabel("查看后续节次，当前第\(firstRow)至\(lastRow)节，第\(page + 1)页，共\(pageCount)页")
                }
            } else {
                Text(entry.segment > 0 && entry.snapshot != nil && entry.week > 0 && !entry.expired && !entry.hasSegmentRows
                     ? "时间表未设置第\(entry.segmentStart)节及之后的时间" : entry.message)
                    .font(.system(size: 12)).foregroundColor(muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(widgetPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(URL(string: entry.nextWeek ? "studyhelper://schedule/next" : "studyhelper://schedule"))
    }
    private var widgetPadding: CGFloat {
        if #available(iOSApplicationExtension 17.0, *) { return 0 }
        return 12
    }
    private var weekly: some View {
        GeometryReader { geometry in
            let rows = lastRow - firstRow + 1
            let headerHeight: CGFloat = 28
            let capacity = pageCount > 1 ? pageSize : rows
            let height = min(44, max(1, (geometry.size.height - headerHeight) / CGFloat(capacity)))
            HStack(alignment: .top, spacing: 0) {
                VStack(spacing: 0) {
                    Text(family == .systemSmall && entry.week > 0 ? "第 \(entry.week) 周" : "")
                        .font(.system(size: 8)).foregroundColor(muted)
                        .frame(maxWidth: .infinity).frame(height: headerHeight)
                    ForEach(firstRow...lastRow, id: \.self) { section in
                        Text(["\(section)", entry.startTime(section), entry.endTime(section)]
                            .filter { !$0.isEmpty }.joined(separator: "\n"))
                            .font(.system(size: 9)).lineLimit(3).minimumScaleFactor(0.6)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity).frame(height: height).clipped()
                            .accessibilityLabel("第\(section)节，\(entry.startTime(section))至\(entry.endTime(section))")
                    }
                }.frame(width: 28).foregroundColor(axisInk)
                ForEach(0..<7) { day in
                    VStack(spacing: 0) {
                        VStack(spacing: 1) {
                            Text(names[day]).font(.system(size: 10, weight: .medium)).foregroundColor(axisInk)
                            Text(entry.dayLabel(day)).font(.system(size: 8)).foregroundColor(muted)
                        }.frame(maxWidth: .infinity).frame(height: headerHeight)
                        ZStack(alignment: .top) {
                            VStack(spacing: 0) {
                                ForEach(firstRow...lastRow, id: \.self) { _ in
                                    Color.clear.frame(height: height)
                                        .overlay(alignment: .top) { gridLine.frame(height: 0.5) }
                                }
                            }
                            courseCells(day: day, height: height)
                        }.frame(height: CGFloat(rows) * height)
                            .overlay(alignment: .leading) { gridLine.frame(width: 0.5) }
                    }.frame(maxWidth: .infinity)
                        .background(!entry.nextWeek && day == entry.day ? Color(courseHex: "#EAF0DF") : Color.clear)
                        .cornerRadius(5)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .clipped()
        }
    }
    private func courseCells(day: Int, height: CGFloat) -> some View {
        let visible = entry.blocks.filter { $0.day == day && $0.last >= firstRow && $0.first <= lastRow }
        return ForEach(Array(visible.enumerated()), id: \.offset) { _, block in
            let first = max(firstRow, block.first)
            let last = min(lastRow, block.last)
            Text(block.courseDetails).font(.system(size: 12, weight: .medium)).minimumScaleFactor(0.5)
                .lineLimit((last - first + 1) * 5)
                .padding(.horizontal, 2).padding(.vertical, 1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: max(1, CGFloat(last - first + 1) * height - 2), alignment: .center)
                .background(Color(courseHex: block.fill)).foregroundColor(Color(courseHex: block.ink))
                .cornerRadius(5)
                .padding(.horizontal, 1).clipped().offset(y: CGFloat(first - firstRow) * height + 1)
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

private func stackedScheduleConfiguration(segment: Int, title: String, summary: String) -> some WidgetConfiguration {
    StaticConfiguration(kind: WeekSelection.segmentKind(segment), provider: ScheduleProvider(segment: segment)) { entry in
        ScheduleWidgetView(entry: entry)
    }
    .configurationDisplayName(Text(title))
    .description(Text(summary))
    .supportedFamilies([.systemLarge])
}

struct DayScheduleWidget: Widget {
    var body: some WidgetConfiguration {
        stackedScheduleConfiguration(segment: 1, title: "课间学伴·白天课表", summary: "第1–6节。与午后和晚间课表叠放，上下轻扫查看全天课程。")
    }
}

struct AfternoonScheduleWidget: Widget {
    var body: some WidgetConfiguration {
        stackedScheduleConfiguration(segment: 2, title: "课间学伴·午后／傍晚课表", summary: "第7–12节，含傍晚课程。使用与白天课表相同的大号尺寸进行叠放。")
    }
}

struct EveningScheduleWidget: Widget {
    var body: some WidgetConfiguration {
        stackedScheduleConfiguration(segment: 3, title: "课间学伴·晚间课表", summary: "第13–18节，显示已设置的晚间节次；不足18节时显示至实际末节。")
    }
}

struct ExtendedScheduleWidget: Widget {
    var body: some WidgetConfiguration {
        stackedScheduleConfiguration(segment: 4, title: "课间学伴·延长课表19–24节", summary: "时间表超过18节时添加，与其他大号课表叠放，继续查看第19–24节。")
    }
}

struct LateScheduleWidget: Widget {
    var body: some WidgetConfiguration {
        stackedScheduleConfiguration(segment: 5, title: "课间学伴·延长课表25–30节", summary: "时间表超过24节时添加。五张分段课表可覆盖完整的第1–30节。")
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
        DayScheduleWidget()
        AfternoonScheduleWidget()
        EveningScheduleWidget()
        ExtendedScheduleWidget()
        LateScheduleWidget()
    }
}
