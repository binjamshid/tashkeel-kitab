import UIKit

extension KeyboardSurfaceKeys {
    /// Physical left-to-right order. The surface lays out Return across two rows.
    func padRows(
        layer: KeyboardSurfaceLayer, traits: KeyboardSurfaceTraits, snapshot: KeyboardSurfaceSnapshot
    ) -> [[KeyboardControlSpec]] {
        let printable: [[KeyboardControlSpec]]
        let alphabetTarget: KeyboardSurfaceLayer
        let shiftTarget: KeyboardSurfaceLayer
        let numberTarget: KeyboardSurfaceLayer
        let isLatin: Bool
        let isShifted: Bool
        switch layer {
        case .letters, .arabicShift:
            isShifted = layer == .arabicShift
            isLatin = false
            printable = padArabicRows(shifted: isShifted)
            alphabetTarget = .latin
            shiftTarget = isShifted ? .letters : .arabicShift
            numberTarget = .numbers
        case .latin, .latinShift:
            isShifted = layer == .latinShift
            isLatin = true
            printable = padLatinRows(shifted: isShifted)
            alphabetTarget = .letters
            shiftTarget = isShifted ? .latin : .latinShift
            numberTarget = .numbers
        case .numbers, .symbols:
            isShifted = layer == .symbols
            isLatin = false
            printable = padNumberRows(
                symbols: isShifted, westernDigits: isShifted || traits.keyboardType == .asciiCapableNumberPad
            )
            alphabetTarget = .latin
            shiftTarget = isShifted ? .numbers : .symbols
            numberTarget = .letters
        case .emoji:
            return []
        }

        var delete = deleteKey
        var enter = returnKey(traits: traits, snapshot: snapshot)
        if isLatin {
            delete.symbol = "delete.left"
            if enter.symbol == "return.right" { enter.symbol = "return" }
        }
        let top = printable[0] + [delete]
        let second = [padTab(isLatin: isLatin)] + printable[1] + [enter]
        var alphabet = layerKey(alphabetTarget, width: 44)
        if alphabetTarget == .latin {
            alphabet.title = "abc"
            alphabet.label = strings["layer.latin"]
        }
        let third = [alphabet] + printable[2]
        let fourth = [padShift(target: shiftTarget, selected: isShifted, side: "left")]
            + printable[3] + [padShift(target: shiftTarget, selected: isShifted, side: "right")]

        var leftNumbers = layerKey(numberTarget, width: 44)
        leftNumbers.id = "key.layer.numbers.left"
        if numberTarget == .numbers { leftNumbers.title = isLatin ? "123" : "١٢٣؟." }
        var rightNumbers = leftNumbers
        rightNumbers.id = "key.layer.numbers.right"
        let bottom = [
            traits.needsInputModeSwitchKey ? padGlobe : padMarkKey,
            leftNumbers,
            KeyboardControlSpec(
                id: "key.emoji", symbol: "face.smiling", label: strings["key.emoji"],
                command: .layer(.emoji(0)), style: .function, weight: 0, minimumWidth: 44
            ),
            KeyboardControlSpec(
                id: "key.space", title: isLatin ? "" : "ع", label: strings["key.space"],
                hint: strings["hint.space"], command: .action(.space), weight: 4, minimumWidth: 58
            ),
            rightNumbers,
            KeyboardControlSpec(
                id: "key.dismiss", symbol: "keyboard.chevron.compact.down", label: strings["key.dismiss"],
                command: .action(.dismissKeyboard), style: .function, weight: 0, minimumWidth: 44
            ),
        ]
        return padUniqueIDs([top, second, third, fourth, bottom])
    }

