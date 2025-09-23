import Foundation

/// Represents a room in the house.
enum Room: String, CaseIterable, Identifiable {
    case parlor
    case hall
    case library
    case upstairs

    var id: String { rawValue }

    /// Display name for the room.
    var displayName: String {
        switch self {
        case .parlor:
            return "Parlor"
        case .hall:
            return "Hall"
        case .library:
            return "Library"
        case .upstairs:
            return "Upstairs"
        }
    }
}

/// A lightweight model representing a light or group of lights in a room.
/// This is a UI state model and not persisted.
/// 
/// - Note: For groups, the `id` should be mapped by `TuyaService.ids(for:)` when sending commands.
struct RoomLight: Identifiable, Equatable {
    let id: String
    let name: String
    let isGroup: Bool
    var isOn: Bool = false
    var brightness: Int = 1000
}

/// Provides the inventory of lights for each room.
struct RoomInventory {
    /// Returns the lights composing the specified room.
    /// 
    /// - Parameter room: The room to fetch lights for.
    /// - Returns: An array of `RoomLight` representing the lights in the room.
    static func lights(for room: Room) -> [RoomLight] {
        switch room {
        case .parlor:
            return [
                RoomLight(id: "GROUP_PARLOR_CEILING", name: "Parlor Ceiling", isGroup: true),
                RoomLight(id: "READING_PLACEHOLDER", name: "Reading", isGroup: false),
                RoomLight(id: "TABLE_PLACEHOLDER", name: "Table", isGroup: false),
                RoomLight(id: "GROUP_PARLOR_TALL", name: "Parlor Tall", isGroup: true)
            ]
        case .hall:
            return [
                RoomLight(id: "HALL_STRIP", name: "Strip Light", isGroup: false),
                RoomLight(id: "HALL_CEILING", name: "Hall Ceiling", isGroup: false),
                RoomLight(id: "HALL_TALL", name: "Hall Tall", isGroup: false),
                RoomLight(id: "FRONT_PORCH", name: "Front Porch", isGroup: false)
            ]
        case .library:
            return [
                RoomLight(id: "LIB_TABLE", name: "Library Table", isGroup: false),
                RoomLight(id: "LIBRARY_MAIN", name: "Library", isGroup: false)
            ]
        case .upstairs:
            return [
                RoomLight(id: "UPSTAIRS_BATH", name: "Upstairs Bath", isGroup: false),
                RoomLight(id: "EDISON", name: "Edison", isGroup: false),
                RoomLight(id: "ANN_BEDROOM", name: "Ann Bedroom", isGroup: false),
                RoomLight(id: "GROUP_MARK_BEDROOM", name: "Mark Bedroom", isGroup: true)
            ]
        }
    }
}

