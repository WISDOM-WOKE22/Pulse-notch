import AppKit
import PNCore
import PNCalendar

/// F7 wiring: Settings › Calendar → CalendarService; the Join action on the meeting peek.
extension AppDelegate {
    func setUpCalendar() {
        calendar.inCall = { [weak self] in self?.devices.capture.state.isActive ?? false }
        supervisor.register(calendar)
        store.registerActionHandler(prefix: CalendarLogic.peekID) { [weak self] activity, action in
            guard action.id.hasPrefix(CalendarLogic.joinActionPrefix) else { return }
            if let s = activity.content.meta["join"], let url = URL(string: s) { CalendarService.join(url) }
            self?.store.dismissPeek()
        }
        applyCalendarSettings()
        for key in [Settings.ignoreAllDay, Settings.ignoreDeclined, Settings.meetingJoinButton, Settings.hideDuringCalls] {
            let stream = settings.changes(of: key)
            settingsTasks.append(Task { @MainActor [weak self] in for await _ in stream { self?.applyCalendarSettings() } })
        }
        let lead = settings.changes(of: Settings.meetingLeadMinutes)
        settingsTasks.append(Task { @MainActor [weak self] in for await _ in lead { self?.applyCalendarSettings() } })
        let hidden = settings.changes(of: Settings.hiddenCalendars)
        settingsTasks.append(Task { @MainActor [weak self] in for await _ in hidden { self?.applyCalendarSettings() } })
        let off = settings.changes(of: Settings.disabledCategories)
        settingsTasks.append(Task { @MainActor [weak self] in for await _ in off { self?.applyCalendarSettings() } })
    }

    func applyCalendarSettings() {
        var l = calendar.logic
        l.hiddenCalendars = Set(settings[Settings.hiddenCalendars])
        l.ignoreAllDay = settings[Settings.ignoreAllDay]
        l.ignoreDeclined = settings[Settings.ignoreDeclined]
        l.leadMinutes = settings[Settings.meetingLeadMinutes]
        l.joinButton = settings[Settings.meetingJoinButton]
        l.hideDuringCallsActive = settings[Settings.hideDuringCalls]
        if l != calendar.logic { calendar.logic = l }
        // Calendar never asks for access by itself: it runs once access was given (from the module or Settings).
        let on = !settings[Settings.disabledCategories].contains(.calendar)
        supervisor.setEnabled(on, serviceID: calendar.id)
    }
}
