import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct PillWidgets: WidgetBundle {
    var body: some Widget { PillWidget() }
}

struct PillWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PillAttributes.self) { context in
            Dropdown(state: context.state)
                .widgetURL(claudeLink)
        } dynamicIsland: { context in
            DynamicIsland {
                // Only iPhones show this one. Leaving it empty makes every redraw on the Mac faster
                DynamicIslandExpandedRegion(.bottom) { EmptyView() }
            } compactLeading: {
                // The Mac menu bar only draws this slot, so the logo and status share it
                PillFace(state: context.state)
            } compactTrailing: {
                EmptyView()
            } minimal: {
                PillFace(state: context.state)
            }
            .widgetURL(claudeLink)
        }
    }

    /// Clicking the pill goes to the app the chat runs in. Opening the app any other way shows the settings.
    private var claudeLink: URL? { URL(string: "claudelive://claude") }
}
