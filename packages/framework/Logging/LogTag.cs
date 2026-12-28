using System;

namespace Framework.Logging
{
    // A name, not an enum: an enum in a package is closed, so a game could never add its own
    // domain. The members below are framework-level only — a game declares its tags in its own
    // code (`public static readonly LogTag Puzzle = new("Puzzle");`). See rules/logging.md Card 3.
    public readonly struct LogTag : IEquatable<LogTag>
    {
        public static readonly LogTag General = new("General");
        public static readonly LogTag EventBus = new("EventBus");
        public static readonly LogTag SaveLoad = new("SaveLoad");
        public static readonly LogTag DebugCommands = new("DebugCommands");

        private readonly string _name;

        // default(LogTag) and a blank name read as General: a logger must not throw over its label.
        public string Name => string.IsNullOrWhiteSpace(_name) ? nameof(General) : _name;

        public LogTag(string name)
        {
            _name = name;
        }

        public static bool operator ==(LogTag left, LogTag right) => left.Equals(right);

        public static bool operator !=(LogTag left, LogTag right) => !left.Equals(right);

        public bool Equals(LogTag other) => string.Equals(Name, other.Name, StringComparison.Ordinal);

        public override bool Equals(object obj) => obj is LogTag other && Equals(other);

        public override int GetHashCode() => StringComparer.Ordinal.GetHashCode(Name);

        public override string ToString() => Name;
    }
}
