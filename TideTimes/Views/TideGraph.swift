import SwiftUI
import Foundation

/// A view that displays tide data in a graph format, showing high and low tides with colored indicators.
struct TideGraph: View {
    // MARK: - Properties

    /// The continuous tide data for the curve
    let tideData: [TideData]

    /// The official NOAA extremes for indicators
    let extremeData: [TideData]

    /// The width of the graph
    let width: CGFloat

    /// The height of the graph
    let height: CGFloat

    // STATIONARY CENTER LINE: Current time state
    @State private var currentTime = Date()
    private let timer = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    // Callback to refresh tide data
    let onRefreshData: (() -> Void)?

    // MARK: - Private Properties

    private var minHeight: Double {
        let min = tideData.map { $0.height }.min() ?? 0
        let max = tideData.map { $0.height }.max() ?? 0
        return min == max ? min - 1 : floor(min)
    }

    private var maxHeight: Double {
        let min = tideData.map { $0.height }.min() ?? 0
        let max = tideData.map { $0.height }.max() ?? 0
        return min == max ? max + 1 : ceil(max)
    }

    private var heightRange: Double {
        let range = maxHeight - minHeight
        return range == 0 ? 1 : range
    }

    // STATIONARY CENTER LINE: Show ±12 hours around current time
    private func getStartTime(for currentTime: Date) -> Date {
        // 12 hours before current time
        return currentTime.addingTimeInterval(-12 * 3600)
    }

    private func getEndTime(for currentTime: Date) -> Date {
        // 12 hours after current time
        return currentTime.addingTimeInterval(12 * 3600)
    }

    private var highLowTides: [TideData] {
        // Filter extremes to show only those within the 24-hour window
        let startTime = getStartTime(for: currentTime)
        let endTime = getEndTime(for: currentTime)

        let filteredExtremes = extremeData.filter { extreme in
            let localExtremeTime = convertGMTToLocal(extreme.time)
            let isInRange = localExtremeTime >= startTime && localExtremeTime <= endTime

            // DEBUG: Print filtering details
            print("🔍 EXTREME FILTERING:")
            print("   Type: \(extreme.type.rawValue)")
            print("   GMT Time: \(extreme.time)")
            print("   Local Time: \(localExtremeTime)")
            print("   Window: \(startTime) to \(endTime)")
            print("   In Range: \(isInRange)")

            return isInRange
        }

        print("🔍 FILTERED EXTREMES: \(filteredExtremes.count) out of \(extremeData.count) total")
        return filteredExtremes
    }

    // MARK: - Private Methods

    // STATIONARY CENTER LINE: Position data relative to center (current time)
    private func xPosition(for time: Date, currentTime: Date) -> CGFloat {
        let centerX = width / 2

        // CRITICAL FIX: Convert GMT data time to local time for proper positioning
        let localDataTime = convertGMTToLocal(time)
        let timeOffset = localDataTime.timeIntervalSince(currentTime)
        let secondsPerPixel = (24 * 3600) / Double(width) // 24 hours across full width
        let pixelOffset = CGFloat(timeOffset / secondsPerPixel)

        // DEBUG: Print positioning details
        print("🔧 POSITION DEBUG:")
        print("   GMT Time: \(time)")
        print("   Local Time: \(localDataTime)")
        print("   Current Time: \(currentTime)")
        print("   Time Offset: \(timeOffset) seconds")
        print("   X Position: \(centerX + pixelOffset)")

        return centerX + pixelOffset
    }

    private func yPosition(for heightValue: Double) -> CGFloat {
        let normalizedHeight = (heightValue - minHeight) / heightRange
        return self.height * (1 - CGFloat(normalizedHeight))
    }

