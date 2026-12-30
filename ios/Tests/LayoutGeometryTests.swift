import UIKit
import XCTest

final class LayoutGeometryTests: XCTestCase {
    private let keys = KeyboardSurfaceKeys(strings: .init())

    func testEveryUsableRowPointHitsOneKeyAcrossPhoneAndPadWidths() throws {
        let sizes: [(CGFloat, UIUserInterfaceIdiom, Bool, CGFloat, UIEdgeInsets)] = [
            (320, .phone, false, 2, .zero),
            (375, .phone, false, 3, .zero),
            (390, .phone, false, 3, .zero),
            (420, .phone, false, 3, .zero),
            (852, .phone, true, 3, .init(top: 0, left: 40, bottom: 0, right: 40)),
            (320, .pad, true, 2, .zero),
            (768, .pad, false, 2, .zero),
            (1024, .pad, true, 2, .init(top: 0, left: 0, bottom: 20, right: 0)),
        ]

        for (width, idiom, landscape, scale, insets) in sizes {
            for layer in [KeyboardSurfaceLayer.letters, .numbers, .symbols] {
                for needsGlobe in [false, true] {
                    let viewport = viewport(width, idiom: idiom, landscape: landscape, scale: scale, insets: insets)
                    let layout = layout(viewport, layer: layer, globe: needsGlobe)
                    XCTAssertEqual(layout.rows.count, 4)
                    XCTAssertEqual(
                        layout.rows.flatMap { $0 }.filter { $0.key.command == .globe }.count,
                        needsGlobe ? 1 : 0)
                    for row in layout.rows {
                        XCTAssertEqual(row.first?.target.minX, layout.bounds.minX)
                        XCTAssertEqual(row.last?.target.maxX, layout.bounds.maxX)
                        let midY = try XCTUnwrap(row.first).target.midY
                        for x in stride(from: layout.bounds.minX + 0.25, to: layout.bounds.maxX, by: 1) {
                            let point = CGPoint(x: x, y: midY)
                            XCTAssertEqual(row.filter { $0.target.contains(point) }.count, 1)
                            XCTAssertNotNil(layout.key(at: point, inStrip: false))
                        }
                        for slot in row {
                            XCTAssertTrue(layout.bounds.contains(slot.cap), slot.key.id)
                            XCTAssertTrue(slot.target.contains(slot.cap), slot.key.id)
                            XCTAssertGreaterThan(slot.cap.width, 0, slot.key.id)
                            XCTAssertGreaterThan(slot.cap.height, 0, slot.key.id)
                            for edge in [slot.cap.minX, slot.cap.maxX, slot.cap.minY, slot.cap.maxY] {
                                XCTAssertTrue(edge.isFinite)
                                XCTAssertEqual(edge * scale, (edge * scale).rounded(), accuracy: 0.0001)
                            }
                        }
                    }
                }
            }
        }
    }

    func testArabicLetterRowsUsePhysicalLeftToRightOrderInEitherLocale() {
        let viewport = viewport(390)
        let english = layout(viewport, direction: .leftToRight)
        let arabic = layout(viewport, direction: .rightToLeft)
        for (left, right) in zip(english.rows, arabic.rows) {
            XCTAssertEqual(left.map { $0.key.command }, right.map { $0.key.command })
            XCTAssertEqual(left.map(\.target), right.map(\.target))
        }
        XCTAssertEqual(english.rows[0].map { $0.key.title }.joined(), "ضصثقفغعهخحج")
        XCTAssertEqual(english.rows[1].map { $0.key.title }.joined(), "شسيبلاتنمكة")
        XCTAssertEqual(english.rows[2].dropLast().map { $0.key.title }.joined(), "ءظطذدزروى")
        XCTAssertEqual(english.strip.map(\.key.id), ["mode.full", "mode.internalOnly", "mode.endings", "mode.literal"])
        XCTAssertEqual(english.strip.map(\.key.id), Array(arabic.strip.map(\.key.id).reversed()))
    }

