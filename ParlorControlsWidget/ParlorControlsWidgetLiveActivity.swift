//
//  ParlorControlsWidgetLiveActivity.swift
//  ParlorControlsWidget
//
//  Created by Mark Hiner on 9/24/25.
//

import ActivityKit
import WidgetKit
import SwiftUI

struct ParlorControlsWidgetAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        // Dynamic stateful properties about your activity go here!
        var emoji: String
    }

    // Fixed non-changing properties about your activity go here!
    var name: String
}

struct ParlorControlsWidgetLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ParlorControlsWidgetAttributes.self) { context in
            // Lock screen/banner UI goes here
            VStack {
                Text("Hello \(context.state.emoji)")
            }
            .activityBackgroundTint(Color.cyan)
            .activitySystemActionForegroundColor(Color.black)

        } dynamicIsland: { context in
            DynamicIsland {
                // Expanded UI goes here.  Compose the expanded UI through
                // various regions, like leading/trailing/center/bottom
                DynamicIslandExpandedRegion(.leading) {
                    Text("Leading")
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text("Trailing")
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text("Bottom \(context.state.emoji)")
                    // more content
                }
            } compactLeading: {
                Text("L")
            } compactTrailing: {
                Text("T \(context.state.emoji)")
            } minimal: {
                Text(context.state.emoji)
            }
            .widgetURL(URL(string: "http://www.apple.com"))
            .keylineTint(Color.red)
        }
    }
}

extension ParlorControlsWidgetAttributes {
    fileprivate static var preview: ParlorControlsWidgetAttributes {
        ParlorControlsWidgetAttributes(name: "World")
    }
}

extension ParlorControlsWidgetAttributes.ContentState {
    fileprivate static var smiley: ParlorControlsWidgetAttributes.ContentState {
        ParlorControlsWidgetAttributes.ContentState(emoji: "😀")
     }
     
     fileprivate static var starEyes: ParlorControlsWidgetAttributes.ContentState {
         ParlorControlsWidgetAttributes.ContentState(emoji: "🤩")
     }
}

#Preview("Notification", as: .content, using: ParlorControlsWidgetAttributes.preview) {
   ParlorControlsWidgetLiveActivity()
} contentStates: {
    ParlorControlsWidgetAttributes.ContentState.smiley
    ParlorControlsWidgetAttributes.ContentState.starEyes
}
