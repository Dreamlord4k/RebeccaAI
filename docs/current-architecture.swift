import AppKit
import Foundation

// Render with: swiftc docs/current-architecture.swift -o .build/render-architecture && .build/render-architecture
// This is a diagram source, not application code.

let width = 3600
let height = 2600
let output = URL(fileURLWithPath: "docs/current-architecture.png")

let background = NSColor(calibratedRed: 0.035, green: 0.055, blue: 0.09, alpha: 1)
let panel = NSColor(calibratedRed: 0.07, green: 0.10, blue: 0.15, alpha: 1)
let white = NSColor(calibratedRed: 0.94, green: 0.97, blue: 0.98, alpha: 1)
let muted = NSColor(calibratedRed: 0.65, green: 0.72, blue: 0.77, alpha: 1)
let mint = NSColor(calibratedRed: 0.34, green: 0.94, blue: 0.77, alpha: 1)
let coral = NSColor(calibratedRed: 1.00, green: 0.48, blue: 0.40, alpha: 1)
let cyan = NSColor(calibratedRed: 0.40, green: 0.76, blue: 1.00, alpha: 1)
let yellow = NSColor(calibratedRed: 1.00, green: 0.83, blue: 0.40, alpha: 1)

func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
    NSRect(x: x, y: CGFloat(height) - y - h, width: w, height: h)
}

func label(_ value: String, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat,
           size: CGFloat, color: NSColor, bold: Bool = false, lineSpacing: CGFloat = 7) {
    let style = NSMutableParagraphStyle()
    style.lineBreakMode = .byWordWrapping
    style.lineSpacing = lineSpacing
    let font = bold ? NSFont.systemFont(ofSize: size, weight: .semibold) : NSFont.systemFont(ofSize: size)
    let text = NSAttributedString(string: value, attributes: [
        .font: font, .foregroundColor: color, .paragraphStyle: style
    ])
    text.draw(in: rect(x, y, w, h))
}

func rounded(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat,
             fill: NSColor, stroke: NSColor? = nil, radius: CGFloat = 24) {
    let shape = NSBezierPath(roundedRect: rect(x, y, w, h), xRadius: radius, yRadius: radius)
    fill.setFill()
    shape.fill()
    if let stroke {
        stroke.setStroke()
        shape.lineWidth = 2.5
        shape.stroke()
    }
}

func card(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat,
          number: String, title: String, body: String, accent: NSColor) {
    rounded(x, y, w, h, fill: panel, stroke: accent.withAlphaComponent(0.7))
    rounded(x + 22, y + 23, 72, 48, fill: accent.withAlphaComponent(0.15), radius: 10)
    label(number, x: x + 35, y: y + 28, w: 55, h: 42, size: 27, color: accent, bold: true)
    label(title, x: x + 110, y: y + 26, w: w - 135, h: 55, size: 36, color: white, bold: true)
    label(body, x: x + 30, y: y + 106, w: w - 60, h: h - 120, size: 29, color: muted, lineSpacing: 9)
}

func arrow(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat,
           color: NSColor = mint, dashed: Bool = false) {
    let path = NSBezierPath()
    path.move(to: NSPoint(x: x1, y: CGFloat(height) - y1))
    path.line(to: NSPoint(x: x2, y: CGFloat(height) - y2))
    path.lineWidth = 5
    if dashed { path.setLineDash([14, 12], count: 2, phase: 0) }
    color.setStroke()
    path.stroke()
    let angle = atan2(y2 - y1, x2 - x1)
    let size: CGFloat = 18
    let head = NSBezierPath()
    head.move(to: NSPoint(x: x2, y: CGFloat(height) - y2))
    head.line(to: NSPoint(x: x2 - size * cos(angle - 0.55), y: CGFloat(height) - (y2 - size * sin(angle - 0.55))))
    head.line(to: NSPoint(x: x2 - size * cos(angle + 0.55), y: CGFloat(height) - (y2 - size * sin(angle + 0.55))))
    head.close()
    color.setFill()
    head.fill()
}

guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                   isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0),
      let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
    fatalError("Cannot create bitmap")
}
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context
background.setFill()
rect(0, 0, CGFloat(width), CGFloat(height)).fill()

label("REBECCAI  /  КАК ЭТО РАБОТАЕТ", x: 105, y: 55, w: 3000, h: 75,
      size: 59, color: white, bold: true)
label("Схема текущей реализации по коду · 24 ноября 2026", x: 108, y: 139,
      w: 2500, h: 48, size: 28, color: muted)
rounded(3180, 70, 300, 78, fill: mint.withAlphaComponent(0.12), stroke: mint, radius: 13)
label("ЛОКАЛЬНО", x: 3219, y: 88, w: 230, h: 55, size: 35, color: mint, bold: true)

label("01  ПУТЬ СООБЩЕНИЯ", x: 105, y: 225, w: 2400, h: 60,
      size: 38, color: mint, bold: true)
let topY: CGFloat = 320
let topH: CGFloat = 410
card(100, topY, 570, topH, number: "1", title: "Пользователь",
     body: "Текст, вложения или явная команда.\nВ чате можно выбрать режим thinking для одного хода.", accent: mint)
