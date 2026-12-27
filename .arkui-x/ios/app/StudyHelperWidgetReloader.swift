import WidgetKit


@_cdecl("StudyHelperReloadWidgets")
public func studyHelperReloadWidgets() {
    WidgetCenter.shared.reloadTimelines(ofKind: "StudyHelperSchedule")
    WidgetCenter.shared.reloadTimelines(ofKind: "StudyHelperNextWeekSchedule")
    if #available(iOS 17.0, *) {
        WidgetCenter.shared.reloadTimelines(ofKind: "StudyHelperCustomSchedule")
    }
}