    private func hourLines(for currentTime: Date) -> [Date] {
        var lines: [Date] = []
        let calendar = Calendar.current
        let startTime = getStartTime(for: currentTime)
        let endTime = getEndTime(for: currentTime)
        var current = startTime
        while current <= endTime {
            lines.append(current)
            current = calendar.date(byAdding: .hour, value: 1, to: current)!
        }
        print("🔄 GRID REFRESH: Generated \(lines.count) hour lines")
        print("   Current Time: \(currentTime)")
        print("   Start Time: \(startTime)")
        print("   End Time: \(endTime)")
        print("   First Line: \(lines.first ?? Date())")
        print("   Last Line: \(lines.last ?? Date())")
        return lines
    }

    private func hourLabels(for currentTime: Date) -> [(Date, String)] {
        let formatter = DateFormatter()
        formatter.dateFormat = "ha"
        formatter.timeZone = TimeZone.current // Local timezone
        let allHours = hourLines(for: currentTime)
        let labels = allHours.enumerated().compactMap { idx, date in
            return idx % 3 == 0 ? (date, formatter.string(from: date)) : nil
        }
        print("🔄 GRID REFRESH: Generated \(labels.count) hour labels")
        print("   Current Time: \(currentTime)")
        print("   Current Time Formatted: \(formatter.string(from: currentTime))")
        print("   TimeZone: \(TimeZone.current.identifier)")
        print("   GMT Offset: \(TimeZone.current.secondsFromGMT()) seconds")
        if let firstLabel = labels.first {
            print("   First Label: \(firstLabel.1) at \(firstLabel.0)")
        }
        return labels
    }

    // Helper function to convert GMT time to local time
    private func convertGMTToLocal(_ gmtTime: Date) -> Date {
        // EDT (June) = GMT - 4 hours = subtract 14400 seconds
        return gmtTime.addingTimeInterval(-14400)
    }

    // MARK: - Body

    var body: some View {
        ZStack {
            if tideData.isEmpty {
                Text("No data available")
                    .frame(width: width, height: height)
            } else {
                // Horizontal lines (every half foot)
                let lineCount = Int((maxHeight - minHeight) * 2) + 1
                ForEach(0..<lineCount, id: \.self) { i in
                    let value = minHeight + (Double(i) * 0.5)
                    let y = yPosition(for: value)
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: width, y: y))
                    }
                    .stroke(Color.gray.opacity(0.5), style: StrokeStyle(
                        lineWidth: value.truncatingRemainder(dividingBy: 1) == 0 ? 1.5 : 1,
                        dash: value.truncatingRemainder(dividingBy: 1) == 0 ? [] : [5, 2]
                    ))

                    // Only show foot annotations for whole numbers
                    if value.truncatingRemainder(dividingBy: 1) == 0 {
                        Text("\(Int(value)) ft")
                            .font(.caption2)
                            .foregroundColor(.gray)
                            .position(x: 30, y: y - 8)
                    }
                }

                // Vertical hour lines and annotations - FIXED FOR LOCAL TIME
                ForEach(hourLines(for: currentTime), id: \.self) { date in
                    // CRITICAL FIX: Grid lines are already in local time, position them directly
                    let centerX = width / 2
                    let timeOffset = date.timeIntervalSince(currentTime)
                    let secondsPerPixel = (24 * 3600) / Double(width)
                    let pixelOffset = CGFloat(timeOffset / secondsPerPixel)
                    let x = centerX + pixelOffset

                    Path { path in
                        path.move(to: CGPoint(x: x, y: 0))
                        path.addLine(to: CGPoint(x: x, y: height))
                    }
                    .stroke(Color.gray.opacity(0.5), lineWidth: 1)
                    .animation(.easeInOut(duration: 0.3), value: currentTime)
                }

                ForEach(hourLabels(for: currentTime), id: \.0) { (date, label) in
                    // CRITICAL FIX: Grid labels are already in local time, position them directly
                    let centerX = width / 2
                    let timeOffset = date.timeIntervalSince(currentTime)
                    let secondsPerPixel = (24 * 3600) / Double(width)
                    let pixelOffset = CGFloat(timeOffset / secondsPerPixel)
                    let x = centerX + pixelOffset

                    Text(label)
                        .font(.caption2)
                        .foregroundColor(.gray)
                        .position(x: x, y: height + 10)
                        .animation(.easeInOut(duration: 0.3), value: currentTime)
                }

