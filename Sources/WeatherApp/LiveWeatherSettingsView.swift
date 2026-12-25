import SwiftUI
import WeatherCore

struct LiveWeatherSettingsView: View {
    @ObservedObject var service: LiveWeatherService
    @Binding var enabled: Bool
    @Binding var city: WeatherCity?
    @Binding var fallback: WeatherMode
    @State private var query = ""

    var body: some View {
        GroupBox(String(localized: "Live Weather", table: "LiveWeather")) {
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: $enabled) {
                    Text(String(localized: "Match effects to the weather", table: "LiveWeather"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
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
                    Picker(String(localized: "When it’s dry", table: "LiveWeather"), selection: $fallback) {
                        ForEach(WeatherMode.allCases, id: \.self) { mode in
                            Text(mode.title).tag(mode)
                        }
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
