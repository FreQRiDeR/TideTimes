import Foundation
import CoreLocation

// MARK: - NOAA API Response Models

/// NOAA station data structure
struct NOAAStation: Codable {
    let id: String
    let name: String
    let lat: Double
    let lng: Double
    let timezone: String?
}

/// Response structure for NOAA stations list
struct NOAAStationsListResponse: Codable {
    let stations: [NOAAStation]
}

/// NOAA tide prediction data structure
struct NOAAPrediction: Codable {
    let t: String
    let v: String
}

/// Response structure for NOAA tide predictions
struct NOAATideResponse: Codable {
    let predictions: [NOAAPrediction]
}

/// NOAA tide extreme data structure
struct NOAAExtreme: Codable {
    let t: String  // time
    let v: String  // value/height
    let type: String  // "H" for high, "L" for low
}

/// Response structure for NOAA tide extremes
struct NOAAExtremeResponse: Codable {
    let predictions: [NOAAExtreme]
}



/// NOAA real-time water level data structure
struct NOAAWaterLevel: Codable {
    let t: String  // time
    let v: String  // value/height
    let s: String? // sigma (quality)
    let f: String? // flags
    let q: String? // quality
}

/// Response structure for NOAA real-time water levels
struct NOAAWaterLevelResponse: Codable {
    let data: [NOAAWaterLevel]
}

// MARK: - TideService

/// Service responsible for fetching tide data from NOAA API
class TideService: NSObject {
    // MARK: - Properties
    
    private let session: URLSession
    private let baseURL = "https://api.tidesandcurrents.noaa.gov/api/prod/datagetter"
    
    // MARK: - Initialization
    
