# Architecture and Data Flow

Understand the app's targets, persistence, and integration boundaries.

## Overview

The app starts in `AppDefinition`, which creates a SwiftData container for `Recipe`, `Cookbook`, and `MealPlan`. Its personal configuration uses the private CloudKit database. If the container cannot be opened, the app displays an error rather than presenting an empty library.

The main app selects either that container or the active household container and injects it into the SwiftUI environment. Switching libraries changes the identity of the root content so views use the selected container. `HouseholdLibraryManager` restores membership and handles invitations, library selection, and synchronization. The active household is synchronized periodically while the scene is active.

## Targets

- **App:** SwiftUI screens, SwiftData models, import, sharing, planning, and system integrations.
- **Shared:** cooking-session data, storage, activity attributes and intents, timer metadata, and quantity helpers used across targets.
- **Widget extension:** cookbook, meal plan and grocery widgets, plus cooking and timer Live Activities.
- **Share extension:** collects shared content for import into the app.
- **Watch app:** presents the cooking experience and communicates with the phone.

Target membership determines which symbols are available to each product. Shared source files are compiled into their respective targets; they do not constitute a separate framework.

## Persistence and sharing

Recipes and plans encode several collections as JSON strings in their SwiftData models. Their computed properties decode those strings and return empty arrays if decoding fails. Cookbook membership is represented by recipe cookbook IDs. Changes to these representations must preserve compatibility with existing stored data.

Household synchronization is distinct from the personal SwiftData CloudKit configuration. The household manager selects a local household container and coordinates its synchronization with shared CloudKit records. Individual recipe and cookbook invitations also have their own import paths.

Widgets use codable snapshots published to an app group rather than querying the app's live model context. The share extension uses a separate app-group import queue. When changing either interchange format, consider readers in other targets and data left behind by earlier versions.

## Building documentation

Select the app scheme in Xcode and choose **Product > Build Documentation**. DocC combines this catalog with source comments and the app target's symbol information. Extension and watch targets have their own symbol graphs; build their schemes separately when inspecting those targets.

For a command-line build, run `xcodebuild docbuild -scheme 'Apron Buddy' -destination 'platform=macOS,arch=arm64'` in a normal shell. A restricted execution environment that prevents the Swift macro plugin from starting its own sandbox can fail before DocC runs, reporting a malformed response from `swift-plugin-server` and `sandbox_apply: Operation not permitted`. Run the build from Xcode or a shell that permits the plugin sandbox in that case.
