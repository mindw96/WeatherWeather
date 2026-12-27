import SwiftUI
import WeatherCore

struct LiveWeatherSettingsView: View {
    @ObservedObject var service: LiveWeatherService
    @Binding var enabled: Bool
    @Binding var city: WeatherCity?
    @Binding var fallback: WeatherMode
    @Binding var options: LiveWeatherOptions
    @State private var query = ""

    var body: some View {
        GroupBox(String(localized: "Live Weather", table: "LiveWeather")) {
            VStack(alignment: .leading, spacing: 10) {
                switchRow(String(localized: "Match effects to the weather", table: "LiveWeather"), isOn: $enabled)
                Text(String(localized: "Checks every 15 minutes and retries sooner after a connection failure. Open-Meteo receives your search terms and city coordinates. Your location is never requested.", table: "LiveWeather"))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if enabled {
                    if let city {
                        Label(city.displayName, systemImage: "mappin.and.ellipse")
                            .font(.callout).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack {
                        TextField(String(localized: "City name, e.g. Seattle or Seoul", table: "LiveWeather"), text: $query)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { service.search(query) }
                            .accessibilityLabel(String(localized: "Search for a city for Live Weather", table: "LiveWeather"))
                        Button(String(localized: "Search", table: "LiveWeather")) { service.search(query) }
                            .disabled(service.isSearching || query.trimmingCharacters(in: .whitespacesAndNewlines).count < 2)
                        if service.isSearching { ProgressView().controlSize(.small) }
                    }
                    if let searchError = service.searchError {
                        Text(searchError).font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(service.searchResults) { result in
                        Button {
                            city = result
                            service.cancelSearch()
                            query = ""
                        } label: {
                            HStack {
                                Text(result.displayName).multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer()
                                Image(systemName: "plus.circle")
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.bordered)
                    }
                    Text(service.status).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let date = service.lastUpdated {
                        Text(String(localized: "Weather as of \(date.formatted(date: .abbreviated, time: .shortened))", table: "LiveWeather"))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    ViewThatFits(in: .horizontal) {
                        HStack { weatherActions }
                        VStack(alignment: .leading) { weatherActions }
                    }
                    weatherOptions
                    Text(String(localized: "A manually selected effect lasts 30 minutes. If the connection drops, the last weather reading applies for up to an hour before the default effect returns.", table: "LiveWeather"))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 5) {
                    Text(String(localized: "Weather data from", table: "LiveWeather"))
                    Link("Open-Meteo", destination: URL(string: "https://open-meteo.com/")!)
                    Text(String(localized: "· adapted for effects ·", table: "LiveWeather"))
                    Link("CC BY 4.0", destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!)
                }
                .font(.caption2).foregroundStyle(.secondary)
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var weatherOptions: some View {
        Divider()
        switchRow(String(localized: "Show city and weather in the menu", table: "LiveWeather"), isOn: $options.showSummary)
        switchRow(String(localized: "Match intensity to rain and snow", table: "LiveWeather"), isOn: $options.followPrecipitation)
        switchRow(String(localized: "Match wind speed", table: "LiveWeather"), isOn: $options.followWindSpeed)
        switchRow(String(localized: "Match wind direction", table: "LiveWeather"), isOn: $options.followWindDirection)
        Divider()
        switchRow(String(localized: "Use day and night effects when dry", table: "LiveWeather"), isOn: $options.useDayNight)
        if options.useDayNight {
            dryEffect(String(localized: "Day", table: "LiveWeather"), selection: $options.dayMode)
            dryEffect(String(localized: "Night", table: "LiveWeather"), selection: $options.nightMode)
        }
        Picker(options.useDayNight ? String(localized: "If weather is unavailable", table: "LiveWeather")
                                   : String(localized: "When it’s dry", table: "LiveWeather"), selection: $fallback) {
            ForEach(WeatherMode.allCases, id: \.self) { mode in Text(mode.title).tag(mode) }
        }
    }

    private func switchRow(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) { Text(title).frame(maxWidth: .infinity, alignment: .leading) }
    }

    private func dryEffect(_ title: String, selection: Binding<WeatherMode?>) -> some View {
        Picker(title, selection: selection) {
            Text(String(localized: "By season", table: "LiveWeather")).tag(nil as WeatherMode?)
            ForEach(WeatherMode.allCases, id: \.self) { mode in Text(mode.title).tag(Optional(mode)) }
        }
    }

    @ViewBuilder
    private var weatherActions: some View {
        if let until = service.manualUntil {
            Button(String(localized: "Resume Live Weather", table: "LiveWeather"), action: service.resumeAutomatic)
            Text(String(localized: "Manual until \(until.formatted(date: .omitted, time: .shortened))", table: "LiveWeather"))
                .font(.caption).foregroundStyle(.secondary)
        } else {
            Button(String(localized: "Refresh Weather", table: "LiveWeather")) { service.refresh(force: true) }
                .disabled(city == nil || service.isFetching)
        }
        if service.isFetching { ProgressView().controlSize(.small) }
    }
}
