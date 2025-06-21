import Foundation

/// Represents a single tide data point with its time, height, and type.
struct TideData: Identifiable, Codable, Equatable {
    // MARK: - Properties
    
    /// Unique identifier for the tide data point
    let id: UUID
    
    /// The time when this tide measurement was taken
    let time: Date
    
    /// The height of the tide in feet
    let height: Double
    
    /// The type of tide (high, low, or normal)
    var type: TideType

    /// Whether this is an exact extreme from NOAA (true) or interpolated data (false)
    let isExactExtreme: Bool
    
    // MARK: - Types
    
    /// Represents the type of tide measurement
    enum TideType: String, Codable, Equatable {
        case high = "High"
        case low = "Low"
        case normal = "Normal"
    }
    
    // MARK: - Coding Keys
    
    private enum CodingKeys: String, CodingKey {
        case id
        case time
        case height
        case type
        case isExactExtreme
    }
    
    // MARK: - Initialization
    
    /// Creates a new tide data point with the specified values
    /// - Parameters:
    ///   - id: Unique identifier (defaults to a new UUID)
    ///   - time: The time of the measurement
    ///   - height: The height in feet
    ///   - type: The type of tide
    ///   - isExactExtreme: Whether this is an exact extreme from NOAA
    init(id: UUID = UUID(), time: Date, height: Double, type: TideType, isExactExtreme: Bool = false) {
        self.id = id
        self.time = time
        self.height = height
        self.type = type
        self.isExactExtreme = isExactExtreme
    }
    
    /// Creates a tide data point from a decoder
    /// - Parameter decoder: The decoder to read from
    /// - Throws: DecodingError if the data is invalid
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? container.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        self.time = try container.decode(Date.self, forKey: .time)
        self.height = try container.decode(Double.self, forKey: .height)
        self.type = try container.decode(TideType.self, forKey: .type)
        self.isExactExtreme = (try? container.decodeIfPresent(Bool.self, forKey: .isExactExtreme)) ?? false
    }
}

// MARK: - Equatable

extension TideData {
    static func == (lhs: TideData, rhs: TideData) -> Bool {
        lhs.id == rhs.id &&
        lhs.time == rhs.time &&
        lhs.height == rhs.height &&
        lhs.type == rhs.type
    }
}

// MARK: - Response Types

/// Response structure for tide data API calls
struct TideResponse: Codable {
    let status: Int
    let heights: [TideData]
    let extremes: [TideData]
}

/// Represents a geographical location
struct Location: Identifiable, Codable, Equatable {
    // MARK: - Properties
    
    /// Unique identifier for the location
    let id: UUID
    
    /// Name of the location
    let name: String
    
    /// Latitude coordinate
    let latitude: Double
    
    /// Longitude coordinate
    let longitude: Double
    
    // MARK: - Equatable
    
    static func == (lhs: Location, rhs: Location) -> Bool {
        lhs.id == rhs.id &&
        lhs.name == rhs.name &&
        lhs.latitude == rhs.latitude &&
        lhs.longitude == rhs.longitude
    }
}

struct TideStation: Codable, Equatable, Identifiable {
    let id: String
    let name: String
    let lat: Double
    let lng: Double
    let timezone: String?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case lat
        case lng
        case timezone
    }
}
