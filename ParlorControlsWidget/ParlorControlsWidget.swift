import WidgetKit
import SwiftUI

struct ParlorEntry: TimelineEntry { let date: Date; let nextEventName: String; let targetDate: Date? }

struct ParlorProvider: TimelineProvider {
    typealias Entry = ParlorEntry

    func placeholder(in context: Context) -> ParlorEntry { ParlorEntry(date: .now, nextEventName: "Sunset", targetDate: Date().addingTimeInterval(3600)) }
    func snapshot(in context: Context) -> ParlorEntry {
        var (label, nextDate) = computeNextEvent()
        if nextDate == nil {
            let cal = Calendar.current
            let now = Date()
            nextDate = cal.nextDate(after: now, matching: DateComponents(minute: 0, second: 0), matchingPolicy: .nextTime) ?? now.addingTimeInterval(3600)
            label = "Sunset"
        }
        return ParlorEntry(date: .now, nextEventName: label, targetDate: nextDate)
    }
    func getSnapshot(in context: Context, completion: @escaping (ParlorEntry) -> Void) {
        completion(snapshot(in: context))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<ParlorEntry>) -> Void) {
        var (label, nextDate) = computeNextEvent()
        if nextDate == nil {
            let cal = Calendar.current
            let now = Date()
            nextDate = cal.nextDate(after: now, matching: DateComponents(minute: 0, second: 0), matchingPolicy: .nextTime) ?? now.addingTimeInterval(3600)
            label = "Sunset"
        }
        let entry = ParlorEntry(date: .now, nextEventName: label, targetDate: nextDate)
        let policy: TimelineReloadPolicy = .after((nextDate ?? Date().addingTimeInterval(3600)).addingTimeInterval(5))
        completion(Timeline(entries: [entry], policy: policy))
    }

    // MARK: - Sunrise/Sunset helpers (simple network-based calculation)
    private struct SunriseSunsetResponse: Decodable {
        struct Results: Decodable { let sunrise: String; let sunset: String }
        let results: Results
        let status: String
    }

    private func fetchSunTimes(lat: Double, lon: Double) -> (Date?, Date?) {
        var components = URLComponents(string: "https://api.sunrise-sunset.org/json")!
        components.queryItems = [
            URLQueryItem(name: "lat", value: String(lat)),
            URLQueryItem(name: "lng", value: String(lon)),
            URLQueryItem(name: "formatted", value: "0")
        ]
        guard let url = components.url else { return (nil, nil) }

        var sunrise: Date? = nil
        var sunset: Date? = nil
        let semaphore = DispatchSemaphore(value: 0)
        let task = URLSession.shared.dataTask(with: url) { data, response, _ in
            defer { semaphore.signal() }
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), let data else { return }
            if let decoded = try? JSONDecoder().decode(SunriseSunsetResponse.self, from: data), decoded.status == "OK" {
                let iso = ISO8601DateFormatter()
                iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                func parseISO(_ s: String) -> Date? {
                    if let d = iso.date(from: s) { return d }
                    let fallback = ISO8601DateFormatter(); fallback.formatOptions = [.withInternetDateTime]
                    return fallback.date(from: s)
                }
                sunrise = parseISO(decoded.results.sunrise)
                sunset  = parseISO(decoded.results.sunset)
            }
        }
        task.resume()
        _ = semaphore.wait(timeout: .now() + 4)
        return (sunrise, sunset)
    }

    private func computeNextEvent(now: Date = Date()) -> (String, Date?) {
        // Use the same coordinates as the main app
        let latitude: Double = 36.6854
        let longitude: Double = -78.8976
        let (sunriseUTC, sunsetUTC) = fetchSunTimes(lat: latitude, lon: longitude)
        guard let sunriseUTC, let sunsetUTC else { return ("Sunrise", nil) }
        // Convert to local timezone just for clarity in comparisons (Dates are absolute, so this is optional)
        let sunrise = sunriseUTC
        let sunset  = sunsetUTC
        if now < sunrise {
            return ("Sunrise", sunrise)
        } else if now < sunset {
            return ("Sunset", sunset)
        } else {
            // Next sunrise is tomorrow: re-fetch naive approximation by adding 1 day to today’s sunrise
            if let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: sunrise) {
                return ("Sunrise", tomorrow)
            } else {
                return ("Sunrise", nil)
            }
        }
    }
}

