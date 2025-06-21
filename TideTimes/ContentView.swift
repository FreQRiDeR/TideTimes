//
//  ContentView.swift
//  TideTimes
//
//  Created by terraMODA on 6/12/25.
//

import SwiftUI

struct ContentView: View {
    @EnvironmentObject var viewModel: TideViewModel
    @State private var searchText = ""
    @State private var isSearching = false
    @FocusState private var isSearchFocused: Bool
    
    var body: some View {
        NavigationView {
            VStack {
                if viewModel.selectedStation == nil {
                    // Welcome screen
                    VStack(spacing: 24) {
                        VStack(spacing: 8) {
                            Text("Welcome to TideTimes")
                                .font(.system(size: 34, weight: .bold, design: .rounded))
                                .foregroundColor(.primary)
                            
                            Text("Get accurate tide predictions for your location")
                                .font(.system(size: 17, weight: .regular, design: .rounded))
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.top, 0)
                        
                        // Search bar
                        HStack {
                            Image(systemName: "magnifyingglass")
                                .foregroundColor(.secondary)
                                .font(.system(size: 17, weight: .medium))
                            
                            TextField("Search for a location", text: $searchText)
                                .textFieldStyle(.plain)
                                .font(.system(size: 17, weight: .regular, design: .rounded))
                                .focused($isSearchFocused)
                                .onChange(of: searchText) { newValue in
                                    viewModel.filterStations(query: newValue)
                                }
                                .onAppear {
                                    if viewModel.allStations.isEmpty {
                                        Task { await viewModel.loadAllStations() }
                                    }
                                }
                            
                            if !searchText.isEmpty {
                                Button(action: {
                                    searchText = ""
                                    isSearchFocused = true
                                }) {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(.secondary)
                                        .font(.system(size: 17, weight: .medium))
                                }
                            }
                        }
                        .padding(12)
                        .background(Color(.systemGray6))
                        .cornerRadius(10)
                        .padding(.horizontal)
                        
                        if viewModel.isLoading {
                            ProgressView()
                                .scaleEffect(1.2)
                                .padding()
                        } else if !viewModel.searchResults.isEmpty {
                            List(viewModel.searchResults) { station in
                                Button(action: {
                                    Task {
                                        await viewModel.selectLocation(station)
                                        isSearchFocused = false
                                    }
                                }) {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(station.name)
                                                .font(.system(size: 17, weight: .medium, design: .rounded))
                                                .foregroundColor(.primary)
                                            Text("Lat: \(station.lat), Lon: \(station.lng)")
                                                .font(.system(size: 13, weight: .regular, design: .rounded))
                                                .foregroundColor(.secondary)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundColor(.secondary)
                                    }
                                    .padding(.vertical, 8)
                                }
                            }
                            .listStyle(.plain)
                            .frame(height: 200)
                        }
                        
                        Button(action: {
                            viewModel.requestLocationPermission()
                        }) {
                            HStack {
                                Image(systemName: "location.fill")
                                    .font(.system(size: 17, weight: .medium))
                                Text("Use Current Location")
                                    .font(.system(size: 17, weight: .medium, design: .rounded))
                            }
                            .padding(.vertical, 12)
                            .padding(.horizontal, 24)
                            .background(Color.accentColor)
                            .foregroundColor(.white)
                            .cornerRadius(12)
                        }
                        .padding(.top, 20)
                    }
                    .padding()
                } else {
                    // Main tide view
                    ScrollView {
                        VStack(spacing: 24) {
                            if let station = viewModel.selectedStation {
                                VStack(spacing: 8) {
                                    Text(station.name)
                                        .font(.system(size: 28, weight: .bold, design: .rounded))
                                        .foregroundColor(.primary)
                                    
                                    Text("Tide Times")
                                        .font(.system(size: 18, weight: .regular, design: .rounded))
                                        .foregroundColor(.secondary)
                                }
                                .padding(.top, -40)

                                // NOW table at the top
                                if !viewModel.tideData.isEmpty {
                                    NOWTable(
                                        currentTideHeight: viewModel.currentTideHeight
                                    )
                                    .padding(.top, 0)
                                }

                                if viewModel.isLoading {
                                    ProgressView()
                                        .scaleEffect(1.2)
                                        .padding()
                                } else if let error = viewModel.error {
                                    Text(error.localizedDescription)
                                        .font(.system(size: 17, weight: .medium, design: .rounded))
                                        .foregroundColor(.red)
                                        .padding()
                                } else {
                                    TideGraph(
                                        tideData: viewModel.tideData,
                                        extremeData: viewModel.extremeData,
                                        width: UIScreen.main.bounds.width - 40,
                                        height: 200,
                                        onRefreshData: {
                                            Task {
                                                await viewModel.fetchTideData()
                                                await viewModel.fetchCurrentTideHeight()
                                            }
                                        }
                                    )
                                    .padding(.horizontal)
                                    
                                    // High and Low tide times (only those plotted on graph)
                                    VStack(alignment: .leading, spacing: 16) {
                                        ForEach(viewModel.exactExtremeTides) { tide in
                                            TideTimeRow(tide: tide)
                                        }
                                    }
                                    .padding()
                                    .background(Color(.systemGray6))
                                    .cornerRadius(16)
                                    .padding(.horizontal)
                                }
                            }
                        }
                    }
                }
            }
            .navigationBarItems(
                leading: Group {
                    if !viewModel.locationHistory.isEmpty {
                        HistoryDropdownMenu()
                            .environmentObject(viewModel)
                    }
                },
                trailing: Group {
                    if viewModel.selectedStation != nil {
                        Button(action: {
                            viewModel.deselectStation()
                            isSearchFocused = true
                        }) {
                            Image(systemName: "mappin.and.ellipse")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundColor(.accentColor)
                                .accessibilityLabel("Change Location")
                        }
                    }
                }
            )
        }
        .onAppear {
            isSearchFocused = true
        }
    }
}

