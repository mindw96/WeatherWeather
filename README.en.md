# Window Weather

[한국어](README.md) · [Get help](docs/SUPPORT.en.md) · [Privacy](docs/PRIVACY.en.md) · [Release notes](docs/releases/1.2.0/RELEASE_NOTES.en.md)

Snow settles on the top edge of a Finder window. Move it, and a little snow falls off. Bring another window forward, and it covers the snow behind it.

Window Weather adds eight animated effects to the windows you already use on your Mac. It works offline without an account. Version 1.2.0 supports English and Korean (쌓임쌓임).

## Install

Window Weather runs on macOS 14 or later on Apple silicon and Intel Macs. The [GitHub release of 1.2.0 (build 23)](https://github.com/mindw96/WeatherWeather/releases/tag/v1.2.0) is signed and notarized.

| Source | Install | Update |
| --- | --- | --- |
| [Mac App Store](https://apps.apple.com/app/id6833310691) | Open the listing in your region and install the app. | Use the App Store. |
| [GitHub Releases](https://github.com/mindw96/WeatherWeather/releases/latest) | Download the [universal DMG](https://github.com/mindw96/WeatherWeather/releases/download/v1.2.0/WindowWeather-1.2.0-macOS-universal.dmg) and drag the app to Applications. If you prefer the [universal ZIP](https://github.com/mindw96/WeatherWeather/releases/download/v1.2.0/WindowWeather-1.2.0-macOS-universal.zip), unzip it and move `WindowWeather.app` to Applications. | Choose **Check for Updates…** or leave automatic checks enabled. Sparkle checks daily and lets you choose when to install. |

For updates, stick with the source you installed from. The `-update.zip` file and `appcast.xml` on GitHub are for Sparkle.

## Try it on your desktop

1. Open a regular window and leave a little space above it. In **Effects**, choose **Snow**, then move the window after snow has collected. Try **Autumn Leaves** or **Cherry Blossoms** with a strong wind.
2. Switch to **Rain** for a thin layer of water. **Bubbles**, **Fireflies**, and **Stardust** linger briefly at the edges. **Confetti** adds a little color.
3. In **Displays**, click a numbered screen in the layout or use its switch in the list. You can keep the active window clear, exclude specific apps, and set a separate rule for accumulation on full-screen windows.
4. At the bottom of any tab, choose **Pause** or **Resume**. The eraser clears what has settled. Close settings to keep the effect running. Click the Dock icon to reopen settings. Press **⌘Q** while Window Weather is active to quit.

Before a meeting, choose **General → Hide for 30 Minutes**. To end the break early, choose **Show Now**. Both actions are available in Shortcuts alongside **Change Effect** and **Resume Live Weather**. On macOS 27.3 or later, you can add buttons to Control Center and turn on Live Activities to see the remaining time.

## Match the weather in a city

**Live Weather** starts off. Turn it on and search for a city to switch automatically between snow, rain, and your chosen effect for dry days. A manual choice overrides the weather for 30 minutes.

Window Weather sends your search term, the language for search results, and the chosen city’s coordinates to [Open-Meteo](https://open-meteo.com/). The app translates weather data into visual effects under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). It does not request your Mac’s location or screen recording permission. [Read how your data is handled](docs/PRIVACY.en.md).

## Try the 1.4.0 development build

The [build 28 plan](docs/releases/1.4.0/PLAN.md) covers the development branch. The public download above is still 1.2.0.

- **Effects** offers three contrast levels and **Save scene…**. A scene stores effect, intensity, wind, accumulation, reactions, and snowman visibility and styling. Apply, rename or delete it in **Favorite scenes**. With Live Weather enabled, the whole scene overrides automatic settings for 30 minutes.
- **Displays** lets you scale intensity and allow the snowman per display. At 60% intensity and a 50% display scale, the result is 30%.
- **Live Weather** can follow precipitation, wind speed and direction independently. Choose dry day and night effects or let the selected city’s season decide. Showing the city and current conditions in the menu is optional.
- In **General**, choose a timeout of 15, 30, 60 or 120 minutes, until local midnight or until you resume. Choose normal, half intensity at 20 fps, still or paused effects on battery. Plugging in preserves manual pauses.
- Under **Global Shortcuts**, choose **Customize…** to assign keys for showing and hiding effects, cycling both ways, clearing accumulation, opening settings or using the first three scenes in saved order. If you hide the Dock icon, open the app again in Finder or Spotlight to reach settings.

## Build from source

Use Xcode 27.3 and XcodeGen. The first build downloads the pinned Sparkle dependency. From the project root, run

```sh
./script/build_and_run.sh
```

The script creates a development copy in `dist/WindowWeather.app` for your Mac’s architecture and launches it. Add `--build-only` to skip launching it.

| Command | What it checks |
| --- | --- |
| `swift test` | Simulation, window geometry, and weather rules |
| `python3 script/test_update_config.py` | Sparkle settings |
| `./script/build_and_run.sh --validate-weather-service` | Weather responses using test data |
| `./script/build_and_run.sh --previews` | All eight effects and window corners |
| `./script/build_and_run.sh --smoke` | A test window and the settings controls in an unlocked session |

The app code and documentation are available under the [MIT License](LICENSE). The GitHub build includes third-party notices for Sparkle. You can [report a problem or suggest an improvement](https://github.com/mindw96/WeatherWeather/issues).
