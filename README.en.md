<p align="center">
  <img src="https://raw.githubusercontent.com/m-finder/FancyToolApp/main/doc/icon.png" width="112" height="112" alt="FancyTool icon">
</p>

<h1 align="center">FancyTool</h1>

<p align="center">Make your macOS menu bar more useful—and more fun.</p>

<p align="center"><a href="README.md">简体中文</a> · English</p>

<p align="center">
  <a href="https://github.com/m-finder/FancyTool/releases">Download FancyTool</a> ·
  <a href="#quick-start">Get started</a> ·
  <a href="https://github.com/m-finder/FancyTool/issues">Report an issue</a>
</p>

<p align="center">macOS 14.6+ · Swift / SwiftUI / AppKit · Free and open source</p>

FancyTool brings colorful text, clipboard history, system monitoring, quick controls, and screenshots to your menu bar, along with animated icons and a status dog. Enable the modules you need for a lightweight, practical Mac utility with a little personality.

## Animated module previews

<table>
  <tr><th>Texter</th><th>Monitor</th></tr>
  <tr>
    <td align="center"><a href="https://raw.githubusercontent.com/m-finder/FancyToolApp/main/doc/screenshots/texter.gif"><img src="https://raw.githubusercontent.com/m-finder/FancyToolApp/main/doc/screenshots/texter.gif" width="384" alt="Signature colors, borders, and the status pup making a heart"></a></td>
    <td align="center"><a href="https://raw.githubusercontent.com/m-finder/FancyToolApp/main/doc/screenshots/monitor.gif"><img src="https://raw.githubusercontent.com/m-finder/FancyToolApp/main/doc/screenshots/monitor.gif" width="384" alt="Menu bar metrics and the live system monitor panel"></a></td>
  </tr>
  <tr><th>Duo · Mode 1</th><th>Runner</th></tr>
  <tr>
    <td align="center"><a href="https://raw.githubusercontent.com/m-finder/FancyToolApp/main/doc/screenshots/duo-ring.gif"><img src="https://raw.githubusercontent.com/m-finder/FancyToolApp/main/doc/screenshots/duo-ring.gif" width="384" alt="Ring-style Duo controls with barking on volume changes and a face mask when muted"></a></td>
    <td align="center"><a href="https://raw.githubusercontent.com/m-finder/FancyToolApp/main/doc/screenshots/runner.gif"><img src="https://raw.githubusercontent.com/m-finder/FancyToolApp/main/doc/screenshots/runner.gif" width="384" alt="Animated icon settings and status pup animations"></a></td>
  </tr>
  <tr><th>Duo · Mode 2</th><th>Rounder</th></tr>
  <tr>
    <td align="center"><a href="https://raw.githubusercontent.com/m-finder/FancyToolApp/main/doc/screenshots/duo-battery.gif"><img src="https://raw.githubusercontent.com/m-finder/FancyToolApp/main/doc/screenshots/duo-battery.gif" width="384" alt="Battery-style Duo controls with barking on volume changes and a face mask when muted"></a></td>
    <td align="center"><a href="https://raw.githubusercontent.com/m-finder/FancyToolApp/main/doc/screenshots/rounder.gif"><img src="https://raw.githubusercontent.com/m-finder/FancyToolApp/main/doc/screenshots/rounder.gif" width="384" alt="Screen corners and corner radius settings"></a></td>
  </tr>
  <tr><th colspan="2">Paster</th></tr>
  <tr>
    <td align="center" colspan="2"><a href="https://raw.githubusercontent.com/m-finder/FancyToolApp/main/doc/screenshots/paster.gif"><img src="https://raw.githubusercontent.com/m-finder/FancyToolApp/main/doc/screenshots/paster.gif" width="900" alt="Clipboard history and pinned item examples"></a></td>
  </tr>
  <tr><th colspan="2">Shotter</th></tr>
  <tr>
    <td align="center" colspan="2"><a href="https://raw.githubusercontent.com/m-finder/FancyToolApp/main/doc/screenshots/shotter.gif"><img src="https://raw.githubusercontent.com/m-finder/FancyToolApp/main/doc/screenshots/shotter.gif" width="900" alt="Adding a rectangle, arrow, step number, and text to a screenshot of Settings"></a></td>
  </tr>
</table>

### Status dog interactions

| Copy feedback · Paster | Screenshot feedback · Shotter | Click interaction · Runner |
| --- | --- | --- |
| Fetches a note after copying | Raises a camera after a screenshot | Left-click for head pats or a spin |

<p align="center"><a href="https://raw.githubusercontent.com/m-finder/FancyToolApp/main/doc/screenshots/interactions.gif"><img src="https://raw.githubusercontent.com/m-finder/FancyToolApp/main/doc/screenshots/interactions.gif" width="900" alt="Status dog interactions for copy, screenshots and clicks"></a></p>

Menu bar folding is unavailable on macOS 27 and later.

## Features

