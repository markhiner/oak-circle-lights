import Foundation

struct ColorTemperatureCalculator {
    /// Returns a scheduled color temperature (Kelvin) based on the current local time and the provided sunset.
    ///
    /// Schedule (local time):
    /// - 21:30 → 05:30: hold 3000 K
    /// - 05:30 → 08:00: ramp 3000 → 4500 K
    /// - 08:00 → 14:00: hold 6200 K
    /// - 14:00 → sunset: ramp 6200 → 4300 K
    /// - sunset → 21:30: ramp 4300 → 3000 K
    ///
    /// Notes:
    /// - If sunset is earlier than 14:00, the 14:00 → sunset ramp effectively collapses.
    /// - All calculations are in the current calendar/time zone.
    static func kelvin(now: Date = .now, sunset: Date, calendar: Calendar = .current) -> Int {
        return debugKelvin(now: now, sunset: sunset, calendar: calendar).0
    }

    static func debugKelvin(now: Date = .now, sunset: Date, calendar: Calendar = .current) -> (Int, String) {
        let tzCal = calendar

        // Build key anchor times for "today" in local time
        let today = now
        guard
            let t0530 = tzCal.date(bySettingHour: 5, minute: 30, second: 0, of: today),
            let t0800 = tzCal.date(bySettingHour: 8, minute: 0, second: 0, of: today),
            let t1400 = tzCal.date(bySettingHour: 14, minute: 0, second: 0, of: today),
            let t2130 = tzCal.date(bySettingHour: 21, minute: 30, second: 0, of: today)
        else {
            return (4500, "🕒 TOD Kelvin 4500K — fallback (couldn't build anchor times)")
        }

        let prev2130 = tzCal.date(byAdding: .day, value: -1, to: t2130)!
        let next0530 = tzCal.date(byAdding: .day, value: 1, to: t0530)!

        func lerpK(start: Date, end: Date, k0: Double, k1: Double, at t: Date) -> (Int, Double) {
            guard end > start else { return (clampKelvin(Int(round(k1))), 1.0) }
            let total = end.timeIntervalSince(start)
            let elapsed = t.timeIntervalSince(start)
            let f = max(0.0, min(1.0, elapsed / total))
            let k = k0 + f * (k1 - k0)
            return (clampKelvin(Int(round(k))), f)
        }

        let timeFormatter: DateFormatter = {
            let df = DateFormatter()
            df.dateStyle = .none
            df.timeStyle = .short
            df.timeZone = .current
            return df
        }()

        let nowStr = timeFormatter.string(from: now)
        let s0530 = timeFormatter.string(from: t0530)
        let s0800 = timeFormatter.string(from: t0800)
        let s1400 = timeFormatter.string(from: t1400)
        let s2130 = timeFormatter.string(from: t2130)
        let sSunset = timeFormatter.string(from: sunset)

        // Piecewise schedule with explanations
        if now >= prev2130 && now < t0530 {
            let k = 3000
            let expl = "🕒 TOD Kelvin \(k)K — now \(nowStr); segment 21:30→05:30 hold 3000K; anchors: 05:30=\(s0530), 08:00=\(s0800), 14:00=\(s1400), sunset=\(sSunset), 21:30=\(s2130)"
            return (k, expl)
        } else if now >= t0530 && now < t0800 {
            let (k, f) = lerpK(start: t0530, end: t0800, k0: 3000, k1: 4500, at: now)
            let pct = Int(round(f * 100))
            let expl = "🕒 TOD Kelvin \(k)K — now \(nowStr); segment \(s0530)→\(s0800) ramp 3000→4500 (f=\(pct)%); sunset=\(sSunset)"
            return (k, expl)
        } else if now >= t0800 && now < t1400 {
            let k = 6200
            let expl = "🕒 TOD Kelvin \(k)K — now \(nowStr); segment 08:00→14:00 hold 6200K; sunset=\(sSunset)"
            return (k, expl)
        } else if now >= t1400 && now < sunset {
            let (k, f) = lerpK(start: t1400, end: sunset, k0: 6200, k1: 4300, at: now)
            let pct = Int(round(f * 100))
            let expl = "🕒 TOD Kelvin \(k)K — now \(nowStr); segment \(s1400)→sunset(\(sSunset)) ramp 6200→4300 (f=\(pct)%)."
            return (k, expl)
        } else if now >= sunset && now < t2130 {
            let (k, f) = lerpK(start: sunset, end: t2130, k0: 4300, k1: 3000, at: now)
            let pct = Int(round(f * 100))
            let expl = "🕒 TOD Kelvin \(k)K — now \(nowStr); segment sunset(\(sSunset))→21:30 ramp 4300→3000 (f=\(pct)%)."
            return (k, expl)
        } else if now >= t2130 && now < next0530 {
            let k = 3000
            let expl = "🕒 TOD Kelvin \(k)K — now \(nowStr); segment 21:30→05:30 hold 3000K; anchors: sunset=\(sSunset), 21:30=\(s2130)"
            return (k, expl)
        } else {
            let k = 6200
            let expl = "🕒 TOD Kelvin \(k)K — now \(nowStr); default daytime; sunset=\(sSunset)"
            return (k, expl)
        }
    }

    private static func clampKelvin(_ k: Int) -> Int {
        // Tuya typical safe range; adjust if your bulbs support a different range
        let minK = 2700
        let maxK = 6500
        return max(minK, min(maxK, k))
    }
}
