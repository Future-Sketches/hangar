public struct DisplayIdentity: Codable, Hashable, Sendable {
    public let vendor: UInt32
    public let model: UInt32
    public let serial: UInt32?
    public let name: String

    /// A serial of 0 means "none" and is stored as nil.
    public init(vendor: UInt32, model: UInt32, serial: UInt32?, name: String) {
        self.vendor = vendor
        self.model = model
        self.serial = (serial == 0) ? nil : serial
        self.name = name
    }

    var isBuiltIn: Bool { name.lowercased().contains("built-in") }

    /// Same screen model; serials are compared only when both are known.
    func matches(_ other: DisplayIdentity) -> Bool {
        vendor == other.vendor && model == other.model
            && (serial == nil || other.serial == nil || serial == other.serial)
    }
}

public struct ScreenFingerprint: Codable, Hashable, Sendable {
    public let displays: [DisplayIdentity]

    public init(displays: [DisplayIdentity]) {
        self.displays = displays.sorted {
            ($0.vendor, $0.model, $0.serial ?? 0, $0.name) < ($1.vendor, $1.model, $1.serial ?? 0, $1.name)
        }
    }

    /// Multiset intersection size. Pairs with equal serials are matched first, then
    /// pairs where a serial is missing (vendor + model only).
    public func overlap(with other: ScreenFingerprint) -> Int {
        var free = other.displays
        var mine = displays
        var count = 0
        // Pass 1: both serials known and equal. Pass 2: any compatible pair.
        for strict in [true, false] {
            var rest: [DisplayIdentity] = []
            for d in mine {
                let idx = free.firstIndex { o in
                    strict ? (d.serial != nil && d.serial == o.serial && d.matches(o)) : d.matches(o)
                }
                if let idx {
                    free.remove(at: idx)
                    count += 1
                } else {
                    rest.append(d)
                }
            }
            mine = rest
        }
        return count
    }

    /// Same screens: same size and everything overlaps.
    public func isSame(as other: ScreenFingerprint) -> Bool {
        displays.count == other.displays.count && overlap(with: other) == displays.count
    }
}

/// "SAMSUNG + ARZOPA + laptop"; the built-in screen goes last and is called "laptop".
/// Only the built-in: "Laptop only".
public func suggestedName(for fp: ScreenFingerprint) -> String {
    let external = fp.displays.filter { !$0.isBuiltIn }.map(\.name)
    let hasBuiltIn = fp.displays.contains { $0.isBuiltIn }
    if external.isEmpty { return hasBuiltIn ? "Laptop only" : "No screens" }
    return (external + (hasBuiltIn ? ["laptop"] : [])).joined(separator: " + ")
}
