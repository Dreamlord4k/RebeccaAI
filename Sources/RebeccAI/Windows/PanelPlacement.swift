import CoreGraphics

enum PanelPlacement {
    static func containsInteractivePoint(_ point: CGPoint, size: CGSize, inset: CGFloat) -> Bool {
        let rect = CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset)
        return rect.contains(point)
            && (point.x - rect.minX) + (rect.maxY - point.y) >= 10
            && (rect.maxX - point.x) + (point.y - rect.minY) >= 10
    }

    static func frames(mascot: CGRect, area: CGRect, preferredLeft: Bool? = nil,
                       chatSize: CGSize = CGSize(width: 340, height: 480)) -> (chat: CGRect, hud: CGRect, chatLeft: Bool) {
        let gap: CGFloat = 8
        let anchorSize = CGSize(width: min(mascot.width, area.width), height: min(mascot.height, area.height))
        let anchor = CGRect(x: min(max(mascot.minX, area.minX), area.maxX - anchorSize.width),
                            y: min(max(mascot.minY, area.minY), area.maxY - anchorSize.height),
                            width: anchorSize.width, height: anchorSize.height)
        let left = max(0, anchor.minX - area.minX - gap)
        let right = max(0, area.maxX - anchor.maxX - gap)
        let chatWidth = min(chatSize.width, area.width)
        let chatHeight = min(chatSize.height, area.height)
        let separate = area.height >= max(chatHeight, 360) && ((left >= chatWidth && right >= 260) || (right >= chatWidth && left >= 260))
        let leftFits = left >= chatWidth && right >= 260
        let rightFits = right >= chatWidth && left >= 260
        let chatLeft: Bool
        if separate {
            if preferredLeft == true && leftFits { chatLeft = true }
            else if preferredLeft == false && rightFits { chatLeft = false }
            else { chatLeft = leftFits }
        } else if let preferredLeft, (preferredLeft ? left : right) >= min(chatWidth, max(left, right)) {
            chatLeft = preferredLeft
        } else { chatLeft = left >= right }
        if separate {
            let chatX = chatLeft ? anchor.minX - gap - chatWidth : anchor.maxX + gap
            let hudX = chatLeft ? anchor.maxX + gap : anchor.minX - gap - 260
            let chatY = max(area.minY, min(anchor.midY - chatHeight / 2, area.maxY - chatHeight))
            let hudY = max(area.minY, min(anchor.midY - 180, area.maxY - 360))
            return (CGRect(x: chatX, y: chatY, width: chatWidth, height: chatHeight),
                    CGRect(x: hudX, y: hudY, width: 260, height: 360), chatLeft)
        }
        let available = max(left, right)
        let width = min(chatWidth, available >= 160 ? available : area.width)
        let x = available >= 160 ? (chatLeft ? anchor.minX - gap - width : anchor.maxX + gap) : area.minX
        let spacing = min(gap, max(0, area.height / 4))
        let hudHeight = min(360, max(0, (area.height - spacing) / 2))
        let stackedChatHeight = min(chatHeight, max(0, area.height - hudHeight - spacing))
        let hudWidth = min(260, width)
        let hudX = chatLeft ? x + width - hudWidth : x
        return (CGRect(x: x, y: area.minY + hudHeight + spacing, width: width, height: stackedChatHeight),
                CGRect(x: hudX, y: area.minY, width: hudWidth, height: hudHeight), chatLeft)
    }
}
