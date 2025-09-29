import SwiftUI

struct ParlorView: View {
    @EnvironmentObject var api: TuyaService

    @State private var sunrise: Date? = nil
    @State private var sunset: Date? = nil
    @State private var targetDate: Date? = nil
    @State private var nextEventName: String = "Sunset"

    @ViewBuilder
    private func countdownBar() -> some View {
        if let target = targetDate {
            HStack(spacing: 6) {
                Image(systemName: nextEventName == "Sunrise" ? "sunrise.fill" : "sunset.fill")
                    .font(.system(size: 14, weight: .semibold))
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let remaining = max(0, Int(target.timeIntervalSince(context.date)))
                    let hours = remaining / 3600
                    let minutes = (remaining % 3600) / 60
                    let seconds = remaining % 60
                    Text(String(format: "%02d:%02d:%02d", hours, minutes, seconds))
                        .monospacedDigit()
                        .font(.system(size: 14, weight: .bold))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .glassEffect(.regular.tint(.white.opacity(0.10)).interactive(), in: .rect(cornerRadius: 999))
        }
    }

    private struct SunriseSunsetResponse: Decodable {
        struct Results: Decodable { let sunrise: String; let sunset: String }
        let results: Results
        let status: String
    }

    private func fetchSunTimes(lat: Double, lon: Double) async throws -> (Date, Date) {
        var components = URLComponents(string: "https://api.sunrise-sunset.org/json")!
        components.queryItems = [
            URLQueryItem(name: "lat", value: String(lat)),
            URLQueryItem(name: "lng", value: String(lon)),
            URLQueryItem(name: "formatted", value: "0")
        ]
        let url = components.url!
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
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

    private func computeNextEvent(now: Date = Date()) {
        guard let sunrise, let sunset else { targetDate = nil; return }
        if now < sunrise {
            nextEventName = "Sunrise"
            targetDate = sunrise
        } else if now < sunset {
            nextEventName = "Sunset"
            targetDate = sunset
        } else {
            nextEventName = "Sunrise"
            targetDate = Calendar.current.date(byAdding: .day, value: 1, to: sunrise)
        }
    }

    var body: some View {
        List(api.groupedDevices(from: api.devices)) { device in
            HStack {
                Image(systemName: device.online ? "lightbulb.fill" : "lightbulb")
                    .foregroundStyle(device.online ? .yellow : .gray)
                Text(device.name)
                Spacer()
                if device.category == "group" {
                    Text("Group")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .task {
            do {
                let (sRise, sSet) = try await fetchSunTimes(lat: 36.6854, lon: -78.8976)
                sunrise = sRise
                sunset = sSet
                computeNextEvent()
            } catch {
                // Leave `targetDate` nil to hide the countdown on failure
            }
        }
        .overlay(alignment: .center) {
            if api.devices.isEmpty {
                ContentUnavailableView("No Devices", systemImage: "lightbulb.slash", description: Text("Pull to refresh"))
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle("")
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 8) {
                    Text("Parlor")
                        .font(.headline.weight(.bold))
                    countdownBar()
                }
            }
        }
    }
}

#Preview {
    NavigationStack { ParlorView().environmentObject(TuyaService()) }
}