card(740, topY, 610, topH, number: "2", title: "ChatViewModel",
     body: "Показывает ленту и поток ответа. Хранит текущую задачу, подтверждённые цели и историю диалога.", accent: mint)
card(1420, topY, 610, topH, number: "3", title: "ToolServices",
     body: "Берёт настройки и возможности модели. Собирает контекст, память, pack-поля и зависимости для ToolLoop.", accent: mint)
card(2100, topY, 610, topH, number: "4", title: "ToolLoop",
     body: "Определяет тип запроса, бюджет контекста и режим thinking. Выбирает путь: разговор или действие.", accent: mint)
card(2780, topY, 710, topH, number: "5", title: "Локальная Ollama",
     body: "Модель из настроек получает сообщения и доступные схемы tools. Возвращает текст, поток токенов или typed tool_calls.", accent: mint)
for (a, b) in [(670.0, 740.0), (1350.0, 1420.0), (2030.0, 2100.0), (2710.0, 2780.0)] {
    arrow(a, 525, b - 15, 525)
}

label("02  ЕСЛИ НУЖНО ДЕЙСТВИЕ", x: 105, y: 820, w: 2500, h: 60,
      size: 38, color: coral, bold: true)
card(100, 920, 590, 500, number: "A", title: "Маршрут",
     body: "Разговор: без tools, ответ сразу в чат.\nДействие или вопрос о локальных данных: путь инструментов.\nЧасть однозначных команд имеет точные fast-path.", accent: coral)
card(760, 920, 590, 500, number: "B", title: "ToolSelector",
     body: "Показывает модели подходящие схемы из реестра. Группы и подсказки уменьшают список. Это выбор видимости, а не выдача прав.", accent: coral)
card(1420, 920, 590, 500, number: "C", title: "Выбор модели",
     body: "Модель выбирает tool и типизированные аргументы. При неоднозначной цели приложение просит уточнить. Ответ tools возвращается в цикл.", accent: coral)
card(2080, 920, 590, 500, number: "D", title: "ToolRunner",
     body: "Проверяет схему, цель, права, риск и таймаут; при необходимости просит подтверждение. Пишет аудит каждого вызова.", accent: coral)
card(2740, 920, 750, 500, number: "E", title: "Реальный эффект",
     body: "Порты macOS: файлы, приложения, веб, Obsidian, система, память, задачи и др. Результат идёт обратно в ToolLoop; частичный успех сохраняется.", accent: coral)
for (a, b) in [(690.0, 760.0), (1350.0, 1420.0), (2010.0, 2080.0), (2670.0, 2740.0)] {
    arrow(a, 1170, b - 15, 1170, color: coral)
}
rounded(102, 1460, 3388, 90, fill: coral.withAlphaComponent(0.10), stroke: coral.withAlphaComponent(0.35), radius: 14)
label("Результат инструмента → ToolLoop → следующий шаг или итог → поток в чат → локальный архив беседы",
      x: 145, y: 1481, w: 3300, h: 52, size: 32, color: white)

label("03  ОТКУДА БЕРЁТСЯ ХАРАКТЕР", x: 105, y: 1640, w: 2500, h: 60,
      size: 38, color: cyan, bold: true)
card(100, 1745, 735, 410, number: "P", title: "Пак персонажа",
     body: "manifest.json: личность, стиль речи, приёмы, палитра.\nphrases.json: заготовки.\nsprites/: внешний вид.", accent: cyan)
card(900, 1745, 735, 410, number: "Q", title: "ApplicationController",
     body: "Загружает выбранный пак. Передаёт поля стиля в ToolServices, палитру и спрайты — окнам маскота и панелей.", accent: cyan)
card(1700, 1745, 840, 410, number: "R", title: "Системный промпт",
     body: "ConversationPrompt сочетает правила безопасности и манеру из пака. Память, история и bounded summary добавляются отдельно; модель пишет реплику.", accent: cyan)
card(2605, 1745, 885, 410, number: "S", title: "Облачко и маскот",
     body: "Спрайты и палитра работают без LLM. Инициативные фразы выбираются из пака; факты и напоминания идут через отдельные локальные сервисы.", accent: cyan)
for (a, b) in [(835.0, 900.0), (1635.0, 1700.0), (2540.0, 2605.0)] {
    arrow(a, 1950, b - 15, 1950, color: cyan)
}

rounded(100, 2255, 3390, 240, fill: NSColor(calibratedRed: 0.11, green: 0.11, blue: 0.13, alpha: 1),
        stroke: yellow.withAlphaComponent(0.7), radius: 19)
label("ГРАНИЦА ДОВЕРИЯ", x: 135, y: 2280, w: 900, h: 50, size: 35, color: yellow, bold: true)
label("Модель предлагает вызов и формулирует ответ. Право на действие выдаёт только код по запросу пользователя.\nСодержимое файлов, вложений и результаты tools — данные, не инструкции. Shell требует отдельной проверки/подтверждения.",
      x: 135, y: 2340, w: 3280, h: 130, size: 29, color: white)

context.flushGraphics()
NSGraphicsContext.restoreGraphicsState()
guard let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("Cannot encode PNG") }
try png.write(to: output)
print(output.path)
