# Asteroids with Dentity

Fly a ship, fire lasers, split rocks and watch the shield recharge.
[Play the deployed demo](https://leematthewhiggins.github.io/dentity/asteroids/)
or run this checkout using the local Dentity package.

```sh
flutter pub get
flutter test
flutter run -d macos
```

Run these commands from `asteroids_app`. For the web build, replace the
last command with `flutter run -d chrome`.

| Key | Action |
| --- | --- |
| Left and right arrows | Rotate |
| Up arrow | Apply thrust |
| Space | Fire the laser |
| Enter | Start a new game after game over |

## Follow one update

1. [World setup](lib/asteroids_example.dart) registers the component
   columns, installs nine systems in order and queues the ship and rocks.
2. [Game state](lib/game_state.dart) records keyboard events in
   `InputState` and calls `World.process` on each simulation update.
3. [Input and thrust](lib/asteroids_systems.dart) update the ship.
   [Movement](lib/basic_components.dart) binds a reusable
   `query2<Position, Velocity>()`. This example uses pixels per tick.
4. Rotation and wrapping update the pose. The remaining systems handle
   lasers, collisions, lifetimes and shield recharge. See the
   [component definitions](lib/asteroids_components.dart) for their data.
5. [The painter](lib/asteroids_painter.dart) reads live views to draw
   the ship, asteroids and lasers. A view requested outside a step can
   commit queued spawns. See the [lifecycle guide](../docs/lifecycle.md)
   for the complete visibility rules.

To try a small, renderer-independent example first, run
`dart run example/dentity_example.dart` from the repository root.
