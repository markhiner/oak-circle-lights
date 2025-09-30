import Foundation
import UserNotifications

struct NotificationScheduler {
    // Coordinates used elsewhere in the app (Danville, VA area)
    private static let latitude: Double = 36.6854
    private static let longitude: Double = -78.8976

    // Identifiers so we can update/cancel specific requests
    private static let idSunset1Hour   = "sunset_1h"
    private static let idSunset1Minute = "sunset_1m"
    private static let idSunrise1Minute = "sunrise_1m"

    static func scheduleSunEvents() async {
        let center = UNUserNotificationCenter.current()
        // Request authorization (alert + sound)
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            if !granted {
                #if DEBUG
                print("[Notifications] Authorization not granted")
                #endif
                return
            }
        } catch {
            #if DEBUG
            print("[Notifications] Authorization error: \(error)")
            #endif
            return
        }

        // Cancel any existing pending requests for these IDs so we don't duplicate
        await center.removePendingNotificationRequests(withIdentifiers: [idSunset1Hour, idSunset1Minute, idSunrise1Minute])

        // Fetch sunrise/sunset (UTC ISO8601), convert to Date
        guard let (sunrise, sunset) = try? await fetchSunTimes(lat: latitude, lon: longitude) else {
            #if DEBUG
            print("[Notifications] Failed to fetch sun times; skipping scheduling")
            #endif
            return
        }

        // Compute local event times to schedule
        let cal = Calendar.current
        let now = Date()

        // Events relative to today's sunrise/sunset
        var oneHourBeforeSunset = sunset.addingTimeInterval(-3600)
        var oneMinuteBeforeSunset = sunset.addingTimeInterval(-60)
        var oneMinuteBeforeSunrise = sunrise.addingTimeInterval(-60)

        // If any target is in the past, push it to tomorrow using +1 day on the base sunrise/sunset
        if oneHourBeforeSunset <= now { oneHourBeforeSunset = cal.date(byAdding: .day, value: 1, to: sunset)!.addingTimeInterval(-3600) }
        if oneMinuteBeforeSunset <= now { oneMinuteBeforeSunset = cal.date(byAdding: .day, value: 1, to: sunset)!.addingTimeInterval(-60) }
        if oneMinuteBeforeSunrise <= now { oneMinuteBeforeSunrise = cal.date(byAdding: .day, value: 1, to: sunrise)!.addingTimeInterval(-60) }

        // Schedule the notifications
        await scheduleNotification(id: idSunset1Hour,   title: "Sunset in 1 hour",   fireDate: oneHourBeforeSunset)
        await scheduleNotification(id: idSunset1Minute, title: "Sunset in 1 minute", fireDate: oneMinuteBeforeSunset)
        await scheduleNotification(id: idSunrise1Minute, title: "Sunrise in 1 minute", fireDate: oneMinuteBeforeSunrise)

        #if DEBUG
        let df = DateFormatter(); df.dateStyle = .none; df.timeStyle = .medium
        print("[Notifications] Scheduled — 1h before sunset: \(df.string(from: oneHourBeforeSunset))")
        print("[Notifications] Scheduled — 1m before sunset: \(df.string(from: oneMinuteBeforeSunset))")
        print("[Notifications] Scheduled — 1m before sunrise: \(df.string(from: oneMinuteBeforeSunrise))")
        #endif
    }

    private static func scheduleNotification(id: String, title: String, fireDate: Date) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.sound = UNNotificationSound(named: UNNotificationSoundName("alert.wav"))

        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fireDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        let req = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
        do {
            try await UNUserNotificationCenter.current().add(req)
        } catch {
            #if DEBUG
            print("[Notifications] Failed to schedule \(id): \(error)")
            #endif
        }
    }

    // MARK: - Sunrise/Sunset network fetch
    private struct SunriseSunsetResponse: Decodable {
        struct Results: Decodable { let sunrise: String; let sunset: String }
        let results: Results
        let status: String
    }

    private static func fetchSunTimes(lat: Double, lon: Double) async throws -> (Date, Date) {
        var components = URLComponents(string: "https://api.sunrise-sunset.org/json")!
        components.queryItems = [
            URLQueryItem(name: "lat", value: String(lat)),
            URLQueryItem(name: "lng", value: String(lon)),
            URLQueryItem(name: "formatted", value: "0") // ISO8601 UTC
        ]
        let url = components.url!
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let decoded = try JSONDecoder().decode(SunriseSunsetResponse.self, from: data)
        guard decoded.status == "OK" else { throw URLError(.cannotParseResponse) }

        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        func parseISO(_ s: String) -> Date? {
            if let d = iso.date(from: s) { return d }
            let fallback = ISO8601DateFormatter(); fallback.formatOptions = [.withInternetDateTime]
            return fallback.date(from: s)
        }
        guard let sunrise = parseISO(decoded.results.sunrise), let sunset = parseISO(decoded.results.sunset) else {
            throw URLError(.cannotParseResponse)
        }
        return (sunrise, sunset)
    }
}
