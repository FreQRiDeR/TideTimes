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

    private func getStartTime(for currentTime: Date) -> Date {
        // Returns midnight of the current local day
        let calendar = Calendar.current
        return calendar.startOfDay(for: currentTime)
    }

    private func getEndTime(for currentTime: Date) -> Date {
        // Returns midnight of the next local day
        let calendar = Calendar.current
        return calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: currentTime))!
    }

    private var highLowTides: [TideData] {
        // Filter extremes to show only those within the 24-hour window
        let startTime = getStartTime(for: currentTime)
        let endTime = getEndTime(for: currentTime)

        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        formatter.timeZone = TimeZone.current

        print("🔍 FILTERING WINDOW:")
        print("   Start: \(formatter.string(from: startTime))")
        print("   End: \(formatter.string(from: endTime))")
        print("   Current: \(formatter.string(from: currentTime))")
        print("   Timezone: \(TimeZone.current.identifier) (GMT\(TimeZone.current.secondsFromGMT()/3600))")

        let filteredExtremes = extremeData.filter { extreme in
            // Convert GMT to local time for filtering
            let localExtremeTime = convertGMTToLocal(extreme.time)
            let isInRange = localExtremeTime >= startTime && localExtremeTime < endTime

            print("   \(extreme.type.rawValue): GMT=\(extreme.time), Local=\(formatter.string(from: localExtremeTime)), InRange=\(isInRange)")

            return isInRange
        }

        print("🔍 FILTERED EXTREMES: \(filteredExtremes.count) out of \(extremeData.count) total")
        for extreme in filteredExtremes {
            let localTime = convertGMTToLocal(extreme.time)
            print("   \(extreme.type.rawValue): \(formatter.string(from: localTime)) - \(String(format: "%.1f", extreme.height)) ft")
        }
        
        return filteredExtremes
    }

    // MARK: - Private Methods

    // Position data on graph - the graph shows a full 24-hour day from midnight to midnight
    private func xPosition(for time: Date, currentTime: Date) -> CGFloat {
        let startTime = getStartTime(for: currentTime) // Midnight today
        let endTime = getEndTime(for: currentTime)     // Midnight tomorrow
        
        // Convert GMT data time to local time
        let localDataTime = convertGMTToLocal(time)
        
        // Calculate position as fraction of the full day
        let totalDaySeconds = endTime.timeIntervalSince(startTime) // Should be 86400 (24 hours)
        let timeFromStart = localDataTime.timeIntervalSince(startTime)
        let fraction = timeFromStart / totalDaySeconds
        
        return width * CGFloat(fraction)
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
        return lines
    }

    private func hourLabels(for currentTime: Date) -> [(Date, String)] {
        let formatter = DateFormatter()
        formatter.dateFormat = "ha"
        formatter.timeZone = TimeZone.current
        let allHours = hourLines(for: currentTime)
        let labels = allHours.enumerated().compactMap { idx, date in
            return idx % 3 == 0 ? (date, formatter.string(from: date)) : nil
        }
        return labels
    }

    // Helper function to convert GMT time to local time
    private func convertGMTToLocal(_ gmtTime: Date) -> Date {
        // NOAA returns times in GMT timezone, but they represent the LOCAL time at the station
        // We just need to add the timezone offset
        let offset = TimeZone.current.secondsFromGMT(for: gmtTime)
        let localTime = gmtTime.addingTimeInterval(TimeInterval(offset))
        return localTime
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
                            .position(x: 18, y: y - 8)
                    }
                }

                // Vertical hour lines
                ForEach(hourLines(for: currentTime), id: \.self) { date in
                    let x = xPosition(for: date, currentTime: currentTime)

                    Path { path in
                        path.move(to: CGPoint(x: x, y: 0))
                        path.addLine(to: CGPoint(x: x, y: height))
                    }
                    .stroke(Color.gray.opacity(0.5), lineWidth: 1)
                    .animation(.easeInOut(duration: 0.3), value: currentTime)
                }

                // Hour labels
                ForEach(hourLabels(for: currentTime), id: \.0) { (date, label) in
                    let x = xPosition(for: date, currentTime: currentTime)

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

                // High and low tide indicators
                ForEach(highLowTides) { data in
                    let x = xPosition(for: data.time, currentTime: currentTime)
                    let y = yPosition(for: data.height)

                    Circle()
                        .fill(data.type == .high ? Color.green : Color.red)
                        .frame(width: 10, height: 10)
                        .position(x: x, y: y)
                }

                // RED LINE: Current time indicator
                let localNow = Date()
                let nowX = xPosition(for: localNow, currentTime: currentTime)
                Path { path in
                    path.move(to: CGPoint(x: nowX, y: 0))
                    path.addLine(to: CGPoint(x: nowX, y: height))
                }
                .stroke(Color.red, style: StrokeStyle(lineWidth: 2, dash: [5, 3]))

                // White dot at current tide height
                let (closestBefore, closestAfter) = nearestTidePoints(to: localNow)
                if let before = closestBefore, let after = closestAfter {
                    // Linear interpolation for current tide height
                    let beforeLocal = convertGMTToLocal(before.time)
                    let afterLocal = convertGMTToLocal(after.time)
                    let total = afterLocal.timeIntervalSince(beforeLocal)
                    let elapsed = localNow.timeIntervalSince(beforeLocal)
                    let ratio = total > 0 ? elapsed / total : 0
                    let interpolatedHeight = before.height + (after.height - before.height) * ratio
                    let x = nowX
                    let y = yPosition(for: interpolatedHeight)
                    
                    let _ = {
                        print("📍 CURRENT HEIGHT INTERPOLATION:")
                        print("   Before: \(String(format: "%.1f", before.height)) ft at \(beforeLocal)")
                        print("   After: \(String(format: "%.1f", after.height)) ft at \(afterLocal)")
                        print("   Interpolated: \(String(format: "%.1f", interpolatedHeight)) ft")
                    }()
                    
                    Circle()
                        .fill(Color.white)
                        .frame(width: 10, height: 10)
                        .overlay(Circle().stroke(Color.accentColor, lineWidth: 2))
                        .position(x: x, y: y)
                }
            }
        }
        .frame(width: width, height: height + 20)
        .clipped() // Prevent content from drawing outside bounds
        .id(currentTime.timeIntervalSince1970)
        .onReceive(timer) { _ in
            let newTime = Date()
            print("🔄 SYNCHRONIZED REFRESH: Updating currentTime from \(currentTime) to \(newTime)")
            currentTime = newTime
            onRefreshData?()
        }
        .onAppear {
            currentTime = Date()
            print("🔄 GRID REFRESH: Initial currentTime set to \(currentTime)")
        }
    }

    // Helper to find the two closest tideData points around a given time
    private func nearestTidePoints(to time: Date) -> (TideData?, TideData?) {
        // Convert current local time to GMT to match against GMT tide data
        let gmtTime = convertLocalToGMT(time)
        let sorted = tideData.sorted { $0.time < $1.time }
        let before = sorted.last(where: { $0.time <= gmtTime })
        let after = sorted.first(where: { $0.time >= gmtTime })
        return (before, after)
    }
    
    // Helper to convert local time to GMT
    private func convertLocalToGMT(_ localTime: Date) -> Date {
        // Convert local time back to GMT by subtracting the offset
        let offset = TimeZone.current.secondsFromGMT(for: localTime)
        let gmtTime = localTime.addingTimeInterval(TimeInterval(-offset))
        return gmtTime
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
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(.primary)

            // Current time
            Text(formatCurrentTime(currentTime))
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(.secondary)

            // Current tide height from NOAA real-time data
            Text(formatTideHeight(currentTideHeight))
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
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