    func testPopupsStayInBoundsAtBothEdgesAndOverTopAndBottomRows() throws {
        for width in [CGFloat(320), 390, 800] {
            let viewport = viewport(width)
            let layout = layout(viewport)
            for row in [layout.rows[0], layout.rows[3]] {
                for anchor in [row[0].target, row[row.count - 1].target] {
                    for count in [1, 4, 10] {
                        let popup = KeyboardSurfacePopupLayout(
                            anchor: anchor, bounds: layout.bounds, count: count,
                            viewport: viewport, isModeMenu: false)
                        XCTAssertTrue(layout.bounds.contains(popup.frame))
                        XCTAssertEqual(popup.options.count, count)
                        for (index, option) in popup.options.enumerated() {
                            XCTAssertTrue(popup.frame.contains(option))
                            XCTAssertEqual(
                                popup.selection(
                                    at: CGPoint(x: option.midX, y: option.midY),
                                    anchor: anchor), index)
                        }
                        XCTAssertEqual(
                            popup.selection(
                                at: CGPoint(x: anchor.midX, y: anchor.midY),
                                anchor: anchor), 0)
                        XCTAssertNil(popup.selection(at: CGPoint(x: -20, y: -20), anchor: anchor))
                    }
                }
            }

            let modeAnchor = try XCTUnwrap(layout.strip.last).target
            let menu = KeyboardSurfacePopupLayout(
                anchor: modeAnchor, bounds: layout.bounds, count: 4,
                viewport: viewport, isModeMenu: true)
            XCTAssertTrue(layout.bounds.contains(menu.frame))
            XCTAssertEqual(Set(menu.options.map(\.minX)).count, 1)
        }
    }

    func testMeasuredArabicPhoneLayoutAndSpacing() {
        let layout = layout(viewport(420))
        XCTAssertEqual(layout.rows[0][0].cap.minX, 6.67, accuracy: 1)
        XCTAssertEqual(layout.rows[1][0].cap.midY - layout.rows[0][0].cap.midY, 56, accuracy: 0.5)
        XCTAssertEqual(layout.rows[0][0].cap.height, 45, accuracy: 0.5)
        XCTAssertEqual(layout.rows[1][10].cap.midX, 398, accuracy: 1)
        XCTAssertEqual(layout.rows[2][8].cap.midX, 323, accuracy: 1)
        XCTAssertEqual(layout.rows[2][9].cap.midX, 390, accuracy: 1)
        XCTAssertEqual(layout.rows[3].map(\.key.id), ["key.layer.numbers", "key.emoji", "key.space", "key.marks", "key.return"])
        XCTAssertEqual(layout.rows[3][2].cap.midX, 185, accuracy: 1)
        XCTAssertEqual(layout.rows[3][3].cap.midX, 288, accuracy: 1)
    }

    func testPortraitRowTargetsAndLandscapeHeight() {
        let phone = viewport(320)
        let view = layout(phone, globe: true)
        for row in view.rows {
            XCTAssertGreaterThanOrEqual(row.first?.target.height ?? 0, 44)
        }
        for slot in view.rows[3] {
            XCTAssertGreaterThanOrEqual(slot.target.width, 44, slot.key.id)
        }

        XCTAssertLessThan(viewport(852, landscape: true).preferredHeight, phone.preferredHeight)
        XCTAssertEqual(viewport(320, idiom: .pad, landscape: true).preferredHeight, phone.preferredHeight)
        XCTAssertGreaterThan(viewport(768, idiom: .pad).preferredHeight, phone.preferredHeight)
    }

    private func viewport(
        _ width: CGFloat, idiom: UIUserInterfaceIdiom = .phone, landscape: Bool = false,
        scale: CGFloat = 3, insets: UIEdgeInsets = .zero
    ) -> KeyboardSurfaceViewport {
        let empty = KeyboardSurfaceViewport(
            bounds: CGRect(x: 0, y: 0, width: width, height: 0),
            safeAreaInsets: insets, idiom: idiom, isLandscape: landscape, scale: scale)
        return KeyboardSurfaceViewport(
            bounds: CGRect(x: 0, y: 0, width: width, height: empty.preferredHeight),
            safeAreaInsets: insets, idiom: idiom, isLandscape: landscape, scale: scale)
    }

    private func layout(
        _ viewport: KeyboardSurfaceViewport, layer: KeyboardSurfaceLayer = .letters,
        globe: Bool = false, direction: UIUserInterfaceLayoutDirection = .leftToRight
    )
        -> KeyboardSurfaceLayout
    {
        let snapshot = KeyboardSurfaceSnapshot()
        let traits = KeyboardSurfaceTraits(needsInputModeSwitchKey: globe)
        return KeyboardSurfaceLayout(
            viewport: viewport, strip: keys.strip(snapshot: snapshot, localeDirection: direction),
            rows: keys.rows(layer: layer, traits: traits, snapshot: snapshot))
    }
}