struct Action: Identifiable { let id = UUID(); let title: String; let systemName: String; let path: String }

struct ParlorControlsView: View {
    let entry: ParlorEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.calendar) private var calendar

    @ViewBuilder
    private func countdownView() -> some View {
        // Always derive a fallback target so the countdown shows even if entry.targetDate is nil
        let cal = Calendar.current
        let now = Date()
        let target = entry.targetDate ?? (cal.nextDate(after: now, matching: DateComponents(minute: 0, second: 0), matchingPolicy: .nextTime) ?? now.addingTimeInterval(3600))

        VStack {
            Text("Parlor")
                .font(.custom("Heavitas", size: 14))
                .foregroundStyle(.white.opacity(0.9))

            let remaining = max(0, target.timeIntervalSinceNow)
            let finalTen: TimeInterval = 10 * 60
            let finalHour: TimeInterval = 60 * 60

            let baseColor: Color = remaining <= finalTen ? .orange : (remaining <= finalHour ? .red : .clear)
            let textColor: Color = remaining <= finalTen ? .red : .white
            let tint = baseColor.opacity(remaining <= finalTen ? 0.6 : (remaining <= finalHour ? 0.35 : 0.0))

            HStack(spacing: 6) {
                Image(systemName: entry.nextEventName == "Sunrise" ? "sunrise.fill" : "sunset.fill")
                    .foregroundStyle(.white.opacity(0.9))
                Text(timerInterval: Date.now...target, countsDown: true)
                    .monospacedDigit()
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(textColor)
            }
            .padding(8)
            .background(tint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
            )
        }
    }

    private let actions: [Action] = [
        Action(title: "Hi",   systemName: "lightbulb.max", path: "high"),
        Action(title: "Med",  systemName: "lightbulb.min", path: "medium"),
        Action(title: "Lo",   systemName: "lightbulb", path: "low"),
        Action(title: "Mood", systemName: "face.smiling", path: "mood"),
        Action(title: "Off",  systemName: "lightbulb.slash", path: "off")
    ]

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                VStack(spacing: 8) {
                    countdownView()
                    VStack(spacing: 8) {
                        HStack(spacing: 8) { control(actions[0]); control(actions[1]) }
                        HStack(spacing: 8) { control(actions[2]); control(actions[3]) }
                        HStack(spacing: 8) { control(actions[4]) }
                    }
                }
                .padding(8)
            default:
                VStack(alignment: .leading, spacing: 10) {
                    Text("Parlor")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                    countdownView()
                    HStack(spacing: 8) {
                        ForEach(actions) { action in control(action) }
                    }
                }
                .padding(12)
            }
        }
        .containerBackground(for: .widget) {
            Color(.sRGB, red: 28/255, green: 33/255, blue: 41/255, opacity: 1)
        }
    }

    @ViewBuilder
    private func control(_ action: Action) -> some View {
        Link(destination: URL(string: "tuya://parlor/\(action.path)")!) {
            VStack(spacing: 4) {
                Image(systemName: action.systemName)
                    .symbolVariant(.fill)
                    .foregroundStyle(action.path == "off" ? .red : .yellow)
                    .frame(width: 26, height: 22)
                if family != .systemSmall {
                    Text(action.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(8)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .widgetURL(URL(string: "tuya://parlor/\(action.path)"))
    }
}

struct ParlorControlsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ParlorControlsWidget", provider: ParlorProvider()) { entry in
            ParlorControlsView(entry: entry)
                .widgetURL(URL(string: "tuya://parlor"))
        }
        .configurationDisplayName("Parlor Controls")
        .description("Quick parlor lighting controls")
        .supportedFamilies([WidgetFamily.systemSmall, WidgetFamily.systemMedium])
    }
}

#Preview(as: WidgetFamily.systemSmall) {
    ParlorControlsWidget()
} timeline: {
    ParlorEntry(date: .now, nextEventName: "Sunset", targetDate: Date().addingTimeInterval(3600))
}

#Preview(as: WidgetFamily.systemMedium) {
    ParlorControlsWidget()
} timeline: {
    ParlorEntry(date: .now, nextEventName: "Sunset", targetDate: Date().addingTimeInterval(3600))
}
