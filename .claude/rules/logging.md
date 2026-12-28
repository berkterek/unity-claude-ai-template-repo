---
paths:
  - "**/*.cs"
---
# Logging Rules (NON-NEGOTIABLE)

> Read the **Cards** section first. The prose below is reference detail.

Runtime game code logs through `Framework.Logging.DLog`, never through `UnityEngine.Debug`. Editor code is
the exception, not a grey area — the split is by *where the file lives*, and it is mechanically checkable,
which is why it is a hook and not a suggestion.

## Cards

### Card 1: Game Code Logs Through DLog — `UnityEngine.Debug` Is for Editor Code Only

**WHEN:** Any `.cs` file under `_GameFolders/Scripts/Games/` or `_Framework/` writes a log line.

**WRONG:**
```csharp
public sealed class ScoreService : IScoreService
{
    public void AddScore(int amount)
    {
        Debug.Log($"score += {amount}");   // ships in every build, cannot be filtered, no tag
    }
}
```

**RIGHT:**
```csharp
using Framework.Logging;

public sealed class ScoreService : IScoreService
{
    public void AddScore(int amount)
    {
        DLog.Log(GameLogTag.Score, $"score += {amount}");   // the game's own tag — Card 3
    }
}
```

**GOTCHA:** `Debug.Log` has three costs that only show up late. It is compiled into release builds, so the
string interpolation runs and allocates on a shipped device even though nobody reads the output. It carries
no tag, so a hundred log lines from six domains arrive as one undifferentiated stream in the device console.
And it cannot be turned off per domain — the only lever is deleting the line, which is why `Debug.Log` calls
get deleted during debugging and re-added a week later. `DLog` is `[Conditional]`-stripped and tag-filtered,
so none of the three applies.

---

### Card 2: Editor Code Keeps `UnityEngine.Debug`

**WHEN:** Writing a file under `Scripts/Editors/`, `_Framework/Editors/`, any `Editor/` folder, a test
assembly, or a block guarded by `#if UNITY_EDITOR`.

**WRONG:**
```csharp
// A custom inspector routing through DLog — the tag filter can silently swallow tool output
[CustomEditor(typeof(ConfigCatalog))]
public sealed class ConfigCatalogEditor : Editor
{
    public override void OnInspectorGUI() => DLog.Log(LogTag.General, "inspector drawn");
}
```

**RIGHT:**
```csharp
[CustomEditor(typeof(ConfigCatalog))]
public sealed class ConfigCatalogEditor : Editor
{
    public override void OnInspectorGUI() => Debug.Log("[ConfigCatalogEditor] inspector drawn");
}
```

**GOTCHA:** Editor code never ships, so the release-build argument that motivates `DLog` does not apply to
it — and routing tool output through `DLog`'s tag filter means an Editor tool can go silent because some
unrelated runtime code called `DLog.Disable`. The two log paths answer different questions; do not unify
them.

---

### Card 3: One Tag Per Domain — Declared in Game Code, Never in the Package

**WHEN:** A new domain starts logging.

**WRONG:**
```csharp
DLog.Log(LogTag.General, "[Audio] clip missing");   // General is the catch-all; the tag now means nothing
DLog.Log(new LogTag("Audio"), "clip missing");      // inline name: a typo is a second tag, and nothing reports it
```

**RIGHT:**
```csharp
// _GameFolders/Scripts/Games/Concretes/Infrastructure/GameLogTag.cs — the game's one tag list
public static class GameLogTag
{
    public static readonly LogTag Audio = new("Audio");
}

DLog.Log(GameLogTag.Audio, "clip missing");
```

**GOTCHA:** `LogTag` is a struct carrying a name (framework 0.4.0+), so **declaring the field is the whole
job** — `DLog` tracks the *muted* tags, so a new tag is live at once and there is no second place to forget.
`LogTag` itself holds only the framework's own tags (`General`, `EventBus`, `SaveLoad`, `DebugCommands`); never
edit the package, or its copy under `Library/PackageCache/`, to add a game's domain. Two tags with the same name
are the same tag. `Log`/`Warning` are `[Conditional]` on Editor/development builds, so a live tag costs nothing
in release; `DLog.Disable(tag)` mutes a noisy domain during a session. A tag is not a constant: no `switch` case,
default parameter or attribute argument.

