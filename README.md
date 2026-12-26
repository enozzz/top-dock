<p align="center"><img src="docs/images/icone.png" width="128" height="128" alt="Top Dock icon"></p>

<h1 align="center">Top Dock</h1>

<p align="center">
Your desktops (Spaces) and their windows, always in sight, right in the middle of the Mac menu bar.
</p>

<p align="center">
<a href="https://github.com/enozzz/top-dock/releases"><img src="https://img.shields.io/github/v/release/enozzz/top-dock?include_prereleases&label=download" alt="Latest version"></a>
<img src="https://img.shields.io/badge/status-beta-orange" alt="Beta">
<img src="https://img.shields.io/badge/macOS-14%2B-blue" alt="macOS 14 or later">
<a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT license"></a>
<a href="https://github.com/sponsors/enozzz"><img src="https://img.shields.io/badge/sponsor-%E2%9D%A4-ea4aaa?logo=githubsponsors&logoColor=white" alt="Sponsor Top Dock"></a>
</p>

<p align="center"><a href="https://enozzz.github.io/top-dock/">Website</a> · <a href="README.fr.md">Lire en français</a></p>

<p align="center"><img src="docs/images/barre-au-repos.png" width="589" alt="Top Dock in the menu bar: three desktop pills with their window icons, two icons grouped in orange, and the shelf of apps without windows at the end"></p>

Top Dock is a small, free and open-source menu bar app for macOS: an indicator and switcher for Spaces,
the virtual desktops of macOS, that also shows your windows. One pill per desktop (Space) on each
display, with an icon for each of its windows, so you always know which Space you're on and where
everything is. Hover a pill to peek at a desktop, click to go there, and tidy up your windows and
desktops without leaving the bar.

Top Dock doesn't replace the Dock: it fills the gap between the Dock, which shows your apps, and Mission
Control, which you have to open. It is especially handy with the Dock hidden.

