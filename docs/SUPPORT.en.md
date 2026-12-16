# Window Weather support

[한국어](SUPPORT.md) · [Privacy](PRIVACY.en.md) · [Contact the developer](https://github.com/mindw96/WeatherWeather/issues)

Window Weather runs on macOS 14 or later. No account is required to use the app. In Korean, it appears as **쌓임쌓임**.

## How do I open settings or stop the effect?

Click the Dock icon or choose **Settings…** from the menu bar. With Window Weather active, press **⌘,** to open settings or **⌘Q** to quit. Closing settings leaves the effect running.

Use **Hide for 30 Minutes** for a temporary break and **Show Now** to end it early. You can also set a keyboard shortcut to hide and restore effects while you work in another app. If the shortcut is already in use, try a different combination.

## How do I switch languages?

Version 1.2.0 supports English and Korean. To choose a language for Window Weather alone, open **System Settings → General → Language & Region**. Under **Applications**, add Window Weather or select its existing entry. Choose English or Korean, then quit and reopen the app. [Apple’s language settings guide](https://support.apple.com/guide/mac-help/change-the-system-language-mh26684/mac)

## Why are effects missing on a window?

- If you see **Paused**, choose **Resume**. Check **Displays** to see whether your screen is enabled, then check **Excluded Apps** for the app in question.
- Turn on **Show effects on the active window** to include the window you’re using.
- To see snow collect, use a regular window with space above it and turn on **Let snow settle on windows**. For full-screen and maximized windows, also enable **Accumulate on full-screen windows**.
- The preview works even when all displays are turned off in the app. Window Weather uses window geometry and does not need Screen Recording or Accessibility permission.

## How do I move the snowman?

Choose **Snow** and enable **Show Snowman**. Drag its hat, body, or arm. If it’s hidden behind an excluded window, open **Customize Snowman → Position Snowman** and click or drag in the preview. You can choose a display if more than one is enabled. You can also focus the preview and use the arrow keys. The app remembers a position for each display.

## Why doesn’t Live Weather match what I see outside?

Under **Live Weather**, enable **Match effects to the weather** and choose a city. Check the country and region when several places have the same name. Weather data comes from [Open-Meteo](https://open-meteo.com/) and can differ from conditions on your street. The app checks about every 15 minutes while running.

- A manual effect takes priority for 30 minutes. Choose **Resume Live Weather** to switch back sooner.
- Check the **When it’s dry** setting. Snow can appear on a dry day if you chose it as your fallback.
- If the connection fails, the app can use its last observation until that reading is an hour old. It then uses your fallback effect.

## Where are the shortcuts and timers?

Search for Window Weather in Shortcuts to find **Change Effect**, **Hide for 30 Minutes**, **Show Now**, and **Resume Live Weather**. Set up a city first to use the last action.

Control Center buttons and Live Activities require macOS 27.3 or later. To try a countdown, open Window Weather, enable **Show time remaining in Live Activities** and choose **Hide for 30 Minutes**. If the system cannot show the countdown, the timer still runs.

## How do I update or change login settings?

Use the Mac App Store if you installed the app there. For a GitHub installation, choose **Check for Updates…**. To stop automatic startup, disable **Open at login** under **Quick Controls & Startup**.

## Get help

[Open a GitHub issue](https://github.com/mindw96/WeatherWeather/issues) for support, suggestions, privacy questions, or help resetting local settings. Please include the app version, macOS version, installation source, display count, and steps to reproduce the issue.

**Issues are public.** Remove private details from screenshots and leave out credentials, personal documents, and identifying information. Posting an issue may require a GitHub account.
