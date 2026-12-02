# Cooking and System Integrations

Trace a cooking session across the app and system surfaces.

## Cooking session

`CookingSession` is a codable snapshot of a recipe's steps, ingredients, current step, and timers. Its optional library ID identifies the originating library, and its measurement version helps the app interpret resolved step measurements. A valid session must contain steps and have a current step index within their bounds before accessing its current step.

`CookingSessionStore` persists and updates the active session, coordinates Live Activity updates, and manages system timers where supported. Timer authorization and scheduling can fail; the store exposes messages for the interface. Activity updates are serialized so an older update does not overtake a newer one.

The shared activity attributes and intents allow Live Activity controls to interact with the session. The watch cooking bridge transfers cooking information between the phone and watch. Siri and Shortcuts use the app's recipe and cooking intents.

## Widget snapshots

`WidgetSnapshotPublisher` constructs a `SharedKitchenSnapshot` from app data. `SharedKitchenSnapshotStore` saves and loads the codable snapshot in the shared app group for widget timelines. The snapshot is a point-in-time representation; it can be stale until the app publishes a new one and WidgetKit refreshes its timeline.

When modifying shared models, retain decoding compatibility and update every target that consumes them. Verify changes with the app, relevant widget or Live Activity, and watch target as appropriate.
