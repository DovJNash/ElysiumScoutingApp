/// Game and match words that stay in English in the Hebrew app (V3.2).
const gameWords = [
  'Fuel',
  'Climb',
  'Tower',
  'Hive',
  'Pollen',
  'Nectar',
  'AUTO',
  'Teleop',
  'Endgame',
  'Qualification',
  'Practice',
  'Playoffs',
  'Final',
];

final _inHebrew = RegExp(
  // Small words are written together with the next one: "באוטונומי".
  r'(?<![א-ת])[ובלמשהכ]{0,4}-?('
  'פיול|דלק|'
  'טיפוס|טיפוסים|טיפס|טיפסו|לטפס|מטפס|'
  'מגדל|כוורת|פולן|נקטר|'
  'אוטונומי|אוטונומית|אוטונומיים|אוטונומיות|'
  'טלאופ|אנדגיים|'
  'מוקדמות|קוואל|קוואלים|אימון|אימונים|פלייאוף|גמר'
  r')(?![א-ת])',
);

/// The game words that [text] has in Hebrew letters.
List<String> hebrewGameWords(String text) =>
    [for (final m in _inHebrew.allMatches(text)) m.group(1)!];

/// [text] with AUTO for the Autonomous (V3.2). For the texts of the forms:
/// the files of forms that were sent stay as they are.
String withAuto(String text) => text
    .replaceAll(
        RegExp(r'\b(the )?autonomous( period)?\b', caseSensitive: false), 'AUTO')
    .replaceAllMapped(
        RegExp(r'(?<![א-ת])([ובלמשהכ]{0,3})-?אוטונומית?(?![א-ת])'),
        (m) => m.group(1)!.isEmpty ? 'AUTO' : '${m.group(1)}-AUTO');