    private func padArabicRows(shifted: Bool) -> [[KeyboardControlSpec]] {
        let marks = padMarks
        let dagger = marks[8]
        // The inventory records the logical characters for mirrored pairs. The capture supplies the glyph on the cap.
        let shiftedTop = ["±", "!", "@", "#", "$", "٪", "^", "&", "*"].map { padText($0) }
            + [padText(")", showing: "("), padText("(", showing: ")"), padText("_"), padText("+")]
        let shiftedSecond = [padOptions(marks[0], adding: [dagger])] + Array(marks[1..<8]) + [
            padText("]", showing: "["), padText("[", showing: "]"),
            padText("}", showing: "{"), padText("{", showing: "}"),
        ]
        let shiftedThird = [padText("»", showing: "«"), padText("«", showing: "»")]
            + letters("ىبلآت") + ["٫", "٬", ":", "\"", "|"].map { padText($0) }
        let shiftedFourth = [padText("ـ"), padText("'")] + letters("طئءأإؤ")
            + [padText(">", showing: "<"), padText("<", showing: ">"), padText("؟")]
        if shifted { return [shiftedTop, shiftedSecond, shiftedThird, shiftedFourth] }

        let top = [padText("§")] + padDigits(western: false) + [padText("-"), padText("=")]
        var second = letters("ضصثقفغعهخحجة")
        second[0] = padOptions(second[0], adding: [dagger])
        let third = letters("شسيبلاتنمك") + [padText("؛"), padText("\\")]
        let fourth = [padText("ـ")] + letters("ظطذدزرو") + ["،", ".", "/"].map { padText($0) }
        return [
            padFlickRow(top, using: shiftedTop), padFlickRow(second, using: shiftedSecond),
            padFlickRow(third, using: shiftedThird), padFlickRow(fourth, using: shiftedFourth),
        ]
    }

    private func padLatinRows(shifted: Bool) -> [[KeyboardControlSpec]] {
        let top = [padText("`")] + padDigits(western: true) + [padText("-"), padText("=")]
        let second = "qwertyuiop[]".map { padText(String($0)) }
        let third = "asdfghjkl;'\\".map { padText(String($0)) }
        let fourth = "§zxcvbnm,./".map { padText(String($0)) }
        let shiftedTop = "~!@#$%^&*()_+".map { padText(String($0)) }
        let shiftedSecond = "QWERTYUIOP{}".map { padText(String($0)) }
        let shiftedThird = "ASDFGHJKL:\"|".map { padText(String($0)) }
        let shiftedFourth = "±ZXCVBNM<>?".map { padText(String($0)) }
        if shifted { return [shiftedTop, shiftedSecond, shiftedThird, shiftedFourth] }

        // Letters use Shift for case. Only the punctuation and number caps show flick hints.
        return [
            padFlickRow(top, using: shiftedTop),
            padFlickRow(second, using: shiftedSecond, skipping: 0..<10),
            padFlickRow(third, using: shiftedThird, skipping: 0..<9),
            padFlickRow(fourth, using: shiftedFourth, skipping: 1..<8),
        ]
    }

    private func padNumberRows(symbols: Bool, westernDigits: Bool) -> [[KeyboardControlSpec]] {
        let digits = padDigits(western: westernDigits)
        if symbols {
            return [
                [padText("~")] + digits + [padText("_"), padText("+")],
                ["<", ">", "[", "]", "{", "}", "#", "%", "^", "*", "=", "|"].map { padText($0) },
                ["-", "/", ":", ";", "(", ")", "$", "&", "@", "£", "¥", "\\"].map { padText($0) },
                ["`", "§", "°", "•", "÷", "×", "±", "\"", "'", "€", "﷼"].map { padText($0) },
            ]
        }
        return [
            [padText("§")] + digits + [padText("٫"), padText("٬")],
            ["[", "]", "{", "}", "#", "٪", "^", "*", "+", "=", "\\", "|"].map { padText($0) },
            ["-", "/", ":", "؛", "(", ")", "$", "&", "@", "£", "¥", "~"].map { padText($0) },
            ["%", "±", "…", ".", "،", "؟", "!", "’", "”", "_", "€"].map { padText($0) },
        ]
    }

    private func padDigits(western: Bool) -> [KeyboardControlSpec] {
        let primary = western ? "1234567890" : "١٢٣٤٥٦٧٨٩٠"
        let alternate = western ? "١٢٣٤٥٦٧٨٩٠" : "1234567890"
        return zip(primary, alternate).map { digit, other in
            padOptions(text(String(digit)), adding: [text(String(other))])
        }
    }

