import Foundation

/// Live weather from Open-Meteo (free for personal use, no key; data CC BY 4.0, "Weather data by Open-Meteo.com").
/// Celsius and km/h. The home city is set in Settings ("weatherCity", Toronto by default).
enum Weather {
    struct Place: Codable { let name: String; let latitude: Double; let longitude: Double; var population: Int? }

    struct Day { let key: String; let code: Int; let high: Double; let low: Double; let rainChance: Int? }
    struct Forecast {
        let place: Place
        let temp: Double, feelsLike: Double, code: Int, wind: Double
        let days: [Day]
    }

    static var homeCity: String {
        let s = UserDefaults.standard.string(forKey: "weatherCity")?.trimmingCharacters(in: .whitespaces) ?? ""
        return s.isEmpty ? "Toronto" : s
    }

    enum Failure: Error { case notFound, http }

    // MARK: answers

    /// Kaya's answer to a weather question, or nil if the forecast couldn't be fetched (then Hermes takes it).
    static func answer(day: Date?, place: String?) async -> String? {
        let name = place?.trimmingCharacters(in: .whitespaces).isEmpty == false ? place! : homeCity
        guard let f = try? await forecast(for: name) else { return nil }
        let cal = Calendar.current
        let city = f.place.name
        if let day, !cal.isDateInToday(day) {
            if day < cal.startOfDay(for: Date()) { return "I can only look ahead, not up past weather." }
            // days[0] is the place's own today, so "N days ahead" is days[N], even in another time zone.
            let ahead = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: day).day ?? 0
            guard ahead < f.days.count else {
                return "I can only see about two weeks ahead, so I don't know the weather for then yet."
            }
            let d = f.days[ahead]
            let label = ahead == 1 ? "Tomorrow"
                : ahead < 7 ? day.formatted(.dateTime.weekday(.wide))
                : day.formatted(.dateTime.weekday(.wide).month(.wide).day())
            return "\(label) in \(city): \(describe(d.code)), high of \(deg(d.high)) and low of \(deg(d.low))\(chance(d))."
        }
        var s = "Right now it's \(deg(f.temp)) and \(describe(f.code)) in \(city)"
        if abs(f.feelsLike - f.temp) >= 3 { s += ", feels like \(deg(f.feelsLike))" }
        s += "."
        if let t = f.days.first {              // the place's own today
            s += " Today's high is \(deg(t.high)) and the low \(deg(t.low))\(chance(t))."
        }
        if f.wind >= 30 { s += " It's windy, around \(Int(f.wind.rounded())) km/h." }
        return s
    }

    /// One short line for the morning briefing, or nil.
    static func briefingLine(city: String = homeCity) async -> String? {
        guard let f = try? await forecast(for: city),
              let t = f.days.first else { return nil }
        return "Outside it's \(deg(f.temp)) and \(describe(f.code)), with a high of \(deg(t.high))\(chance(t))."
    }

    private static func deg(_ v: Double) -> String { "\(Int(v.rounded()))°" }

    private static func chance(_ d: Day) -> String {
        guard let p = d.rainChance, p >= 20 else { return "" }
        let what = [71, 73, 75, 77, 85, 86].contains(d.code) ? "snow" : "rain"
        return ", \(p)% chance of \(what)"
    }

    /// WMO weather codes, as Open-Meteo returns them.
    static func describe(_ code: Int) -> String {
        switch code {
        case 0: return "clear"
        case 1: return "mostly clear"
        case 2: return "partly cloudy"
        case 3: return "cloudy"
        case 45, 48: return "foggy"
        case 51, 53, 55: return "drizzly"
        case 56, 57: return "freezing drizzle"
        case 61: return "light rain"
        case 63: return "rainy"
        case 65: return "heavy rain"
        case 66, 67: return "freezing rain"
        case 71: return "light snow"
        case 73: return "snowy"
        case 75: return "heavy snow"
        case 77: return "snow grains"
        case 80, 81, 82: return "rain showers"
        case 85, 86: return "snow showers"
        case 95: return "thunderstorms"
        case 96, 99: return "thunderstorms with hail"
        default: return "mixed weather"
        }
    }

    // MARK: fetching

    private static var placeCache: [String: Place] = [:]
    private static var forecastCache: [String: (at: Date, f: Forecast)] = [:]
    private static let lock = NSLock()

    // Synchronous helpers: NSLock can't be used directly in async functions.
    private static func cachedForecast(_ key: String) -> (at: Date, f: Forecast)? {
        lock.lock(); defer { lock.unlock() }; return forecastCache[key]
    }
    private static func store(_ f: Forecast, _ key: String) {
        lock.lock(); defer { lock.unlock() }; forecastCache[key] = (Date(), f)
    }
    private static func cachedPlace(_ key: String) -> Place? {
        lock.lock(); defer { lock.unlock() }; return placeCache[key]
    }
    private static func store(_ p: Place, _ key: String) {
        lock.lock(); defer { lock.unlock() }; placeCache[key] = p
    }

    static func forecast(for name: String) async throws -> Forecast {
        let key = name.lowercased()
        let cached = cachedForecast(key)
        // Reuse for 10 minutes, but never across midnight (days[0] must still be today).
        if let cached, Date().timeIntervalSince(cached.at) < 600,
           Calendar.current.isDate(cached.at, inSameDayAs: Date()) { return cached.f }
        let place = try await geocode(name)
        let f = try await fetch(place)
        store(f, key)
        return f
    }

    /// Whether this names a real town, not just any spot on the map that shares the word.
    static func isTown(_ name: String) async -> Bool {
        guard let p = try? await geocode(name, needPopulation: true) else { return false }
        return (p.population ?? 0) >= 20_000
    }

    private static func geocode(_ name: String, needPopulation: Bool = false) async throws -> Place {
        let key = name.lowercased()
        let cached = cachedPlace(key)
        if let cached, !needPopulation || cached.population != nil { return cached }
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [URLQueryItem(name: "name", value: name), URLQueryItem(name: "count", value: "1"),
                        URLQueryItem(name: "language", value: "en"), URLQueryItem(name: "format", value: "json")]
        struct R: Decodable { struct P: Decodable { let name: String; let latitude: Double; let longitude: Double; let population: Int? }; let results: [P]? }
        let r = try JSONDecoder().decode(R.self, from: try await get(c.url!))
        guard let p = r.results?.first else { throw Failure.notFound }
        let place = Place(name: p.name, latitude: p.latitude, longitude: p.longitude, population: p.population)
        store(place, key)
        return place
    }

    private static func fetch(_ p: Place) async throws -> Forecast {
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [
            URLQueryItem(name: "latitude", value: String(p.latitude)),
            URLQueryItem(name: "longitude", value: String(p.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,weather_code,wind_speed_10m"),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "16"),
        ]
        struct R: Decodable {
            struct Cur: Decodable {
                let temperature_2m: Double; let apparent_temperature: Double
                let weather_code: Int; let wind_speed_10m: Double
            }
            struct Daily: Decodable {
                let time: [String]; let weather_code: [Int?]
                let temperature_2m_max: [Double?]; let temperature_2m_min: [Double?]
                let precipitation_probability_max: [Int?]?
            }
            let current: Cur; let daily: Daily
        }
        let r = try JSONDecoder().decode(R.self, from: try await get(c.url!))
        let d = r.daily
        let n = min(d.time.count, d.weather_code.count, d.temperature_2m_max.count, d.temperature_2m_min.count)
        // The last day can be blank for places ahead of UTC; stop there rather than lose the whole forecast.
        var days: [Day] = []
        for i in 0..<n {
            guard let code = d.weather_code[i], let high = d.temperature_2m_max[i], let low = d.temperature_2m_min[i] else { break }
            let rain = d.precipitation_probability_max.flatMap { i < $0.count ? $0[i] : nil }
            days.append(Day(key: d.time[i], code: code, high: high, low: low, rainChance: rain))
        }
        return Forecast(place: p, temp: r.current.temperature_2m, feelsLike: r.current.apparent_temperature,
                        code: r.current.weather_code, wind: r.current.wind_speed_10m, days: days)
    }

    private static func get(_ url: URL) async throws -> Data {
        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.http }
        return data
    }
}