A project on framework 0.3.0 or older has a closed `LogTag` enum and cannot declare a tag — update the package
pin in `Packages/manifest.json` first.

---

### Card 4: An Error Path Never Logs and Continues Silently

**WHEN:** A catch block or a guard clause swallows a failure.

**WRONG:**
```csharp
catch (JsonException)
{
    return default;   // the fallback happens, and nothing anywhere records that it did
}
```

**RIGHT:**
```csharp
catch (JsonException ex)
{
    DLog.Error(LogTag.SaveLoad, $"Corrupt save for key={key}, falling back to default. {ex.Message}");
    return default;
}
```

When the failure carries an exception, pass the exception object, not its `Message`:

```csharp
catch (JsonException ex)
{
    DLog.Error(LogTag.SaveLoad, $"Corrupt save for key={key}, falling back to default.", ex);
}
```

**GOTCHA:** `DLog.Error` is the one method that is **neither `[Conditional]`-stripped nor tag-filtered** — an
error is a defect report, not a diagnostic, so it survives into release builds and cannot be silenced by
`DLog.Disable`. That asymmetry is deliberate and the comment in `DLog.cs` says so; do not "tidy" the
attributes or the tag gate back on. The bug that produced it: `EventBus` catches each subscriber's
exception and reports it through `Error(LogTag.EventBus, …, exception)`; `LogTag.EventBus` was not enabled,
and nearly all game logic runs inside subscribers — so every subscriber exception was invisible in the Editor
and compiled out of release at the same time. Two independent mechanisms had to fail together, which is why
neither was noticed alone.

Both halves are closed in the framework now (every tag is live unless muted, and `Error` is
unconditional), so this reads as history rather than a live defect. It is kept because the *asymmetry* it
justifies is still there and still looks like an oversight to anyone tidying `DLog.cs` — and because it is
the reason `EventBus.Publish` carries the only `catch (Exception)` this codebase permits: the bus cannot
know what a subscriber may throw, and one subscriber's failure must not become another's.

Second half of the same rule: `exception.Message` loses the file and line. The two-argument overload calls
`Debug.LogException`, which is what makes the stack trace clickable — use it whenever you have the object.

---

## Where Each Path Applies

| Path | Log with | Why |
|---|---|---|
| `_GameFolders/Scripts/Games/**` | `DLog` | Ships to device — needs stripping and tag filtering |
| `_Framework/**` except `Editors/` | `DLog` | Same; `DLog` itself is the one exception, it wraps `Debug` |
| `_GameFolders/Scripts/Editors/**`, `_Framework/Editors/**`, any `Editor/` folder | `UnityEngine.Debug` | Never ships; must not be filterable by runtime state |
| `Scripts/Tests/**` | `UnityEngine.Debug` | Test output must always appear |
| Inside `#if UNITY_EDITOR` in a runtime file | `UnityEngine.Debug` | Editor-only branch of a shipping file |

## Enforcement

`check-dlog-usage.sh` blocks `Debug.Log` / `Debug.LogWarning` / `Debug.LogError` in runtime game paths with
exit 2. It is a `PreToolUse` content hook, so it judges the result of the pending edit, not the file on disk
— a file that already contains a violation can still be edited to remove it.

The one deliberate carve-out in the hook: `Debug.LogError` inside a **module null-guard** is allowed, because
`bootstrap-pattern.md` mandates that exact shape (`if (config == null) { Debug.LogError(...); return; }`) in
every `*Module.Install()`, and that code runs before any container — and therefore before any `DLog`
configuration — exists. Do not widen this carve-out to ordinary services.

## Common Mistakes

| Mistake | Solution |
|---------|----------|
| `Debug.Log` in a service, handler, controller or view | `DLog.Log(GameLogTag.<Domain>, ...)` (Card 1) |
| `DLog` inside a custom inspector or EditorWindow | `UnityEngine.Debug` — Editor code is exempt (Card 2) |
| Reusing `LogTag.General` for a real domain | Declare a field in `GameLogTag` (Card 3) |
| Editing the framework's `LogTag` to add a game domain | Declare it in `GameLogTag`; package edits are lost on the next resolve (Card 3) |
| A catch or guard that returns a default with no log | Log the fallback with `DLog.Error` (Card 4) |
| Passing `exception.Message` to `DLog.Error` instead of the exception | Use the 3-arg overload — `Message` alone loses file and line (Card 4) |
