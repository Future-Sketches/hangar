/// AeroSpace's `window-layout` (`window-parent-container-layout`) values from `list-windows`.
public enum WindowLayout: Hashable, Sendable, Codable {
    case hTiles
    case vTiles
    case hAccordion
    case vAccordion
    case floating
    case other(String)

    public init(raw: String) {
        switch raw {
        case "h_tiles": self = .hTiles
        case "v_tiles": self = .vTiles
        case "h_accordion": self = .hAccordion
        case "v_accordion": self = .vAccordion
        case "floating": self = .floating
        default: self = .other(raw)
        }
    }

    public var rawValue: String {
        switch self {
        case .hTiles: "h_tiles"
        case .vTiles: "v_tiles"
        case .hAccordion: "h_accordion"
        case .vAccordion: "v_accordion"
        case .floating: "floating"
        case .other(let s): s
        }
    }

    public var isFloating: Bool { self == .floating }
    public var isAccordion: Bool { self == .hAccordion || self == .vAccordion }
    public var isTiled: Bool { self == .hTiles || self == .vTiles || self == .hAccordion || self == .vAccordion }
    public var isHorizontal: Bool { self == .hTiles || self == .hAccordion }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self.init(raw: raw)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public struct Window: Codable, Hashable, Sendable, Identifiable {
    public let id: Int
    public let appName: String
    public let bundleId: String?
    public let title: String
    public let workspace: String
    public let monitorId: Int
    public let layout: WindowLayout?
    public let isFullscreen: Bool

    public init(
        id: Int,
        appName: String,
        bundleId: String?,
        title: String,
        workspace: String,
        monitorId: Int,
        layout: WindowLayout? = nil,
        isFullscreen: Bool = false
    ) {
        self.id = id
        self.appName = appName
        self.bundleId = bundleId
        self.title = title
        self.workspace = workspace
        self.monitorId = monitorId
        self.layout = layout
        self.isFullscreen = isFullscreen
    }

    enum CodingKeys: String, CodingKey {
        case id = "window-id"
        case appName = "app-name"
        case bundleId = "app-bundle-id"
        case title = "window-title"
        case workspace
        case monitorId = "monitor-id"
        case layout = "window-layout"
        case isFullscreen = "window-is-fullscreen"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        appName = try c.decode(String.self, forKey: .appName)
        bundleId = try c.decodeIfPresent(String.self, forKey: .bundleId)
        title = try c.decode(String.self, forKey: .title)
        workspace = try c.decode(String.self, forKey: .workspace)
        monitorId = try c.decode(Int.self, forKey: .monitorId)
        layout = try c.decodeIfPresent(WindowLayout.self, forKey: .layout)
        isFullscreen = try c.decodeIfPresent(Bool.self, forKey: .isFullscreen) ?? false
    }
}