struct TideTimeRow: View {
    let tide: TideData
    
    var body: some View {
        HStack(spacing: 16) {
            Circle()
                .fill(tide.type == .high ? Color.green : Color.red)
                .frame(width: 12, height: 12)
            
            Text(tide.type == .high ? "High Tide" : "Low Tide")
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundColor(.primary)
            
            Spacer()
            
            VStack(alignment: .trailing, spacing: 4) {
                Text("\(tide.height, specifier: "%.1f") ft")
                    .font(.system(size: 17, weight: .medium, design: .rounded))
                    .foregroundColor(.primary)
                
                Text(formatTideTime(tide.time))
                    .font(.system(size: 15, weight: .regular, design: .rounded))
                    .foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color(.systemBackground))
        .cornerRadius(12)
    }

    // Helper function to format tide time in local timezone
    private func formatTideTime(_ gmtTime: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        formatter.timeZone = TimeZone.current

        // Convert GMT time to local time
        let timeZone = TimeZone.current
        let gmtOffset = timeZone.secondsFromGMT(for: gmtTime)
        let localTime = gmtTime.addingTimeInterval(TimeInterval(gmtOffset))

        return formatter.string(from: localTime)
    }
}

struct SearchView: View {
    @EnvironmentObject var viewModel: TideViewModel
    @Environment(\.dismiss) var dismiss
    @State private var searchText = ""

    var body: some View {
        NavigationView {
            Group {
                if viewModel.isLoading {
                    ProgressView("Loading stations...")
                        .font(.system(size: 17, weight: .medium, design: .rounded))
                } else {
                    List {
                        Section {
                            TextField("Search locations...", text: $searchText)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 17, weight: .regular, design: .rounded))
                                .onChange(of: searchText) { newValue in
                                    viewModel.filterStations(query: newValue)
                                }
                                .onAppear {
                                    if viewModel.allStations.isEmpty {
                                        Task { await viewModel.loadAllStations() }
                                    }
                                }
                        }

                        if !viewModel.searchResults.isEmpty {
                            Section {
                                ForEach(viewModel.searchResults) { station in
                                    Button {
                                        Task {
                                            await viewModel.selectLocation(station)
                                            dismiss()
                                        }
                                    } label: {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(station.name)
                                                .font(.system(size: 17, weight: .medium, design: .rounded))
                                                .foregroundColor(.primary)
                                            Text("Lat: \(station.lat), Lon: \(station.lng)")
                                                .font(.system(size: 13, weight: .regular, design: .rounded))
                                                .foregroundColor(.secondary)
                                        }
                                    }
                                }
                            }
                        } else if !searchText.isEmpty {
                            Section {
                                Text("No locations found")
                                    .font(.system(size: 17, weight: .regular, design: .rounded))
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Search Locations")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                    .font(.system(size: 17, weight: .medium, design: .rounded))
                }
            }
        }
    }
}

struct HistoryDropdownMenu: View {
    @EnvironmentObject var viewModel: TideViewModel
    @State private var isShowingHistory = false

    var body: some View {
        Menu {
            Section("Recent Locations") {
                ForEach(viewModel.locationHistory) { station in
                    Button(action: {
                        Task {
                            await viewModel.selectFromHistory(station)
                        }
                    }) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(station.name)
                                .font(.system(size: 15, weight: .medium))
                            Text("Lat: \(String(format: "%.2f", station.lat)), Lon: \(String(format: "%.2f", station.lng))")
                                .font(.system(size: 12, weight: .regular))
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
        } label: {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(.accentColor)
                .accessibilityLabel("Location History")
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(TideViewModel())
}
