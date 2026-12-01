/// Cleaning and comparing the names of exercises and templates (ADR-019, ADR-020).
public enum NameRules {
    /// Whether nothing is left of a typed name after cleaning it.
    public static func isEmpty(_ name: String) -> Bool {
        cleanedName(name).isEmpty
    }

    /// Trims the ends and turns each run of whitespace into one space.
    static func cleanedName(_ name: String) -> String {
        name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Names with the same key are duplicates. `lowercased()` ignores the device language,
    /// so the answer is the same on every device.
    static func comparisonKey(for name: String) -> String {
        cleanedName(name).lowercased()
    }
}
