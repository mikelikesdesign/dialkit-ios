# DialKit for iOS

Tune your SwiftUI app's values live, on device. DialKit adds a drawer of sliders, toggles, color pickers, and spring editors to any screen, so you can dial in sizes, colors, and animations while the app runs, compare versions side by side, and write the results straight back into your Swift code.

## Try it with Claude Code

Open your iOS project in [Claude Code](https://claude.com/claude-code) and paste:

```text
Add DialKit (https://github.com/mikelikesdesign/dialkit-ios) to this app as a Swift
package, tracking the main branch, and follow its README.

Pick one SwiftUI screen with visual values worth tuning, like sizes, corner radii,
spacing, colors, opacity, and spring animations. Move those values into a Codable,
Equatable model struct whose property defaults are the current values. Create a
DialPanelState for it with matching controls (sliders with sensible ranges, colors as
hex strings, DialSpring for animations), bind the view to dial.values, and add a single
DialRoot overlay at the top of the screen. Then build and run it so I can try the drawer.
```

When you like what you've tuned, ask it to set up [Save changes](#save-changes-optional) too, or tap **Copy prompt** in the drawer and paste the values back into Claude Code.

![DialKit demo](media/dialkit.gif)

## Credit

This Swift package is based on the original [DialKit repository](https://github.com/joshpuckett/dialkit) by [Josh Puckett](https://github.com/joshpuckett).

## What you get

- Config-driven controls keyed by writable key paths into your model
- Shared global store for multiple panels
- Optional draggable FAB with persisted position per `storageID`
- Mobile drawer presentation plus inline presentation
- Content-sized iPhone drawer with medium/tall drag states and shared multi-panel picker
- Iterations viewer with an editable base, preview gallery, and optional persistence
- Optional Save changes that writes tuned values into your Swift code
- Built-in copy action, color picker, tap-to-edit sliders, drag guide marks, and slider step haptics
- Nested groups, spring controls, transition controls, actions, text, toggle, color, select, and slider controls

## Requirements

- iOS 17 or later
- Xcode 15.3 or later (Swift 5.10)
- A model type that conforms to `Codable` and `Equatable`
- macOS 14 or later to build the package or run `swift test` on a Mac
- For [Save changes](#save-changes-optional): the Mac you build on, and, to save from an iPhone, a phone on the same local network

The drawer is designed for iPhone first. The package also builds for macOS so it can be developed and tested on a Mac, and a dedicated iPad presentation isn't available yet.

## Installation

### Xcode

1. Choose **File > Add Package Dependencies…**
2. Paste `https://github.com/mikelikesdesign/dialkit-ios`
3. Set **Dependency Rule** to **Branch** `main` and add the **DialKit** library to your app target.

The latest tag, `v0.3`, predates the iterations viewer and Save changes, so track `main` to get everything in this README.

### Package.swift

```swift
dependencies: [
    .package(url: "https://github.com/mikelikesdesign/dialkit-ios.git", branch: "main")
],
targets: [
    .target(
        name: "MyApp",
        dependencies: [
            .product(name: "DialKit", package: "dialkit-ios")
        ]
    )
]
```

Then import it where you need it:

```swift
import DialKit
```

## Quick Start

A complete SwiftUI screen with a tunable card. Run it, tap the floating button, and drag the sliders:

```swift
import DialKit
import SwiftUI

struct CardModel: Codable, Equatable {
    var title = "Card"
    var cornerRadius = 24.0
    var isEnabled = true
    var fill = "#F97316"
    var style = "glass"
    var spring: DialSpring = .default
    var transition: DialTransition = .default
}

struct CardPreview: View {
    @StateObject private var dial = DialPanelState(
        name: "Card",
        initial: CardModel(),
        controls: [
            .text("title", keyPath: \.title),
            .slider("cornerRadius", keyPath: \.cornerRadius, range: 0.0...48.0, step: 1.0),
            .toggle("isEnabled", keyPath: \.isEnabled),
            .color("fill", keyPath: \.fill),
            .select("style", keyPath: \.style, options: ["glass", "solid"]),
            .group(
                "motion",
                children: [
                    .spring("spring", keyPath: \.spring),
                    .transition("transition", keyPath: \.transition),
                    .action("shuffle")
                ]
            )
        ],
        onAction: { path in
            print("Dial action:", path)
        }
    )

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: dial.values.cornerRadius)
                .fill(dial.values.isEnabled ? .orange : .gray)
                .overlay {
                    Text(dial.values.title)
                        .foregroundStyle(.white)
                }
                .padding(40)

            DialRoot(
                position: .bottomRight,
                defaultOpen: false,
                mode: .drawer,
                storageID: "card-preview"
            )
        }
    }
}
```

A few important details:

- Keep `DialPanelState` alive for as long as you want the panel to exist. In SwiftUI that usually means `@StateObject`.
- `dial.values` is the source of truth for the tuned values.
- You only need one `DialRoot` to render every active panel.
- In drawer mode, `DialRoot` shows a draggable FAB by default and opens a mobile bottom drawer when tapped.
- If you do not want the FAB on screen, use the binding-driven drawer initializer and open DialKit from your own control or gesture.


## Core Concepts

DialKit has three main pieces:

- `DialPanelState<Model>`: owns the editable values for one panel
- `DialControl<Model>`: describes the controls that should be shown for that model
- `DialRoot`: renders every registered panel from the shared global store

The typical flow is:

1. Define a `Model` that contains the values you want to tune.
2. Create a `DialPanelState<Model>` with an initial value and a list of controls.
3. Bind your UI directly to `dial.values`.
4. Add a single `DialRoot` near the top of your screen hierarchy.


## Public API Overview

### `DialRoot`

Default FAB-driven drawer setup:

```swift
DialRoot(
    position: .bottomRight,
    defaultOpen: false,
    mode: .drawer,
    storageID: "default"
)
```

Host-controlled drawer setup:

```swift
@State private var isDialPresented = false

DialRoot(
    position: .bottomRight,
    storageID: "default",
    showsFAB: false,
    isPresented: $isDialPresented
)
```

Supported positions:

- `.topRight`
- `.topLeft`
- `.bottomRight`
- `.bottomLeft`

In drawer mode, `position` is the initial FAB anchor, not a panel alignment.

Supported modes:

- `.drawer`: draggable FAB + mobile bottom drawer
- `.inline`: always-expanded panel rendered in place

Drawer behavior:

- `defaultOpen: false` starts closed with only the FAB visible when you use the legacy drawer initializer
- `defaultOpen: true` starts with the drawer open at the medium height
- the mobile drawer can be dragged between medium and tall states, then dragged down to dismiss
- short control lists size the drawer to content; longer lists scroll once the drawer reaches its height cap
- `isPresented` makes the host app the source of truth for drawer visibility
- when `isPresented` changes to `true`, DialKit opens the drawer at the medium height
- when `isPresented` changes to `false`, DialKit dismisses the drawer
- user-driven dismissals also write `false` back into the binding
- `showsFAB` defaults to `false` on the binding-driven initializer; set it to `true` if you want both your own trigger and the built-in FAB
- `storageID` namespaces the persisted FAB position only when the FAB is enabled

The package declares macOS support so it can be built and tested from a Mac host, but `drawer` mode is currently iPhone-first. A dedicated iPad presentation is deferred for now.

### Custom Triggers

You can open DialKit from your own app UI by toggling a Boolean binding. In the demo, the drawer opens with a triple tap gesture instead of the default FAB.

![Drawer interaction demo](media/drawer-interaction.gif)

```swift
import DialKit
import SwiftUI

struct CardModel: Codable, Equatable {
    var title = "Card"
    var cornerRadius = 24.0
    var isEnabled = true
}

struct CardPreview: View {
    @StateObject private var dial = DialPanelState(
        name: "Card",
        initial: CardModel(),
        controls: [
            .text("title", keyPath: \.title),
            .slider("cornerRadius", keyPath: \.cornerRadius, range: 0.0...48.0, step: 1.0),
            .toggle("isEnabled", keyPath: \.isEnabled)
        ]
    )
    @State private var isDialPresented = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: dial.values.cornerRadius)
                .fill(dial.values.isEnabled ? .orange : .gray)
                .overlay {
                    Text(dial.values.title)
                        .foregroundStyle(.white)
                }
                .padding(40)

            Button("Tune Card") {
                isDialPresented = true
            }
            .buttonStyle(.borderedProminent)
            .padding()

            DialRoot(
                position: .bottomRight,
                storageID: "card-preview",
                showsFAB: false,
                isPresented: $isDialPresented
            )
        }
    }
}
```

Any SwiftUI interaction can drive the same binding. In the demo, a triple-tap gesture flips `isDialPresented` to `true`; you can also use a toolbar button, a custom overlay handle, a long-press gesture, or any other SwiftUI interaction that opens the drawer.

### `DialPanelState<Model>`

```swift
DialPanelState(
    name: "Card",
    initial: CardModel(),
    controls: [...],
    onAction: { path in ... }
)
```

Public behavior:

- `values`: the current tuned model
- `updateValues(_:)`: commit programmatic edits, including changes inside reference models
- `presets`: saved presets for that panel
- `activePresetID`: currently loaded preset, if any
- `controls`: the current control definitions
- `configure(name:initial:controls:)`: update the control config at runtime
- `savePreset(named:)`: returns whether a new version was saved
- `versionSaveError`: the last save failure, cleared after a successful save
- `loadPreset(id:)`
- `clearActivePreset()`
- `deletePreset(id:)`
- `renameVersion(id:name:)` (pass `nil` for the base)
- `copyInstructionText()`

For programmatic edits to a class model, or a struct containing class instances, use
`updateValues` so DialKit publishes the change, invalidates the selected thumbnail,
and saves the selected version when persistence is enabled:

```swift
dial.updateValues { values in
    values.opacity = 0.3
}
```

Each call commits the model and invalidates its preview. Direct in-place mutations
such as `dial.values.opacity = 0.3` on a class, or edits through another reference to
that object, cannot be observed automatically. Models containing only value types
can continue to use direct property edits on `dial.values`.

Saving a version copies the outgoing model so further edits belong to the new
version. Models containing only value types are copied directly. For reference
models, DialKit uses a `Codable` round-trip by default, including models encoded
as a single scalar value.

If a class or a nested reference has state excluded from `Codable`, supply
`copyValues`. For example, if your model implements an independent `deepCopy()`:

```swift
let dial = DialPanelState(
    name: "Card",
    initial: CardModel(),
    controls: CardModel.controls,
    copyValues: { $0.deepCopy() }
)
```

The copier must preserve every version-relevant property and independently copy
every mutable reference, without modifying the original. It may throw if copying
is unavailable. Use value-based `Equatable` that compares all version-relevant
state. DialKit rejects copies that change those values or the configured control
values: `savePreset` returns `false`, sets `versionSaveError`, and leaves the
versions and selection intact. The built-in save button displays the error.

`copyValues` preserves in-memory state; persistence still saves only properties
included in `Codable`. Include a property in your encoding if it must survive
an app restart.

### `DialStore`

```swift
DialStore.shared
```

`DialPanelState` instances automatically register with the shared global store, and `DialRoot` renders whatever is currently active from that store. Most apps do not need to talk to `DialStore` directly, but it is public.

### `DialPreset<Model>`

`presets` is an array of public `DialPreset<Model>` values. Each preset contains:

- `id`
- `name`
- `values`

## Defining Controls

DialKit uses writable key paths into your model. Each control gets a path string and a key path.

```swift
[
    .slider("opacity", keyPath: \.opacity, range: 0.0...1.0, step: 0.05),
    .slider("blur", keyPath: \.blur, range: 0.0...40.0, step: 1.0, unit: "pt"),
    .toggle("enabled", keyPath: \.enabled),
    .text("title", keyPath: \.title, placeholder: "Title"),
    .color("fill", keyPath: \.fill),
    .select(
        "style",
        keyPath: \.style,
        options: [
            DialOption("glass", label: "Glass"),
            DialOption("solid", label: "Solid")
        ]
    ),
    .spring("spring", keyPath: \.spring),
    .transition("transition", keyPath: \.transition),
    .group("motion", collapsed: false, children: [...]),
    .action("shuffle")
]
```

Supported controls:

- `slider`: numeric values backed by `Double`, `Float`, `CGFloat`, or `Int`, with optional `step` and `unit`
- `toggle`: `Bool`
- `text`: `String`
- `color`: `String` hex color values
- `select`: `String` with either `[String]` or `[DialOption]`
- `spring`: `DialSpring`
- `transition`: `DialTransition`
- `group`: nested folders of controls
- `action`: callback-only button routed through `onAction`

Paths are also used to generate stable action identifiers. A nested action inside `group("motion")` with `action("shuffle")` is delivered as `motion.shuffle`.

### `DialOption`

`DialOption` is a public helper type for labeled select options:

```swift
DialOption("glass", label: "Glass")
DialOption(value: "spring-physics", label: "Physics Spring")
```

Use `[String]` when the stored value and visible label should match. Use `[DialOption]` when you want a separate stored value and display label.

## Working With Multiple Panels

Multiple panel states can exist at the same time. They automatically register with the shared `DialStore`.

```swift
struct MultiPreview: View {
    @StateObject private var cardDial = DialPanelState(
        name: "Card",
        initial: CardModel(),
        controls: CardModel.controls
    )

    @StateObject private var shadowDial = DialPanelState(
        name: "Shadow",
        initial: ShadowModel(),
        controls: ShadowModel.controls
    )

    var body: some View {
        ZStack {
            PreviewSurface(card: cardDial.values, shadow: shadowDial.values)
            DialRoot(storageID: "multi-preview")
        }
    }
}
```

Drawer mode uses one shared drawer. If multiple panels are active, DialKit shows a picker in the drawer header and renders the selected panel. Inline mode renders all active panels in place.

## Iterations viewer

Tap **New version** (the plus icon) to fork the current values and start editing the new version. As soon as the drawer has two versions, a horizontal row of thumbnails appears beneath the toolbar. Tap a thumbnail to switch and keep tuning. Swipe sideways to reach more versions.

The panel toolbar holds **Copy prompt** (and **Save changes** while the [helper](#save-changes-optional) runs). Below it, the versions row shows **New version**, and once there are two or more versions, a grid button beside it in both drawer and inline mode. Tap it to open the full gallery. The iPhone sheet opens partway so you can still see the running app. Drag up for more room, or tap a thumbnail to load it and return to the editor. Closing or swiping down leaves the selection alone.

**V1** is the editable base. New saves default to **V2**, **V3**, and so on. Older saved names like **Version 3** count toward the next number. Changes belong to the selected version. Use a card’s **…** menu or long-press to rename it or delete a saved version. The base can be renamed but cannot be deleted; deleting the selected version restores the base. **Copy prompt** still copies the active values and the instruction to apply them as defaults.

On iOS, DialKit captures the exposed area of the app above or below the editor when you save, switch from the strip, or open Versions. The strip also refreshes the active thumbnail after edits settle. Previews come from the editor’s own window. If no preview is available, the version still works. To focus every thumbnail on a particular design, supply a sized SwiftUI view on `DialRoot`:

```swift
DialRoot()
    .dialVersionPreview(for: dial) { values in
        CardArtwork(values: values)
            .frame(width: 360, height: 240)
    }
```

Versions stay in memory by default. To restore values, names, the selected version, and available previews on the next launch, give the panel a stable `persistKey`. Use a different key for each panel and model schema.

```swift
let dial = DialPanelState(
    name: "Card",
    initial: CardModel(),
    controls: CardModel.controls,
    persistKey: "card-study"
)
```

## Save changes (optional)

**Save changes** writes the values you tuned straight into your Swift code, so you don't need to copy a prompt into an AI agent. Your next build starts with the new values.

An app can't edit files on your Mac by itself, so saving uses a small helper, `dialkit-save`, that runs in the background on your Mac. Two one-time additions to your Xcode project start it for you whenever you build in Debug: no Terminal needed. Without the helper, the toolbar shows **Copy prompt** on its own. Save changes exists only in Debug builds.

### Set it up once

1. **Start the helper when you build.** In Xcode choose **Product > Scheme > Edit Scheme**, select **Build > Pre-actions**, click **+ > New Run Script Action**, set **Provide build settings from** to your app, and paste:

   ```sh
   # DialKit Save changes (Debug only): starts the dialkit-save helper in the background.
   PACKAGES="${BUILD_DIR%/Build/*}/SourcePackages"
   for dir in "${DIALKIT_PATH:-}" $(sed -n 's/.*"location" *: *"\(\/[^"]*\)".*/\1/p' "$PACKAGES/workspace-state.json" 2>/dev/null) "$PACKAGES"/checkouts/*; do
     if [ -f "$dir/Tools/DialKitSave/xcode-pre-build.sh" ]; then exec /bin/sh "$dir/Tools/DialKitSave/xcode-pre-build.sh"; fi
   done
   ```

   Turn on **Shared** for the scheme if your team should get it too. The script finds DialKit through Swift Package Manager; set a `DIALKIT_PATH` build setting if yours lives elsewhere.

2. **Bundle the save key.** Select your app target, open **Build Phases**, choose **+ > New Run Script Phase**, name it `Bundle DialKit save key`, and paste:

   ```sh
   # Debug builds only: copy dialkit-save's key so this app can save from a phone.
   if [ "$CONFIGURATION" = "Debug" ] && [ -f "$SCRIPT_INPUT_FILE_0" ]; then
     cp "$SCRIPT_INPUT_FILE_0" "$SCRIPT_OUTPUT_FILE_0"
     chmod 644 "$SCRIPT_OUTPUT_FILE_0"
   else
     rm -f "$SCRIPT_OUTPUT_FILE_0"
   fi
   ```

   Under **Input Files** add `$(SRCROOT)/.dialkit/save-key`, and under **Output Files** add `$(TARGET_BUILD_DIR)/$(UNLOCALIZED_RESOURCES_FOLDER_PATH)/DialKitSaveKey`.

3. **Let a phone find it.** Add these keys to your app's Info.plist (a Debug-only one if you have it):

   ```xml
   <key>NSBonjourServices</key>
   <array>
       <string>_dialkit-save._tcp</string>
   </array>
   <key>NSLocalNetworkUsageDescription</key>
   <string>DialKit finds dialkit-save on your Mac to save tuned values into your code.</string>
   ```

Then build and run. Both scripts run in Xcode's script sandbox as is; you don't need to turn `ENABLE_USER_SCRIPT_SANDBOXING` off. The first time, the helper builds in the background, which takes a few minutes; your app doesn't wait for it, and **Save changes** appears once the helper is running. After that, every Debug build checks that it's running and starts it if not. There's only ever one copy, and it's rebuilt and restarted by itself when DialKit updates. Release builds never start it or contain the key. The first time you press Save on a phone, iOS asks once to allow local network access.

### Using it

The panel toolbar shows a wide **Save changes** button next to an icon-only **Copy prompt** button, the same layout as DialKit web. Save changes is dimmed when every value already matches your code. Press it and it reads **Saving…**, then **Saved**. The helper logs every save to `~/Library/Logs/DialKitSave.log`, such as `[dialkit] saved 2 values from "Card" to Sources/CardModel.swift`.

To stop the helper, run `"$HOME/Library/Application Support/DialKitSave/build/release/dialkit-save" stop`; your next Debug build starts it again. You can also run it yourself in a Terminal with `swift run --package-path /path/to/dialkit-ios/Tools/DialKitSave dialkit-save` from your project folder, and stop it with Control-C.

### Security

Only apps you built can save. The helper writes to the folder that holds your `.xcodeproj`, where a random key lives in `.dialkit/save-key`, readable only by you. Your Debug builds carry that key, and the app signs each request with it (HMAC-SHA256, with the time and a one-time value, so a request can't be replayed). The key itself never goes over the network. The helper signs its replies the same way, so another device on the Wi-Fi that pretends to be the helper can't make Save appear or claim values were saved.

- The key never goes into git: the helper adds `.dialkit/` to your `.gitignore`, or puts a `.gitignore` inside `.dialkit/` if you have none. Release builds never contain it.
- Anyone you give a Debug build to also gets the key. To change it, delete `.dialkit/save-key` and build again; older builds then see only **Copy prompt**.
- A phone whose build has no key, or a different one, sees only **Copy prompt**, and the Xcode console says how to fix it. The Simulator and Mac apps connect over this Mac's own loopback and need no key.
- The helper refuses connections that don't come from this Mac or a private local network address, handles at most 16 connections at once, and only replaces literal values in `.swift` files under its folder. `dialkit-save --no-lan` accepts the Simulator only.

### What gets written

DialKit remembers the file and line where each `DialPanelState` is created. For each value that differs from your code, the helper updates, in order:

1. a labeled argument in the panel's `initial:` value, such as `initial: CardModel(cornerRadius: 12)`;
2. otherwise the property's default in the model, such as `var cornerRadius = 24.0`.

It replaces number, Bool and string literals, and `DialSpring` and `DialTransition` values, and leaves the rest of the file untouched. Nested model structs work the same way. Anything else, such as a value computed in code or a property without a default, is skipped: the button reads **Saved 3 of 4** (or **Couldn't save**), and for the next 10 seconds the filled Copy prompt button copies just the values that weren't written. The helper's Terminal lists what it skipped and why.

## Actions

Action controls are useful when you want the panel to trigger app logic that is not a direct key-path write.

```swift
let dial = DialPanelState(
    name: "Card",
    initial: CardModel(),
    controls: [
        .group(
            "actions",
            children: [
                .action("shuffle"),
                .action("resetLayout")
            ]
        )
    ],
    onAction: { path in
        switch path {
        case "actions.shuffle":
            print("shuffle")
        case "actions.resetLayout":
            print("reset")
        default:
            break
        }
    }
)
```

## Springs and Transitions

DialKit includes two animation-oriented value types.

### `DialSpring`

```swift
.time(duration: 0.35, bounce: 0.24)
.physics(stiffness: 200, damping: 25, mass: 1)
```

The spring control can switch between time-based and physics-based editing.

Useful public helpers:

```swift
let spring = DialSpring.default
let physics = spring.resolvedPhysics
let faster = spring.updatingTime(duration: 0.2)
let heavier = spring.updatingPhysics(mass: 1.5)
```

### `DialTransition`

```swift
.easing(duration: 0.3, bezier: .standard)
.spring(.default)
```

The transition control supports:

- easing curves via `DialBezier`
- time-based spring mode
- physics spring mode

It also exposes a public mode-switching helper:

```swift
let easing = DialTransition.default.switching(to: .easing)
let physics = DialTransition.default.switching(to: .advanced)
```

## Colors

Color controls are stored as strings for parity with the upstream DialKit model.

Supported formats:

- `#RGB`
- `#RRGGBB`
- `#RRGGBBAA`

Example:

```swift
var fill = "#F97316"
```

DialKit converts these values to SwiftUI colors internally for the built-in control UI, and the built-in color control preserves alpha when you use `#RRGGBBAA`.

## Runtime Reconfiguration

You can swap the control schema at runtime by calling `configure(name:initial:controls:)` on an existing panel state.

```swift
dial.configure(
    name: "Card",
    initial: CardModel(),
    controls: CardModel.advancedControls
)
```

When you reconfigure a panel:

- compatible current values are preserved
- invalid values are clamped or reset to fallback values
- existing presets are normalized to the new control schema

## Using DialKit from UIKit

DialKit's UI is built with SwiftUI, but UIKit apps can still use it by embedding `DialRoot` in a small `UIHostingController` bridge.

If you pin a full-screen `UIHostingController` over an interaction-heavy UIKit screen, the overlay can intercept touches even when the drawer is visually closed. For UIKit, there are two recommended patterns depending on the kind of screen you are building.

### Option 1: Host-Controlled Drawer (Recommended for interaction-heavy screens)

Use the binding-driven initializer, disable the built-in FAB, and open the drawer from your own UIKit button or gesture. This is the safest option for drawing, scrubbing, camera gestures, games, or any custom touch surface.

```swift
import Combine
import DialKit
import SwiftUI
import UIKit

struct CardModel: Codable, Equatable {
    var title = "Card"
    var cornerRadius = 24.0
    var isEnabled = true
}

@MainActor
final class DialPresentationBridge: ObservableObject {
    @Published var isPresented = false
}

private struct DialDrawerOverlay: View {
    @ObservedObject var presentation: DialPresentationBridge

    var body: some View {
        DialRoot(
            position: .bottomRight,
            storageID: "card-preview",
            showsFAB: false,
            isPresented: $presentation.isPresented
        )
    }
}

final class CardViewController: UIViewController {
    private let presentationBridge = DialPresentationBridge()
    private var cancellables: Set<AnyCancellable> = []

    private let dial = DialPanelState(
        name: "Card",
        initial: CardModel(),
        controls: [
            .text("title", keyPath: \.title),
            .slider("cornerRadius", keyPath: \.cornerRadius, range: 0.0...48.0, step: 1.0),
            .toggle("isEnabled", keyPath: \.isEnabled)
        ]
    )

    private lazy var dialHost = UIHostingController(
        rootView: DialDrawerOverlay(presentation: presentationBridge)
    )

    override func viewDidLoad() {
        super.viewDidLoad()

        addChild(dialHost)
        dialHost.view.frame = view.bounds
        dialHost.view.backgroundColor = .clear
        dialHost.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(dialHost.view)
        dialHost.didMove(toParent: self)

        dial.$values
            .receive(on: DispatchQueue.main)
            .sink { [weak self] values in
                self?.apply(values)
            }
            .store(in: &cancellables)
    }

    @objc
    private func openDial() {
        presentationBridge.isPresented = true
    }

    private func apply(_ values: CardModel) {
        // Update your UIKit view hierarchy from dial.values.
    }
}
```

### Option 2: Built-in FAB (Use a passthrough container)

If you want DialKit's built-in FAB in a UIKit app, keep `DialRoot` mounted but place the hosting view inside a passthrough container.

When the drawer is closed, the container should let non-interactive overlay space fall through to UIKit.
When the drawer is open, the container should stop passing touches through so backdrop tap-to-dismiss and drag-to-dismiss still work.

```swift
import Combine
import DialKit
import SwiftUI
import UIKit

struct CardModel: Codable, Equatable {
    var title = "Card"
    var cornerRadius = 24.0
    var isEnabled = true
}

@MainActor
final class DialPresentationBridge: ObservableObject {
    @Published var isPresented = false
}

private struct DialFABOverlay: View {
    @ObservedObject var presentation: DialPresentationBridge

    var body: some View {
        DialRoot(
            position: .bottomRight,
            storageID: "card-preview",
            showsFAB: true,
            isPresented: $presentation.isPresented
        )
    }
}

final class PassthroughHostingContainerView: UIView {
    weak var hostedView: UIView?
    var allowsPassthrough = true

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard allowsPassthrough else {
            return super.hitTest(point, with: event)
        }

        guard
            let hostedView,
            !isHidden,
            alpha > 0.01,
            isUserInteractionEnabled
        else {
            return nil
        }

        let hostedPoint = convert(point, to: hostedView)
        return interactiveHit(in: hostedView, at: hostedPoint, with: event)
    }

    private func interactiveHit(in view: UIView, at point: CGPoint, with event: UIEvent?) -> UIView? {
        guard
            !view.isHidden,
            view.alpha > 0.01,
            view.isUserInteractionEnabled,
            view.point(inside: point, with: event)
        else {
            return nil
        }

        for subview in view.subviews.reversed() {
            let subviewPoint = view.convert(point, to: subview)
            if let hitView = interactiveHit(in: subview, at: subviewPoint, with: event) {
                return hitView
            }
        }

        guard view !== hostedView else {
            return nil
        }

        if view is UIControl || view is UIScrollView {
            return view
        }

        return !(view.gestureRecognizers?.isEmpty ?? true) ? view : nil
    }
}

final class CardViewController: UIViewController {
    private let presentationBridge = DialPresentationBridge()
    private let dialContainerView = PassthroughHostingContainerView()
    private var cancellables: Set<AnyCancellable> = []

    private let dial = DialPanelState(
        name: "Card",
        initial: CardModel(),
        controls: [
            .text("title", keyPath: \.title),
            .slider("cornerRadius", keyPath: \.cornerRadius, range: 0.0...48.0, step: 1.0),
            .toggle("isEnabled", keyPath: \.isEnabled)
        ]
    )

    private lazy var dialHost = UIHostingController(
        rootView: DialFABOverlay(presentation: presentationBridge)
    )

    override func viewDidLoad() {
        super.viewDidLoad()

        presentationBridge.$isPresented
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isPresented in
                self?.dialContainerView.allowsPassthrough = !isPresented
            }
            .store(in: &cancellables)

        dialContainerView.translatesAutoresizingMaskIntoConstraints = false
        dialContainerView.backgroundColor = .clear
        view.addSubview(dialContainerView)

        NSLayoutConstraint.activate([
            dialContainerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            dialContainerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            dialContainerView.topAnchor.constraint(equalTo: view.topAnchor),
            dialContainerView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        addChild(dialHost)
        dialHost.view.translatesAutoresizingMaskIntoConstraints = false
        dialHost.view.backgroundColor = .clear
        dialContainerView.hostedView = dialHost.view
        dialContainerView.addSubview(dialHost.view)

        NSLayoutConstraint.activate([
            dialHost.view.leadingAnchor.constraint(equalTo: dialContainerView.leadingAnchor),
            dialHost.view.trailingAnchor.constraint(equalTo: dialContainerView.trailingAnchor),
            dialHost.view.topAnchor.constraint(equalTo: dialContainerView.topAnchor),
            dialHost.view.bottomAnchor.constraint(equalTo: dialContainerView.bottomAnchor)
        ])

        dialHost.didMove(toParent: self)
    }
}
```

### Important Notes

- Add the hosting controller high enough in your UIKit hierarchy for the drawer or FAB overlay to sit above your content.
- `dial.values` remains the source of truth for your tuned values.
- Keep `DialPanelState` alive for as long as you want the panel to exist.
- If UIKit needs to drive `isPresented`, prefer an `ObservableObject` bridge over a plain stored `Bool`, so SwiftUI sees external state changes reliably.
- If you mount and unmount the SwiftUI host from UIKit and observe stale drawer state across repeated open/close cycles, recreating the `UIHostingController` per presentation is safer than reusing one that has already driven the drawer lifecycle.


## Tips

- Add `DialRoot` close to the top of your screen hierarchy so the drawer and optional FAB can overlay your content.
- Use a unique `storageID` per screen if you want each screen to remember its own FAB position.
- Use `inline` mode for settings screens, inspectors, or debug panels that should always stay visible.
- The built-in slider UI supports both tap-to-edit values and direct drag interaction with step haptics on iPhone.
- Keep your model small and focused. DialKit works best when each panel represents a coherent group of values.
- Prefer stable path names because they become labels, nested control identifiers, and action paths.


## Working on DialKit

Clone the repo and run the tests from a Mac:

```sh
git clone https://github.com/mikelikesdesign/dialkit-ios.git
cd dialkit-ios
swift test                                   # DialKit and DialKitCore
swift test --package-path Tools/DialKitSave  # the Save changes helper
```

The repo holds two packages:

- `Package.swift`: the `DialKit` library (SwiftUI views in `Sources/DialKit`, model and state logic in `Sources/DialKitCore`). It has no dependencies.
- `Tools/DialKitSave`: the `dialkit-save` Mac helper behind Save changes. It's a separate package so apps that use DialKit never download or compile SwiftSyntax.

## License

DialKit is available under the MIT license. See [LICENSE](LICENSE).
