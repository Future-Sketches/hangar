/// AeroSpace's `workspace-root-container-layout` values from `list-workspaces`.
public enum ContainerLayout: Hashable, Sendable, Codable {
    case hTiles
    case vTiles
    case hAccordion
    case vAccordion
    case other(String)

    public init(raw: String) {
        switch raw {
        case "h_tiles": self = .hTiles
        case "v_tiles": self = .vTiles
        case "h_accordion": self = .hAccordion
        case "v_accordion": self = .vAccordion
        default: self = .other(raw)
        }
    }

    public var rawValue: String {
        switch self {
        case .hTiles: "h_tiles"
        case .vTiles: "v_tiles"
        case .hAccordion: "h_accordion"
        case .vAccordion: "v_accordion"
        case .other(let s): s
        }
    }

    public var isAccordion: Bool { self == .hAccordion || self == .vAccordion }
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

public struct Workspace: Codable, Hashable, Sendable {
    public let name: String
    public let monitorId: Int
    public let isVisible: Bool
    public let rootLayout: ContainerLayout?

    public init(name: String, monitorId: Int, isVisible: Bool, rootLayout: ContainerLayout? = nil) {
        self.name = name
        self.monitorId = monitorId
        self.isVisible = isVisible
        self.rootLayout = rootLayout
    }

    enum CodingKeys: String, CodingKey {
        case name = "workspace"
        case monitorId = "monitor-id"
        case isVisible = "workspace-is-visible"
        case rootLayout = "workspace-root-container-layout"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        monitorId = try c.decode(Int.self, forKey: .monitorId)
        isVisible = try c.decode(Bool.self, forKey: .isVisible)
        rootLayout = try c.decodeIfPresent(ContainerLayout.self, forKey: .rootLayout)
    }
}
