import SwiftUI

enum ControlSection: String, CaseIterable, Identifiable {
    case character, chats, memory, model, sites, quiet, obsidian, system, journal
    var id: String { rawValue }

    var title: String {
        switch self {
        case .character: "Персонаж"
        case .chats: "Чаты"
        case .memory: "Память"
        case .model: "Модель"
        case .sites: "Сайты"
        case .quiet: "Тихий режим"
        case .obsidian: "Obsidian"
        case .system: "Система"
        case .journal: "Журнал"
        }
    }

    var icon: String {
        switch self {
        case .character: "person.crop.square"
        case .chats: "bubble.left.and.bubble.right"
        case .memory: "brain.head.profile"
        case .model: "cpu"
        case .sites: "globe"
        case .quiet: "moon"
        case .obsidian: "doc.text"
        case .system: "gearshape"
        case .journal: "list.bullet.rectangle"
        }
    }
}

@MainActor
final class ControlNavigation: ObservableObject {
    @Published var selection: ControlSection = .character {
        didSet { if oldValue != selection { onSelectionChange?(selection) } }
    }
    var onSelectionChange: ((ControlSection)->Void)?
}
