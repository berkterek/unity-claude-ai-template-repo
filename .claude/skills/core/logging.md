---
name: logging
description: DLog usage pattern — project logging implementation, location, namespace, and code examples
model-tier: normal
---

# DLog — Usage Pattern

## Location
`com.berkterek.framework` package, `Logging/` — read-only from a game project
Assembly: `FrameworkLogging` | Namespace: `Framework.Logging`

## Structure

```
LogTag    → struct carrying a name, identifies which system is logging
DLog      → static wrapper; Log/Warning are stripped from release via [Conditional]
```

## Tags

The framework ships its own tags only: `LogTag.General`, `EventBus`, `SaveLoad`, `DebugCommands`.

When adding a new system, declare its tag in the game's own `GameLogTag` — never in the package:

```csharp
// _GameFolders/Scripts/Games/Concretes/Infrastructure/GameLogTag.cs
using Framework.Logging;

namespace Game.Concretes.Infrastructure
{
    public static class GameLogTag
    {
        public static readonly LogTag Puzzle = new("Puzzle");
    }
}
```

## Usage

```csharp
DLog.Log(GameLogTag.Puzzle, "Message");
DLog.Warning(GameLogTag.Puzzle, "Warning message");
DLog.Error(GameLogTag.Puzzle, "Error message", exception);
```

## Enabling / Disabling Tags

Every tag is active by default, including newly declared ones. To mute a noisy one at runtime:

```csharp
DLog.Disable(LogTag.EventBus);  // mute EventBus logs
DLog.Enable(LogTag.EventBus);   // bring them back
```

## Important Behavior

- `Log`, `Warning`, `Enable` and `Disable` are marked with `[Conditional("UNITY_EDITOR")]` and `[Conditional("DEVELOPMENT_BUILD")]` — stripped from release builds, zero runtime cost
- `Error` is neither stripped nor muted by `Disable` — see `rules/logging.md` Card 4
- Use `DLog` instead of `Debug.Log` directly so no logs leak into production