    private func padText(_ value: String, showing title: String? = nil) -> KeyboardControlSpec {
        var key = text(value)
        if let title { key.title = title }
        return padOptions(key, adding: numberAlternates(value))
    }

    private func padFlickRow(
        _ base: [KeyboardControlSpec], using shifted: [KeyboardControlSpec], skipping columns: Range<Int> = 0..<0
    ) -> [KeyboardControlSpec] {
        zip(base, shifted).enumerated().map { column, pair in
            let (key, alternate) = pair
            guard !columns.contains(column), key.command != alternate.command,
                  case .action(let action) = alternate.command else {
                // Reserve the shared baseline even when this cap has no upper symbol.
                var plain = key
                plain.secondary = ""
                return plain
            }
            var result = padOptions(key, adding: [alternate])
            result.secondary = alternate.title
            result.flickAction = action
            result.hint = strings["hint.flick"]
            return result
        }
    }

    private func padOptions(_ original: KeyboardControlSpec, adding additional: [KeyboardControlSpec])
        -> KeyboardControlSpec
    {
        guard !additional.isEmpty else { return original }
        var key = original
        var base = original
        base.alternatives = []
        base.hint = nil
        var options = [base]
        for var option in original.alternatives + additional where !options.contains(where: { $0.command == option.command }) {
            option.alternatives = []
            option.hint = nil
            options.append(option)
        }
        key.alternatives = options
        key.hint = strings["hint.alternates"]
        return key
    }

    private var padMarks: [KeyboardControlSpec] {
        [
            mark("\u{064E}", name: "fatha"), mark("\u{064B}", name: "fathatan"),
            mark("\u{0650}", name: "kasra"), mark("\u{064D}", name: "kasratan"),
            mark("\u{064F}", name: "damma"), mark("\u{064C}", name: "dammatan"),
            mark("\u{0652}", name: "sukun"), mark("\u{0651}", name: "shadda"),
            mark("\u{0670}", name: "dagger"),
        ]
    }

    private var padMarkKey: KeyboardControlSpec {
        let marks = padMarks
        var key = padOptions(marks[1], adding: marks + [text("ـ")])
        key.id = "key.marks"
        key.style = .function
        key.weight = 0
        key.minimumWidth = 44
        key.label = strings["key.marks"]
        key.hint = strings["hint.marks"]
        return key
    }

    private var padGlobe: KeyboardControlSpec {
        KeyboardControlSpec(
            id: "key.globe", symbol: "globe", label: strings["key.globe"], hint: strings["hint.globe"],
            command: .globe, style: .function, weight: 0, minimumWidth: 44
        )
    }

    private func padTab(isLatin: Bool) -> KeyboardControlSpec {
        KeyboardControlSpec(
            id: "key.tab", symbol: isLatin ? "arrow.right.to.line" : "arrow.left.to.line", label: strings["key.tab"],
            command: .action(.text("\t")), style: .function, weight: 0, minimumWidth: 44
        )
    }

    private func padShift(target: KeyboardSurfaceLayer, selected: Bool, side: String) -> KeyboardControlSpec {
        let symbol: String?
        let title: String
        let label: String
        switch target {
        case .symbols:
            (symbol, title, label) = (nil, "#+=", strings["layer.symbols"])
        case .numbers:
            (symbol, title, label) = (nil, "١٢٣", strings["layer.numbers"])
        default:
            (symbol, title, label) = (selected ? "shift.fill" : "shift", "", strings["key.shift"])
        }
        return KeyboardControlSpec(
            id: "key.shift." + side, title: title, symbol: symbol, label: label,
            command: .layer(target), style: .function, weight: 0, minimumWidth: 44, isSelected: selected
        )
    }

    private func padUniqueIDs(_ rows: [[KeyboardControlSpec]]) -> [[KeyboardControlSpec]] {
        var seen = Set<String>()
        return rows.enumerated().map { row, keys in
            keys.enumerated().map { column, original in
                guard !seen.insert(original.id).inserted else { return original }
                var key = original
                key.id += ".pad.\(row).\(column)"
                return key
            }
        }
    }
}
