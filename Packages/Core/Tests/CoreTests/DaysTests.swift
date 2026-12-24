import Core
import Foundation
import Testing

/// The keys are stored and compared with the server's, so they must stay what a DateFormatter writes.
@Test func daysMatchADateFormatter() {
    for zone in ["America/Sao_Paulo", "UTC", "Pacific/Auckland"].map({ TimeZone(identifier: $0)! }) {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        formatter.dateFormat = "yyyy-MM-dd"
        for hours in stride(from: 0, to: 24 * 900, by: 7) {
            let date = Date(timeIntervalSince1970: 1_750_000_000 + Double(hours) * 3600)
            let day = formatter.string(from: date)
            #expect(Days.key(date, in: zone) == day)
            #expect(Days.key(Days.noon(day, in: zone), in: zone) == day)
        }
    }
}

@Test func daysCrossMonthsAndYears() {
    #expect(Days.adding(1, to: "2026-12-31") == "2027-01-01")
    #expect(Days.adding(-1, to: "2028-03-01") == "2028-02-29")
    #expect(Days.weekday("2026-12-21") == 1)
    #expect(Days.weekday("2026-12-27") == 7)
    #expect(Days.week(of: "2027-01-03") == ["2026-12-28", "2026-12-29", "2026-12-30", "2026-12-31", "2027-01-01", "2027-01-02", "2027-01-03"])
}
