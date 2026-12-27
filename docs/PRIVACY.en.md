# Window Weather privacy policy

This policy covers Window Weather (쌓임쌓임) for macOS, including the Mac App Store and GitHub editions. Updated December 27, 2026.

Window Weather works without an account. The developer operates no sign-in service, advertising network, usage analytics, or tracking service for the app. You can choose effects offline. The optional weather service and the GitHub edition’s update checks use an internet connection.

## What stays on your Mac

**Windows and displays.** To position effects, the app processes window and display geometry, identifiers, window order and opacity, the active app, and process identifiers locally. It does not record your screen, collect window titles or document contents, or save a history of your windows.

**Settings.** Your Mac stores the effect, intensity, wind settings, scene names and settings, battery behavior, display choices and scales, excluded apps, snowman appearance and position, startup preferences, shortcut choice, timer deadlines, and selected city. Exclusions use app names and bundle identifiers. If you choose an app file, Window Weather reads its name and identifier. Display settings may use hardware identifiers to recognize a reconnected display. macOS manages the optional login item.

**Input.** To move the snowman, the app uses the current pointer position and saves the snowman’s relative position for each display. It does not log pointer movements or general keyboard input. If you enable a global shortcut, it registers only the combination you choose.

In 1.4.0, an optional menu summary can reveal your chosen city and temperature to someone looking at your menu. It is off by default.

Window Weather does not send window details, excluded apps, display identifiers, pointer movements, or keyboard shortcut events to the developer or the weather provider.

## Shortcuts, Control Center, and Live Activities

macOS manages actions you add to Shortcuts and Control Center. If you turn on Live Activities, the app gives the system the timer’s start and end times, whether effects are hidden, and the effect name when applicable. These details may appear on system surfaces visible to others, depending on your settings. This feature uses no developer-operated server or push notification service.

## Optional Live Weather

Live Weather starts off. If you enable it, Window Weather connects directly to Open-Meteo over HTTPS.

- When you search for a city, `geocoding-api.open-meteo.com` receives your search text and the language requested for the results.
- When you select a city, `api.open-meteo.com` receives that city’s latitude and longitude to look up the weather. The app normally checks every 15 minutes. You can also refresh manually. Starting in 1.2.1, a temporary failure can trigger another request for that city after 30 seconds to 15 minutes or when the connection returns.
- Open-Meteo receives normal network request information, including your IP address. Window Weather does not request location permission or determine your device’s location.

The selected city, including its coordinates, is saved locally. The app does not save a history of searches. Weather responses stay in memory. The weather session uses no persistent disk cache or cookie store.

[Open-Meteo’s privacy policy](https://open-meteo.com/en/terms) explains that it may process IP addresses to maintain the service or prevent abuse. Its troubleshooting logs can contain coordinates. The provider says it deletes logs after 90 days and does not share the log data with third parties. It does not specify a separate retention period for city search terms. The developer of Window Weather does not control these logs.

## Downloads and updates

For the **Mac App Store edition**, Apple handles downloads and updates under [Apple’s privacy policy](https://www.apple.com/legal/privacy/).

The **GitHub edition** uses Sparkle to check GitHub Releases for new versions. Automatic checks are on by default and can be turned off in settings. You can also check manually and choose when to download an update. GitHub and its delivery services receive standard request information, such as your IP address. Sparkle system profiling is disabled. Update checks do not include your city, weather, or window data. See the [GitHub privacy statement](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement).

## Your choices and contact

Turning off Live Weather cancels pending searches and weather requests and stops new ones. It leaves your selected city on your Mac and cannot recall requests already received by Open-Meteo. For questions about the provider’s records, use the contact details in [Open-Meteo’s policy](https://open-meteo.com/en/terms).

Local preferences remain until you change or remove them. Removing the app alone may leave preferences behind. Quit the app before removing its local preferences or container. [Contact the developer](SUPPORT.en.md) for help with a reset or privacy questions. The developer cannot remotely access or delete these settings.

External links open in your browser. [GitHub Issues](https://github.com/mindw96/WeatherWeather/issues) is public and may require a GitHub account. Please leave out passwords, keys, personal documents, and identifying details.