> **Beta.** Top Dock is a young app. It is used every day, but you may run into bugs and rough edges:
> please [report them](https://github.com/enozzz/top-dock/issues/new/choose), it helps a lot.

## Features

**See where everything is**

- One pill per desktop on every display, numbered like in Mission Control, with an icon for each window
  (most recent first, or grouped by app). Optionally, a shelf for open apps without windows, and the
  desktops of your other displays.
- The bar sits in the free space between the app menus and the menu bar icons. You can let it overlap
  them, move it by dragging a pill sideways, or resize its parts by dragging their edges.
- Magnification like the Dock, with the title of the window under the pointer.
- Optionally, a large app icon on every window in Mission Control, to tell them apart at a glance
  (macOS 27 or later).

<p align="center"><img src="docs/images/loupe-et-titre.png" width="679" alt="The pill under the pointer magnified, with the title of the window below its icon"></p>

**Switch instantly**

- Hover a pill and its desktop appears at once, without the sliding animation. Leave the bar and you
  are back where you started. Click and you stay.
- Click an icon to bring its window to the front.

**Previews**

- Hover an icon to see thumbnails of that app's windows; pause on one to see it at full size.
- Optionally, whole desktops in miniature, their windows spread out like in Mission Control. The window or
  the desktop under the pointer can also grow, and the rest dim.

<p align="center"><img src="docs/images/apercus-des-fenetres.png" width="800" alt="Thumbnails of the three TextEdit windows, one of them on another desktop, under the bar (light mode)"></p>
<p align="center"><img src="docs/images/bureaux-en-miniature.png" width="800" alt="Three desktops in miniature side by side under the bar, each with its own wallpaper and windows"></p>

**Organize**

- Drag a window by its title bar onto a pill to carry it to that desktop. Or drop its icon, a group or
  a selection onto another desktop's pill to send the windows there while you stay where you are; a
  right-click offers “Move To” as well (macOS 26.4 or later).
- Drag an icon onto the trash and hold until its ring fills to close its window, or onto “Duplicate”
  to open a new one.
- Middle-click an icon to close its window, like a tab; on a desktop's pill, it closes the desktop if it
  has no windows, and on a shelf icon it quits the app. What will close fades first and closes once the
  pointer leaves the bar and its previews; until then, clicking it again cancels it.
- Drop an icon onto another to group their windows, like folders on iOS: one click brings the whole
  group to the front. Groups can be renamed and colored.
- Create a desktop with the “+” that appears on hover, close one with a right-click on its pill.
- Reorder desktops: ⌘-drag a pill, or right-click it › “Move Desktop Left” or “Move Desktop Right”
  (macOS 26.4 or later). Selected pills move together, and can be dragged by their number without ⌘.
- ⌘-click and ⇧-click to select several windows or desktops and act on them at once.

**Fits your setup**

- Hides automatically like the Dock if you want; many settings per display, and a performance mode.
- No need to disable System Integrity Protection (SIP): Top Dock works with it turned on.
- Works with VoiceOver, Reduce Motion, Reduce Transparency and Increase Contrast.
- Available in English, French, Spanish, German and Italian.
- Light on resources: about 0.2 % of CPU when idle.

## Top Dock and similar apps

- **Space indicators** such as WhichSpace or Spaceman show the current Space, or every Space, in the menu
  bar. Top Dock also shows the windows on each one, switches Spaces on hover and lets you organize
  windows and desktops from the bar.
- **Window switchers** such as AltTab show your windows when you press a shortcut. Top Dock keeps them in
  sight, desktop by desktop.
- **Window managers** such as Rectangle or yabai place and resize windows. Top Dock doesn't: it
  complements them rather than replacing them.

## Install

Requires macOS 14 Sonoma or later, on Apple silicon or Intel.

1. Download `TopDock.dmg` from the latest version on the
   [Releases page](https://github.com/enozzz/top-dock/releases).
2. Open it and drag **TopDock** into **Applications**.
3. Open Top Dock. The first time, macOS refuses to open it: this version is not notarized by Apple yet,
   which requires a paid developer account. Close the message without moving the app to the Trash,
   open **System Settings › Privacy & Security**, scroll down to the message about Top Dock, click
   **Open Anyway**, then confirm (macOS may ask for your password). On macOS 14, you can instead
   Control-click the app in Applications and choose **Open**.
4. Top Dock explains, then asks for two permissions: **Accessibility** and **Screen Recording**. After
   allowing Screen Recording, click **Relaunch Top Dock** when it offers to.

Top Dock lives in the menu bar: its icon gives access to **Settings…**, **Permissions…**, **Pause** and
**Quit Top Dock**.

**Updates.** There are no automatic updates yet. To hear about new versions, click **Watch › Custom ›
Releases** at the top of this page. To update, quit Top Dock, replace it in Applications with the new
download, and allow it once more with **Open Anyway**. macOS may then no longer recognize the
permissions: if Top Dock says one is missing while it is checked, select Top Dock in that list in System
Settings, remove it with **−**, then allow it again.

**Uninstall.** Quit Top Dock from its menu bar icon, then move it to the Trash. You can also remove it
from the Accessibility and Screen Recording lists in System Settings › Privacy & Security. Its settings
are in `~/Library/Preferences/io.github.enozzz.topdock.plist` and its reports in
`~/Library/Logs/Top Dock` (in the Finder, **Go › Go to Folder…**).

## Privacy

- No account, no analytics, no tracking. This version makes no network request at all.
- **Accessibility** is used to switch desktops, measure the menu bar, focus and close windows, fit a
  window you send to a smaller display, receive clicks on the bar itself, hold the pointer at the edge of
  the display while previews are cut off there and, if you turn them on, place app icons on windows in
  Mission Control. The keyboard is only watched for Esc, while you drag or select something in the bar,
  and Top Dock checks how long ago a key was last pressed, never which one. The optional global shortcuts
  use the standard system hotkeys. Without this permission, Top Dock shows your desktops but cannot
  switch between them.
- **Screen Recording** is used only for window previews and titles. Captures stay in memory and are
  never written to disk. macOS may briefly show its recording indicator while a preview is captured, and
  from macOS 15 on it asks from time to time to confirm this permission. Without it, there are no
  previews and app names replace window titles.
- **Save a Report**, in the menu bar icon, writes a text file to `~/Library/Logs/Top Dock` and sends it
  nowhere. It lists identifiers of displays, desktops, windows and apps, the names of your displays,
  your Mac model and language, the settings you changed and the names of your window groups, never a
  window title. Read it before attaching it to an issue.

## Known limitations

- **Creating and closing desktops** happens directly when macOS allows it (recent versions), without
  opening Mission Control. Otherwise, or if macOS refuses, it goes through Mission Control, which opens
  for a moment; if Mission Control doesn't respond as expected on a version of macOS, these actions are
  grayed out (**Try Again** in Settings › Desktops).
- **Moving a window to another desktop** by dropping its icon on a pill, or with “Move To”, needs macOS
  26.4 or later, which lets an app do it without turning off System Integrity Protection; on earlier
  versions, the icon stays in its pill. Dragging the window itself, by its title bar, onto a pill works
  everywhere. It needs the “Move left a Space” and “Move right a Space” shortcuts (Control-Left Arrow
  and Control-Right Arrow, on by default) in System Settings › Keyboard › Keyboard Shortcuts… › Mission
  Control.
- **Reordering desktops** from the bar needs macOS 26.4 or later; on earlier versions, or if macOS
  refuses, use Mission Control.
- Previews of a desktop that isn't shown display the last known image, marked with a clock.
- A window closed while minimized or in full screen stays in its group until Top Dock is relaunched.
- **MacBooks with a notch**: the bar goes to one side of the notch, but this has only been tried with a
  simulated notch so far. If macOS hides Top Dock's icon because the menu bar is too crowded, its menu
  and Settings can't be reached: make room by removing other icons, or set an “Open Settings” shortcut
  beforehand in Settings › Clicks and shortcuts.
- When there isn't enough room in the menu bar, the bar shrinks, down to the current desktop's pill, or
  hides.

## Build from source

You need Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
git clone https://github.com/enozzz/top-dock.git
cd top-dock
make install
```

`make install` builds the Release configuration, copies it to `~/Applications/TopDock.app` and launches
it. `make test` runs the tests; `make lint` needs SwiftLint and SwiftFormat
(`brew install swiftlint swiftformat`).

Without a certificate, the app is signed ad hoc and macOS may ask for the permissions again after each
build. To keep them, copy `Config/Signature.local.xcconfig.exemple` to `Config/Signature.local.xcconfig`
and set your own Apple Development team.

The code and its comments are written in French; [CONTRIBUTING.md](CONTRIBUTING.md) sums up the rules.

## Feedback

Bug reports and ideas are welcome in the [issues](https://github.com/enozzz/top-dock/issues), in English
or French. See [CONTRIBUTING.md](CONTRIBUTING.md) before proposing a change, and
[SECURITY.md](SECURITY.md) to report a security problem privately.

## Support Top Dock

Top Dock is free and open source. If it makes your days easier, you can support its development on
[GitHub Sponsors](https://github.com/sponsors/enozzz), with a one-time or monthly donation. Thank you!

## License and credits

Top Dock is free software under the [MIT license](LICENSE).

- Instant desktop switching uses the C library of
  [InstantSpaceSwitcher](https://github.com/jurplel/InstantSpaceSwitcher) by jurplel, under the MIT
  license ([Vendor/ISS](Vendor/ISS)).
- Sending a window to another desktop is adapted from [WhichSpace](https://github.com/gechr/WhichSpace)
  by George Christou, under the MIT license.
- Bringing one window to the front without the app's other windows is adapted from
  [yabai](https://github.com/asmvik/yabai) by Åsmund Vikane, under the MIT license.
- Update support comes from [Sparkle](https://sparkle-project.org), under the MIT license; it stays
  inactive until signed releases are available.

Their license texts ship inside the app, in `Contents/Resources/licences-tierces.txt`.