    override init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        self.session = URLSession(configuration: config)
        super.init()
    }
    
    // MARK: - Public Methods
    
    /// Fetches tide data for a specific station and date
    /// - Parameters:
    ///   - station: The tide station to fetch data for
    ///   - date: The date to fetch data for
    /// - Returns: Array of tide data points
    func fetchTideData(for station: TideStation, date: Date) async throws -> [TideData] {
        // Return ONLY continuous data for curve and current height calculation
        let continuousData = try await fetchTidePredictions(for: station, date: date)

        // DEBUG: Print continuous data summary
        print("📈 NOAA CONTINUOUS DATA:")
        print("📍 Station: \(station.name) (\(station.id))")
        print("🔢 Total continuous points: \(continuousData.count)")
        if let first = continuousData.first, let last = continuousData.last {
            let formatter = DateFormatter()
            formatter.dateFormat = "h:mm a"
            formatter.timeZone = TimeZone.current
            print("⏰ Time range: \(formatter.string(from: first.time)) - \(formatter.string(from: last.time))")
        }
        print(String(repeating: "-", count: 30))

        return continuousData
    }

    func fetchTideExtremeData(for station: TideStation, date: Date) async throws -> [TideData] {
        // Use NOAA's official extreme predictions for reliable high/low times
        let extremeResult = try await fetchTideExtremes(for: station, date: date)

        print("🌊 NOAA OFFICIAL EXTREME TIDES:")
        print("📍 Station: \(station.name) (\(station.id))")
        print("📅 Date: \(date)")
        print("🔢 Total extremes returned: \(extremeResult.predictions.count)")

        var exactExtremes: [TideData] = []
        for extreme in extremeResult.predictions {
            guard let extremeDate = parseNOAADate(extreme.t),
                  let height = Double(extreme.v) else { continue }

            let tideType: TideData.TideType = extreme.type == "H" ? .high : .low
            exactExtremes.append(TideData(time: extremeDate, height: height, type: tideType, isExactExtreme: true))
        }

        let sortedExtremes = exactExtremes.sorted { $0.time < $1.time }

        // Ensure we return exactly 4 tides (2 high, 2 low) for the day
        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: date)
        let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay)!

        let tidesInRange = sortedExtremes.filter { tide in
            tide.time >= startOfDay && tide.time < endOfDay
        }

        let finalTides = Array(tidesInRange.prefix(4))

        print("✅ OFFICIAL NOAA EXTREMES (\(finalTides.count) tides):")
        for (index, tide) in finalTides.enumerated() {
            let formatter = DateFormatter()
            formatter.dateFormat = "h:mm a"
            formatter.timeZone = TimeZone.current
            print("   \(index + 1). \(formatter.string(from: tide.time)) | \(String(format: "%.1f", tide.height)) ft | \(tide.type.rawValue)")
        }
        print(String(repeating: "=", count: 50))

        return finalTides
    }

    /// Calculate high and low tide extremes from actual water level data
    private func calculateExtremesFromActualData(_ data: [TideData]) -> [TideData] {
        guard data.count >= 20 else {
            print("❌ Not enough data points (\(data.count)) to calculate extremes")
            return []
        }

        let sortedData = data.sorted { $0.time < $1.time }
        print("🔍 ANALYZING \(sortedData.count) DATA POINTS FOR EXTREMES:")
        print("📊 Height range: \(String(format: "%.1f", sortedData.map { $0.height }.min() ?? 0)) - \(String(format: "%.1f", sortedData.map { $0.height }.max() ?? 0)) ft")
        print("⏰ Time range: \(sortedData.first?.time ?? Date()) to \(sortedData.last?.time ?? Date())")

        var extremes: [TideData] = []

        // Use a larger window to find significant extremes (about 1 hour of data)
        let windowSize = max(10, sortedData.count / 24) // Roughly 1 hour worth of data points

        for i in windowSize..<(sortedData.count - windowSize) {
            let current = sortedData[i]
            var isLocalMax = true
            var isLocalMin = true

            // Check against all points in the window
            for j in (i - windowSize)...(i + windowSize) {
                if j != i {
                    if sortedData[j].height >= current.height {
                        isLocalMax = false
                    }
                    if sortedData[j].height <= current.height {
                        isLocalMin = false
                    }
                }
            }

            if isLocalMax {
                extremes.append(TideData(time: current.time, height: current.height, type: .high, isExactExtreme: true))
                print("🔺 Found HIGH at \(current.time): \(String(format: "%.3f", current.height)) ft")
            } else if isLocalMin {
                extremes.append(TideData(time: current.time, height: current.height, type: .low, isExactExtreme: true))
                print("🔻 Found LOW at \(current.time): \(String(format: "%.3f", current.height)) ft")
            }
        }

        // Filter to get the most significant extremes spread across the day
        let sortedExtremes = extremes.sorted { $0.time < $1.time }

        // Take up to 4 extremes, ensuring they're spread out
        var finalExtremes: [TideData] = []
        var lastTime: Date?

        for extreme in sortedExtremes {
            if let last = lastTime {
                // Only include if it's at least 3 hours from the last extreme
                if extreme.time.timeIntervalSince(last) >= 3 * 3600 {
                    finalExtremes.append(extreme)
                    lastTime = extreme.time
                }
            } else {
                finalExtremes.append(extreme)
                lastTime = extreme.time
            }

            if finalExtremes.count >= 4 { break }
        }

        print("✅ CALCULATED \(finalExtremes.count) EXTREMES FROM ACTUAL DATA")
        return finalExtremes
    }

    /// Fetches the current real-time tide height for a specific station
    /// - Parameter station: The tide station to fetch current data for
    /// - Returns: Current tide height in feet, or nil if not available
    func fetchCurrentTideHeight(for station: TideStation) async throws -> Double? {
        let now = Date()
        let calendar = Calendar.current

        // Get data from the last hour to ensure we have recent data
        let startTime = calendar.date(byAdding: .hour, value: -1, to: now)!

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyyMMdd HH:mm"
        dateFormatter.timeZone = TimeZone(identifier: "GMT")

        let beginDate = dateFormatter.string(from: startTime)
        let endDate = dateFormatter.string(from: now)

        var components = URLComponents(string: baseURL)!
        components.queryItems = [
            URLQueryItem(name: "station", value: station.id),
            URLQueryItem(name: "begin_date", value: beginDate),
            URLQueryItem(name: "end_date", value: endDate),
            URLQueryItem(name: "product", value: "water_level"), // Real-time water levels
            URLQueryItem(name: "datum", value: "MLLW"),
            URLQueryItem(name: "units", value: "english"),
            URLQueryItem(name: "time_zone", value: "gmt"),
            URLQueryItem(name: "format", value: "json")
        ]

        guard let url = components.url else {
            throw TideError.invalidURL
        }

        do {
            let response: NOAAWaterLevelResponse = try await performRequest(url)

            // Get the most recent water level reading
            if let latestReading = response.data.last,
               let height = Double(latestReading.v) {

                // DEBUG: Print current tide height info
                print("🌊 CURRENT TIDE HEIGHT:")
                print("📍 Station: \(station.name) (\(station.id))")
                print("⏰ Time: \(latestReading.t)")
                print("📏 Height: \(height) ft")
                print("🔍 Quality: \(latestReading.q ?? "N/A")")
                print(String(repeating: "-", count: 30))

                return height
            }
        } catch {
            // If real-time data fails, return nil - NO PREDICTIONS
            print("❌ Real-time data unavailable - no predictions used")
            return nil
        }

        return nil
    }



    /// Searches for tide stations by name
    /// - Parameter query: The search query string
    /// - Returns: Array of matching tide stations
    func searchLocations(query: String) async throws -> [TideStation] {
        var components = URLComponents(string: "https://api.tidesandcurrents.noaa.gov/mdapi/prod/webapi/stations.json")!
        components.queryItems = [
            URLQueryItem(name: "type", value: "tidepredictions"),
            URLQueryItem(name: "format", value: "json")
        ]
        
        guard let url = components.url else {
            throw URLError(.badURL)
        }
        
        let stationResponse: NOAAStationsListResponse = try await performRequest(url)
        
        let filtered = query.isEmpty
            ? stationResponse.stations
            : stationResponse.stations.filter { $0.name.localizedCaseInsensitiveContains(query) }
        
        return filtered.map { station in
            TideStation(
                id: station.id,
                name: station.name,
                lat: station.lat,
                lng: station.lng,
                timezone: station.timezone ?? ""
            )
        }
    }
    
    /// Finds nearby tide stations by coordinates
    /// - Parameters:
    ///   - latitude: The latitude coordinate
    ///   - longitude: The longitude coordinate
    /// - Returns: Array of nearby tide stations
    func findNearbyStations(latitude: Double, longitude: Double) async throws -> [TideStation] {
        // Validate coordinates are within reasonable bounds
        guard latitude >= -90 && latitude <= 90,
              longitude >= -180 && longitude <= 180 else {
            throw TideError.invalidLocation
        }
        
        var components = URLComponents(string: "https://api.tidesandcurrents.noaa.gov/mdapi/prod/webapi/stations.json")!
        components.queryItems = [
            URLQueryItem(name: "type", value: "tidepredictions"),
            URLQueryItem(name: "lat", value: String(latitude)),
            URLQueryItem(name: "lon", value: String(longitude)),
            URLQueryItem(name: "range", value: "25"),
            URLQueryItem(name: "format", value: "json")
        ]
        
        guard let url = components.url else {
            throw TideError.invalidURL
        }
        
        let stationResponse: NOAAStationsListResponse = try await performRequest(url)
        
        // Filter out stations that are too far from the requested location
        let stations = stationResponse.stations.filter { station in
            let stationLocation = CLLocation(latitude: station.lat, longitude: station.lng)
            let userLocation = CLLocation(latitude: latitude, longitude: longitude)
            let distance = stationLocation.distance(from: userLocation) / 1609.34 // Convert meters to miles
            
            // Only include stations within 25 miles
            return distance <= 25
        }
        
        guard !stations.isEmpty else {
            throw TideError.noNearbyStations
        }
        
        return stations.map { station in
            TideStation(
                id: station.id,
                name: station.name,
                lat: station.lat,
                lng: station.lng,
                timezone: station.timezone ?? ""
            )
        }
    }
    
    // MARK: - Private Helper Methods
    
    private func parseNOAADate(_ string: String) -> Date? {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        formatter.timeZone = TimeZone(identifier: "GMT")
        return formatter.date(from: string)
    }
    

    
    /// Fetches tide predictions for smooth graph curve (predictions needed for future)
    /// - Parameters:
    ///   - station: The tide station to fetch data for
    ///   - date: The date to fetch data for
    /// - Returns: Array of predicted tide data points
    private func fetchTidePredictions(for station: TideStation, date: Date) async throws -> [TideData] {
        let calendar = Calendar.current
        let startDate = calendar.startOfDay(for: date)
        let endDate = calendar.date(byAdding: .day, value: 1, to: startDate)!

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyyMMdd"
        let beginDate = dateFormatter.string(from: startDate)
        let endDateStr = dateFormatter.string(from: endDate)

        var components = URLComponents(string: baseURL)!
        components.queryItems = [
            URLQueryItem(name: "station", value: station.id),
            URLQueryItem(name: "begin_date", value: beginDate),
            URLQueryItem(name: "end_date", value: endDateStr),
            URLQueryItem(name: "product", value: "predictions"),
            URLQueryItem(name: "datum", value: "MLLW"),
            URLQueryItem(name: "units", value: "english"),
            URLQueryItem(name: "time_zone", value: "gmt"),
            URLQueryItem(name: "interval", value: "6"), // 6-minute intervals for smooth curve
            URLQueryItem(name: "format", value: "json")
        ]

        guard let url = components.url else {
            throw TideError.invalidURL
        }

        let response: NOAATideResponse = try await performRequest(url)
        return response.predictions.compactMap { prediction in
            guard let date = parseNOAADate(prediction.t),
                  let height = Double(prediction.v) else {
                return nil
            }
            return TideData(time: date, height: height, type: .normal)
        }
    }

    /// Fetches actual water level measurements for a specific station and date
    private func fetchActualWaterLevels(for station: TideStation, date: Date) async throws -> [TideData] {
        let calendar = Calendar.current

        // Get 3 days of data centered on the requested date for complete coverage
        let startDate = calendar.date(byAdding: .day, value: -1, to: date)!
        let endDate = calendar.date(byAdding: .day, value: 2, to: date)!

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyyMMdd HH:mm"
        dateFormatter.timeZone = TimeZone(identifier: "GMT")

        let beginDate = dateFormatter.string(from: startDate)
        let endDateStr = dateFormatter.string(from: endDate)

        var components = URLComponents(string: baseURL)!
        components.queryItems = [
            URLQueryItem(name: "station", value: station.id),
            URLQueryItem(name: "begin_date", value: beginDate),
            URLQueryItem(name: "end_date", value: endDateStr),
            URLQueryItem(name: "product", value: "water_level"), // Actual measurements
            URLQueryItem(name: "datum", value: "MLLW"),
            URLQueryItem(name: "units", value: "english"),
            URLQueryItem(name: "time_zone", value: "gmt"),
            URLQueryItem(name: "format", value: "json")
        ]

        guard let url = components.url else {
            throw TideError.invalidURL
        }

        let response: NOAAWaterLevelResponse = try await performRequest(url)

        print("📊 ACTUAL WATER LEVEL DATA FOR GRAPH:")
        print("📍 Station: \(station.name) (\(station.id))")
        print("📅 Date Range: \(beginDate) to \(endDateStr)")
        print("🔢 Total measurements: \(response.data.count)")

        let measurements: [TideData] = response.data.compactMap { measurement in
            guard let date = parseNOAADate(measurement.t),
                  let height = Double(measurement.v) else {
                return nil
            }
            return TideData(time: date, height: height, type: .normal)
        }

        // If we don't have enough data, throw an error to fall back to predictions
        if measurements.count < 10 { // Need at least 10 data points for extremes calculation
            print("⚠️ Insufficient actual data (\(measurements.count) points), falling back to predictions")
            throw TideError.noNearbyStations // Use existing error type as fallback indicator
        }

        return measurements
    }

    /// Fetches extreme tide data for a specific station and date
    /// - Parameters:
    ///   - station: The tide station to fetch data for
    ///   - date: The date to fetch data for
    /// - Returns: Array of tide extreme points
    private func fetchTideExtremes(for station: TideStation, date: Date) async throws -> NOAAExtremeResponse {
        let calendar = Calendar.current
        let startDate = calendar.startOfDay(for: date)
        let endDate = calendar.date(byAdding: .day, value: 1, to: startDate)!

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyyMMdd"
        let beginDate = dateFormatter.string(from: startDate)
        let endDateStr = dateFormatter.string(from: endDate)

        var components = URLComponents(string: baseURL)!
        components.queryItems = [
            URLQueryItem(name: "station", value: station.id),
            URLQueryItem(name: "begin_date", value: beginDate),
            URLQueryItem(name: "end_date", value: endDateStr),
            URLQueryItem(name: "product", value: "predictions"),
            URLQueryItem(name: "interval", value: "hilo"),
            URLQueryItem(name: "datum", value: "MLLW"),
            URLQueryItem(name: "units", value: "english"),
            URLQueryItem(name: "time_zone", value: "gmt"),
            URLQueryItem(name: "format", value: "json")
        ]

        guard let url = components.url else {
            throw TideError.invalidURL
        }

        return try await performRequest(url)
    }

    private func performRequest<T: Decodable>(_ url: URL) async throws -> T {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd HH:mm"
        dateFormatter.timeZone = TimeZone(identifier: "GMT")

        // DEBUG: Print the API URL being called
        print("🌐 API REQUEST:")
        print("📡 URL: \(url.absoluteString)")

        do {
            let (data, response) = try await session.data(from: url)

            guard let httpResponse = response as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }

            // DEBUG: Print raw JSON response
            print("📥 RAW JSON RESPONSE:")
            print("🔢 Status Code: \(httpResponse.statusCode)")
            print("📊 Data Size: \(data.count) bytes")

            if let jsonString = String(data: data, encoding: .utf8) {
                print("📄 JSON DATA:")
                print(jsonString)
            } else {
                print("❌ Could not convert data to string")
            }
            print(String(repeating: "=", count: 80))

            switch httpResponse.statusCode {
            case 200:
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .custom { decoder in
                    let container = try decoder.singleValueContainer()
                    let dateString = try container.decode(String.self)
                    guard let date = dateFormatter.date(from: dateString) else {
                        throw DecodingError.dataCorruptedError(
                            in: container,
                            debugDescription: "Invalid date format"
                        )
                    }
                    return date
                }
                return try decoder.decode(T.self, from: data)

            case 404:
                throw NSError(
                    domain: "TideService",
                    code: 404,
                    userInfo: [NSLocalizedDescriptionKey: "Station not found"]
                )
            case 429:
                throw NSError(
                    domain: "TideService",
                    code: 429,
                    userInfo: [NSLocalizedDescriptionKey: "Too many requests. Please try again later."]
                )
            default:
                throw NSError(
                    domain: "TideService",
                    code: httpResponse.statusCode,
                    userInfo: [NSLocalizedDescriptionKey: "Server error: \(httpResponse.statusCode)"]
                )
            }
        } catch {
            print("❌ API ERROR: \(error)")
            throw error
        }
    }
}

enum TideError: LocalizedError {
    case invalidURL
    case invalidLocation
    case noNearbyStations
    case noStationSelected
    case locationServicesDenied
    
    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid URL"
        case .invalidLocation:
            return "Invalid location"
        case .noNearbyStations:
            return "No nearby stations found"
        case .noStationSelected:
            return "No station selected"
        case .locationServicesDenied:
            return "Location services are disabled. Please enable them in Settings to use this feature, or select a station manually."
        }
    }
}
