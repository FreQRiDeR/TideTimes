import Foundation
import SwiftUI
import CoreLocation
import Combine

/// View model responsible for managing tide data and location services
@MainActor
final class TideViewModel: NSObject, ObservableObject {
    // MARK: - Published Properties
    
    /// The current tide data (continuous data for curve and current height)
    @Published private(set) var tideData: [TideData] = []

    /// The official NOAA extremes (4 per day for indicators and list)
    @Published private(set) var extremeData: [TideData] = []
    
    /// The currently selected tide station
    @Published private(set) var selectedStation: TideStation?
    
    /// The current search text
    @Published var searchText = ""
    
    /// The search results for locations
    @Published private(set) var searchResults: [TideStation] = []
    
    /// Loading state indicator
    @Published private(set) var isLoading = false
    
    /// Current error state
    @Published private(set) var error: Error?
    
    /// All available tide stations
    @Published private(set) var allStations: [TideStation] = []

    /// History of successfully viewed locations (last 10)
    @Published private(set) var locationHistory: [TideStation] = []

    /// Only the exact NOAA extreme tides (usually 4 per day) that should be displayed in the list
    /// This returns exactly the same tides that have dots plotted on the graph, filtered to the current local day
    var exactExtremeTides: [TideData] {
        let calendar = Calendar.current
        let now = Date()
        let startOfDay = calendar.startOfDay(for: now)
        let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay)!
        // Filter extremes to only those in the current local day
        return extremeData.filter { $0.time >= startOfDay && $0.time < endOfDay }.sorted { $0.time < $1.time }
    }

    /// The current tide height from NOAA's real-time data
    @Published private(set) var currentTideHeight: Double?
    
    // MARK: - Private Properties
    
    private let tideService: TideService
    private let locationManager: CLLocationManager
    private var cancellables = Set<AnyCancellable>()
    private var isLocationRequested = false
    
    // MARK: - Initialization
    
    override init() {
        self.tideService = TideService()
        self.locationManager = CLLocationManager()
        super.init()
        
        setupLocationManager()
        setupSearchDebounce()
        loadLocationHistory()
        loadLastSelectedStation()
    }
    
    // MARK: - Private Setup
    
    private func setupLocationManager() {
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = 1000 // Update location when user moves 1km
    }
    
    private func setupSearchDebounce() {
        $searchText
            .removeDuplicates()
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] text in
                self?.filterStations(query: text)
            }
            .store(in: &cancellables)
    }
    
    private func loadLastSelectedStation() {
        if let stationData = UserDefaults.standard.data(forKey: "lastSelectedStation"),
           let station = try? JSONDecoder().decode(TideStation.self, from: stationData) {
            Task {
                await selectLocation(station)
            }
        }
    }
    
    private func saveLastSelectedStation(_ station: TideStation) {
        if let stationData = try? JSONEncoder().encode(station) {
            UserDefaults.standard.set(stationData, forKey: "lastSelectedStation")
        }
    }

    private func loadLocationHistory() {
        if let historyData = UserDefaults.standard.data(forKey: "locationHistory"),
           let history = try? JSONDecoder().decode([TideStation].self, from: historyData) {
            locationHistory = history
        }
    }

    private func saveLocationHistory() {
        if let historyData = try? JSONEncoder().encode(locationHistory) {
            UserDefaults.standard.set(historyData, forKey: "locationHistory")
        }
    }

    private func addToHistory(_ station: TideStation) {
        // Remove if already exists to avoid duplicates
        locationHistory.removeAll { $0.id == station.id }

        // Add to beginning of array
        locationHistory.insert(station, at: 0)

        // Keep only last 10 locations
        if locationHistory.count > 10 {
            locationHistory = Array(locationHistory.prefix(10))
        }

        // DEBUG: Print history update
        print("📍 LOCATION HISTORY UPDATED:")
        print("✅ Added: \(station.name) (\(station.id))")
        print("📋 Total history items: \(locationHistory.count)")

        // Save to UserDefaults
        saveLocationHistory()
    }
    
    // MARK: - Public Methods
    
    /// Requests permission to use location services
    func requestLocationPermission() {
        // First check if we have a saved station
        if let stationData = UserDefaults.standard.data(forKey: "lastSelectedStation"),
           let station = try? JSONDecoder().decode(TideStation.self, from: stationData) {
            Task {
                await selectLocation(station)
            }
        }
        
        isLocationRequested = true
        switch locationManager.authorizationStatus {
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
        case .restricted, .denied:
            // Don't show error if we have a saved station
            if UserDefaults.standard.data(forKey: "lastSelectedStation") == nil {
                error = NSError(
                    domain: "TideTimes",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "Location access denied. Please enable location services in Settings to find nearby tide stations, or search for a location manually."]
                )
            }
            isLocationRequested = false
        case .authorizedWhenInUse, .authorizedAlways:
            locationManager.requestLocation()
        @unknown default:
            isLocationRequested = false
            break
        }
    }
    
    /// Fetches tide data for the currently selected station
    func fetchTideData() async {
        guard let station = selectedStation else { return }

        isLoading = true
        error = nil

        do {
            // Fetch both datasets separately
            async let continuousData = tideService.fetchTideData(for: station, date: Date())
            async let extremesData = tideService.fetchTideExtremeData(for: station, date: Date())

            tideData = try await continuousData
            extremeData = try await extremesData
        } catch {
            self.error = error
            tideData = []
            extremeData = []
        }

        isLoading = false
    }

    /// Fetches the current real-time tide height
    func fetchCurrentTideHeight() async {
        guard let station = selectedStation else {
            currentTideHeight = nil
            return
        }

        do {
            currentTideHeight = try await tideService.fetchCurrentTideHeight(for: station)
        } catch {
            print("❌ Failed to fetch current tide height: \(error)")
            // Keep the previous value if fetch fails
        }
    }

    /// Loads all available tide stations
    func loadAllStations() async {
        isLoading = true
        do {
            allStations = try await tideService.searchLocations(query: "")
        } catch {
            self.error = error
        }
        isLoading = false
    }
    
    /// Filters stations based on the search query
    /// - Parameter query: The search query string
    func filterStations(query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            searchResults = []
        } else {
            searchResults = allStations.filter {
                $0.name.localizedCaseInsensitiveContains(trimmed) ||
                $0.id.localizedCaseInsensitiveContains(trimmed)
            }
        }
    }
    
    /// Searches for locations matching the query
    /// - Parameter query: The search query string
    func searchLocations(query: String) async {
        guard !query.isEmpty else {
            searchResults = []
            return
        }
        
        isLoading = true
        error = nil
        
        do {
            searchResults = try await tideService.searchLocations(query: query)
        } catch {
            self.error = error
            searchResults = []
        }
        
        isLoading = false
    }
    
    /// Selects a tide station and fetches its data
    /// - Parameter station: The station to select
    func selectLocation(_ station: TideStation) async {
        selectedStation = station
        saveLastSelectedStation(station)
        searchText = ""
        searchResults = []

        // Fetch both tide data and current height
        await fetchTideData()
        await fetchCurrentTideHeight()

        // Add to history only if data was successfully fetched (no error)
        if error == nil {
            addToHistory(station)
        }
    }
    
    /// Deselects the current station and clears related data
    func deselectStation() {
        selectedStation = nil
        searchText = ""
        searchResults = []
        tideData = []
        extremeData = []
    }

    /// Selects a location from history
    /// - Parameter station: The station from history to select
    func selectFromHistory(_ station: TideStation) async {
        await selectLocation(station)
    }
}

