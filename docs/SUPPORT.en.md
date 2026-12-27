# Window Weather support

[한국어](SUPPORT.md) · [Privacy](PRIVACY.en.md) · [Contact the developer](https://github.com/mindw96/WeatherWeather/issues)

Window Weather runs on macOS 14 or later. No account is required to use the app. In Korean, it appears as **쌓임쌓임**.

## How do I open settings or stop the effect?

Click the Dock icon or choose **Settings…** from the menu bar. With Window Weather active, press **⌘,** to open settings or **⌘Q** to quit. Closing settings leaves the effect running.

In 1.4.0, open the app again in Finder or Spotlight if you hide the Dock icon. Choose **General → Hide effects** to select a duration. If effects stay hidden after you resume, check **On battery** in General and **Intensity scale** in Displays.

In version 1.2.0, **Pause** and **Resume** are at the bottom of every settings tab. The eraser clears what has settled. Choose **General → Hide for 30 Minutes** for a temporary break and **Show Now** to end it early.

In **General**, set a keyboard shortcut to hide and restore effects while you work in another app. If a new combination is unavailable, your previous shortcut keeps working. If setup fails the first time, pick another combination and turn the switch back on.

## How do I switch languages?

Version 1.2.0 supports English and Korean. To choose a language for Window Weather alone, open **System Settings → General → Language & Region**. Under **Applications**, add Window Weather or select its existing entry. Choose English or Korean, then quit and reopen the app. [Apple’s language settings guide](https://support.apple.com/guide/mac-help/change-the-system-language-mh26684/mac)

## Why are effects missing on a window?

- If you see **Paused**, choose **Resume**. In **Displays**, click a numbered screen in the layout or use its switch in the list to enable it. Check **Excluded Apps** for the app in question.
- Turn on **Show effects on the active window** to include the window you’re using.
- To see snow collect, use a regular window with space above it and turn on **Effects → Snow → Let snow settle on windows**. For full-screen and maximized windows, also enable **Displays → Accumulate on full-screen windows**.
- The preview works even when all displays are turned off in the app. Window Weather uses window geometry and does not need Screen Recording or Accessibility permission.

## Why is the weather still?

Starting in 1.3.0, turning on **Reduce Motion** in macOS keeps the desktop and preview still. The effect follows windows as you move them and stays hidden on excluded windows. You can still drag the snowman. Turning off Reduce Motion resumes animation unless you paused it in the app.

## How do I move the snowman?

In **Effects**, choose **Snow** and enable **Show Snowman**. Drag its hat, body, or arm. If it’s hidden behind an excluded window, open **Customize Snowman → Position Snowman** and click or drag in the preview. You can choose a display if more than one is enabled. You can also focus the preview and use the arrow keys. The app remembers a position for each display.

## Why doesn’t Live Weather match what I see outside?

Under **Live Weather**, enable **Match effects to the weather** and choose a city. Check the country and region when several places have the same name. Weather data comes from [Open-Meteo](https://open-meteo.com/) and can differ from conditions on your street. The app normally checks every 15 minutes. Starting in 1.2.1, your previous effect stays visible during the first check after relaunch. After a connection failure, retries start at 30 seconds and gradually slow to once every 15 minutes. A restored connection can trigger an earlier check.

- Choose **Refresh Weather** to check again. If you pick an effect yourself, it takes priority for 30 minutes. During that time, **Resume Live Weather** replaces **Refresh Weather** so you can switch back sooner.
- Check the **When it’s dry** setting. Snow can appear on a dry day if you chose it as your fallback.
- If the connection fails, the app can use its last observation until that reading is an hour old. It then uses your fallback effect.

## Where are the shortcuts and timers?

Search for Window Weather in Shortcuts to find **Change Effect**, **Hide for 30 Minutes**, **Show Now**, and **Resume Live Weather**. Set up a city first to use the last action.

Control Center buttons and Live Activities require macOS 27.3 or later. To try a countdown, open **General**, enable **Show time remaining in Live Activities** and choose **Hide for 30 Minutes**. If the system cannot show the countdown, the timer still runs.

## How do I update or change login settings?

Use the Mac App Store if you installed the app there. For a GitHub installation, choose **General → Check for Updates…**. To stop automatic startup, disable **Open at login** under **General → Quick Controls & Startup**.

## Get help

[Open a GitHub issue](https://github.com/mindw96/WeatherWeather/issues) for support, suggestions, privacy questions, or help resetting local settings. Please include the app version, macOS version, installation source, display count, and steps to reproduce the issue.

**Issues are public.** Remove private details from screenshots and leave out credentials, personal documents, and identifying information. Posting an issue may require a GitHub account.
