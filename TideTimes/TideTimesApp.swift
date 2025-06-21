//
//  TideTimesApp.swift
//  TideTimes
//
//  Created by terraMODA on 6/12/25.
//

import SwiftUI

@main
struct TideTimesApp: App {
    @StateObject private var viewModel = TideViewModel()
    
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(viewModel)
        }
    }
}