// MARK: - CLLocationManagerDelegate

extension TideViewModel: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            switch manager.authorizationStatus {
            case .authorizedWhenInUse, .authorizedAlways:
                // Only request location if explicitly requested by user
                if isLocationRequested {
                    manager.requestLocation()
                }
            case .denied, .restricted:
                // Don't show error if we have a saved station
                if UserDefaults.standard.data(forKey: "lastSelectedStation") == nil {
                    error = NSError(
                        domain: "TideTimes",
                        code: 1,
                        userInfo: [NSLocalizedDescriptionKey: "Location access denied. Please enable location services in Settings to find nearby tide stations, or search for a location manually."]
                    )
                }
                isLocationRequested = false
            case .notDetermined:
                break
            @unknown default:
                isLocationRequested = false
                break
            }
        }
    }
    
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.first else { return }
        Task { @MainActor in
            do {
                let nearbyStations = try await tideService.findNearbyStations(
                    latitude: location.coordinate.latitude,
                    longitude: location.coordinate.longitude
                )
                if let nearestStation = nearbyStations.first {
                    await selectLocation(nearestStation)
                } else {
                    error = NSError(
                        domain: "TideTimes",
                        code: 2,
                        userInfo: [NSLocalizedDescriptionKey: "No tide stations found near your location. Please try searching for a location manually."]
                    )
                }
            } catch TideError.noNearbyStations {
                error = NSError(
                    domain: "TideTimes",
                    code: 2,
                    userInfo: [NSLocalizedDescriptionKey: "No tide stations found within 25 miles of your location. Please try searching for a location manually."]
                )
            } catch TideError.invalidLocation {
                error = NSError(
                    domain: "TideTimes",
                    code: 3,
                    userInfo: [NSLocalizedDescriptionKey: "Invalid location detected. Please try searching for a location manually."]
                )
            } catch {
                self.error = error
            }
            isLocationRequested = false
        }
        manager.stopUpdatingLocation()
    }
    
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.error = error
            isLocationRequested = false
        }
    }
}

// MARK: - Date Formatting

private let dateFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateStyle = .medium
    formatter.timeStyle = .none
    return formatter
}()