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
    
    /// Fetches tide prediction data for a specific station and date
    /// - Parameters:
    ///   - station: The tide station to fetch data for
    ///   - date: The date to fetch data for
    /// - Returns: Array of tide data points (predictions only)
    func fetchTideData(for station: TideStation, date: Date) async throws -> [TideData] {
        let continuousData = try await fetchTidePredictions(for: station, date: date)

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

    /// Fetches the current real-time tide height for a specific station
    func fetchCurrentTideHeight(for station: TideStation) async throws -> Double? {
        let now = Date()
        let calendar = Calendar.current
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
            URLQueryItem(name: "product", value: "water_level"),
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

            if let latestReading = response.data.last,
               let height = Double(latestReading.v) {

                print("🌊 CURRENT TIDE HEIGHT:")
                print("📍 Station: \(station.name) (\(station.id))")
                print("⏰ Time: \(latestReading.t)")
                print("📏 Height: \(height) ft")
                print("🔍 Quality: \(latestReading.q ?? "N/A")")
                print(String(repeating: "-", count: 30))

                return height
            }
        } catch {
            print("❌ Real-time data unavailable")
            return nil
        }

        return nil
    }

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
    
    func findNearbyStations(latitude: Double, longitude: Double) async throws -> [TideStation] {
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
        
        let stations = stationResponse.stations.filter { station in
            let stationLocation = CLLocation(latitude: station.lat, longitude: station.lng)
            let userLocation = CLLocation(latitude: latitude, longitude: longitude)
            let distance = stationLocation.distance(from: userLocation) / 1609.34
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
            URLQueryItem(name: "interval", value: "6"),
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

        print("🌐 API REQUEST:")
        print("📡 URL: \(url.absoluteString)")

        do {
            let (data, response) = try await session.data(from: url)

            guard let httpResponse = response as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }

            print("📥 RAW JSON RESPONSE:")
            print("🔢 Status Code: \(httpResponse.statusCode)")
            print("📊 Data Size: \(data.count) bytes")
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
