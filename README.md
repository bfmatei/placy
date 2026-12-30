# Placy

Placy is a macOS menu bar app that places windows on a grid. Point at a window, open the grid with a keyboard shortcut, a mouse button or a trackpad tap, and pick a spot.

<picture>
  <source media="(prefers-color-scheme: light)" srcset="Resources/GridLight.png">
  <img src="Resources/Grid.png" alt="The 4×2 page with the centered half selected, above a row of buttons." width="252">
</picture>
<picture>
  <source media="(prefers-color-scheme: light)" srcset="Resources/SixthsLight.png">
  <img src="Resources/Sixths.png" alt="The 3×2 page with the centered third selected." width="252">
</picture>
<picture>
  <source media="(prefers-color-scheme: light)" srcset="Resources/SplitLight.png">
  <img src="Resources/Split.png" alt="A custom page with a wide middle column in the top row and three equal columns in the bottom row." width="252">
</picture>

You can point anywhere in a window, including at a web page. The pages and the buttons are yours to change, and a button can have its own shortcut. Placy is a native app without any dependencies, and it never connects to the internet.

## Install

Placy needs a Mac with Apple silicon and macOS 14 or newer. Install it with [Homebrew](https://brew.sh):

```sh
brew install --cask bfmatei/tap/placy
open /Applications/Placy.app
```

Or [download Placy](https://github.com/bfmatei/placy/releases/latest/download/Placy.zip), open the zip in Finder and move the app to Applications. Every release is signed, and Apple has checked it for malware. You can also [build it yourself](#development).

The first time, a short tutorial lets you practice on a pretend window, then helps with the next steps. Choose **Show Tutorial…** from Placy’s menu to see it again.

## Let Placy move windows

macOS only allows this if you do. In **System Settings → Privacy & Security**, open **System & App Protection Override**. Before macOS 27.3 the page [has another name](#troubleshooting), and all you have to do there is turn on Placy.

On macOS 27.3 or newer, click **+** and choose Placy. It’s usually under **Recently Requested**, or you can pick it from Applications. Then choose one:

- **Choose Apps** covers only the apps you add. For each one, choose **At Any Time**, or **Ask First** if macOS should check with you. To add another app later, click **ⓘ** next to Placy.
- **Override System Protections** covers every app. macOS has you confirm a long list that includes “Monitor Everything You Do”, then enter your password. The list is the same for every app that asks. [Privacy](#privacy) says what Placy does with it.

To switch between the two, remove Placy with **−** and add it again with **+**.

While Placy has no access, it asks for every app at launch and when you open the page from its settings. Turn on **Ask for each app** in the tutorial or the settings, and it only asks for the app you point at.

## Open the grid

Point at a window and press **⌃⌥⇧⌘S**. Choose **Settings…** from Placy’s menu to change how the grid opens. You can use all three ways at once.

- **Keyboard shortcut.** Use any key with ⌃, ⌥ or ⌘, or a function key on its own. Placy warns you about ones that other apps often use, such as ⌘C.
- **Mouse button.** Use the middle button, a side button or another extra one, with or without modifier keys. This needs access to every app.
- **Trackpad tap.** Tap with three, four or five fingers at once, without pressing down. Swipes, pinches and clicks don’t count. The tap is off until you turn it on.

The trackpad has its own permission, because Placy has to notice the tap over other apps. Turn on Placy in **System Settings → Privacy & Security → Input Monitoring**. macOS describes this as watching your keyboard, but Placy only looks at touches and mouse clicks. Access to every app may already cover this, and Placy’s settings show whether it does.

## Place a window

The grid opens under the pointer, however you open it. Placing a window also brings it to the front.

- **Click a cell** or drag across several. The amber highlight and screen preview follow your selection. The page stays fixed while you drag.
- **Scroll or swipe over the grid** to change pages, or click a mark at the bottom. Each display remembers its own page.
- **Use a button under the grid** for a common spot. Point at it to preview it, then click it.
- **Use the keyboard** if you prefer. The arrow keys move between cells and buttons, and ⇧ with them covers several cells. Return or Space places the window, and Tab changes pages. VoiceOver reads the cells, buttons and pages.
- **Pick the spot a window already fills** to put it back where it was before.
- **Cancel** by moving the pointer off the grid. Escape, or opening the grid again, also closes it. So does releasing a drag outside it.

Placy starts with two pages, eighths (4×2) and sixths (3×2):

| Placement | Page | Selection |
| --- | --- | --- |
| Eighth | 4×2 | One cell |
| Sixth | 3×2 | One cell |
| Top-left quarter | 4×2 | First two cells of the top row |
| Centered half | 4×2 | Middle two columns across both rows |
| Centered third | 3×2 | Middle column across both rows |
| Left two-thirds | 3×2 | First two columns across both rows |
| Top half | Either | Entire top row |

Placements use the display under the pointer and leave room for the Dock and menu bar.

## Make your own pages

In Placy’s settings you can add up to nine pages, reorder them and remove the ones you don’t use.

- Each page has one to four rows and one to eight columns.
- Turn on **Different columns in each row** to split the bottom row differently from the top.
- Drag a line in the preview to resize the cells next to it. Lines snap to 5% steps and thirds.
- **Space between windows** leaves a gap between placed windows and around the edge of the display. Very thin cells get a smaller one.

With more than one display connected, **Show on** chooses which displays show the page. Every display keeps at least one page, and new pages show on all of them.

## Choose the buttons

The row under the cells holds up to five buttons. Add, reorder and remove them in Placy’s settings, or remove them all to hide the row.

- **Full screen** selects every cell, so the window fills the display apart from the Dock and menu bar.
- **Center** centers the window and keeps its size.
- **Next display** moves the window to the same spot on the next display, from left to right. A window that isn’t on the grid keeps its size. The button only shows with more than one display connected.
- **Restore** puts the window back where it was before Placy first moved it. If you move the window yourself and place it again, it goes back to where you put it. It’s dimmed until Placy has moved the window, and Placy forgets these positions when it quits.
- **Custom size** centers the window at a fixed size in points, title bar included. Placy comes with one for 1080p (1920×1080), to record demos that look like a 1080p screen. If a display is too small, the window gets as large as possible in the same shape. The button’s tooltip shows the size you’ll get.
- **Part of the grid** saves a cell or several of them, such as the left two-thirds.

Each button can have its own **Shortcut**, which works on the window under the pointer without opening the grid. If the window already fills that spot, it goes back to where it was before.

## Login and menu bar

- Turn on **Open at login** in Placy’s settings to start it when you sign in. If macOS needs your approval first, a button there opens Login Items.
- Turn on **Hide icon** to remove it from the menu bar. The grid still opens as usual.
- To get to the settings without the icon, open Placy again. You can also **right-click the open grid** for Placy’s menu.

## Update or uninstall

If you installed Placy with Homebrew, run `brew upgrade placy`. It restarts Placy if it’s running. Otherwise, quit Placy, [download it again](https://github.com/bfmatei/placy/releases/latest/download/Placy.zip) and replace the copy in Applications. The bottom of Placy’s settings shows which version you have.

To uninstall:

1. Turn off **Open at login** in Placy’s settings, then choose **Quit Placy** from its menu.
2. If you used Homebrew, run `brew uninstall placy`. Otherwise, move Placy from Applications to the Trash.
3. In **System Settings → Privacy & Security**, remove Placy from **System & App Protection Override** and **Input Monitoring**.
4. To delete its settings too, run `defaults delete dev.matei.placy`.

## Troubleshooting

**I can’t find the permission page.** Apple has renamed it twice:

| macOS | Page in Privacy & Security |
| --- | --- |
| 27.3 or newer | System & App Protection Override |
| 27.0 to 27.2 | Device Control and Data Access |
| 26 or older | Accessibility |

**macOS doesn’t ask, or Placy isn’t in the list.** Since macOS 27.3 you may have to add Placy yourself. Click **+** on the page and choose it. The same goes for Input Monitoring.

**Placy is allowed, but windows don’t move.** This can happen after you build Placy yourself, because macOS treats every build as a new app. Remove Placy from the page with **−**, then allow it again. On macOS 27.3 or newer, also check that the app is one of those you chose.

**The shortcut does nothing.** Another app may use it. Placy’s menu then says **Shortcut unavailable**. Choose a different one in the settings.

**The menu bar icon is missing.** macOS leaves icons out when the menu bar is full. Open Placy again to get to its settings.

**A window won’t move, or doesn’t fill its spot.** Placy skips full-screen windows and ones with a fixed size. Some apps have a minimum size. Placy then keeps the selected edge or center aligned.

**The trackpad tap does nothing.** Turn on Placy in Input Monitoring, then quit it and open it again. If you use three fingers and Look Up opens too, turn off its three-finger tap in **System Settings → Trackpad**.

**The mouse button does nothing.** It needs access to every app. If you only chose some, [switch to every app](#let-placy-move-windows). If macOS can’t see the button, such as a DPI button, give it Placy’s keyboard shortcut in your mouse’s app.

**The menu bar shows that Placy is using its access.** macOS 27.3 does this for every app with this permission. To make it smaller, click **ⓘ** next to Placy on the permission page and turn off **Live Activities**. A badge always stays.

## Privacy

Placy works entirely on your Mac. It has no accounts, ads or analytics, and it never connects to the internet. The link to new versions opens in your browser.

To place a window, Placy looks at which app it belongs to, where it is and how big it is. It doesn’t read titles or anything inside windows, take screenshots, or see what you type in other apps. It only notices:

- the shortcuts you choose. macOS tells Placy about those, and not about other keys
- clicks outside the grid while it’s open, to close it
- extra mouse buttons, if you use one to open the grid
- touches on the trackpad and mouse clicks, if you turn on the trackpad tap

Your settings stay on your Mac.

## Development

Placy uses Apple’s frameworks and has no other dependencies. Building it takes Swift 6 or newer, which comes with Apple’s Command Line Tools. If you don’t have them, run `xcode-select --install` first.

```sh
git clone https://github.com/bfmatei/placy.git
cd placy
make install
open /Applications/Placy.app
```

| Command | What it does |
| --- | --- |
| `make test` | Runs the tests |
| `make app` | Builds `dist/Placy.app` |
| `make run` | Builds the app and opens it |
| `make install` | Builds the app and copies it to Applications |
| `make release` | Signs the app for other Macs and packs it as `dist/Placy.zip` |
| `make publish` | Runs `make release`, then publishes the app on GitHub and Homebrew |
| `make artwork` | Draws the icon and the pictures above again |

The default build uses local ad hoc signing, so macOS treats every rebuild as a new app. You may need to remove Placy from the permission page and allow it again. To avoid that, pass the name of an installed development identity as `SIGN_IDENTITY` to `make app` or `make install`.

`make release` also has Apple check the app, which takes a paid Apple Developer account. Set it up once:

1. [Create a **Developer ID Application** certificate](https://developer.apple.com/help/account/certificates/create-developer-id-certificates/). If Apple asks for an intermediary, choose **G2 Sub-CA**, because the older one expires on February 1, 2027.
2. Create an app-specific password for your [Apple Account](https://account.apple.com). This command asks for it and saves it in your keychain:

   ```sh
   xcrun notarytool store-credentials notary --apple-id you@example.com --team-id YOUR_TEAM_ID
   ```

If Apple rejects the app, `xcrun notarytool log SUBMISSION_ID --keychain-profile notary` says why. If you have several Developer ID certificates, pass the hash of one as `SIGN_IDENTITY`. `security find-identity -v -p codesigning` lists them.

To publish a new version, raise both version numbers in `Resources/Info.plist`, then commit and push. With the [GitHub CLI](https://cli.github.com) signed in, run:

```sh
make publish NOTES="What changed"
```

This attaches `dist/Placy.zip` to a GitHub release and updates the [Homebrew cask](https://github.com/bfmatei/homebrew-tap/blob/main/Casks/placy.rb).

## Security and license

If you find a security problem, please [report it privately](SECURITY.md).

Placy is available under the [MIT License](LICENSE).
