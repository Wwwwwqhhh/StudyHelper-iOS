import WidgetKit


@_cdecl("StudyHelperReloadWidgets")
public func studyHelperReloadWidgets() {
    WidgetCenter.shared.reloadTimelines(ofKind: "StudyHelperSchedule")
    WidgetCenter.shared.reloadTimelines(ofKind: "StudyHelperNextWeekSchedule")
    for segment in 1...5 {
        WidgetCenter.shared.reloadTimelines(ofKind: "StudyHelperScheduleSegment.\(segment)")
    }
    if #available(iOS 17.0, *) {
        WidgetCenter.shared.reloadTimelines(ofKind: "StudyHelperCustomSchedule")
    }
}
