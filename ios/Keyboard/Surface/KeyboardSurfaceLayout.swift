import UIKit

struct KeyboardSurfaceViewport {
    let bounds: CGRect
    let safeAreaInsets: UIEdgeInsets
    let idiom: UIUserInterfaceIdiom
    let isLandscape: Bool
    let scale: CGFloat

    var isWidePad: Bool { idiom == .pad && bounds.width >= 600 }

    private var isCompactLandscape: Bool {
        idiom != .pad && isLandscape && bounds.width >= 500
    }

    var suggestionHeight: CGFloat {
        if isWidePad { return 45 }
        return isCompactLandscape ? 34 : 40
    }

    var preferredHeight: CGFloat {
        let rowHeight: CGFloat
        if isWidePad {
            rowHeight = 63
        } else {
            rowHeight = isCompactLandscape ? 36 : 51
        }
        return suggestionHeight + 4 * rowHeight + safeAreaInsets.top + safeAreaInsets.bottom + 3
    }

    func pixel(_ value: CGFloat) -> CGFloat {
        let displayScale = max(1, scale)
        return (value * displayScale).rounded() / displayScale
    }
}

struct KeyboardSurfaceLayout {
    struct Slot {
        let key: KeyboardControlSpec
        let target: CGRect
        let cap: CGRect
    }

    let bounds: CGRect
    let stripFrame: CGRect
    let stripStatusFrame: CGRect
    let strip: [Slot]
    let rows: [[Slot]]

    init(
        viewport: KeyboardSurfaceViewport, strip: [KeyboardControlSpec], rows: [[KeyboardControlSpec]],
        leadingStatusWidth: CGFloat = 0, stripDirection: UIUserInterfaceLayoutDirection = .leftToRight
    ) {
        let outer = viewport.bounds
        let safe = viewport.safeAreaInsets
        let left = min(outer.maxX, outer.minX + safe.left)
        let top = min(outer.maxY, outer.minY + safe.top)
        let right = max(left, outer.maxX - safe.right)
        let bottom = max(top, outer.maxY - safe.bottom)
        let bounds = CGRect(x: left, y: top, width: right - left, height: bottom - top)
        self.bounds = bounds
        let suggestionHeight = min(bounds.height, viewport.suggestionHeight)
        let keysTop = min(bottom, max(top, viewport.pixel(top + suggestionHeight)))
        let stripFrame = CGRect(x: left, y: top, width: bounds.width, height: max(0, keysTop - top))
        self.stripFrame = stripFrame
        let statusWidth = min(bounds.width, max(0, viewport.pixel(leadingStatusWidth)))
        let rtl = stripDirection == .rightToLeft
        stripStatusFrame = CGRect(
            x: rtl ? right - statusWidth : left, y: top, width: statusWidth, height: stripFrame.height)
        let choicesFrame = CGRect(
            x: rtl ? left : left + statusWidth, y: top,
            width: bounds.width - statusWidth, height: stripFrame.height)
        self.strip = Self.slots(strip, frame: choicesFrame, viewport: viewport, isStrip: true)

        let height = max(0, bottom - keysTop) / CGFloat(max(1, rows.count))
        self.rows = rows.enumerated().map { index, row in
            let minY = index == 0 ? keysTop : viewport.pixel(keysTop + height * CGFloat(index))
            let maxY = index == rows.count - 1 ? bottom : viewport.pixel(keysTop + height * CGFloat(index + 1))
            return Self.slots(
                row, frame: CGRect(x: left, y: minY, width: bounds.width, height: max(0, maxY - minY)),
                viewport: viewport, isStrip: false
            )
        }
    }

    func key(at point: CGPoint, inStrip: Bool) -> KeyboardControlSpec? {
        if inStrip {
            return strip.first(where: { $0.target.contains(point) })?.key
        }
        for row in rows {
            if let slot = row.first(where: { $0.target.contains(point) }) {
                return slot.key
            }
        }
        return nil
    }

    func slot(id: String) -> Slot? {
        if let item = strip.first(where: { $0.key.id == id }) { return item }
        for row in rows {
            if let item = row.first(where: { $0.key.id == id }) { return item }
        }
        return nil
    }

    private static func slots(
        _ keys: [KeyboardControlSpec], frame: CGRect, viewport: KeyboardSurfaceViewport, isStrip: Bool
    ) -> [Slot] {
        let widePad = viewport.isWidePad
        let minimumScale: CGFloat = widePad && !isStrip ? 1.35 : 1
        let minimums = keys.map { $0.minimumWidth * minimumScale }
        let minimumTotal = minimums.reduce(0, +)
        let minimumFactor = minimumTotal > frame.width ? frame.width / minimumTotal : 1
        let remainingWidth = max(0, frame.width - minimumTotal)
        let totalWeight = keys.reduce(CGFloat(0)) { $0 + $1.weight }
        var idealEdge = frame.minX

        return keys.enumerated().map { index, key in
            let left = min(frame.maxX, max(frame.minX, viewport.pixel(idealEdge)))
            idealEdge +=
                minimums[index] * minimumFactor
                + remainingWidth * (totalWeight == 0 ? 0 : key.weight / totalWeight)
            let right = index == keys.count - 1 ? frame.maxX : min(frame.maxX, viewport.pixel(idealEdge))
            let target = CGRect(x: left, y: frame.minY, width: max(0, right - left), height: frame.height)
            if isStrip { return Slot(key: key, target: target, cap: target) }

            let horizontalInset = min(target.width / 2, widePad ? 4 : 2.5)
            let verticalInset = min(target.height / 2, widePad ? 4 : 3.5)
            let minX = min(right, max(left, viewport.pixel(left + horizontalInset)))
            let maxX = max(minX, min(right, viewport.pixel(right - horizontalInset)))
            let minY = min(target.maxY, max(target.minY, viewport.pixel(target.minY + verticalInset)))
            let maxY = max(minY, min(target.maxY, viewport.pixel(target.maxY - verticalInset)))
            let cap = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
            return Slot(key: key, target: target, cap: cap)
        }
    }
}

