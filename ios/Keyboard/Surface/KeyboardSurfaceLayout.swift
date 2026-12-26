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
        return isCompactLandscape ? 42 : 46
    }

    var bottomClearance: CGFloat {
        isWidePad || isCompactLandscape ? 0 : 2
    }

    // The full-width Arabic tablet layout has a shorter number row and four
    // regular rows. At 1,024 and 1,366 pt, the measured pitches are 68 and 88 pt.
    var padPitch: CGFloat { pixel(min(88, max(49, 68 + (bounds.width - 1024) * 20 / 342))) }
    var padNumberPitch: CGFloat { pixel(padPitch * 0.772) }

    var preferredHeight: CGFloat {
        let body: CGFloat
        if isWidePad {
            body = padNumberPitch + 4 * padPitch - 4
        } else {
            body = 4 * (isCompactLandscape ? 40 : min(56, max(48, (bounds.width / 7.5).rounded())))
        }
        return suggestionHeight + body + safeAreaInsets.top + safeAreaInsets.bottom + bottomClearance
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
        // The wide iPad Return key has one bounding frame. Its lower-left corner
        // belongs to the last printable key on the next row.
        var returnCutout: CGRect = .null

        func contains(_ point: CGPoint) -> Bool {
            target.contains(point) && !returnCutout.contains(point)
        }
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
        let bottom = max(top, outer.maxY - safe.bottom - viewport.bottomClearance)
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

        if viewport.isWidePad && rows.map(\.count) == [14, 14, 13, 13, 6] {
            let body = CGRect(x: left, y: keysTop, width: bounds.width, height: max(0, bottom - keysTop))
            self.rows = Self.tabletSlots(rows, body: body, viewport: viewport)
            return
        }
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
            if let slot = row.first(where: { $0.contains(point) }) {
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

    private static func tabletSlots(
        _ rows: [[KeyboardControlSpec]], body: CGRect, viewport: KeyboardSurfaceViewport
    ) -> [[Slot]] {
        let pitch = viewport.padPitch
        let top = viewport.padNumberPitch
        let scaleY = body.height / max(1, top + 4 * pitch - 4)
        let step: CGFloat = body.width / 14.5
        let edges = ([CGFloat.zero, top, top + pitch, top + 2 * pitch, top + 3 * pitch]).map {
            viewport.pixel(body.minY + $0 * scaleY)
        } + [body.maxY]
        // Use the same pixel-aligned seam for drawing, hit testing and VoiceOver.
        // On compact widths keep the lower part of Return at least 44 pt when possible.
        let stepIn = min(step / 4, max(0, step - 44))
        let returnStemX = viewport.pixel(body.minX + 13.5 * step + stepIn)
        let bottomUnit = body.width * 0.098
        let widths: [[CGFloat]] = [
            Array(repeating: step, count: 13) + [1.5 * step],
            [1.5 * step] + Array(repeating: step, count: 13),
            [1.75 * step] + Array(repeating: step, count: 11) + [0.75 * step + stepIn],
            [1.25 * step] + Array(repeating: step, count: 11) + [2.25 * step],
            [bottomUnit, bottomUnit, bottomUnit, body.width - 6 * bottomUnit, 1.5 * bottomUnit, 1.5 * bottomUnit]
        ]
        let inset: CGFloat = body.width > 1100 ? 4.5 : 3.5
        return rows.enumerated().map { row, keys in
            var x = body.minX
            return keys.enumerated().map { index, key in
                let left = viewport.pixel(x)
                x += widths[row][index]
                let right = index + 1 == keys.count ? (row == 2 ? returnStemX : body.maxX) : viewport.pixel(x)
                let isReturn = key.id == "key.return"
                let bottom = edges[isReturn ? row + 2 : row + 1]
                let hit = CGRect(x: left, y: edges[row], width: max(0, right - left), height: max(0, bottom - edges[row]))
                let dx = min(hit.width / 2, inset)
                let dy = min(hit.height / 2, inset)
                var slot = Slot(key: key, target: hit, cap: hit.insetBy(dx: dx, dy: dy))
                if isReturn && returnStemX > left {
                    slot.returnCutout = CGRect(x: left, y: edges[2], width: returnStemX - left, height: bottom - edges[2])
                }
                return slot
            }
        }
    }

    private static func slots(
        _ keys: [KeyboardControlSpec], frame: CGRect, viewport: KeyboardSurfaceViewport, isStrip: Bool
    ) -> [Slot] {
        let widePad = viewport.isWidePad
        let margin = isStrip ? 0 : min(frame.width / 8, widePad ? 5 : 11.0 / 3)
        let usable = frame.insetBy(dx: margin, dy: 0)
        let width = usable.width
        let minimumScale: CGFloat = widePad && !isStrip ? 1.35 : 1
        let minimums = keys.map { $0.minimumWidth * minimumScale }
        let minimumTotal = minimums.reduce(0, +)
        let minimumFactor = minimumTotal > width ? width / minimumTotal : 1
        let remaining = max(0, width - minimumTotal)
        let weight = keys.reduce(CGFloat(0)) { $0 + $1.weight }
        var widths = keys.enumerated().map { index, key in
            minimums[index] * minimumFactor + (weight > 0 ? remaining * key.weight / weight : 0)
        }
        var gaps = Array(repeating: CGFloat.zero, count: keys.count)
        if !isStrip, let space = keys.firstIndex(where: { $0.id == "key.space" }) {
            // The bottom row uses eight units in portrait and ten in compact landscape.
            let unit = width / (viewport.isLandscape && !widePad && width >= 500 ? 10 : 8)
            let single = min(max(44, unit), width / CGFloat(keys.count))
            let action = min(2 * unit, max(0, width - single * CGFloat(keys.count - 1)))
            widths = Array(repeating: single, count: keys.count)
            widths[widths.count - 1] = action
            widths[space] = width - single * CGFloat(keys.count - 2) - action
        } else if !isStrip, keys.count == 10, keys.first?.title == "ء", keys.last?.id == "key.delete" {
            // Preserve the alignment of all nine keys with the two rows above.
            let pitch = width / 11
            widths = Array(repeating: pitch, count: 9) + [pitch * 1.4]
            gaps[9] = pitch * 0.6
        } else if !isStrip, keys.count == 7, keys.last?.id == "key.delete" {
            widths = [width * 0.13] + Array(repeating: width * 0.14, count: 5) + [width * 0.13]
            gaps[1] = width * 0.02
            gaps[6] = width * 0.02
        }
        var idealEdge = usable.minX
        var hitEdge = frame.minX

        return keys.enumerated().map { index, key in
            idealEdge += gaps[index]
            let left = min(frame.maxX, max(frame.minX, viewport.pixel(idealEdge)))
            idealEdge += widths[index]
            let last = index == keys.count - 1
            let right = last ? usable.maxX : min(frame.maxX, viewport.pixel(idealEdge))
            // Divide visual gaps between the two hit areas. Do not leave a dead gutter.
            let hitRight = last ? frame.maxX : min(frame.maxX, viewport.pixel(idealEdge + gaps[index + 1] / 2))
            let target = CGRect(x: hitEdge, y: frame.minY, width: max(0, hitRight - hitEdge), height: frame.height)
            hitEdge = hitRight
            if isStrip { return Slot(key: key, target: target, cap: target) }

            let horizontalInset = min((right - left) / 2, widePad || width > 500 ? 4 : 3)
            let verticalInset = min(target.height / 2, widePad || target.height < 45 ? 4 : 5.5)
            let minX = min(target.maxX, max(target.minX, viewport.pixel(left + horizontalInset)))
            let maxX = max(minX, min(target.maxX, viewport.pixel(right - horizontalInset)))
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
        let markRow = !isModeMenu && count == 10
        let maximumColumns = markRow ? 10 : max(1, min(8, Int(available.width / 38)))
        let columns = isModeMenu ? 1 : max(1, min(count, maximumColumns))
        let rows = max(1, (count + columns - 1) / columns)
        let width = min(available.width, isModeMenu ? 156 : (markRow ? available.width : CGFloat(columns) * 40))
        let height = min(available.height, CGFloat(rows) * (isModeMenu ? 44 : 56))
        let firstColumnWidth = width / CGFloat(columns)
        let expandsLeft = !isModeMenu && !markRow && anchor.midX >= bounds.midX
        let preferredX: CGFloat
        if markRow {
            preferredX = available.minX
        } else if isModeMenu {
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
            let logicalColumn = markRow ? (index + 6) % columns : index % columns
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
