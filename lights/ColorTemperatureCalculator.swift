import Foundation

struct ColorTemperatureCalculator {
    static func kelvin(now: Date = .now, sunrise: Date, sunset: Date) -> Int {
        return kelvin(now: now, sunrise: sunrise, sunset: sunset)
    }

    static func kelvin(now: Date, sunrise: Date, sunset: Date) -> Int {
        // Handle edge case where sunrise > sunset (polar regions)
        guard sunrise <= sunset else {
            // Clamp to 4500 for daytime (between sunrise and sunset) and 3700 for night as fallback
            if isBetween(date: now, start: sunrise, end: sunset) {
                return 4500
            } else {
                return 3700
            }
        }

        let threeHoursBeforeSunset = addHours(-3, to: sunset)
        let threeHoursAfterSunset = addHours(3, to: sunset)

        if now >= sunrise && now < threeHoursBeforeSunset {
            return 5500
        } else if now >= threeHoursBeforeSunset && now < sunset {
            return 4500
        } else if now >= sunset && now < threeHoursAfterSunset {
            return 4000
        } else {
            // Covers from 3 hours after sunset to next sunrise
            return 3700
        }
    }

    private static func addHours(_ hours: Int, to date: Date) -> Date {
        return Calendar.current.date(byAdding: .hour, value: hours, to: date)!
    }

    private static func isBetween(date: Date, start: Date, end: Date) -> Bool {
        return date >= start && date < end
    }
}