| Module | Features |
| --- | --- |
| **Texter** | Edit menu bar text, choose fonts and gradient colors, and add shimmer, a signature or rainbow border with a choice of direction, and a gradient background. |
| **Paster** | Keep text and image clipboard history, pin items, limit both item count and total size to 256 MB, search by content or source application, and optionally paste automatically. |
| **Monitor** | Show CPU, memory, storage, battery, and network speed as needed, with a compact menu bar layout and a panel of live values and charts. |
| **Duo** | See battery, Wi-Fi, and sound status in one menu bar item. Control Bluetooth, volume, and display appearance; choose Wi-Fi networks, paired devices, and input sources. |
| **Shotter** | Capture a region, window, or screen with pixel dimensions shown during selection, or manually scroll within a fixed area to stitch a long screenshot. Add shapes, arrows, freehand strokes, highlights, text, numbers, and opaque redactions. Adjust colors, line widths, and font sizes; move or delete annotations; undo, redo, pin, copy, or save a full-resolution PNG. |
| **Runner** | Choose built-in animations or drop in custom GIFs, resized for display on import with file size and frame count limits, and adjust playback speed with CPU usage. The status dog reacts to system load, charging, inactivity, screenshot copies, and signature changes. |
| **Rounder** | Add adjustable rounded corners to the screen. |

The interface supports Simplified Chinese, English, Japanese, Korean, German, and French. FancyTool checks for updates once a day, supports manual checks, and shows a menu bar notice when a new version is available.

## Quick start

1. Download FancyTool from [Releases](https://github.com/m-finder/FancyTool/releases), move it to **Applications**, and launch it.
2. Open the FancyTool menu in the menu bar and enable the modules you need.
3. Open **Settings** to configure signatures, monitoring, clipboard history, screenshot shortcuts, and animated icons.

### Common actions

| Action | How |
| --- | --- |
| Open the clipboard panel | `⇧⌘C`; configurable in Settings |
| Take a screenshot | `⇧⌘S`; configurable in Settings |
| Take a scrolling screenshot | Select an area within one display, then click **Scrolling screenshot** in the toolbar or press `S`. Scroll down inside the area, then click **Finish** to edit, copy, or save the long screenshot |
| Focus clipboard search | `⌘F`; separate search terms with spaces |
| Change clipboard page | `Tab` / `⇧Tab` |
| Select a clipboard item on the current page | `⌘1`–`⌘5` |
| Confirm text and close Texter | Press `Return` in the input field |
| Close Texter, Monitor, or Duo | Click its menu bar item again, click outside the panel, or press `Esc` |
| Undo / redo screenshot annotations | `⌘Z` / `⇧⌘Z` |
| Adjust a screenshot selection | Hold `Shift` to select a square or `Space` to move the selection while dragging; press `Return` to capture the screen under the pointer |
| Edit screenshot annotations | Press `V` to select or move an annotation, `Delete` to remove it, or arrow keys to nudge it |
| Copy / save a screenshot | Press `⌘C` or `Return` to copy, or `⌘S` to save a PNG; while entering text, `Return` confirms the text |
| Interact with the status dog | Left-click to spin; right-click to open the menu |

The screenshot toolbar provides colors, line widths, and font sizes. Select an existing annotation to change its style. Click the active drawing tool again to return to selection mode, or double-click text to edit it. Copying or saving flattens annotations and opaque redactions into the image.

A live preview shows the stitched image and its pixel dimensions while scrolling. Keep fixed toolbars and floating content outside the selected area, and leave some overlap between views. If content is missing, scroll back until the preview resumes, then continue down slowly.

### Permissions

| Feature | Required permission |
| --- | --- |
| Screenshots | Screen Recording |
| Clipboard automatic paste | Accessibility; without it, you can still copy a history item and paste manually |
| Nearby Wi-Fi networks in Duo | Location Services, requested when you open the network list |
| Paired Bluetooth devices in Duo | Bluetooth, requested when you open the device list |

Manage these permissions in **System Settings → Privacy & Security**.

## System support

| macOS version | Details |
| --- | --- |
| **14.6 or later** | Minimum supported version |
| **26 or later** | Texter, Monitor, Duo, and Paster use native glass materials; earlier versions use a compatible appearance |

## Build from source

Use Xcode with the **macOS 26 SDK or later**. The project uses Swift 6 and resolves dependencies through Swift Package Manager.

```sh
git clone https://github.com/m-finder/FancyTool.git
cd FancyTool
open FancyTool.xcodeproj
```

Select the `FancyTool` scheme, configure signing for your environment, and run. To check compilation without signing:

```sh
xcodebuild -project FancyTool.xcodeproj \
  -scheme FancyTool \
  -configuration Debug \
  -sdk macosx \
  build CODE_SIGNING_ALLOWED=NO
```

## Support the project

FancyTool is free and open source. Feedback is welcome. You can also [buy the author a coffee ☕️](https://www.ifdian.net/a/m-finder).

<details>
<summary>Thank you to our supporters</summary>

| Name | Amount | Date | Message |
| --- | --- | --- | --- |
| *龙 | ¥10.00 | 2025-08-27 15:00:00 | ☕️ |
| *豪 | ¥50.00 | 2025-09-02 23:12:00 | — |
| *强 | ¥5.00 | 2025-11-01 11:55:00 | Pretty good |

</details>

## License

FancyTool is open-source software licensed under the MIT license.
