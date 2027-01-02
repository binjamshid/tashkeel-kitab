import Foundation

/// A pronunciation note for ordinary prose, never an insertable spelling.
/// Explicit user marks, inflection and the copyable preview stay intact.
enum ArabicPause: Equatable {
    case taMarbuta, longA, doubled, still, connected

    static func guidance(_ word: String, decision: ArabicGrammar.Decision) -> Self? {
        guard decision.hasResolvedRole,
              decision.pos.hasPrefix("اسم") || decision.pos == "صفة" || decision.pos.hasPrefix("فعل"),
              let letters = ArabicMarks.units(word), letters.count > 1,
              let end = letters.last, let letter = end.first else { return nil }
        if letter == "ة" { return .taMarbuta }
        if letter == "ا" || letter == "ى" {
            return letters[letters.count-2].contains("ً") || end.contains("ً") ? .longA : nil
        }
        if end.contains("ً") { return .longA }
        guard let voice = end.first(where: ArabicMarks.short), voice != "ْ" else { return nil }
        if end.contains("ّ") { return .doubled }
        if decision.state == "مجزوم", decision.sign.contains("السكون"), voice == "ِ" {
            return .connected
        }
        if letter == "و" || letter == "ي" { return nil }
        return .still
    }

    var ar: String {
        switch self {
        case .taMarbuta: return "تُنطق التاء المربوطة هاءً ساكنة في الوقف المعتاد، وتبقى تاءً في الوصل."
        case .longA: return "يُعوَّض عن تنوين الفتح بألف عند الوقف في القراءة المعتادة."
        case .doubled: return "تسقط الحركة الأخيرة عند الوقف ويبقى التشديد."
        case .still: return "يسكن الحرف الأخير عند الوقف المعتاد، وتبقى علامة الإعراب في الكتابة."
        case .connected: return "الكسرة للوصل. عند الوقف يعود السكون، والفعل مجزوم في الحالين."
        }
    }

    var en: String {
        switch self {
        case .taMarbuta: return "A final tāʾ marbūṭa is usually pronounced as a quiet h at a pause and as t in connected speech."
        case .longA: return "At a pause the ending -an is usually pronounced as a long ā."
        case .doubled: return "The final short vowel drops at a pause. Keep the doubled consonant."
        case .still: return "The final consonant is usually pronounced without its short vowel at a pause. Keep the written ending."
        case .connected: return "The kasra links the next word. Pause with sukun. The verb is jussive in both readings."
        }
    }
}