                // Tide curve
                Path { path in
                    guard let first = tideData.first else { return }
                    let firstPoint = CGPoint(x: xPosition(for: first.time, currentTime: currentTime), y: yPosition(for: first.height))
                    path.move(to: firstPoint)

                    for data in tideData.dropFirst() {
                        let point = CGPoint(x: xPosition(for: data.time, currentTime: currentTime), y: yPosition(for: data.height))
                        path.addLine(to: point)
                    }
                }
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .animation(.interpolatingSpring(stiffness: 120, damping: 12), value: tideData)

                // High and low tide indicators with debug info
                ForEach(highLowTides) { data in
                    let x = xPosition(for: data.time, currentTime: currentTime)
                    let y = yPosition(for: data.height)

                    // DEBUG: Print extreme positioning
                    let _ = print("🔴 EXTREME POSITIONING:")
                    let _ = print("   Type: \(data.type.rawValue)")
                    let _ = print("   Time: \(data.time)")
                    let _ = print("   Height: \(String(format: "%.3f", data.height)) ft")
                    let _ = print("   X Position: \(x)")
                    let _ = print("   Y Position: \(y)")
                    let _ = print("   Graph bounds: width=\(width), height=\(height)")

                    Circle()
                        .fill(data.type == .high ? Color.green : Color.red)
                        .frame(width: 10, height: 10)
                        .position(x: x, y: y)
                }

                // STATIONARY RED LINE: Always at center (current time)
                Path { path in
                    let centerX = width / 2
                    path.move(to: CGPoint(x: centerX, y: 0))
                    path.addLine(to: CGPoint(x: centerX, y: height))
                }
                .stroke(Color.red, style: StrokeStyle(lineWidth: 2, dash: [5, 3]))
            }
        }
        .frame(width: width, height: height + 20)
        .id(currentTime.timeIntervalSince1970) // Force view recreation when currentTime changes
        .onReceive(timer) { _ in
            let newTime = Date()
            print("🔄 SYNCHRONIZED REFRESH: Updating currentTime from \(currentTime) to \(newTime)")
            currentTime = newTime

            // CRITICAL FIX: Refresh tide data at the same time as grid
            onRefreshData?()
        }
        .onAppear {
            currentTime = Date()
            print("🔄 GRID REFRESH: Initial currentTime set to \(currentTime)")
        }
    }
}



// MARK: - NOW Table View

struct NOWTable: View {
    let currentTideHeight: Double?

    @State private var currentTime = Date()

    // Timer publisher that fires every minute
    private let timer = Timer.publish(every: 60, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 20) {
            // Title
            Text("Now:")
                .font(.system(size: 18, weight: .bold)) // Increased by 4pt and bold
                .foregroundColor(.primary)

            // Current time
            Text(formatCurrentTime(currentTime))
                .font(.system(size: 18, weight: .bold)) // Increased by 4pt and bold
                .foregroundColor(.secondary)

            // Current tide height from NOAA real-time data
            Text(formatTideHeight(currentTideHeight))
                .font(.system(size: 18, weight: .bold)) // Increased by 4pt and bold
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity) // Center the content
        .onReceive(timer) { _ in
            currentTime = Date()
        }
        .onAppear {
            currentTime = Date()
        }
    }

    // Helper function to format current time for display
    private func formatCurrentTime(_ time: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        formatter.timeZone = TimeZone.current
        return formatter.string(from: time)
    }

    // Helper function to format tide height for display
    private func formatTideHeight(_ height: Double?) -> String {
        guard let height = height else { return "-- ft" }
        return String(format: "%.1f ft", height)
    }
}

// MARK: - Preview

// Preview temporarily disabled due to import issues
// Will be restored after testing the main fix