struct KeyboardSurfacePopupLayout {
    let frame: CGRect
    let options: [CGRect]

    init(anchor: CGRect, bounds: CGRect, count: Int, viewport: KeyboardSurfaceViewport, isModeMenu: Bool) {
        let insetX = min(4, bounds.width / 2)
        let insetY = min(4, bounds.height / 2)
        let available = bounds.insetBy(dx: insetX, dy: insetY)
        let maximumColumns = max(1, min(6, Int(available.width / 44)))
        let columns = isModeMenu ? 1 : max(1, min(count, maximumColumns))
        let rows = max(1, (count + columns - 1) / columns)
        let width = min(available.width, isModeMenu ? 156 : CGFloat(columns) * 46)
        let height = min(available.height, CGFloat(rows) * 44)
        let firstColumnWidth = width / CGFloat(columns)
        let expandsLeft = !isModeMenu && anchor.midX + width - firstColumnWidth / 2 > available.maxX
        let preferredX: CGFloat
        if isModeMenu {
            preferredX = anchor.midX - width / 2
        } else if expandsLeft {
            preferredX = anchor.midX - width + firstColumnWidth / 2
        } else {
            preferredX = anchor.midX - firstColumnWidth / 2
        }
        let x = min(max(preferredX, available.minX), available.maxX - width)
        let fitsAbove = anchor.minY - height - 4 >= available.minY
        let preferredY = fitsAbove ? anchor.minY - height - 4 : anchor.maxY + 4
        let y = min(max(preferredY, available.minY), available.maxY - height)
        let frame = CGRect(
            x: viewport.pixel(x), y: viewport.pixel(y),
            width: viewport.pixel(x + width) - viewport.pixel(x),
            height: viewport.pixel(y + height) - viewport.pixel(y)
        )
        self.frame = frame
        let columnWidth = frame.width / CGFloat(columns)
        let rowHeight = frame.height / CGFloat(rows)
        self.options = (0..<count).map { index in
            let logicalRow = index / columns
            let row = fitsAbove ? rows - 1 - logicalRow : logicalRow
            let logicalColumn = index % columns
            let column = expandsLeft ? columns - 1 - logicalColumn : logicalColumn
            let minX = viewport.pixel(frame.minX + CGFloat(column) * columnWidth)
            let maxX = viewport.pixel(frame.minX + CGFloat(column + 1) * columnWidth)
            let minY = viewport.pixel(frame.minY + CGFloat(row) * rowHeight)
            let maxY = viewport.pixel(frame.minY + CGFloat(row + 1) * rowHeight)
            return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        }
    }

    func selection(at point: CGPoint, anchor: CGRect) -> Int? {
        if let slot = options.firstIndex(where: { $0.contains(point) }) { return slot }

        if frame.contains(point) { return nil }

        // Between the anchor and popup, let the thumb travel through the gutter.
        guard frame.union(anchor).insetBy(dx: -4, dy: -4).contains(point), !options.isEmpty else {
            return nil
        }
        if anchor.contains(point) { return 0 }
        let column = options.indices.filter { options[$0].minY == options[0].minY }
        return column.min { abs(options[$0].midX - point.x) < abs(options[$1].midX - point.x) }
    }
}

struct KeyboardTouchOrder<Action> {
    private struct Entry {
        let sequence: UInt64
        var isFinished = false
        var action: Action?
    }

    private var entries: [Entry] = []
    private var lastSequence: UInt64 = 0

    func isFirst(_ sequence: UInt64) -> Bool { entries.first?.sequence == sequence }

    mutating func begin() -> UInt64 {
        lastSequence += 1
        entries.append(Entry(sequence: lastSequence))
        return lastSequence
    }

    mutating func finish(_ sequence: UInt64, action: Action?) {
        guard let index = entries.firstIndex(where: { $0.sequence == sequence }),
              !entries[index].isFinished else { return }
        entries[index].action = action
        entries[index].isFinished = true
    }

    mutating func next() -> Action? {
        while entries.first?.isFinished == true {
            if let action = entries.removeFirst().action { return action }
        }
        return nil
    }

    mutating func cancelAll() {
        entries.removeAll(keepingCapacity: true)
    }

    mutating func retainOnly(_ sequence: UInt64) {
        entries.removeAll { $0.sequence != sequence }
    }
}

struct KeyboardSpaceScrub {
    static let stepWidth: CGFloat = 9
    private(set) var x: CGFloat

    mutating func offset(to newX: CGFloat, direction: UIUserInterfaceLayoutDirection) -> Int {
        let steps = Int((newX - x) / Self.stepWidth)
        x += CGFloat(steps) * Self.stepWidth
        return direction == .rightToLeft ? -steps : steps
    }
}
