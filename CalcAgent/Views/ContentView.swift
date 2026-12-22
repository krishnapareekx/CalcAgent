//
//  ContentView.swift
//  CalcAgent
//
//  Root view. Shows HomeView inside a navigation stack
//  (the Phase 1 setup check is now reachable from HomeView).
//
//  Folder in Xcode: CalcAgent/Views/
//  Target membership: CalcAgent
//

import SwiftUI

struct ContentView: View {
    var body: some View {
        NavigationStack {
            HomeView()
        }
    }
}

#Preview {
    ContentView()
        .environment(AppModel())
}
