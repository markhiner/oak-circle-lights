//
//  ParlorControlsWidgetBundle.swift
//  ParlorControlsWidget
//
//  Created by Mark Hiner on 9/24/25.
//

import WidgetKit
import SwiftUI

@main
struct ParlorControlsWidgetBundle: WidgetBundle {
    @WidgetBundleBuilder
    var body: some Widget {
        ParlorControlsWidget()
        ParlorControlsWidgetControl()
        ParlorControlsWidgetLiveActivity()
    }
}

