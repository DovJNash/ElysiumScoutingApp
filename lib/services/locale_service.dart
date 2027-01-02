import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LocaleService extends ChangeNotifier {
  LocaleService._();
  static final instance = LocaleService._();

  static const String _prefsKey = 'elysium_locale';
  Locale _locale = const Locale('he');

  /// Every Hebrew text by its English one, for the tests.
  @visibleForTesting
  static Map<String, String> get hebrewTexts => _he;

  Locale get locale => _locale;
  bool get isHebrew => _locale.languageCode == 'he';

  Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    final code = prefs.getString(_prefsKey);
    _locale = Locale(code == 'en' ? 'en' : 'he');
  }

  Future<void> setLocale(Locale locale) async {
    if (locale.languageCode != 'en' && locale.languageCode != 'he') return;
    final nextLocale = Locale(locale.languageCode);
    if (_locale == nextLocale) return;
    _locale = nextLocale;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, locale.languageCode);
  }

  String text(String value) {
    if (!_isHebrew) return value;
    return _he[value] ?? _translateDynamic(value) ?? value;
  }

  /// [value] in a language that may be another one than the app's, for a
  /// picture that is sent to the team (V3.2).
  String textIn(String value, {required bool hebrew}) {
    final app = _locale;
    _locale = Locale(hebrew ? 'he' : 'en');
    try {
      return text(value);
    } finally {
      _locale = app;
    }
  }

  bool get _isHebrew => _locale.languageCode == 'he';

  static const Map<String, String> _he = {
    'English only': 'רק באנגלית',
    'Your sign-in has expired. Log out and log in again.':
        'פג תוקף ההתחברות. יש להתנתק ולהתחבר שוב.',
    'Your sign-in has expired. Log out and log in again':
        'פג תוקף ההתחברות. יש להתנתק ולהתחבר שוב.',
    'Only a Leader can do this.': 'רק מנהל יכול לעשות את זה.',
    'Only a Leader can generate quals.':
        'רק מנהל יכול ליצור משחקי Qualification.',
    'At least 5 characters, no spaces': 'לפחות 5 תווים, בלי רווחים',
    'The password must be at least 5 characters.':
        'הסיסמה חייבת להכיל לפחות 5 תווים.',
    'The password cannot contain spaces.': 'הסיסמה לא יכולה להכיל רווחים.',
    'Enter the access code your team Leader gave you.':
        'יש להזין את קוד הגישה שקיבלתם מראש הצוות.',
    'Leave a code empty to keep it. Scouters can only sign up once the Scouter code is set.':
        'השאירו קוד ריק כדי לא לשנות אותו. סקאוטרים יכולים להירשם רק אחרי שנקבע קוד סקאוטר.',
    'New Scouter code': 'קוד סקאוטר חדש',
    'Codes are stored only on the server and are never bundled in the app.':
        'הקודים נשמרים רק בשרת ולעולם לא נכללים באפליקציה.',
    'Edit competition': 'עריכת תחרות',
    'Delete competition': 'מחיקת תחרות',
    'Edit or delete this competition': 'עריכה או מחיקה של התחרות',
    'Competition updated': 'התחרות עודכנה',
    'Competition deleted': 'התחרות נמחקה',
    'Delete': 'מחיקה',
    'Find a match or team number': 'חיפוש לפי מספר משחק או קבוצה',
    'Hide matches I already scouted': 'להסתיר משחקים שכבר עשיתי',
    'No matches match your search.': 'אין משחקים שמתאימים לחיפוש.',
    'Scouted': 'בוצע',
    'You already scouted this robot': 'כבר עשית סקאוטינג לרובוט הזה',
    'Choose the robot you are scouting': 'על איזה רובוט אתם עושים סקאוט?',
    'No match schedule is available for this competition yet. Choose the robot and type the match number instead.':
        'עדיין אין לוח משחקים לתחרות הזו. בחרו את הרובוט והקלידו את מספר המשחק.',
    'The match after the last one you scouted':
        'המשחק שאחרי האחרון שעשית לו סקאוטינג',
    '1 match is on your to-do list': 'משחק אחד שצריך לעשות עליו סקאוט',
    'Change robot': 'החלפת רובוט',
    'Could not save the form. Check your answers and try again.':
        'לא הצלחנו לשמור את הטופס. בדקו את התשובות ונסו שוב.',
    'No competitions in this season yet.': 'עדיין אין תחרויות בעונה הזו.',
    'Season': 'עונה',
    'Show password': 'הצגת הסיסמה',
    'Hide password': 'הסתרת הסיסמה',
    'Submitted forms': 'טפסים שנשלחו',
    'My Submitted Forms': 'הטפסים ששלחתי',
    'Choose a match myself': 'לבחור משחק בעצמי',
    'My to-do list': 'המקצים שצריך לעשות עליהם סקאוט',
    'Choose a match myself: pick any competition, then the match and the robot.':
        'בחירת משחק בעצמי: בחרו תחרות, ואז את המשחק ואת הרובוט.',
    'Scout a match that is not on my list': 'סקאוטינג למשחק שלא ברשימה שלי',
    'Continue with Google': 'המשך עם Google',
    'Sign in faster next time?': 'להתחבר מהר יותר בפעם הבאה?',
    'Your account is ready. You can also sign in with Google or with your fingerprint or face. You can change this later in your profile.':
        'החשבון שלך מוכן. אפשר גם להתחבר עם Google או עם טביעת אצבע או זיהוי פנים. אפשר לשנות את זה אחר כך בפרופיל.',
    'Not now': 'לא עכשיו',
    'Fingerprint / face': 'טביעת אצבע / פנים',
    'Link Google': 'קישור Google',
    'Fingerprint / face sign-in is on': 'ההתחברות עם טביעת אצבע / פנים הופעלה',
    'Link my Google account': 'קישור חשבון ה־Google שלי',
    'Sign-in': 'התחברות',
    'Sign in with fingerprint or face': 'התחברות עם טביעת אצבע או פנים',
    'Uses the fingerprint or face already saved on this device.':
        'משתמש בטביעת האצבע או בזיהוי הפנים שכבר שמורים במכשיר.',
    'Nothing to set up on this device.': 'אין מה להגדיר במכשיר הזה.',
    'Google account linked. You can now log in with Google.':
        'חשבון ה־Google קושר. אפשר להתחבר עכשיו עם Google.',
    'No account is linked to this Google account yet. Log in with your name and password, then link Google from your profile.':
        'עדיין אין חשבון שמקושר לחשבון ה־Google הזה. התחברו עם שם וסיסמה, ואז קשרו את Google מהפרופיל.',
    'Enter your name first.': 'יש להזין קודם את השם.',
    'Transition': 'טראנזישן',
    'Transition · Hub active for both alliances':
        'טראנזישן · ה-Hub פעיל לשתי הבריתות',
    'Did the robot play defense while the Hub was active?':
        'האם הרובוט שיחק הגנה כשה-Hub היה פעיל?',
    'Played defense': 'שיחק הגנה',
    'Fouls': 'עבירות',
    'Did the robot commit any fouls?': 'האם הרובוט עשה פנלטיז?',
    'Unsure': 'לא בטוח',
    'Describe the fouls': 'תיאור פנלטיז',
    'In a sentence: what happened and when...': 'במשפט: מה קרה ומתי...',
    'Briefly describe the fouls.': 'יש לתאר איזה פנלטיז הרובוט ביצע',
    'Description': 'תיאור',
    'To-do list': 'רשימת משימות',
    'All done! Every assigned match has been submitted.':
        'הכול הושלם! כל המשחקים שהוקצו לך נשלחו.',
    'Match scouting': 'סקאוטינג משחק',
    'This Strategy member can do match scouting or Super Scouting. Choose the type, then tap a robot.':
        'חבר אסטרטגיה יכול לבצע סקאוטינג משחק או סופר סקאוטינג. יש לבחור את הסוג ואז ללחוץ על רובוט.',
    'This person can do match scouting or Super Scouting. Choose the type, then tap a robot.':
        'אפשר לשבץ את האדם הזה לסקאוטינג רגיל או לסופר סקאוטינג. בוחרים את הסוג ואז לוחצים על רובוט.',
    'Choose the match you are watching': 'על איזה משחק אתם עושים סקאוט?',
    'Your assigned matches': 'המשחקים שהוקצו לך',
    'All matches': 'כל המשחקים',
    'Choose the robot to Super Scout': 'בחירת הרובוט לסופר סקאוטינג',
    'Red alliance': 'הברית האדומה',
    'Blue alliance': 'הברית הכחולה',
    'Your assigned robot': 'הרובוט שהוקצה לך',
    'Surrogate': 'מחליף',
    'Match not listed? Enter its number':
        'המשחק לא מופיע? אפשר להקליד את המספר',
    'No match schedule is available for this competition yet.':
        'עדיין אין לוח משחקים לתחרות הזו.',
    'Qualification match number': 'מספר Qualification',
    'Generate quals': 'יצירת משחקי Qualification',
    'Regenerate quals': 'יצירת משחקי Qualification מחדש',
    'Generating quals...': 'יוצר משחקי Qualification...',
    'Regenerate quals?': 'ליצור משחקי Qualification מחדש?',
    'Regenerate': 'יצירה מחדש',
    'No qualification matches generated yet.':
        'עדיין לא נוצרו משחקי Qualification.',
    '* surrogate: plays to fill the match, the result does not count for that team.':
        '* מחליף: משחק כדי להשלים את המשחק, והתוצאה לא נספרת לקבוצה הזו.',
    'SCOUTING SYSTEM': 'מערכת סקאוטינג',
    'LOG IN': 'כניסה',
    'SIGN UP': 'הרשמה',
    'Choose your team': 'בחירת הקבוצה שלך',
    'Israeli FRC teams — 2027 season': 'קבוצות FRC בישראל שרשומות לעונת 2027',
    'Loading teams...': 'טוען קבוצות...',
    'No teams found. Try again later.':
        'לא נמצאו קבוצות, ודאו שיש אינטרנט ורעננו',
    'Team number': 'מספר קבוצה',
    'Team name': 'שם הקבוצה',
    'Team name (optional)': 'שם הקבוצה (לא חובה)',
    'Enter a valid team number.': 'כתבו מספר קבוצה',
    'Continue with this team': 'המשך עם הקבוצה הזו',
    'Back to team list': 'חזרה לרשימת הקבוצות',
    'Can’t load or find your team? Enter it manually':
        'הקבוצה לא נטענת או לא נמצאה? הזן אותה ידנית',
    'e.g. 1937': 'לדוגמה, 1937',
    'e.g. Elysium': 'לדוגמה, אליסיום',
    'Team name could not be found. Please enter it manually.':
        'לא נמצאה הקבוצה, כתבו אותה ידנית',
    'Could not look up the team name. Please enter it manually.':
        'לא ניתן לאתר את שם הקבוצה. יש להזין אותו ידנית.',
    'Looking up team...': 'מחפש את הקבוצה...',
    'Choose a 2027 Israel competition': 'בחירת תחרות בישראל לשנת 2027',
    'Refresh competitions': 'רענון תחרויות',
    'No 2027 Israel competitions found.': 'לא נמצאו תחרויות בישראל לשנת 2027.',
    'Could not load the 2027 Israeli team list. Check the TBA API key and internet connection.':
        'טעינת רשימת הקבוצות בישראל נכשלה. יש לבדוק חיבור לאינטרנט ואת מפתח TBA.',
    'Access your scouting, strategy or lead console':
        'גישה למערכת הסקאוטינג, האסטרטגיה או הניהול',
    'Create an account and choose your team role':
        'יצירת חשבון ובחירת תפקיד בקבוצה',
    'What is your role?': 'מה התפקיד שלך?',
    'Scouter': 'סקאוטר',
    'Strategy': 'אסטרטגיה',
    'Leader': 'מנהל',
    'Live match data collection (access code)':
        'איסוף נתונים בזמן משחק (נדרש קוד)',
    'Super scouting & analytics (access code)':
        'סופר סקאוטינג וניתוח נתונים (נדרש קוד)',
    'Scout rankings & moderation (access code)':
        'דירוג סקאוטרים וניהול טפסים (נדרש קוד)',
    'Back': 'חזרה',
    'Create Scouter Account': 'יצירת חשבון סקאוטר',
    'Create Strategy Account': 'יצירת חשבון אסטרטגיה',
    'Create Leader Account': 'יצירת חשבון מנהל',
    'Welcome Back': 'ברוך שובך',
    'Role: Scouter': 'תפקיד: סקאוטר',
    'Role: Strategy': 'תפקיד: אסטרטגיה',
    'Role: Leader': 'תפקיד: מנהל',
    'Enter your name and password to continue': 'יש להזין שם וסיסמה כדי להמשיך',
    'Name': 'שם',
    'Password': 'סיסמה',
    'Change': 'שינוי',
    'Scouter access code': 'קוד גישה לסקאוטר',
    'Strategy access code': 'קוד גישה לאסטרטגיה',
    'Leader access code': 'קוד גישה למנהל',
    'Ask your team lead for the code for this team':
        'יש לבקש מראש צוות הסקאוטינג או מהצוות המוביל את הקוד לקבוצה',
    'Please enter both name and password.': 'יש להזין שם וסיסמה.',
    'Invalid name or password.': 'השם או הסיסמה שגויים.',
    'Name and password cannot be empty.': 'שם וסיסמה אינם יכולים להיות ריקים.',
    'Sign up failed. Please try again.': 'ההרשמה נכשלה. יש לנסות שוב.',
    'No internet connection. Logging in / signing up needs internet.':
        'אין חיבור לאינטרנט. כניסה והרשמה דורשות חיבור.',
    'Complete Sign Up': 'סיום הרשמה',
    'Log In': 'כניסה',
    'The app could not start': 'היישום לא הצליח להיפתח',
    'Check your internet connection and open the app again.':
        'יש לבדוק את החיבור לאינטרנט ולפתוח את האפליקציה שוב.',
    'The server needs an update for this version of the app. Ask your team Leader.':
        'השרת צריך עדכון לגרסה הזו של האפליקציה. פנו לראש הצוות.',
    'The server refused this account. Log out and log in again.':
        'השרת דחה את החשבון הזה. יש להתנתק ולהתחבר שוב.',
    'Could not reach The Blue Alliance. Check your internet connection.':
        'לא ניתן להתחבר ל־The Blue Alliance. יש לבדוק את החיבור לאינטרנט.',
    'Enter a valid match number first.': 'יש לכתוב מספר משחק תקין',
    'Choose another team': 'בחירת קבוצה אחרת',
    'e.g. 2025isde1': 'לדוגמה, 2025isde1',
    'Competition ID': 'מזהה תחרות',
    'Competition name': 'שם התחרות',
    'Existing team numbers': 'מספרי קבוצות קיימות',
    'Cancel': 'ביטול',
    'Create': 'יצירה',
    'Create competition': 'יצירת תחרות',
    'Event': 'תחרות',
    'Rankings': 'דירוגים',
    'Forms': 'טפסים',
    'Data': 'נתונים',
    'Overall': 'דירוג כללי',
    'Schedule': 'לוח משחקים',
    'Pit': 'פיט סקאוטינג',
    'Super Scouting': 'סופר סקאוטינג',
    'Match Scouting': 'סקאוטינג משחק',
    'My Submissions': 'הטפסים שלי',
    'My Reports': 'הדוחות שלי',
    'Log Out': 'יציאה',
    'Competition': 'תחרות',
    'Select Competition': 'בחירת תחרות',
    'Select Competition for Super Scouting': 'בחירת תחרות לסופר סקאוטינג',
    'Select Competition for Pit Scouting': 'בחירת תחרות לפיט סקאוטינג',
    'Search team number or name': 'חיפוש לפי מספר קבוצה או שם',
    'Competitions': 'תחרויות',
    'Next': 'הבא',
    'Submit': 'שליחה',
    'Submitting...': 'שולח...',
    'Change Team': 'החלפת קבוצה',
    'Match Setup': 'הגדרת משחק',
    'AUTO': 'AUTO',
    'Teleop & Zones': 'Teleop ואזורים',
    'Left': 'שמאל',
    'Center': 'מרכז',
    'Right': 'ימין',
    'No Show': 'לא הופיע',
    'Left Lane': 'מסלול שמאלי',
    'Center Lane': 'מסלול מרכזי',
    'Right Lane': 'מסלול ימני',
    'Did Not Exit': 'לא יצא',
    'Starting Position': 'עמדת התחלה',
    'Left bump': 'Bump ימין',
    'Right bump': 'Bump שמאל',
    'Exit Path': 'מסלול יציאה',
    'AUTO Game Pieces Scored': 'משחקים שנצברו ב-AUTO',
    'How Many Fuels Passed to Alliance Zone':
        'כמה Fuel הרובוט העביר לאזור הברית',
    'Teleop Game Pieces Scored': 'משחקים שנצברו ב-Teleop',
    'Zone Time (seconds)': 'זמן באזור (שניות)',
    'Alliance Zone': 'אזור הברית',
    'Neutral Zone': 'אזור ניטרלי',
    'Opponent Zone': 'אזור היריב',
    'Ratings & Notes': 'דירוגים והערות',
    'Defense played': 'משחק הגנה',
    'Resilience vs defense': 'עמידות מול הגנה',
    'Driver skill': 'מיומנות נהג',
    'Match Number': 'מספר משחק',
    'General Notes': 'הערות כלליות',
    'Mechanical issues, penalties, endgame, cycle notes...':
        'תקלות מכניות, עבירות, סוף משחק והערות על סייקלים...',
    'Running': 'פועל',
    'Track': 'מדוד',
    'Average': 'ממוצע',
    'AUTO vs Teleop Scoring (top teams)':
        'ניקוד AUTO ו-Teleop (קבוצות מובילות)',
    'Overall Rating (top 10)': 'דירוג כללי (10 המובילות)',
    'Scoring & Alliance-Zone Fuel Telemetry (averages)':
        'נתוני ניקוד והעברת Fuel לאזור הברית (ממוצעים)',
    'Shooting rate (BPS)': 'קצב ירי (כדורים לשנייה)',
    'Shooting mechanics': 'מנגנון ירי',
    'Missed shots': 'החטאות',
    'Fuel passing to alliance zone': 'העברת Fuel לאזור הברית',
    'Driver skills': 'מיומנות נהג',
    'Driving technique': 'טכניקת נהיגה',
    'Defensive style': 'סגנון הגנה',
    'AUTO Operation & Routine': 'פעולה ושגרה ב-AUTO',
    'Estimated Shooting Rate (Balls Per Second)':
        'קצב ירי משוער (כדורים לשנייה)',
    'Shooting Mechanics & Capabilities': 'מנגנון ירי ויכולות',
    'Percentage of Missed Shots (%)': 'אחוז החטאות (%)',
    'Fuel Passing / Alliance Zone Mechanism': 'העברת Fuel / מנגנון אזור הברית',
    'Robot Storage Capacity': 'קיבולת אחסון הרובוט',
    'Robot Limitations / Constraints': 'מגבלות הרובוט',
    'Driver Skill Assessment (Strengths & Weaknesses)':
        'הערכת מיומנות הנהג (חוזקות וחולשות)',
    'Penalties & Foul Tendencies': 'עבירות ונטייה לעבירות',
    'Speed When Crossing the "Bump"': 'מהירות במעבר מעל ה-Bump',
    'Preferred Driving Techniques / Methods': 'טכניקות ושיטות נהיגה מועדפות',
    'Defensive Style': 'סגנון הגנה',
    'Paths, game pieces scored, reliability, disruption...':
        'מסלולים, ניקוד, אמינות והשפעה על היריב...',
    'e.g., 2.5 BPS burst / 1.8 BPS sustained':
        'לדוגמה: 2.5 כדורים לשנייה בפרץ / 1.8 באופן רציף',
    'Fixed angle, turret, adjustable hood, range limits...':
        'זווית קבועה, צריח, כוונון זווית וטווח...',
    'e.g., ~15% overall, struggles from far distance':
        'לדוגמה: כ-15% החטאות, קושי בירי מרחוק',
    'Over-bumper vs under-bumper, speed of pickup...':
        'איסוף מעל או מתחת למכשול, מהירות איסוף...',
    'e.g., Holds up to 5 game pieces comfortably':
        'לדוגמה: יכול להכיל בנוחות עד 5 כדורי משחק',
    'Brownouts, tipping risk, slow recovery, fragile parts...':
        'נפילות מתח, סכנת התהפכות, התאוששות איטית וחלקים עדינים...',
    'Spatial awareness, evading defense, alignment precision...':
        'מודעות מרחבית, התחמקות מהגנה ודיוק יישור...',
    'Pinning, frame perimeter, contact fouls...':
        'הצמדה, חריגה ממסגרת הרובוט ועבירות מגע...',
    'Full speed, slows down, or avoids the bump...':
        'מהירות מלאה, האטה או הימנעות מהמכשול...',
    'Field-centric swerve, herding, cycling lanes...':
        'נהיגת סוורב ביחס למגרש, הובלת כדורים ומסלולי סייקל...',
    'Zone denial, lane blocking, pinning timing, or pure scorer...':
        'חסימת אזורים ומסלולים, תזמון הצמדה או התמקדות בניקוד...',
    'No scouting sessions for this event yet.':
        'עדיין אין נתוני סקאוטינג לתחרות זו.',
    'No forms for this event.': 'אין טפסים לתחרות זו.',
    'No scouted matches for this competition yet.':
        'עדיין לא נסרקו משחקים בתחרות זו.',
    'No Super Scouting reports for this competition yet.':
        'אין עדיין דוחות סופר סקאוטינג לתחרות זו.',
    'All Submitted Forms': 'כל הטפסים שנשלחו',
    'Delete form': 'מחיקת טופס',
    'Delete this form?': 'למחוק את הטופס?',
    'It will be removed for everyone.': 'הטופס יימחק עבור כולם.',
    'Close': 'סגירה',
    'Retry now': 'ניסיון נוסף',
    'Sync problem': 'בעיה בסנכרון',
    'Team': 'קבוצה',
    'AUTO Shot': 'קליעות ב-AUTO',
    'AUTO Fuel': 'Fuel ב-AUTO',
    'Tele Shot': 'קליעות ב-Teleop',
    'Tele Fuel': 'Fuel ב-Teleop',
    'Est BPS': 'קצב ירי משוער',
    'Miss %': 'אחוז החטאות',
    'Alliance': 'ברית',
    'Neutral': 'ניטרלי',
    'Opponent': 'יריב',
    'Doing Def': 'הגנה',
    'Stand Def': 'עמידות בהגנה',
    'Driver': 'נהג',
    'Capacity': 'קיבולת',
    'Bump': 'Bump',
    'Defense': 'הגנה',
    'Limitations': 'מגבלות',
    'Penalties': 'עבירות',
    'Load': 'טעינה',
    'No schedule loaded': 'לוח המשחקים לא נטען',
    'Pit Scouting': 'פיט סקאוטינג',
    'AUTO types': 'סוגי AUTO',
    'What the team does well': 'החוזקות של הקבוצה',
    'What is difficult for the team': 'האתגרים של הקבוצה',
    'How the team plays defense': 'סגנון ההגנה של הקבוצה',
    'How is the team different': 'במה הקבוצה מיוחדת',
    'Other notes': 'הערות נוספות',
    'Submit Pit Scouting': 'שליחת פיט סקאוטינג',
    'Submit Super Scouting': 'שליחת סופר סקאוטינג',
    'Select another team': 'בחירת קבוצה אחרת',
    'Replace': 'החלפה',
    'Already submitted': 'כבר נשלח',
    'Report already exists': 'כבר עשית למשחק הזה סקאוט',
    'Form time': 'משך מילוי הטופס',
    'Synced': 'מסונכרן',
    'Waiting for internet': 'ממתין לחיבור לאינטרנט',
    'Match Schedule': 'לוח משחקים',
    'Qualification': 'Qualification',
    'Red': 'אדום',
    'Blue': 'כחול',
    'Matches': 'משחקים',
    'sessions': 'מפגשים',
    'Accuracy': 'דיוק',
    'Avg': 'ממוצע',
    'registered teams': 'קבוצות רשומות',
    'Start position': 'עמדת התחלה',
    'Exit path': 'מסלול יציאה',
    'Notes': 'הערות',
    'No team found. Type the team number to add it.':
        'הקבוצה לא נמצאה. אפשר לחפש לפי מספר קבוצה.',
    'Scout it anyway': 'סקאוטינג בכל זאת',
    'No team match': 'לא נמצאה קבוצה',
    'TBA event key': 'מזהה אירוע TBA',
    'No team found.': 'לא נמצאה קבוצה.',
    'Save on this device. It will upload when internet returns.':
        'נשמר במכשיר ויסונכרן כשהחיבור יחזור.',
    'Language': 'שפה',
    'Pit scouting data': 'נתוני פיט סקאוטינג',
    'Match data': 'נתוני משחקים',
    'Pit data': 'נתוני פיט',
    'Only teams with forms': 'רק קבוצות עם טפסים',
    'No pit forms yet': 'עדיין אין טפסי פיט',
    'Refresh': 'רענון',
    'Showing saved pit data (no connection)':
        'מוצגים נתוני פיט שמורים (אין חיבור)',
    'Enter a competition ID and name.': 'יש להזין מזהה ושם לתחרות.',
    'The ID can only contain letters, numbers, - and _ (no spaces).':
        'המזהה יכול להכיל רק אותיות באנגלית, מספרים, - ו־_ (בלי רווחים).',
    'A competition with this ID already exists.':
        'כבר קיימת תחרות עם המזהה הזה.',
    'Choose at least one team.': 'יש לבחור לפחות קבוצה אחת.',
    'Could not load the Israeli teams. Type the team numbers instead.':
        'לא ניתן לטעון את הקבוצות מישראל. יש להקליד את מספרי הקבוצות.',
    'Select all': 'בחירת הכול',
    'Clear': 'ניקוי',
    'Competition created': 'התחרות נוצרה',
    'No connection: the competition exists only on this device until it is created again while online.':
        'אין חיבור: התחרות קיימת רק במכשיר הזה עד שתיווצר שוב כשיש אינטרנט.',
    'Profile': 'פרופיל',
    'Account details': 'פרטי חשבון',
    'Current password': 'סיסמה נוכחית',
    'New password (leave blank to keep current)':
        'סיסמה חדשה (אפשר להשאיר ריק)',
    'Save changes': 'שמירת שינויים',
    'Profile updated': 'הפרופיל עודכן',
    'Dark mode': 'מצב כהה',
    'Log out': 'יציאה',
    'Your submitted forms': 'הטפסים ששלחת',
    'No forms submitted yet.': 'עדיין לא נשלחו טפסים.',
    'Delete account': 'מחיקת חשבון',
    'This permanently deletes your account. The forms you submitted stay with your team, without your name. This cannot be undone.':
        'החשבון יימחק לתמיד. הטפסים ששלחת יישארו אצל הקבוצה, בלי השם שלך. אי אפשר לבטל את זה.',
    'Deleted account': 'חשבון שנמחק',
    'Forms not sent yet': 'יש טפסים שלא נשלחו',
    'Forgot your password?': 'שכחת את הסיסמה?',
    'Your new password is set.': 'הסיסמה החדשה נשמרה.',
    'New password': 'סיסמה חדשה',
    'Password Recovery Code': 'קוד לשחזור סיסמה',
    'Password Recovery Code for': 'קוד לשחזור סיסמה עבור',
    'Ask your Leader for a Password Recovery Code. A Leader gets one from an admin. It works once, for one hour.':
        'בקשו מהמנהל קוד לשחזור סיסמה. מנהל מקבל קוד מאדמין. הקוד עובד פעם אחת, למשך שעה.',
    'Fill in your name, the code and a new password':
        'מלאו שם, קוד וסיסמה חדשה',
    'The password must be at least 5 characters, with no spaces':
        'הסיסמה צריכה לפחות 5 תווים, בלי רווחים',
    'The name or the code is not right, or the code is too old. Ask for a new code.':
        'השם או הקוד לא נכונים, או שהקוד כבר לא בתוקף. בקשו קוד חדש.',
    'Save and log in': 'שמירה וכניסה',
    'Somebody forgot their password': 'מישהו שכח סיסמה',
    'Create a Password Recovery Code': 'יצירת קוד לשחזור סיסמה',
    'Forgotten passwords': 'שכחו סיסמה',
    'Tap a name to create a Password Recovery Code.':
        'לחצו על שם כדי ליצור קוד לשחזור סיסמה.',
    'Tap a name to create a Password Recovery Code. An admin creates the code for a Leader.':
        'לחצו על שם כדי ליצור קוד לשחזור סיסמה. למנהל, אדמין יוצר את הקוד.',
    'Search by name or team': 'חיפוש לפי שם או קבוצה',
    'Give it only to that person. Whoever has the code can pick a new password for the account.':
        'תנו את הקוד רק למי שהחשבון שלו. מי שיש לו את הקוד יכול לבחור סיסמה חדשה לחשבון.',
    'Create a code': 'יצירת קוד',
    'Works once, for one hour. On the login screen: "Forgot your password?"':
        'עובד פעם אחת, למשך שעה. במסך הכניסה: "שכחת את הסיסמה?"',
    'Copy': 'העתקה',
    'Nobody to show here yet.': 'אין כאן עדיין אף אחד.',
    'Only an admin can create a code for a Leader.':
        'רק אדמין יכול ליצור קוד למנהל.',
    'This person is not in your team.': 'האדם הזה לא בקבוצה שלך.',
    'This account was not found.': 'החשבון הזה לא נמצא.',
    'Write the name in English letters.': 'יש לכתוב את השם באותיות באנגלית.',
    'Names are in English letters now. Ask an admin for your new name.':
        'השמות עכשיו באותיות באנגלית. אפשר לקבל את השם החדש מאדמין.',
    'Your name in English': 'השם שלך באנגלית',
    'The app writes names in English letters now. Your password stays the same. Next time, log in with the new name.':
        'השמות באפליקציה נכתבים עכשיו באותיות באנגלית. הסיסמה לא משתנה. בפעם הבאה מתחברים עם השם החדש.',
    'Name in English letters': 'שם באותיות באנגלית',
    'Your new name is saved.': 'השם החדש נשמר.',
    'Your name was changed': 'השם שלך השתנה',
    'From now on, log in with this name:': 'מעכשיו מתחברים עם השם הזה:',
    'Names in English': 'שמות באנגלית',
    'Accounts with a Hebrew name': 'חשבונות עם שם בעברית',
    'These accounts still have a name that is not in English letters. Tap one to change it, and tell the person the new name.':
        'לחשבונות האלה עדיין יש שם שלא באותיות באנגלית. לחצו על חשבון כדי לשנות את השם, ומסרו את השם החדש למי שהחשבון שלו.',
    'All names are in English letters.': 'כל השמות באותיות באנגלית.',
    'English names only': 'רק שמות באנגלית',
    'New accounts need an English name, and nobody can log in with a Hebrew one.':
        'חשבון חדש צריך שם באנגלית, ואי אפשר להתחבר עם שם בעברית.',
    'Change all the names above first.': 'קודם צריך לשנות את כל השמות שלמעלה.',
    'Some accounts still have a name that is not in English letters.':
        'לחלק מהחשבונות עדיין יש שם שלא באותיות באנגלית.',
    'Use a password instead': 'הרשמה עם סיסמה במקום',
    'Choose your program, team and role. Google opens at the end.':
        'בחרו תוכנית, קבוצה ותפקיד. Google נפתח בסוף.',
    'The form was not saved: this device could not store it. Your answers are still here. Free up some storage and send it again.':
        'הטופס לא נשמר: אין אפשרות לכתוב לאחסון של המכשיר. התשובות עדיין כאן. פנו מקום באחסון ושלחו שוב.',
    'Did the robot show up to the match?': 'האם הרובוט הגיע למשחק?',
    'Yes': 'כן',
    'No': 'לא',
    'Selecting No will submit this match with empty gameplay values and a note that the robot did not show up.':
        'בחירה ב-"לא" תשלח את הטופס ריק עם הערה שהרובוט לא עלה',
    'Robot exit path': 'מסלול יציאת הרובוט',
    'Tap where the robot exited the blue alliance zone.':
        'יש לבחור היכן הרובוט יצא מאזור הברית הכחולה.',
    'Tap the robot starting location in the blue alliance zone.':
        'יש לבחור את נקודת ההתחלה של הרובוט באזור הברית הכחולה.',
    'No selection': 'לא נבחר',
    'Field photo missing; showing schematic.':
        'תמונת המגרש חסרה; מוצגת סכימה חלופית.',
    'Left trench': 'Trench שמאל',
    'Hub': 'Hub',
    'Right trench': 'Trench ימין',
    'None': 'ללא',
    'How many fuels did the robot shoot?': 'כמה Fuel הרובוט ירה?',
    'How many fuels did the robot shoot? (range)':
        'כמה Fuel הרובוט ירה? (טווח)',
    'How many cycles did the robot do?': 'כמה סייקלים הרובוט ביצע?',
    'How many fuels did the robot deliver?': 'כמה Fuel הרובוט העביר?',
    'How many fuels did the robot deliver? (range)':
        'כמה Fuel הרובוט העביר? (טווח)',
    'How fast was the robot intake?': 'מה הייתה מהירות איסוף ה-Fuel?',
    'How fast was the intake?': 'מה הייתה מהירות האיסוף?',
    'AUTO fuels shot (range)': 'טווח כמות ה-Fuel שנורו ב-AUTO',
    'AUTO fuels delivered (range)': 'טווח כמות ה-Fuel שהועברו ב-AUTO',
    'Climb time (seconds)': 'זמן Climb (בשניות)',
    'AUTO Exit Path': 'מסלול יציאה ב-AUTO',
    'Shooting While Moving': 'ירי תוך כדי תנועה',
    'Climb Capability': 'יכולת Climb',
    'Overall AUTO performance': 'ביצועי ה-AUTO הכלליים',
    'Can the robot shoot while moving?': 'האם הרובוט יכול לירות תוך כדי תנועה?',
    'How accurate is the robot shooting?': 'מה דיוק הירי של הרובוט?',
    'Overall teleop performance': 'ביצועי ה-Teleop הכלליים',
    'Did the robot play defense?': 'האם הרובוט שיחק הגנה?',
    'How good was the robot in defense?': 'עד כמה הרובוט היה טוב בהגנה?',
    'Did the robot deal with defense?': 'האם הרובוט התמודד עם הגנה?',
    'How good was the robot at dealing with defense?':
        'עד כמה הרובוט התמודד היטב עם הגנה?',
    'How good was the driver?': 'עד כמה הנהג היה טוב?',
    'Did the robot climb?': 'האם הרובוט עשה Climb?',
    'Climb level': 'רמת Climb',
    'How many seconds did the robot take to climb?':
        'כמה שניות נדרשו לרובוט ל-Climb?',
    'Notes about the match': 'הערות על המשחק',
    'Add notes about the robot or match...':
        'הוספת הערות על הרובוט או המשחק...',
    '0–19 fuels; use this lowest band for roughly 10 or fewer.':
        '0–19 Fuel; יש לבחור בטווח הנמוך הזה עבור כ-10 Fuel או פחות.',
    '20–49 fuels (20+).': '20–49 Fuel (20 ומעלה).',
    '50–74 fuels (50+).': '50–74 Fuel (50 ומעלה).',
    '75–99 fuels.': '75–99 Fuel.',
    '100–124 fuels.': '100–124 Fuel.',
    '125–149 fuels.': '125–149 Fuel.',
    '150–174 fuels.': '150–174 Fuel.',
    '175–199 fuels.': '175–199 Fuel.',
    '200–224 fuels.': '200–224 Fuel.',
    '225–249 fuels.': '225–249 Fuel.',
    '250 or more fuels.': '250 Fuel או יותר.',
    'Over 6 seconds per fuel from first contact to secured; frequent misses or driver resets.':
        'מעל 6 שניות ממגע ב-Fuel ועד קליטתו; יש החטאות רבות או איפוסי נהג.',
    '5–6 seconds per fuel; usually needs a pause or reposition before the next pickup.':
        '5–6 שניות ל-Fuel; לרוב נדרשת עצירה או התאמה מחדש לפני האיסוף הבא.',
    '4–5 seconds per fuel; pickup succeeds, but the robot often slows its route.':
        '4–5 שניות ל-Fuel; האיסוף מצליח אך הרובוט מאט לעיתים קרובות.',
    '3–4 seconds per fuel; steady pickup with occasional hesitation or a missed piece.':
        '3–4 שניות ל-Fuel; איסוף יציב עם היסוס או החטאה מדי פעם.',
    '2–3 seconds per fuel; consistent pickup while maintaining a controlled route.':
        '2–3 שניות ל-Fuel; איסוף עקבי תוך שמירה על מסלול מבוקר.',
    '1.5–2 seconds per fuel; quick pickup with only brief alignment corrections.':
        '1.5–2 שניות ל-Fuel; איסוף מהיר עם תיקוני יישור קצרים בלבד.',
    '1–1.5 seconds per fuel; fast pickup with little interruption to the cycle.':
        '1–1.5 שניות ל-Fuel; איסוף מהיר עם הפרעה מועטה לסייקל.',
    '0.75–1 second per fuel; very rapid pickup, usually without stopping.':
        '0.75–1 שנייה ל-Fuel; איסוף מהיר מאוד, בדרך כלל ללא עצירה.',
    '0.5–0.75 seconds per fuel; near-continuous intake with rare hesitation.':
        '0.5–0.75 שניות ל-Fuel; איסוף כמעט רציף עם היסוס נדיר.',
    'Under 0.5 seconds per fuel; fuel is secured almost immediately on contact.':
        'פחות מ-0.5 שניות ל-Fuel; ה-Fuel נקלט כמעט מיד במגע.',
    'No useful teleop contribution; no reliable scoring or field task was observed.':
        'אין תרומה שימושית ב-Teleop; לא נצפו ניקוד אמין או ביצוע משימה.',
    'Very limited contribution; one task was attempted but repeatedly interrupted.':
        'תרומה מוגבלת מאוד; נעשה ניסיון למשימה אחת אך הוא הופרע שוב ושוב.',
    'Completes a few isolated actions; most cycles are slow, incomplete, or unreliable.':
        'משלים פעולות בודדות; רוב הסייקלים איטיים, חלקיים או לא אמינים.',
    'Contributes intermittently; completes some cycles but has noticeable downtime.':
        'תורם לסירוגין; משלים חלק מהסייקלים אך יש זמן השבתה מורגש.',
    'Completes the basic role at an average pace; several cycles succeed with some errors.':
        'מבצע את התפקיד הבסיסי בקצב ממוצע; כמה סייקלים מצליחים עם טעויות.',
    'Completes most cycles reliably; downtime and missed actions are limited.':
        'משלים את רוב הסייקלים באמינות; זמן ההשבתה והפעולות שהוחמצו מוגבלים.',
    'Maintains a strong pace; scoring or support actions are consistently completed.':
        'שומר על קצב טוב; פעולות הניקוד או התמיכה מתבצעות בעקביות.',
    'Sustains high output; transitions are efficient and failures are uncommon.':
        'שומר על תפוקה גבוהה; המעברים יעילים וכשלים נדירים.',
    'Near-continuous contribution; almost every planned cycle or task is completed.':
        'תורם כמעט ברציפות; כמעט כל סייקל או משימה מתוכננים מושלמים.',
    'Exceptional full-period impact; fast, reliable cycles with virtually no wasted time.':
        'השפעה יוצאת דופן לאורך כל המשחק; סייקלים מהירים ואמינים כמעט ללא זמן מבוזבז.',
    'Under 20% of attempted shots score; count only observed attempts, not passes.':
        'פחות מ-20% מניסיונות הירי קולעים; יש לספור ניסיונות שנצפו ולא מסירות.',
    '20–39% score; fewer than two in five observed attempts reach the target.':
        '20–39% קולעים; פחות משניים מכל חמישה ניסיונות שנצפו מגיעים למטרה.',
    '40–59% score; roughly half of observed attempts reach the target.':
        '40–59% קולעים; בערך מחצית מהניסיונות שנצפו מגיעים למטרה.',
    '60–79% score; most observed attempts reach the target, with occasional misses.':
        '60–79% קולעים; רוב הניסיונות מגיעים למטרה עם החטאות מדי פעם.',
    '80–100% score; at least four in five observed attempts reach the target.':
        '80–100% קולעים; לפחות ארבעה מכל חמישה ניסיונות מגיעים למטרה.',
    'No observable scoring delay; opponents continue their route without adjustment.':
        'אין עיכוב ניקוד נצפה; היריבים ממשיכים במסלול ללא שינוי.',
    'Brief disruption under 10 seconds; an opponent adjusts once but quickly recovers.':
        'הפרעה קצרה של פחות מ-10 שניות; יריב משנה מסלול פעם אחת ומתאושש במהירות.',
    'Moderate disruption for 10–19 seconds; at least one opponent cycle is slowed.':
        'הפרעה בינונית של 10–19 שניות; לפחות סייקל אחד של היריב מואט.',
    'Strong disruption for 20–29 seconds; repeated blocking or redirection is visible.':
        'הפרעה משמעותית של 20–29 שניות; נראים חסימה או שינוי מסלול חוזרים.',
    'Sustained disruption for 30 seconds or more; opposing scoring is repeatedly delayed.':
        'הפרעה מתמשכת של 30 שניות ומעלה; ניקוד היריב מתעכב שוב ושוב.',
    'Cannot complete a scoring route while defended; repeatedly stopped or displaced.':
        'אינו משלים מסלול ניקוד תחת הגנה; נעצר או נדחק שוב ושוב.',
    'Completes fewer than one in four routes under defense; frequent resets are needed.':
        'משלים פחות ממסלול אחד מכל ארבעה תחת הגנה; נדרשים איפוסים רבים.',
    'Completes about half of routes under defense; often finds a workable alternate lane.':
        'משלים כמחצית מהמסלולים תחת הגנה; מוצא לעיתים קרובות נתיב חלופי.',
    'Completes at least three in four routes under defense; rarely loses possession.':
        'משלים לפחות שלושה מכל ארבעה מסלולים תחת הגנה; כמעט לא מאבד החזקה.',
    'Maintains normal scoring through defense; adapts routes with no meaningful delay.':
        'שומר על ניקוד רגיל מול הגנה; מתאים מסלולים ללא עיכוב משמעותי.',
    'No effective result; the action rarely changes the play or is repeatedly unsuccessful.':
        'אין תוצאה יעילה; הפעולה כמעט לא משנה את המשחק או נכשלת שוב ושוב.',
    'Limited effect; the action works occasionally but is often late or incomplete.':
        'השפעה מוגבלת; הפעולה מצליחה מדי פעם אך לרוב מאוחרת או חלקית.',
    'Moderate result; the action usually works, with clear gaps in timing or consistency.':
        'תוצאה בינונית; הפעולה בדרך כלל מצליחה אך יש פערים בתזמון או בעקביות.',
    'Strong result; the action is effective and consistent, with only minor misses.':
        'תוצאה טובה; הפעולה יעילה ועקבית עם החטאות קלות בלבד.',
    'Excellent result; the action is consistently effective and has a clear impact.':
        'תוצאה מצוינת; הפעולה יעילה בעקביות ומשפיעה בבירור.',
    'Leader tools': 'כלי מנהל',
    'Access codes': 'קודי גישה',
    'Assignments': 'שיבוצים',
    'New Strategy code': 'קוד אסטרטגיה חדש',
    'New Leader code': 'קוד מנהל חדש',
    'Update access codes': 'עדכון קודי גישה',
    'Team member': 'חבר צוות',
    'Select the assigned matches. Unassigned matches remain hidden from that account.':
        'בחירת המשחקים שחבר הצוות יכול לסקור. משחקים שלא שובצו יוסתרו ממנו.',
    'No Scouter or Strategy accounts are configured for your team.':
        'לא מוגדרים חשבונות סקאוטר או אסטרטגיה לצוות שלך.',
    'No accounts of your team were found.': 'לא נמצאו חשבונות של הקבוצה.',
    'No Israeli TBA events are available for this year.':
        'אין אירועי TBA ישראליים זמינים לשנה זו.',
    'No matches found for this event.': 'לא נמצאו משחקים באירוע זה.',
    'No assigned events for this year.': 'אין אירועים ששובצו לשנה זו.',
    'No Israel events found for this year.': 'לא נמצאו אירועי ישראל לשנה זו.',
    'Choose an Israel event': 'בחירת אירוע בישראל',
    'Choose a season': 'בחירת עונה',
    'Assigned match': 'משחק ששובץ',
    'Choose a match assigned to you.': 'יש לבחור משחק ששובץ עבורך.',
    'No matches have been assigned to you.': 'לא שובצו עבורך משחקים.',
    'No competitions found.': 'לא נמצאו תחרויות.',
    'Robot did not show up.': 'הרובוט לא הגיע למשחק.',
    'This name is already taken. Choose another name.':
        'השם כבר תפוס. יש לבחור שם אחר.',
    'Only a verified Leader can change team access codes':
        'רק מנהל מאומת יכול לשנות את קודי הגישה של הצוות.',
    'Only a verified Leader can view team members':
        'רק מנהל מאומת יכול לצפות בחברי הצוות.',
    'Only a verified Leader can assign matches':
        'רק מנהל מאומת יכול לשבץ משחקים.',
    'Enter two different, non-empty access codes':
        'יש להזין שני קודי גישה שונים ולא ריקים.',
    'This team has not configured role access codes':
        'לא הוגדרו קודי גישה לצוות זה.',
    'Choose a Scouter or Strategy user from your team':
        'יש לבחור משתמש סקאוטר או אסטרטגיה מהצוות שלך.',
    'Choose someone from your team': 'צריך לבחור מישהו מהקבוצה.',
    'Super Scouting is assigned to a Strategy member or a Leader, for one robot':
        'סופר סקאוטינג משובץ לאנשי אסטרטגיה או למנהלים, על רובוט אחד.',
    '1. Pre-Match': '1. לפני המשחק',
    '2. AUTO': '2. AUTO',
    '3. Teleop + Endgame': '3. Teleop + Endgame',
    'Right Trench': 'Trench ימין',
    'Left Trench': 'Trench שמאל',
    'Right Bump': 'Bump ימין',
    'Left Bump': 'Bump שמאל',
    'Outpost': 'Outpost',
    'Depot': 'Depot',
    'Delivery': 'העברה',
    'Collected balls only': 'רק איסוף Fuel',
    'Nothing': 'כלום',
    'Inactive': 'לא פעיל',
    'Active': 'פעיל',
    'Endgame': 'Endgame',
    'Transition, Inactive, Active, Inactive, Active, Endgame':
        'טראנזישן, לא פעיל, פעיל, לא פעיל, פעיל, Endgame',
    'Transition, Active, Inactive, Active, Inactive, Endgame':
        'טראנזישן, פעיל, לא פעיל, פעיל, לא פעיל, Endgame',
    'Field image could not be loaded.': 'לא ניתן לטעון את תמונת המגרש.',
    'Tap the area where the robot started the match.':
        'יש ללחוץ על האזור שבו הרובוט התחיל את המשחק.',
    'Tap the robot starting position on the field image.':
        'יש לבחור את עמדת ההתחלה של הרובוט בתמונת המגרש.',
    'Did the robot alliance win AUTO?': 'האם הברית של הרובוט ניצחה ב-AUTO?',
    'Did the robot move during AUTO?': 'האם הרובוט זז ב-AUTO?',
    'Number of cycles': 'מספר סייקלים',
    'Number of balls shot by the robot': 'מספר ה-Fuel שהרובוט ירה',
    'Did the robot collect balls during AUTO?': 'הרובוט אסף Fuel ב-AUTO?',
    'Where did the robot collect balls from?': 'מאיפה הרובוט אסף Fuel?',
    'Select all that apply.': 'אפשר לבחור כמה אפשרויות',
    'Alliance won AUTO: the order is': 'הברית ניצחה ב-AUTO: סדר השיפטים הוא',
    'Alliance did not win AUTO: the order is':
        'הברית לא ניצחה ב-AUTO: סדר השיפטים הוא',
    'Did the robot score during this phase?': 'הרובוט ירה בשיפט הזה?',
    'How many balls were shot?': 'כמה Fuel נורו?',
    'Where were the balls collected from?': 'מאיפה נאספו ה-Fuel?',
    'Did the robot face defense?': 'האם הרובוט התמודד עם הגנה?',
    'How well did the robot handle the defense?':
        'עד כמה הרובוט התמודד טוב עם ההגנה?',
    'What did the robot do during this phase?': 'מה הרובוט עשה בשיפט?',
    'How effective was the defense?': 'עד כמה ההגנה הייתה אפקטיבית?',
    'How many balls were delivered?': 'לכמה Fuel הוא עשה דליברי?',
    'What did the robot do during the Endgame?': 'מה הרובוט עשה ב-Endgame?',
    'Shot balls': 'ירי Fuel',
    'Alliance won AUTO': 'הברית ניצחה ב-AUTO',
    'Teleop order': 'סדר השיפטים ב-Teleop',
    'AUTO: robot moved': 'AUTO: הרובוט זז',
    'AUTO: cycles': 'AUTO: סייקלים',
    'AUTO: balls shot': 'AUTO: Fuel שנורו',
    'AUTO: collected balls': 'AUTO: איסוף Fuel',
    'AUTO: collected from': 'AUTO: נאסף מ',
    'AUTO: climbed': 'AUTO: Climb',
    'AUTO: climb level': 'AUTO: רמת Climb',
    'Scored': 'הבקיע',
    'Balls shot': 'Fuel שנורו',
    'Collected from': 'נאסף מ',
    'Faced defense': 'התמודד עם הגנה',
    'Handling of defense': 'התמודדות עם הגנה',
    'Action': 'פעולה',
    'Defense effectiveness': 'אפקטיביות ההגנה',
    'Balls delivered': 'Fuel שהועברו',
    'Climbed': 'עשה Climb',
    'Choose a match, then tap the robot this person should scout in it. Unassigned matches stay hidden from that account.':
        'בחרו משחק ואז לחצו על הרובוט שהאדם הזה צריך לסקאוטל בו. משחקים שלא הוקצו נשארים מוסתרים מהחשבון.',
    'Assigned (no robot)': 'הוקצה (ללא רובוט)',
    'Tap to choose a robot': 'לחצו כדי לבחור רובוט',
    'The match schedule is not available yet.': 'לוח המשחקים עדיין לא זמין.',
    'Which robot do you scout?': 'על איזה רובוט אתם עושים סקאוט?',
    'Tap a match to start scouting the outlined robot.':
        'לחצו על משחק כדי להתחיל לסקאוטל את הרובוט המסומן.',
    'No matches have been assigned to you in this competition.':
        'לא הוקצו לכם משחקים בתחרות הזו.',
    'Does the robot shoot?': 'האם הרובוט יורה?',
    'Shooting rate (balls per second)': 'קצב ירי (BPS)',
    'Shooting accuracy': 'דיוק ירי',
    'Shooting while moving': 'ירי בתנועה',
    'Shooting details (optional)': 'פרטי ירי (אופציונלי)',
    'In a sentence: mechanism, range, anything unusual...':
        'במשפט: מנגנון, טווח, כל דבר חריג...',
    'Collection speed': 'מהירות איסוף',
    'Does the robot climb?': 'האם הרובוט עושה Climb?',
    'Times the robot emptied its container': 'כמה פעמים הרובוט רוקן את המחסנית',
    'Does the robot switch to a defensive role?': 'הרובוט עובר להגנה?',
    'How does it play defense?': 'איך הוא משחק הגנה?',
    'In a sentence or two: when it switches and how effective it is...':
        'במשפט או שניים: מתי הוא עובר ומה היעילות שלו...',
    'Does the robot face defense?': 'האם הרובוט מתמודד עם הגנה?',
    'How does it deal with defense?': 'איך הוא מתמודד עם הגנה?',
    'In a sentence or two: does it get stuck, escape, adapt...':
        'במשפט או שניים: האם הוא נתקע, מתחמק, מסתגל...',
    'How is the robot driving?': 'איך הנהיגה של הרובוט?',
    'Did the robot break?': 'האם הרובוט נשבר/התקלקל?',
    'What broke?': 'מה התקלקל?',
    'In a sentence: what failed and when...': 'במשפט: מה נכשל ומתי...',
    'Slow: about 2–5 balls per second.': 'איטי: כ-2–5 Fuel בשנייה.',
    'Moderate: about 5–8 balls per second.': 'בינוני: כ-5–8 Fuel בשנייה.',
    'Good: about 8–11 balls per second.': 'טוב: כ-8–11 Fuel בשנייה.',
    'Fast: about 11–14 balls per second.': 'מהיר: כ-11–14 Fuel בשנייה.',
    'Very fast: 14 or more balls per second.':
        'מהיר מאוד: 14 Fuel בשנייה ומעלה.',
    'Rarely scores: most shots miss (under about 20% go in).':
        'כמעט לא קולע: רוב הירי מחטיא (פחות מכ-20% נכנסים).',
    'Low accuracy: about 20–40% of the shots go in.':
        'דיוק נמוך: כ-20–40% מהירי נכנס.',
    'Mixed: about 40–60% of the shots go in.': 'מעורב: כ-40–60% מהירי נכנס.',
    'Good: about 60–80% of the shots go in.': 'טוב: כ-60–80% מהירי נכנס.',
    'Excellent: more than 80% of the shots go in.':
        'מצוין: מעל 80% מהירי נכנס.',
    'Cannot shoot while moving: it has to stop first.':
        'לא יכול לירות בתנועה: חייב לעצור קודם.',
    'Tries to shoot while moving but almost always misses.':
        'מנסה לירות בתנועה אבל כמעט תמיד מחטיא.',
    'Hits some shots while driving slowly.': 'קולע חלק מהירי בנסיעה איטית.',
    'Reliable shots while driving at a moderate speed.':
        'ירי אמין בנסיעה במהירות בינונית.',
    'Accurate even while driving at full speed.':
        'מדויק גם בנסיעה במהירות מלאה.',
    'Very slow: takes a long time to pick up even a few balls.':
        'איטי מאוד: לוקח הרבה זמן לאסוף אפילו כמה Fuel.',
    'Slow: needs several seconds and good positioning to fill up.':
        'איטי: צריך כמה שניות ומיקום טוב כדי להתמלא.',
    'Average: picks balls up steadily without losing much time.':
        'ממוצע: אוסף Fuel בקצב יציב בלי לבזבז הרבה זמן.',
    'Fast: fills up quickly while driving through the balls.':
        'מהיר: מתמלא מהר תוך כדי נסיעה דרך ה-Fuel.',
    'Very fast: picks up a full load almost instantly.':
        'מהיר מאוד: אוסף מטען מלא כמעט מיד.',
    'Struggles to drive: slow, loses control or collides often.':
        'מתקשה לנהוג: איטי, מאבד שליטה או מתנגש הרבה.',
    'Shaky: gets where it needs to but wastes time and makes mistakes.':
        'לא יציב: מגיע לאן שצריך אבל מבזבז זמן ועושה טעויות.',
    'Solid: drives its routes without major mistakes.':
        'יציב: נוהג במסלולים בלי טעויות גדולות.',
    'Good: smooth, quick and avoids contact well.':
        'טוב: חלק, מהיר ונמנע ממגע היטב.',
    'Excellent: precise, fast and confident even under pressure.':
        'מצוין: מדויק, מהיר ובטוח גם תחת לחץ.',
    'Shooting': 'ירי',
    'Shooting details': 'פרטי ירי',
    'Climbing': 'Climb',
    'Times the container was emptied': 'כמה פעמים המחסנית רוקנה',
    'Switches to a defensive role': 'עובר להגנה',
    'Defensive role details': 'פירוט של ההגנה',
    'Faces defense': 'מתמודד עם הגנה',
    'Facing defense details': 'פרטי ההתמודדות עם הגנה',
    'Driving': 'נהיגה',
    'Robot broke': 'הרובוט התקלקל',
    'Breakage details': 'פרטי התקלה',
    'Number of balls in the container': 'מספר ה-Fuel במכל',
    'How many balls the container holds, and how they are loaded...':
        'כמה Fuel המכל מחזיק ואיך הם נטענים...',
    'BPS (balls per second)': 'BPS (Fuel בשנייה)',
    'How fast the robot shoots, burst and sustained...':
        'כמה מהר הרובוט יורה, בפרץ וברצף...',
    'How accurate the robot is, and how it was measured...':
        'כמה הרובוט מדויק ואיך זה נמדד...',
    'Shooting accuracy: distance': 'דיוק ירי: מרחק',
    'From which distances it shoots, and how accurate it is from each...':
        'מאילו מרחקים הוא יורה ומה הדיוק מכל מרחק...',
    'Shooting accuracy: while moving': 'דיוק ירי: בתנועה',
    'Whether it shoots while driving, and how accurate it is...':
        'האם הוא יורה תוך כדי נסיעה ומה הדיוק...',
    'Climbing (which stages)': 'Climb (אילו שלבים)',
    'Which levels it can climb (L1, L2, L3) and how reliably...':
        'לאילו רמות הוא עושה Climb (L1, L2, L3) ובאיזו אמינות...',
    'Crossing the bump / trench': 'חציית ה-Bump / ה-Trench',
    'Which of them it can cross, how fast, and any risk...':
        'איזה מהם הוא יכול לחצות, באיזו מהירות ואם יש סיכון...',
    'AUTO type': 'סוג AUTO',
    'Describe the AUTO routines, paths and reliability...':
        'תארו את שגרות ה-AUTO, המסלולים והאמינות...',
    'Scouting data': 'נתוני סקאוטינג',
    'Official data': 'נתונים רשמיים',
    'Home': 'בית',
    'TBA data refreshed.': 'נתוני TBA רועננו.',
    'Could not reach The Blue Alliance. Showing the saved data.':
        'לא ניתן להתחבר ל-The Blue Alliance. מוצגים הנתונים השמורים.',
    'Leave this form?': 'לעזוב את הטופס?',
    'The answers you entered for this match will be lost.':
        'התשובות שהזנתם למשחק הזה יאבדו.',
    'Leave': 'עזיבה',
    'The form you are filling in will be lost.': 'הנתונים של הטופס ייזרקו לפח',
    'The answers you entered for this team will be lost.':
        'התשובות שהזנתם לקבוצה הזו יאבדו.',
    'Could not load your assigned matches.':
        'לא הצלחנו לטעון את המשחקים ששובצו לך.',
    'Try again': 'נסו שוב',
    'Go back to the start?': 'לחזור להתחלה?',
    'A form you have not submitted yet will be lost.':
        'טופס שעוד לא נשלח יאבד.',
    'Go back': 'חזרה',
    'No competitions found for this season.': 'לא נמצאו תחרויות לעונה הזו.',
    'Choose another season to see its data.':
        'בחרו עונה אחרת כדי לראות את הנתונים שלה.',
    'Loading...': 'טוען...',
    'Drive type': 'סוג הנעה',
    'Tank': 'טנק',
    'Swerve': 'סוורב',
    'Which swerve type?': 'איזה סוג סוורב?',
    'Module or brand, for example MK4i, MAXSwerve...':
        'מודול או יצרן, למשל MK4i, MAXSwerve...',
    'Drive motors': 'מנועי הנעה',
    'Kraken': 'קראקן',
    'NEO': 'NEO',
    'Falcon': 'פלקון',
    'Intake locations': 'מיקומי איסוף',
    'Floor': 'רצפה',
    'Shooter type': 'סוג מערכת ירי',
    'Single': 'יחיד',
    'Double': 'כפול',
    'Wide': 'רחב',
    'Turret': 'צריח',
    'Conveyance / transport mechanism': 'מנגנון העברה / הובלה',
    'Spindle': 'ספינדל',
    'Rollers': 'רולרים',
    'Belts': 'רצועות',
    'Conveyance details': 'פרטי מנגנון ההעברה',
    'Other mechanisms, how it is built...': 'מנגנונים נוספים, איך הוא בנוי...',
    'Can cross the bump': 'יכול לעבור על ה-Bump',
    'Can pass under the trench': 'יכול לעבור מתחת לTrench',
    // V1.2.3
    'Create account': 'יצירת חשבון',
    'Match scouting, strategy and analytics in one place':
        'סקאוטינג משחקים, אסטרטגיה וניתוח נתונים במקום אחד',
    'Enter team manually': 'הזנת קבוצה ידנית',
    'or': 'או',
    'Switch to light mode': 'מצב בהיר',
    'Switch to dark mode': 'מצב כהה',
    'Confirm it is you to turn on quick sign-in':
        'אשרו שזה אתם כדי להפעיל התחברות מהירה',
    'Sign in to Elysium Scouting': 'התחברות ל־Elysium Scouting',
    'Scout': 'סקאוטינג',
    'My forms': 'הטפסים שלי',
    'Account': 'חשבון',
    'Account and settings': 'חשבון והגדרות',
    'Profile and sign-in': 'פרופיל והתחברות',
    'Name, password, fingerprint, Google': 'שם, סיסמה, טביעת אצבע, Google',
    'My submitted forms': 'הטפסים ששלחתי',
    'Members, assignments and access codes': 'חברי צוות, שיבוצים וקודי גישה',
    'Refresh competition data': 'רענון נתוני התחרות',
    'Load the latest events, teams and matches':
        'טעינת התחרויות, הקבוצות והמשחקים העדכניים',
    'Log out?': 'לצאת מהחשבון?',
    'You can sign in again any time.': 'אפשר להתחבר שוב בכל רגע',
    'Some of your forms are not uploaded yet. Connect to the internet and wait until they upload before logging out.':
        'חלק מהטפסים שלך עוד לא הועלו. התחברו לאינטרנט וחכו שיועלו לפני היציאה מהחשבון.',
    'Choose your event': 'בחירת תחרות',
    'Choose event': 'בחירת תחרות',
    'Tap to choose the competition': 'הקישו כדי לבחור תחרות',
    'Choose the competition you are working on.': 'באיזו תחרות אתם?',
    'Choose the competition you are scouting.':
        'באיזו תחרות אתם עושים סקאוטינג?',
    'Every tab uses this competition. You can change it any time.':
        'כל הלשוניות משתמשות בתחרות הזו. אפשר להחליף אותה בכל רגע.',
    'teams': 'קבוצות',
    'Made in the app': 'נוצרה באפליקציה',
    'You have matches in another event:': 'יש לך משחקים בתחרות אחרת:',
    'Switch to': 'מעבר אל',
    'Competition data refreshed.': 'נתוני התחרות רועננו.',
    'No connection. Showing the data saved on this device.':
        'אין חיבור. מוצגים הנתונים השמורים במכשיר.',
    'Match': 'משחק',
    'Super': 'סופר',
    'Pre-match': 'לפני המשחק',
    'Phase': 'שיפט',
    'Moved': 'זז',
    'Hub active for both alliances': 'ה-Hub פעיל לשתי הבריתות',
    'Hub active for this alliance': 'ה-Hub פעיל',
    'Hub inactive for this alliance': 'ה-Hub לא פעיל',
    'e.g., 14': 'לדוגמה 14',
    'e.g. 12': 'לדוגמה 12',
    'e.g. 2027isr_practice': 'לדוגמה 2027isr_practice',
    'Continue': 'המשך',
    'Saved on this device. It will upload automatically when internet returns.':
        'נשמר במכשיר ויועלה אוטומטית כשהאינטרנט יחזור.',
    'Saved on this device. It will upload when internet returns.':
        'נשמר בטלפון ויעלה כשיהיה אינטרנט',
    'Pit scouting saved locally and synced when available':
        'הפיט סקאוטינג נשמר במכשיר ויסונכרן כשיהיה חיבור',
    'All done!': 'הכול הושלם!',
    'done': 'הושלמו',
    'Tap a match to scout the outlined robot.':
        'הקישו על משחק כדי לעשות סקאוטינג לרובוט המסומן.',
    'No matches assigned to you here': 'אין לך משחקים משובצים כאן',
    'A Leader assigns matches in Leader tools. Meanwhile you can scout any match yourself.':
        'מנהל משבץ משחקים בכלי המנהל. בינתיים אפשר לעשות סקאוטינג לכל משחק בעצמך.',
    'Every assigned match has been submitted. Great work!':
        'כל המשחקים המשובצים נשלחו. עבודה מצוינת!',
    'Your robot': 'הרובוט שלכם',
    'Your robot (Super Scouting)': 'הרובוט שלך (סופר סקאוטינג)',
    'No connection. Showing the events saved on this device.':
        'אין חיבור. מוצגות התחרויות השמורות במכשיר.',
    'Could not load the competitions. Check your connection.':
        'לא הצלחנו לטעון את התחרויות. בדקו את החיבור.',
    'No connection. Showing the schedule saved on this device.':
        'אין חיבור. מוצג לוח המשחקים השמור במכשיר.',
    'Could not load the schedule. Check your connection and pull down to try again.':
        'לא הצלחנו לטעון את לוח המשחקים. בדקו את החיבור ומשכו למטה כדי לנסות שוב.',
    'No competitions found': 'לא נמצאו תחרויות',
    'No qualification matches yet': 'עדיין אין משחקי Qualification',
    'The schedule is not out yet': 'לוח המשחקים עוד לא פורסם',
    'Generate the quals with the button above.':
        'צרו את משחקי ה-Qualification בעזרת הכפתור למעלה.',
    'A Leader can generate them.': 'מנהל יכול ליצור אותם.',
    'It appears here as soon as the event publishes it. Pull down to check again.':
        'הוא יופיע כאן ברגע שהתחרות תפרסם אותו. משכו למטה כדי לבדוק שוב.',
    'Nothing submitted yet': 'עדיין לא נשלח כלום',
    'Forms you submit appear here. You can open them or delete your own.':
        'טפסים שתשלחו יופיעו כאן. אפשר לפתוח אותם או למחוק את שלכם.',
    'Everything is uploaded.': 'הכול הועלה.',
    'Waiting to upload': 'ממתין להעלאה',
    'waiting to upload (they upload automatically).':
        'ממתינים להעלאה (יועלו אוטומטית).',
    'form': 'טופס',
    'forms': 'טפסים',
    'Delete this form': 'מחיקת הטופס',
    'This also removes it from the server.': 'הוא יימחק גם מהשרת.',
    'Offline': 'לא מקוון',
    'Problem': 'בעיה',
    'Live': 'מחובר',
    'No forms for this event yet': 'עדיין אין טפסים לתחרות הזו',
    'Not enough peer forms': 'אין מספיק טפסים להשוואה',
    'High form accuracy': 'דיוק טפסים גבוה',
    'Low form accuracy': 'דיוק טפסים נמוך',
    'Moderate form accuracy': 'דיוק טפסים בינוני',
    'Tap to inspect. Lead privilege: delete any form.':
        'לחצו לצפייה. הרשאת מנהל: מחיקת טופס',
    'This deletes the competition, its qualification matches and every match assignment for it. Submitted forms are kept on the server: creating a competition with the same ID shows them again.':
        'פעולה זו מוחקת את התחרות, את משחקי ה-Qualification שלה ואת כל השיבוצים למשחקים בה. טפסים שנשלחו נשמרים בשרת: יצירת תחרות עם אותו מזהה תציג אותם שוב.',
    'Team access codes updated': 'קודי הגישה של הקבוצה עודכנו',
    'Saving...': 'שומר...',
    'Year': 'שנה',
    'Scouting': 'סקאוטינג',
    'Official': 'רשמי',
    'Avg AUTO scored': 'ממוצע ניקוד ב-AUTO',
    'Avg teleop scored': 'ממוצע ניקוד ב-Teleop',
    'Scouting + super scouting combined': 'סקאוטינג וסופר סקאוטינג יחד',
    'Overall Team Standing': 'דירוג קבוצות כללי',
    'Weighted index of AUTO, teleop, driver, defense and super-scouting data':
        'מדד משוקלל של AUTO, Teleop, נהג, הגנה ונתוני סופר סקאוטינג',
    'AUTO Shot Est.': 'הערכת ירי ב-AUTO',
    'AUTO Fuel Est.': 'הערכת Fuel ב-AUTO',
    'Tele Shot Est.': 'הערכת ירי ב-Teleop',
    'Tele Fuel Est.': 'הערכת Fuel ב-Teleop',
    'Zone Control (seconds) & Defense / Driver Ratings':
        'שליטה באזורים (שניות) ודירוגי הגנה / נהג',
    'Super Scouting Intelligence (tap a team for the full report)':
        'מודיעין סופר סקאוטינג (הקישו על קבוצה לדוח המלא)',
    'Rank': 'מקום',
    'Record (W-L-T)': 'מאזן (נ-ה-ת)',
    'Played': 'משחקים',
    'Unknown': 'לא ידוע',
    'What they do well': 'במה הם טובים',
    'Difficulties': 'קשיים',
    'Robot showed up': 'הרובוט הגיע',
    'AUTO fuels shot': 'Fuel שנורו ב-AUTO',
    'AUTO cycles': 'סייקלים ב-AUTO',
    'AUTO fuels delivered': 'Fuel שהועברו ב-AUTO',
    'AUTO intake speed': 'מהירות איסוף ב-AUTO',
    'AUTO performance': 'ביצועים ב-AUTO',
    'Shoots while moving': 'יורה תוך כדי תנועה',
    'Teleop fuels shot': 'Fuel שנורו ב-Teleop',
    'Teleop cycles': 'סייקלים ב-Teleop',
    'Teleop fuels delivered': 'Fuel שהועברו ב-Teleop',
    'Teleop intake speed': 'מהירות איסוף ב-Teleop',
    'Teleop accuracy': 'דיוק ב-Teleop',
    'Teleop performance': 'ביצועים ב-Teleop',
    'Defense rating': 'דירוג הגנה',
    'Dealt with defense': 'התמודד עם הגנה',
    'Defense resilience': 'עמידות מול הגנה',
    'Climb time': 'זמן Climb',
    'AUTO scored': 'ניקוד ב-AUTO',
    'Teleop scored': 'ניקוד ב-Teleop',
    'Fuels passed to alliance zone (AUTO)': 'Fuel שהועברו לאזור הברית (AUTO)',
    'Fuels passed to alliance zone (teleop)':
        'Fuel שהועברו לאזור הברית (Teleop)',
    'Alliance zone (s)': 'אזור הברית (שנ׳)',
    'Neutral zone (s)': 'אזור ניטרלי (שנ׳)',
    'Opponent zone (s)': 'אזור היריב (שנ׳)',
    'AUTO exit path': 'מסלול יציאה ב-AUTO',
    'Bump speed': 'מהירות מעבר על ה-Bump',
    'Climb capability': 'יכולת Climb',
    'Shoots': 'יורה',
    'Does not shoot': 'לא יורה',
    'Broke': 'התקלקל',
    'Did not break': 'לא נשבר',
    'Stays on offense': 'נשאר בירי',
    'Does not face defense': 'לא מתמודד עם הגנה',
    'Left trench, left bump, hub, right bump, right trench, or none':
        'Trench שמאל, Bump שמאל, Hub, Bump ימין, Trench ימין, או אף אחד',
    'Can the robot shoot while driving? Describe accuracy and limits.':
        'האם הרובוט יכול לירות תוך כדי נסיעה? תארו דיוק ומגבלות.',
    'Expected climb level, reliability, and time required.':
        'רמת ה-Climb הצפויה, האמינות והזמן הנדרש.',
    'Name cannot be empty.': 'השם לא יכול להיות ריק.',
    'The profile update returned no user.': 'עדכון הפרופיל לא החזיר משתמש.',
    'The account was not deleted.': 'החשבון לא נמחק.',
    'Log in first.': 'יש להתחבר קודם.',
    'Enter your current password before deleting.':
        'הזינו את הסיסמה הנוכחית לפני המחיקה.',
    'Account password unavailable.': 'סיסמת החשבון לא זמינה.',
    'Only a Leader can change team access codes.':
        'רק מנהל יכול לשנות את קודי הגישה של הקבוצה.',
    'Access denied: you can only delete forms you submitted.':
        'אין הרשאה: אפשר למחוק רק טפסים ששלחת.',
    'Access denied: you can only delete your own reports.':
        'אין הרשאה: אפשר למחוק רק דוחות שלך.',
    'The server did not answer in time.': 'השרת לא ענה בזמן.',
    'No connection to the server.': 'אין חיבור לשרת.',
    'The server did not allow deleting a form (it belongs to another account or team).':
        'השרת לא אפשר למחוק את הטופס (הוא שייך לחשבון או לקבוצה אחרים).',
    // V1.4.1
    'Practice': 'Practice',
    'Practice match number': 'מספר משחק Practice',
    'Match number': 'מספר משחק',
    'The number next to a robot: how many people already scout it in that match (match scouts + Super Scouts).':
        'המספר ליד רובוט: כמה אנשים כבר עושים עליו סקאוטינג במשחק הזה (סקאוטרים + סופר סקאוטינג).',
    'Auto-assign': 'שיבוץ אוטומטי',
    'In every match, everyone who is here (and not on a break) is assigned, spread evenly over the robots: first 1 match scout and 1 Super Scout on every robot, then a 2nd and 3rd match scout, then a 2nd Super Scout, then more match scouts. Robots your team scouted least come first. People already assigned by any team count. Existing assignments are kept.':
        'בכל משחק, כל מי שנמצא כאן (ולא בהפסקה) משובץ, באופן שווה בין הרובוטים: קודם סקאוטר 1 ו-1 בסופר סקאוטינג על כל רובוט, אחר כך סקאוטר שני ושלישי, אחר כך שני בסופר סקאוטינג, ואז עוד סקאוטרים. רובוטים שהקבוצה עשתה עליהם הכי פחות סקאוטינג מקבלים עדיפות. אנשים שכבר שובצו, מכל קבוצה, נספרים. שיבוצים קיימים נשארים.',
    'Start over in these matches': 'להתחיל מחדש במשחקים האלה',
    "On: your team's current assignments in these matches are replaced by the new plan. Off: they are kept, and only people who are free are added.":
        'פועל: השיבוצים הנוכחיים של הקבוצה במשחקים האלה מוחלפים בתוכנית החדשה. כבוי: הם נשארים, ורק מי שפנוי מתווסף.',
    "Your team's current assignments in these matches are removed and the new plan is saved instead.":
        'השיבוצים הנוכחיים של הקבוצה במשחקים האלה יימחקו, והתוכנית החדשה תישמר במקומם.',
    'Qualifications': 'Qualification',
    'Playoffs': 'Playoffs',
    'Breaks': 'הפסקות',
    'No breaks': 'אין הפסקות',
    'Shifts with breaks': 'משמרות עם הפסקות',
    'Everyone works a few matches in a row, then has a break. The breaks are spread, so every match keeps about the same number of people.':
        'כל אחד עובד כמה משחקים ברצף ואז יש הפסקה. ההפסקות מפוזרות, כך שבכל משחק יש בערך אותו מספר אנשים.',
    'Matches in a row': 'משחקים ברצף',
    'Break (matches)': 'הפסקה (משחקים)',
    'Shifts': 'משמרות',
    'Break': 'הפסקה',
    'Super Scouting goes to Strategy members and Leaders. They can also be match scouts.':
        'סופר סקאוטינג משובץ לאנשי אסטרטגיה ולמנהלים. הם יכולים גם לעשות סקאוטינג רגיל.',
    'Clear future assignments': 'ניקוי שיבוצים עתידיים',
    'Everyone': 'כולם',
    'Only matches that have not started yet. This cannot be undone.':
        'רק משחקים שעוד לא התחילו. אי אפשר לבטל את זה.',
    'Clearing...': 'מנקה...',
    'Could not clear. Check the connection and try again.':
        'הניקוי לא הצליח. כדאי לבדוק את החיבור ולנסות שוב.',
    'The number next to each person: their assignments in matches that have not started yet.':
        'המספר ליד כל שם: כמה שיבוצים יש לו או לה במשחקים שעוד לא התחילו.',
    'On every robot, at least (match scouts + Super Scouts):':
        'על כל רובוט, לפחות (סקאוטרים + סופר סקאוטינג):',
    'From': 'ממשחק',
    'To': 'עד משחק',
    'Assign everyone in every match': 'לשבץ את כולם בכל משחק',
    'Off: only what is missing is filled, and the others rest.':
        'כבוי: משובץ רק מה שחסר, והשאר נחים.',
    'Who is here?': 'מי נמצא כאן?',
    'Could not load the assignments. Check the connection and try again.':
        'לא הצלחנו לטעון את השיבוצים. כדאי לבדוק את החיבור ולנסות שוב.',
    'Preview': 'תצוגה מקדימה',
    'Assign': 'לשבץ',
    'The number next to each person is how many matches they will have at this event.':
        'המספר ליד כל שם: כמה משחקים יהיו לאותו אדם בתחרות.',
    'Every robot reaches the goal.': 'כל הרובוטים מגיעים ליעד.',
    // V1.4
    'Assigned': 'משובצים',
    'By match': 'לפי משחק',
    'By team': 'לפי קבוצה',
    'This team has no matches in the schedule yet. Type the match number instead.':
        'לקבוצה הזו עוד אין משחקים בלוח. אפשר להקליד את מספר המשחק.',
    'Defense notes': 'הערות על הגנה',
    'Driving notes': 'הערות על נהיגה',
    'Anything else about defense, in your own words...':
        'עוד משהו על ההגנה, במילים שלך...',
    'Anything else about the driving, in your own words...':
        'עוד משהו על הנהיגה, במילים שלך...',
    'Left blank': 'לא מולא',
    'Editing: changes are saved for everyone': 'עריכה: השינויים נשמרים לכולם',
    'Edit': 'עריכה',
    'Edit form': 'עריכת טופס',
    'Match form': 'טופס משחק',
    'Super Scouting report': 'דוח סופר סקאוטינג',
    'Pit Scouting form': 'טופס פיט סקאוטינג',
    'The form was saved.': 'הטופס נשמר.',
    'Leave without saving?': 'לצאת בלי לשמור?',
    'Your changes to this form will be lost.': 'השינויים בטופס הזה יימחקו.',
    'Open form': 'פתיחת הטופס',
    'You can only edit forms of your own team.':
        'אפשר לערוך רק טפסים של הקבוצה שלך.',
    'Only a Leader can edit forms.': 'רק Leader יכול לערוך טפסים.',
    'The form was not found. It may have been deleted.':
        'הטופס לא נמצא. ייתכן שהוא נמחק.',
    'Could not save. Check the connection and try again.':
        'השמירה נכשלה. כדאי לבדוק את החיבור ולנסות שוב.',
    'Log in again.': 'צריך להתחבר מחדש.',
    'Teleop': 'Teleop',
    // V1.3.1
    'Live times from Nexus (frc.nexus)': 'זמנים עדכניים מ-Nexus (frc.nexus)',
    'Live times from Nexus (ftc.nexus)': 'זמנים עדכניים מ-Nexus (ftc.nexus)',
    'On deck': 'בהמתנה ליד המגרש',
    'On field': 'על המגרש',
    'Queuing soon': 'בקרוב בתור',
    'Now queuing': 'בתור עכשיו',
    'Starts in about': 'המשחק מתחיל בעוד בערך',
    'Should start now': 'המשחק אמור להתחיל עכשיו',
    'Nothing to fill in for this shift.': 'אין מה למלא בשיפט הזה.',
    'App version': 'גרסת האפליקציה',
    'Up to date': 'הגרסה עדכנית',
    'A new version is available': 'יש גרסה חדשה',
    'Updating...': 'העדכון מתבצע...',
    'Downloading': 'הורדה',
    'Could not check for updates.': 'לא הצלחנו לבדוק אם יש עדכון.',
    'Checking for updates...': 'בדיקת עדכונים...',
    'Check again': 'בדיקה חוזרת',
    'Install now': 'התקנה עכשיו',
    'Downloading. You can go on using the app.':
        'ההורדה התחילה. אפשר להמשיך להשתמש באפליקציה.',
    'Version {version} is downloaded': 'גרסה {version} ירדה ומוכנה להתקנה',
    'Version {version} was not installed, so this is still the older one.':
        'גרסה {version} לא הותקנה, ולכן זו עדיין הגרסה הקודמת.',
    'The old app from before version 3.1 is still on this phone, with its own icon. Open it, check that all its forms were sent, and then remove it.':
        'האפליקציה הישנה, מלפני גרסה 3.1, עדיין בטלפון ויש לה סמל משלה. צריך לפתוח אותה, לבדוק שכל הטפסים שלה נשלחו, ואז להסיר אותה.',
    'Windows does not let the app change its folder. Move the app to another folder, for example Documents, and try again.':
        'Windows לא מאפשרת לאפליקציה לשנות את התיקייה שלה. אפשר להעביר אותה לתיקייה אחרת, למשל מסמכים, ולנסות שוב.',
    'Update now': 'עדכון עכשיו',
    'You have': 'אצלך',
    'This version has no download for this device.':
        'לגרסה הזו אין קובץ להורדה למכשיר הזה.',
    'Updating is not supported here.': 'אי אפשר לעדכן כאן.',
    'Allow this app to install updates (Android settings), then try again.':
        'צריך לאשר לאפליקציה להתקין עדכונים (בהגדרות אנדרואיד) ולנסות שוב.',
    'The update could not be installed.': 'לא הצלחנו להתקין את העדכון.',
    'The update could not be downloaded.': 'לא הצלחנו להוריד את העדכון.',
    'The update file is not a Windows app.':
        'קובץ העדכון אינו אפליקציית Windows.',
    'Form Customization': 'התאמת טפסים',
    'Remove questions your team does not need. Removed questions stay in the list below and can be added back. Changes apply to every member of the team.':
        'אפשר להסיר שאלות שהקבוצה לא צריכה. שאלות שהוסרו נשארות ברשימה למטה ואפשר להחזיר אותן. השינויים חלים על כל חברי הקבוצה.',
    'On the form': 'בטופס',
    'Removed questions': 'שאלות שהוסרו',
    'All questions were removed.': 'כל השאלות הוסרו.',
    'Nothing was removed.': 'לא הוסר כלום.',
    'Remove': 'הסרה',
    'Add back': 'החזרה',
    'Undo changes': 'ביטול השינויים',
    'Save for the team': 'שמירה לכל הקבוצה',
    'Forms saved for the whole team.': 'הטפסים נשמרו לכל הקבוצה.',
    'Could not save. Try again.': 'השמירה נכשלה. אפשר לנסות שוב.',
    'Active shifts': 'שיפטים פעילים',
    'Inactive shifts': 'שיפטים לא פעילים',
    // V1.3.0
    'Collected balls': 'איסוף Fuel',
    'Every question is optional. Skip what you did not see.':
        'כל השאלות לא חובה. דלגו על מה שלא ראיתם.',
    'Does the robot have a turret or a static shooter?':
        'לרובוט יש צריח או שוטר סטטי?',
    'Static shooter': 'שוטר סטטי',
    'Shooter': 'שוטר',
    'Collection technique': 'טכניקת איסוף',
    'How does it collect? For example: drives through the balls, from the outpost...':
        'איך הוא אוסף? למשל: נוסע דרך ה-Fuel, מה-Outpost...',
    'Not rated': 'לא דורג',
    'Move the slider to rate, or skip it.':
        'הזיזו את הסליידר כדי לדרג, או דלגו.',
    'The match started: start the timer': 'המשחק התחיל: הפעילו את הטיימר',
    'Match over': 'המשחק נגמר',
    'Teleop next': 'תכף Teleop',
    'Teleop starts now': 'Teleop מתחיל עכשיו',
    'Stop the timer': 'עצירת הטיימר',
    'Your match is starting': 'המשחק שלכם מתחיל',
    'Your match starts in {n} minutes': 'המשחק שלכם מתחיל בעוד {n} דקות',
    'Your match starts in 1 minute': 'המשחק שלכם מתחיל בעוד דקה',
    'Your match starts in 2 minutes': 'המשחק שלכם מתחיל בעוד שתי דקות',
    'You have {n} new matches to scout': 'שובצו לכם {n} משחקים חדשים',
    'You have 1 new match to scout': 'שובץ לכם משחק חדש',
    'You have 2 new matches to scout': 'שובצו לכם שני משחקים חדשים',
    'Your assignments changed': 'השיבוצים שלכם השתנו',
    'Version {version} is available': 'גרסה {version} זמינה',
    'Notifications': 'התראות',
    'Upcoming matches': 'משחקים קרובים',
    'New assignments': 'שיבוצים חדשים',
    'New versions': 'גרסאות חדשות',
    'Notifications are off for this app on this phone.':
        'ההתראות של האפליקציה כבויות בטלפון הזה.',
    'Turn on': 'הפעלה',
    'at': 'בשעה',
    'Later': 'אחר כך',
    'Start scouting': 'להתחיל סקאוטינג',
    'Our team': 'הקבוצה שלנו',
    'All teams': 'כל הקבוצות',
    'Download data': 'הורדת נתונים',
    'Could not load the forms of all teams.':
        'לא ניתן לטעון את הטפסים של כל הקבוצות.',
    'Could not load the forms of all teams. Check your internet connection.':
        'לא ניתן לטעון את הטפסים של כל הקבוצות. בדקו את החיבור לאינטרנט.',
    'Weighted index of AUTO, teleop, driver and defense from the match forms':
        'מדד משוקלל של AUTO, Teleop, נהיגה והגנה מטופסי המשחקים',
    'Super Scouting reports': 'דוחות סופר סקאוטינג',
    'Read each report. They are not part of the data analysis.':
        'אפשר לקרוא כל דוח. הדוחות לא נכללים בניתוח הנתונים.',
    'report': 'דוח',
    'reports': 'דוחות',
    'Tap a report to read it.': 'לחצו על דוח כדי לקרוא אותו.',
    'No match': 'ללא משחק',
    'Only forms written by your team. Choose the fields to include.':
        'רק טפסים שהקבוצה שלכם מילאה. בחרו אילו שדות לכלול.',
    'No forms of this type for this competition yet.':
        'אין עדיין טפסים מהסוג הזה בתחרות.',
    'fields': 'שדות',
    'Clear all': 'ניקוי הכול',
    'Download CSV': 'הורדת CSV',
    'Saved': 'נשמר',
    'Could not save the file.': 'לא ניתן לשמור את הקובץ.',
    // V1.2.4
    'What kind exactly?': 'איזה סוג בדיוק?',
    'For example: double turret, double shooter...':
        'למשל: צריח כפול, שוטר כפול...',
    'Version': 'גרסה',
    'Elysium Scouting': 'הסקאוטינג של אליסיום',
    'Made by team 1937 for FRC teams in Israel.':
        'נוצר על ידי אליסיום 1937 💙🐇',
    'Made by team 1937 for FRC and FTC teams in Israel.':
        'נוצר על ידי אליסיום 1937 עבור קבוצות FRC ו-FTC בישראל 💙🐇',
    'FRC or FTC?': 'FRC או FTC?',
    "Your account stays in the program you choose. You can't change it later.":
        'החשבון נשאר בתוכנית שבוחרים. אי אפשר לשנות את זה אחר כך.',
    'Israeli FTC teams — 2026/27 season':
        'קבוצות FTC בישראל שרשומות לעונת 2026/27',
    'Could not load the Israeli FTC team list. You can enter your team number instead.':
        'לא הצלחנו לטעון את רשימת קבוצות ה-FTC בישראל. אפשר להקליד את מספר הקבוצה במקום.',
    "Runs the team's scouting and gives out the access codes.":
        'ניהול הסקאוטינג של הקבוצה וחלוקת קודי הגישה.',
    'Coming soon': 'בקרוב',
    'FTC scouting is on its way.': 'הסקאוטינג ל-FTC בדרך.',
    'Your account': 'החשבון שלך',
    'team': 'קבוצה',
    "When the forms are ready, Leaders will run the team's scouting from here.":
        'כשהטפסים יהיו מוכנים, ניהול הסקאוטינג של הקבוצה יהיה מכאן.',
    'When the forms are ready, they will be filled in here.':
        'כשהטפסים יהיו מוכנים, ממלאים אותם כאן.',
    'Upcoming forms': 'טפסים שבדרך',
    'Pit scouting': 'פיט סקאוטינג',
    'Change name or password': 'שינוי שם או סיסמה',
    'Also: Google sign-in, delete account':
        'וגם: התחברות עם Google ומחיקת החשבון',
    'e.g. 13452': 'לדוגמה, 13452',
    'e.g. BTJ': 'לדוגמה, BTJ',
    'Team logo': 'הלוגו של הקבוצה',
    'Shown for your team in the FTC app': 'מוצג ליד הקבוצה באפליקציית FTC',
    // V2.1: FTC like FRC
    'Teams not published yet': 'הקבוצות עוד לא פורסמו',
    'Teams not listed': 'הקבוצות לא מפורסמות',
    'Access codes of team': 'קודי הגישה של קבוצה',
    'No events are available for this season yet.':
        'עוד אין אירועים בעונה הזאת.',
    "The data from your team's forms will show here.":
        'הנתונים מהטפסים של הקבוצה יופיעו כאן.',
    "Your team's submitted forms will show here.":
        'הטפסים שהקבוצה שלחה יופיעו כאן.',
    'Scouter ratings are worked out from the forms, so they will show here once the forms are ready.':
        'הדירוג של הסקאוטרים מחושב מהטפסים, ולכן יופיע כאן כשהטפסים יהיו מוכנים.',
    'The forms you send will show here.': 'הטפסים שלך יופיעו כאן אחרי השליחה.',
    'Until then, the event, its schedule and the assignments already work. Members and access codes are in Leader tools (account menu).':
        'עד אז, האירוע, לוח המשחקים והשיבוצים כבר עובדים. חברי הקבוצה וקודי הגישה נמצאים בכלי מנהל (בתפריט החשבון).',
    'Until then, the event and its schedule already work.':
        'עד אז, האירוע ולוח המשחקים כבר עובדים.',
    'Super Scouting is assigned to a Leader, for one robot':
        'סופר סקאוטינג משובץ ל-Leader, על רובוט אחד.',
    'The Scouter and Leader codes must be different':
        'קוד הסקאוטר וקוד המנהל צריכים להיות שונים.',
    'The Scouter, Strategy and Leader codes must all be different':
        'קודי הסקאוטר, האסטרטגיה והמנהל צריכים להיות שונים זה מזה.',
    'Ranking Points': 'נקודות דירוג',
    'High Score': 'הניקוד הגבוה',
    'Ranking Score': 'RP ממוצע',
    'Choose an image': 'בחירת תמונה',
    'It is cut to a square': 'התמונה נחתכת לריבוע',
    'Remove logo': 'הסרת הלוגו',
    'Team logo removed': 'הלוגו הוסר',
    'Team logo saved': 'הלוגו נשמר',
    'That file is not an image.': 'הקובץ הזה הוא לא תמונה.',
    'Only a Leader can change the team logo':
        'רק מנהל יכול לשנות את הלוגו של הקבוצה',
    'The logo image is not valid': 'תמונת הלוגו לא תקינה',
    'Log in': 'התחברות',
    'Use the name and password you signed up with.':
        'השתמשו באותו שם וסיסמה שנרשמתם איתם',
    'You fill in a form for each match you watch.':
        'ממלאים טופס על כל משחק שצופים',
    'Super scouting, team data and alliance picks.':
        'סופר סקאוטינג, נתוני תחרות ובחירת בריתות',
    'Runs the scouting: assignments, codes and rankings.':
        'מנהלי סקאוטינג: שיבוצים, קודי קבוצה ודירוגים',
    'Every role needs the access code your team lead gives you.':
        'את קוד הגישה מקבלים מראש צוות הסקאוטינג או מהצוות המוביל בקבוצה',
    'All your assigned matches are submitted.': 'סיימת את כל המשחקים שלך',
    'No scouting data yet': 'עוד אין נתונים',
    'Charts and tables appear here after the first match forms are submitted.':
        'הגרפים יופיעו פה אחרי הטפסים הראשונים.',
    // V1.4.7
    'While the Hub was active': 'כשה-Hub היה פעיל',
    'While the Hub was inactive': 'כשה-Hub לא היה פעיל',
    'The Transition and the shifts when this alliance could score.':
        'הטראנזישן והשיפטים שבהם הברית הזו יכלה לצבור נקודות.',
    'The shifts when only the other alliance could score.':
        'השיפטים שבהם רק הברית השנייה יכלה לצבור נקודות.',
    'Did the robot score while the Hub was active?':
        'הרובוט ירה כשה-Hub היה פעיל?',
    'How many balls were shot in Teleop?': 'כמה Fuel נורו ב-Teleop?',
    'What did the robot do while the Hub was inactive?':
        'מה הרובוט עשה כשה-Hub לא היה פעיל?',
    'How many balls were delivered in Teleop?': 'כמה Fuel הועברו ב-Teleop?',
    'Nothing to fill in here.': 'אין כאן מה למלא.',
    'How well was the robot driven?': 'כמה טוב הרובוט נוהג?',
    '1 = poor, 5 = excellent.': '1 = חלש, 5 = מצוין.',
    'Poor: hard to control, often stuck, hits robots and field elements.':
        'חלש: קשה לשליטה, נתקע הרבה, נתקל ברובוטים ובאלמנטים במגרש.',
    'Below average: slow and hesitant, many wasted movements.':
        'מתחת לממוצע: איטי ומהסס, הרבה תנועות מיותרות.',
    'Average: gets the job done, some hesitation and missed lines.':
        'ממוצע: עושה את העבודה, עם קצת היסוס ומסלולים לא מדויקים.',
    'Good: smooth and confident, quick lines, avoids traffic and defense.':
        'טוב: חלק ובטוח, מסלולים מהירים, מתחמק מעומס ומהגנה.',
    'Excellent: precise and fast under pressure, always in the right place.':
        'מצוין: מדויק ומהיר גם תחת לחץ, תמיד במקום הנכון.',
    'General notes': 'הערות כלליות',
    'Conclusions': 'מסקנות',
    'Shift': 'משמרת',
    'Scout: {name}': 'סקאוט: {name}',
    'Scouts': 'סקאוטרים',
    'Search': 'חיפוש',
    'Reset': 'איפוס',
    'Save': 'שמירה',
    'No forms match these filters.': 'אין טפסים שמתאימים לסינון.',
    'Climb': 'Climb',
    'AUTO fuel': 'Fuel ב-AUTO',
    'Teleop fuel': 'Fuel ב-Teleop',
    'Delivered': 'הועבר',
    'AUTO climb': 'Climb ב-AUTO',
    'Endgame climb': 'Climb ב-Endgame',
    'Level': 'רמה',
    'Handling': 'התמודדות',
    'Fuel scored, from the match forms': 'Fuel שנקלע, מטופסי המקצים',
    'Scoring (averages per match)': 'קליעה (ממוצע למקצה)',
    'Estimated points per match: fuel scored': 'הערכת נקודות למקצה: Fuel שנקלע',
    'Scoring and climbing (averages per match)': 'קליעה ו-Climb (ממוצע למקצה)',
    'Collecting, defense and driving': 'איסוף, הגנה ונהיגה',
    'AUTO (average)': 'AUTO (ממוצע)',
    'Teleop + Endgame (average)': 'Teleop + Endgame (ממוצע)',
    'Fuel scored: AUTO vs Teleop (top teams)':
        'Fuel שנקלע: AUTO מול Teleop (הקבוצות המובילות)',
    'Estimated points per match (top 10)': 'הערכת נקודות למקצה (10 המובילות)',
    'Fuel scored and climbs, from the match forms':
        'Fuel שנקלע ו-Climb, מטופסי המקצים',
    'Estimated points per match: fuel scored, AUTO climb (15) and Endgame climb (L1 10, L2 20, L3 30)':
        'הערכת נקודות למקצה: Fuel שנקלע, Climb ב-AUTO (15) ו-Climb ב-Endgame (L1 10, L2 20, L3 30)',
    'What do you conclude about this robot? For example: a good partner for..., watch out for...':
        'מה המסקנות לגבי הרובוט הזה? למשל: שותף טוב ל..., כדאי להיזהר מ...',
    'Opponent Alliance Zone': 'אזור הברית היריבה',
    'Type the number': 'הקלדת המספר',
    'Tap the number to type it': 'אפשר להקיש על המספר כדי להקליד אותו',
    'Anything else about the robot or the match: strategy, strengths, weaknesses...':
        'כל דבר נוסף על הרובוט או המשחק: אסטרטגיה, חוזקות, חולשות...',
    'Hub active': 'Hub פעיל',
    'Hub inactive': 'Hub לא פעיל',
    'Close the app and open it again.': 'סגרו את האפליקציה ופתחו אותה שוב.',
    // V1.5
    // V1.5.1: competitions with the teams of a TBA event.
    'Teams from a TBA event': 'קבוצות מתחרות ב-TBA',
    'Search event name, city or key': 'חיפוש לפי שם תחרות, עיר או קוד',
    'Could not load the events. Check the internet connection and try again.':
        'לא ניתן לטעון את התחרויות. כדאי לבדוק את החיבור לאינטרנט ולנסות שוב.',
    'No event found.': 'לא נמצאה תחרות.',
    'Choose other teams': 'בחירת קבוצות אחרות',
    'This event has no teams on The Blue Alliance yet.':
        'לתחרות הזו עדיין אין קבוצות ב-The Blue Alliance.',
    'Could not load the teams of this event.':
        'לא ניתן לטעון את הקבוצות של התחרות הזו.',
    'Pit map': 'מפת פיטים',
    'Team list': 'רשימת קבוצות',
    'Tap a team to fill in its pit form. Green: already done.':
        'הקישו על קבוצה כדי למלא את טופס הפיט שלה. ירוק: כבר בוצע.',
    'Pit visit needed': 'צריך לבקר בפיט',
    'Please wait...': 'רגע...',
    'Perform Pit Scouting': 'ביצוע פיט סקאוטינג',
    'Could not reach the server. Try again.': 'אין חיבור לשרת. נסו שוב.',
    'Send to Pit Scouting': 'שליחה לפיט סקאוטינג',
    'Sent to Pit Scouting': 'נשלח לפיט סקאוטינג',
    'Send to Pit Scouting?': 'לשלוח לפיט סקאוטינג?',
    'Send': 'שליחה',
    'Could not send. Check the internet connection and try again.':
        'השליחה נכשלה. בדקו את החיבור לאינטרנט ונסו שוב.',
    'Pit visit after': 'ביקור בפיט אחרי',
    'What malfunctioned': 'מה התקלקל',
    'By team member': 'לפי חבר קבוצה',
    'Regular': 'רגיל',
    'Nobody is assigned at this event yet.': 'עדיין אף אחד לא שובץ בתחרות הזו.',
    'Nobody': 'אף אחד',
    'Not scouted': 'בלי סקאוטינג',
    'No internet: showing the copy saved on this device.':
        'אין אינטרנט: מוצג העותק שנשמר במכשיר.',
    'No internet: it will be sent as soon as there is a connection.':
        'אין אינטרנט: זה יישלח ברגע שיהיה חיבור.',
    'Could not load the assignments. Check the internet connection and try again.':
        'לא הצלחנו לטעון את השיבוצים. בדקו את החיבור לאינטרנט ונסו שוב.',
    // V2.2.1 (beta): the shared scouting network.
    "All teams' data opens after your team sends match forms here.":
        'הנתונים של כל הקבוצות נפתחים אחרי שהקבוצה שולחת כאן טפסי משחק.',
    'Your team sent {sent} of {needed} match forms at this event.':
        'הקבוצה שלחה {sent} מתוך {needed} טפסי משחק בתחרות הזאת.',
    'No connection. Saved copy from {time}.': 'אין חיבור. עותק שמור מ-{time}.',
    'The server needs an update for this version of the app.':
        'השרת צריך עדכון לגרסה הזאת של האפליקציה.',
    'Could not reach the server. Check your internet connection.':
        'אין חיבור לשרת. כדאי לבדוק את החיבור לאינטרנט.',
    'Enter a valid team number': 'צריך להזין מספר קבוצה תקין',
    'Fill in the team name and your name': 'צריך למלא את שם הקבוצה ואת השם שלך',
    'Each code needs 4 to 40 characters, with no spaces':
        'כל קוד צריך 4 עד 40 תווים, בלי רווחים',
    'The three codes must be different': 'שלושת הקודים צריכים להיות שונים',
    'This team is already set up. Ask your team Leader for the code':
        'הקבוצה כבר רשומה. אפשר לבקש את הקוד מהמנהל של הקבוצה',
    'This team was already asked for. Wait for an admin to approve it':
        'כבר נשלחה בקשה לקבוצה הזאת. צריך לחכות לאישור של אדמין',
    'Too many teams are waiting. Try again later':
        'יותר מדי קבוצות מחכות. אפשר לנסות שוב מאוחר יותר',
    'Only an admin can do this': 'רק אדמין יכול לעשות את זה',
    'This request was already handled': 'הבקשה הזאת כבר טופלה',
    'This team is already set up': 'הקבוצה כבר רשומה',
    'What is shared': 'מה משותף',
    'Shared': 'משותף',
    'Shared scouting': 'סקאוטינג משותף',
    'Does your team want shared scouting?': 'האם הקבוצה רוצה סקאוטינג משותף?',
    'There is more to share now.': 'יש עכשיו עוד דברים לשתף.',
    "Yes: your team and other teams get each other's Match, Super and Pit forms and robot pictures, with the first name and the team of the scout, and can plan the scouting of an event together.":
        'כן: הקבוצה וקבוצות אחרות מקבלות זו מזו את טופסי המשחק, הסופר והפיט ואת תמונות הרובוטים, עם השם הפרטי של מי שמילא ומספר הקבוצה, ויכולות לתכנן יחד את הסקאוטינג בתחרות.',
    "Yes: your team and other teams get each other's match forms, with the first name and the team of the scout, and can plan the scouting of an event together.":
        'כן: הקבוצה וקבוצות אחרות מקבלות זו מזו את טופסי המשחק, עם השם הפרטי של מי שמילא ומספר הקבוצה, ויכולות לתכנן יחד את הסקאוטינג בתחרות.',
    'Shared scouting (FTC)': 'סקאוטינג משותף (FTC)',
    'Other teams get its match forms, also those that were already sent. The team gets theirs.':
        'קבוצות אחרות מקבלות את טופסי המשחק של הקבוצה, גם את אלה שכבר נשלחו. הקבוצה מקבלת את שלהן.',
    'The answers and notes of your Match, Super and Pit forms at an event, with the first name of the scout and your team number.':
        'התשובות וההערות בטופסי המשחק, הסופר והפיט של הקבוצה בתחרות, עם השם הפרטי של מי שמילא ומספר הקבוצה.',
    'The answers and notes of your match forms at an event, with the first name of the scout and your team number.':
        'התשובות וההערות בטופסי המשחק של הקבוצה בתחרות, עם השם הפרטי של מי שמילא ומספר הקבוצה.',
    'The plan that teams make together: the first names of the scouts you give for it, and their matches.':
        'התוכנית שהקבוצות מכינות יחד: השמות הפרטיים של הסקאוטרים שהקבוצה נותנת, והמשחקים שלהם.',
    "Full names, the answers to your team's own questions, the pick list, and the assignments you make yourselves.":
        'שמות מלאים, התשובות לשאלות שרק הקבוצה שואלת, רשימת הבחירה, והשיבוצים שהקבוצה עושה בעצמה.',
    'Could not load the shared plan.': 'לא הצלחנו לטעון את התוכנית המשותפת.',
    'Nobody makes the plan of this event yet. An admin chooses who does.':
        'עדיין אין מי שמכין את התוכנית של התחרות הזאת. אדמין בוחר מי יכין.',
    'Makes the plan:': 'התוכנית באחריות:',
    'Scouts your team gives: {n}': 'סקאוטרים שהקבוצה נותנת: {n}',
    'No team gave scouts yet.': 'אף קבוצה עוד לא נתנה סקאוטרים.',
    'Change one match': 'שינוי משחק אחד',
    'There are no matches here yet.': 'עדיין אין כאן משחקים.',
    'Scouts for the shared plan': 'סקאוטרים לתוכנית המשותפת',
    'Other teams see their first name and your team number. What you assign them yourselves stays.':
        'קבוצות אחרות רואות את השם הפרטי ואת מספר הקבוצה. מה שהקבוצה משבצת בעצמה נשאר.',
    'Nobody is free in this match.': 'אין מי שפנוי במשחק הזה.',
    'In every match, everyone who is here (and not on a break) is assigned, spread evenly over the robots. Robots scouted least come first. Matches that people have from their own team stay.':
        'בכל משחק כל מי שנמצא כאן (ולא בהפסקה) מקבל שיבוץ, מפוזר באופן שווה בין הרובוטים. קודם הרובוטים שנצפו הכי מעט. משחקים שאנשים קיבלו מהקבוצה שלהם נשארים.',
    'On: the plan of all teams in these matches is replaced by the new one. Off: it is kept, and only people who are free are added.':
        'דלוק: התוכנית של כל הקבוצות במשחקים האלה מוחלפת בחדשה. כבוי: היא נשארת, ורק מי שפנוי מתווסף.',
    'The plan of all teams in these matches is removed and the new one is saved instead.':
        'התוכנית של כל הקבוצות במשחקים האלה נמחקת, והחדשה נשמרת במקומה.',
    'On every robot, at least:': 'על כל רובוט, לפחות:',
    'Shared assignments': 'שיבוצים משותפים',
    'Who makes the plan of an event': 'מי מכין את התוכנית של תחרות',
    'The Leaders you turn on make the plan of this event for the scouts of all the teams that share.':
        'המנהלים שמופעלים כאן מכינים את התוכנית של התחרות עבור הסקאוטרים של כל הקבוצות שמשתפות.',
    'No team with a Leader shares assignments yet.':
        'עדיין אין קבוצה עם מנהל שמשתפת שיבוצים.',
    'No: nothing of your team goes to other teams, and you get nothing of theirs.':
        'לא: שום דבר של הקבוצה לא עובר לקבוצות אחרות, ושום דבר שלהן לא מגיע אליכם.',
    'The answer is for the whole team.': 'התשובה היא עבור כל הקבוצה.',
    'Stop shared scouting': 'הפסקת הסקאוטינג המשותף',
    'Turn on shared scouting for team {team}?':
        'להפעיל סקאוטינג משותף לקבוצה {team}?',
    'Other teams get its match forms, also those that were already sent, and its robot pictures. The team gets theirs.':
        'קבוצות אחרות מקבלות את טופסי המשחק של הקבוצה, גם את אלה שכבר נשלחו, ואת תמונות הרובוטים שלה. הקבוצה מקבלת את שלהן.',
    'Shared scouting is on for team {team}.':
        'הסקאוטינג המשותף פועל לקבוצה {team}.',
    'These teams said No. Turn it on only when a Leader of the team asks.':
        'הקבוצות האלה ענו לא. להפעיל רק לבקשת מנהל של הקבוצה.',
    'Stop shared scouting?': 'להפסיק את הסקאוטינג המשותף?',
    'Nothing of your team goes to other teams anymore, and everything about shared scouting leaves the app for the whole team.':
        'שום דבר של הקבוצה לא יעבור יותר לקבוצות אחרות, וכל מה שקשור לסקאוטינג משותף ייעלם מהאפליקציה אצל כל הקבוצה.',
    'Stop': 'הפסקה',
    'What other teams get': 'מה קבוצות אחרות מקבלות',
    'The answers of your match forms at an event, marked only with your team number. No names are shared.':
        'התשובות בטופסי המשחק של הקבוצה בתחרות, מסומנות רק במספר הקבוצה. שמות לא משותפים.',
    'Only teams that sent 4 match forms at that event get the forms of all teams there.':
        'רק קבוצות ששלחו 4 טופסי משחק בתחרות מקבלות את הטפסים של כל הקבוצות בה.',
    'What stays with your team': 'מה נשאר בקבוצה',
    'On this device': 'במכשיר הזה',
    'Add your team': 'הוספת הקבוצה',
    'An admin checks the request. After it is approved, sign up with these codes.':
        'אדמין בודק את הבקשה. אחרי האישור אפשר להירשם עם הקודים האלה.',
    'Your name': 'השם שלך',
    'Leader code': 'קוד מנהל',
    'Strategy code': 'קוד אסטרטגיה',
    'Scouter code': 'קוד סקאוטר',
    'Each code needs 4 to 40 characters, with no spaces. The three codes must be different.':
        'כל קוד צריך 4 עד 40 תווים, בלי רווחים. שלושת הקודים צריכים להיות שונים.',
    'Request sent. An admin will check it.': 'הבקשה נשלחה. אדמין יבדוק אותה.',
    'Sending...': 'שולחים...',
    'Send the request': 'שליחת הבקשה',
    'Admin tools': 'כלי אדמין',
    'Teams waiting': 'קבוצות שמחכות',
    'No teams are waiting.': 'אין קבוצות שמחכות.',
    'Asked by': 'בקשה מאת',
    'Approve': 'אישור',
    'Decline': 'דחייה',
    'Approve team {team}?': 'לאשר את קבוצה {team}?',
    'Decline team {team}?': 'לדחות את קבוצה {team}?',
    'Add': 'הוספה',
    'Team not on the app yet? Ask to add it':
        'הקבוצה עוד לא באפליקציה? אפשר לבקש להוסיף אותה',

    // The Event section (V2.2.5).
    'Avg Match': 'ניקוד ממוצע במשחק',
    'Avg Auto Fuel': 'Fuel ממוצע ב-AUTO',
    'Avg Tower': 'Climb ממוצע (Tower)',
    'Total Ranking Points': 'סך כל ה-RP',
    'Captain': 'קפטן',
    'Choice': 'בחירה',
    'Place in the alliance': 'מקום בברית',
    'Match forms': 'טפסי משחק',
    'No forms were sent for this team yet.':
        'עדיין לא נשלחו טפסים על הקבוצה הזו.',
    'matches': 'משחקים',
    'Teams': 'קבוצות',
    'Alliances': 'בריתות',
    'Final': 'Final',
    'Playoff match': 'משחק Playoffs',
    'Tiebreaker': 'שובר שוויון',
    'The teams are not out yet': 'רשימת הקבוצות עוד לא פורסמה',
    'No rankings yet': 'עדיין אין דירוג',
    'They show here after the first qualification matches.':
        'הדירוג יופיע כאן אחרי משחקי ה-Qualification הראשונים.',
    'Could not load the event': 'לא הצלחנו לטעון את התחרות',
    'Check the internet connection and pull down to try again.':
        'בדקו את החיבור לאינטרנט ומשכו למטה כדי לנסות שוב.',
    'No matches in the schedule yet': 'עדיין אין משחקים בלוח',
    // FTC's Data tab: official numbers from FTCScout (V2.2.4).
    'How many points the robot adds to its alliance in a match, worked out from the results. Without fouls.':
        'כמה נקודות הרובוט תורם לברית במשחק, לפי חישוב מהתוצאות. בלי עבירות.',
    'AUTO OPR': 'OPR ב-AUTO',
    'How many points the robot adds in AUTO.': 'כמה נקודות הרובוט תורם ב-AUTO.',
    'Teleop OPR': 'OPR ב-Teleop',
    'How many points the robot adds in Teleop.':
        'כמה נקודות הרובוט תורם ב-Teleop.',
    'Average alliance score': 'ניקוד ברית ממוצע',
    "How many points the robot's alliance gets in a match, on average. Without fouls.":
        'כמה נקודות הברית של הרובוט עושה במשחק, בממוצע. בלי עבירות.',
    'What the robot adds to its alliance': 'כמה הרובוט תורם לברית',
    'Worked out from the results of all its matches, not counted.':
        'מחושב מהתוצאות של כל המשחקים שלו, זו לא ספירה מדויקת.',
    'Both robots together, without fouls.': 'שני הרובוטים ביחד, בלי עבירות.',
    'Distance from the average': 'סטייה מהממוצע',
    'Your Super Scouting forms will show here.':
        'טופסי הסופר סקאוטינג שלכם יופיעו כאן.',
    'Your pit scouting forms will show here.':
        'טופסי הפיט סקאוטינג שלכם יופיעו כאן.',
    '{points} of {max} points': '{points} מתוך {max} נקודות',
    'Only 1 official match, so these numbers can change a lot.':
        'היה רק משחק רשמי אחד, אז המספרים האלה יכולים להשתנות הרבה.',
    'Averages of {n} official matches.': 'ממוצעים של {n} משחקים רשמיים.',
    'Official rank': 'מקום רשמי',
    'Hive in AUTO': 'Hive ב-AUTO',
    'Hive in Teleop': 'Hive ב-Teleop',
    'Artifacts in AUTO': 'ארטיפקטים ב-AUTO',
    'Artifacts in Teleop': 'ארטיפקטים ב-Teleop',
    'What the robot did itself': 'מה הרובוט עשה בעצמו',
    'Recorded for each robot, average per match.':
        'נרשם לכל רובוט בנפרד, ממוצע למשחק.',
    'Leaving in AUTO': 'יציאה ב-AUTO',
    'Parking in AUTO': 'חניה ב-AUTO',
    'Parking at the end': 'חניה בסוף המשחק',
    "Its alliance's scores": 'הניקוד של הברית שלו',
    'Best match': 'המשחק הטוב ביותר',
    'Worst match': 'המשחק החלש ביותר',
    // The Data page: one list of teams, and a page for each team.
    'Points': 'נקודות',
    'Handling defense': 'התמודדות עם הגנה',
    'Our estimate of the points the robot scores in a match: fuel scored and climbs. Not an official score.':
        'ההערכה שלנו לנקודות שהרובוט משיג במשחק: Fuel שנקלע ו-Climb. זה לא ניקוד רשמי.',
    'Average fuel scored in AUTO, per match.':
        'ממוצע ה-Fuel שנקלע ב-AUTO, למשחק.',
    'Average fuel scored in Teleop and Endgame, per match.':
        'ממוצע ה-Fuel שנקלע ב-Teleop וב-Endgame, למשחק.',
    'Average fuel passed to the alliance\'s zone, per match.':
        'ממוצע ה-Fuel שהועבר לאזור הברית, למשחק.',
    'In how many of its matches the robot climbed in Endgame.':
        'בכמה מהמשחקים שלו הרובוט עשה Climb ב-Endgame.',
    'How well it defended, from 1 to 5. Only matches in which it played defense count.':
        'כמה טובה הייתה ההגנה, מ-1 עד 5. נספרים רק משחקים שבהם הרובוט שיחק הגנה.',
    'How well it coped with robots defending against it, from 1 to 5.':
        'כמה טוב הרובוט התמודד עם הגנה עליו, מ-1 עד 5.',
    'How well it was driven, from 1 to 5, as the scouts saw.':
        'כמה טובה הייתה הנהיגה, מ-1 עד 5, לפי הסקאוטרים.',
    'Only 1 match scouted': 'נצפה רק משחק אחד',
    '{n} matches scouted': 'נצפו {n} משחקים',
    'Did not play defense': 'לא שיחק הגנה',
    'Nobody defended against it': 'לא שיחקו נגדו הגנה',
    'Not rated in the forms': 'אין דירוג בטפסים',
    'Did not score, played defense': 'לא קלע, שיחק הגנה',
    'Did not score in the forms': 'לפי הטפסים לא קלע',
    'No scouted team matches the search.': 'אין קבוצה כזו בטפסים.',
    'Sort by': 'מיון לפי',
    'Team number or name': 'מספר או שם קבוצה',
    'Not scouted yet': 'עוד לא נצפתה',
    'Your next match': 'המשחק הבא שלכם',
    '{count} of {n} matches': '{count} מתוך {n} משחקים',
    'Only 1 match scouted, so these numbers can change a lot.':
        'נצפה רק משחק אחד, אז המספרים האלה יכולים להשתנות הרבה.',
    'Averages of {n} scouted matches.': 'ממוצעים של {n} משחקים שנצפו.',
    // V3.2: averages, graphs, one match, Super Scouting and Compare.
    'Back to all matches': 'חזרה לכל המשחקים',
    'Not played yet, averages so far': 'עוד לא שוחק, הממוצעים עד עכשיו',
    'No forms for this match': 'אין טפסים למשחק הזה',
    'Practice matches do not count, so these are averages':
        'משחקי Practice לא נספרים, אז אלה ממוצעים',
    'From the forms of this match.': 'לפי הטפסים של המשחק הזה.',
    'Not scouted in this match': 'לא נצפתה במשחק הזה',
    'Nobody saw it': 'אף אחד לא ראה את זה',
    'Tap a bar to see its number': 'לחיצה על עמודה מראה מספר',
    'No data': 'אין נתונים',
    'Event average': 'ממוצע התחרות',
    'Team average': 'ממוצע הקבוצה',
    'From 1 match': 'ממשחק אחד',
    'Best match {high}, worst match {low}':
        'המשחק הכי טוב {high}, הכי חלש {low}',
    'The mark on a bar is the average of the event.':
        'הסימן על עמודה הוא ממוצע התחרות.',
    'Points in each match': 'נקודות בכל משחק',
    'Summary': 'סיכום',
    'Place': 'מקום',
    'Score': 'ציון',
    '1st': 'ראשון',
    '2nd': 'שני',
    '3rd': 'שלישי',
    '4th': 'רביעי',
    'Choose what to compare': 'בחירה מה להשוות',
    'What to compare': 'מה משווים',
    'Drag what you ticked: the first one counts the most.':
        'גוררים את מה שסומן: הראשון נחשב הכי הרבה.',
    'Drag to change the order': 'גרירה לשינוי הסדר',
    'No data for what you chose': 'אין נתונים למה שנבחר',
    'No data for {what}, so it is not in the score.':
        'אין נתונים על {what}, אז זה לא נכנס לציון.',
    '100 is the best team at the event in everything you chose. What is first counts the most.':
        '100 זו הקבוצה הכי טובה בתחרות בכל מה שנבחר. מה שראשון נחשב הכי הרבה.',
    'The average is of all the teams.': 'הממוצע הוא של כל הקבוצות.',
    'Newest notes': 'ההערות האחרונות',
    'Every report': 'כל הדוחות',
    'Only 1 report, so this can change a lot.':
        'יש רק דוח אחד, אז זה יכול להשתנות הרבה.',
    'Points per match (our estimate)': 'נקודות למשחק (הערכה שלנו)',
    'Collects from': 'אוסף מ',
    'Every scouted match': 'כל המשחקים שנצפו',
    'Estimated points in each match. Tap a match to see its form.':
        'הערכת הנקודות בכל משחק. לחצו על משחק כדי לראות את הטופס שלו.',
    'rating {rating}/5': 'ציון {rating}/5',
    '{n} scouts': '{n} סקאוטרים',
    '{teams} teams, from {forms} match forms.':
        '{teams} קבוצות, מתוך {forms} טופסי משחק.',
    '{teams} teams, from {forms} match forms by the scouts of every team.':
        '{teams} קבוצות, מתוך {forms} טופסי משחק של הסקאוטרים מכל הקבוצות.',
    'The teams appear here after the first match forms are submitted.':
        'הקבוצות יופיעו כאן אחרי שליחת טופסי המשחק הראשונים.',
    // V2.3
    'Counter': 'מונה',
    'Big buttons that count up': 'כפתורים גדולים שסופרים',
    'Yes or no': 'כן או לא',
    'Two buttons': 'שני כפתורים',
    'Rating': 'דירוג',
    'From 1 to 5': 'בין 1 ל־5',
    'One answer': 'תשובה אחת',
    'Choose one from a list': 'בוחרים אחת מרשימה',
    'Several answers': 'יותר מתשובה אחת',
    'Choose as many as fit': 'בוחרים כל מה שמתאים',
    'Place on the field': 'מקום על המגרש',
    'Tap a place on a picture': 'לוחצים על מקום בתמונה',
    'Number': 'מספר',
    'Type a number': 'מקלידים מספר',
    'Text': 'טקסט',
    'Write in your own words': 'כותבים במילים חופשיות',
    'Before the match': 'לפני המשחק',
    'During the match': 'במהלך המשחק',
    'After the match': 'אחרי המשחק',
    'Scoring': 'ניקוד',
    'Climb in AUTO': 'Climb ב-AUTO',
    'Playing defense': 'משחק הגנה',
    'Collecting': 'איסוף',
    'Didn\'t see': 'לא ראיתי',
    'Climbed in AUTO': 'עשה Climb ב-AUTO',
    'Did not climb': 'לא עשה Climb',
    'Defense it played': 'ההגנה שהרובוט שיחק',
    'Did not collect': 'לא אסף',
    'Assign matches': 'שיבוץ משחקים',
    'Scouting forms': 'טפסי סקאוטינג',
    'OK': 'אישור',
    'Robot didn\'t show up': 'הרובוט לא הגיע',
    'Too few matches to tell': 'אין מספיק משחקים כדי לדעת',
    'Steady': 'יציב',
    'Varies': 'משתנה',
    'Changes a lot': 'משתנה מאוד',
    'Someone published a newer version in the meantime. Open the form again to see it.':
        'בינתיים פורסמה גרסה חדשה יותר. אפשר לפתוח את הטופס שוב כדי לראות אותה.',
    'This account cannot publish this form.':
        'אי אפשר לפרסם את הטופס הזה מהחשבון הזה.',
    'Could not publish. Check the connection and try again.':
        'הפרסום לא הצליח. כדאי לבדוק את החיבור ולנסות שוב.',
    'Edit the forms of every team': 'עריכת הטפסים המשותפים לכל הקבוצות',
    'Lowest and highest': 'טווח נקודות',
    'Consistency': 'יציבות',
    'Matches scouted': 'משחקים שנצפו',
    'Pick list': 'פיקליסט',
    'Do not pick': 'לא לבחור',
    'Compare teams': 'השוואת קבוצות',
    'Choose up to 4 teams to see their numbers side by side.':
        'בוחרים עד 4 קבוצות ורואים את המספרים שלהן זה לצד זה.',
    'Choose a team': 'בחירת קבוצה',
    'Add a team': 'הוספת קבוצה',
    'Search by number or name': 'חיפוש לפי מספר או שם',
    'Name of the place': 'שם המקום',
    'Done': 'סיום',
    'Mark places': 'סימון מקומות',
    'Drag on the picture to mark a place. Tap a place to change it.':
        'גוררים על התמונה כדי לסמן מקום. לוחצים על מקום כדי לשנות אותו.',
    'Rename': 'שינוי שם',
    'This form cannot be shown yet': 'עדיין אי אפשר להציג את הטופס הזה',
    'It was filled in with questions that are not on this device. Connect to the internet and open it again.':
        'יש בו שאלות שעוד לא ירדו למכשיר הזה. צריך להתחבר לאינטרנט ולפתוח אותו שוב.',
    'It was filled in with other questions that are not on this device yet. Connect to the internet to see all of it.':
        'חלק מהשאלות בטופס הזה עוד לא ירדו למכשיר. צריך להתחבר לאינטרנט כדי לראות את כל הטופס.',
    'What kind of question?': 'איזה סוג שאלה?',
    'Only counters and yes or no questions fit on the match screen.':
        'במסך המשחק יש מקום רק למונים ולשאלות כן או לא.',
    'The form has no questions.': 'אין שאלות בטופס.',
    'It waits for a question that is not in the form.':
        'היא תלויה בשאלה שלא נמצאת בטופס.',
    'The match screen has room for 6 questions. Move some to after the match.':
        'במסך המשחק יש מקום ל־6 שאלות. צריך להעביר חלק מהן לאחרי המשחק.',
    'Something is missing': 'חסר משהו',
    'Publish to every team?': 'לפרסם לכל הקבוצות?',
    'Publish to your team?': 'לפרסם לקבוצה שלכם?',
    'Scouts get it the next time their app is online. Forms that were already sent stay as they are.':
        'הסקאוטרים יקבלו אותו בפעם הבאה שהאפליקציה שלהם תתחבר לאינטרנט. טפסים שכבר נשלחו נשארים כמו שהם.',
    'Publish': 'פרסום',
    'Published to every team.': 'פורסם לכל הקבוצות.',
    'Published to your team.': 'פורסם לקבוצה שלכם.',
    'Only the order or the game changed.': 'השתנו רק הסדר או פרטי המשחק.',
    'Discard your changes?': 'למחוק את השינויים שלך?',
    'The form goes back to the published version.': 'הטופס חוזר לגרסה שפורסמה.',
    'Discard': 'מחיקה',
    'Publishing...': 'מפרסמים...',
    'Every team': 'כל הקבוצות',
    'Only our team': 'רק הקבוצה שלנו',
    'Every team gets these questions.': 'כל הקבוצות מקבלות את השאלות האלה.',
    'Questions only your team gets.': 'שאלות שרק הקבוצה שלכם מקבלת.',
    'Your changes are not published yet.': 'השינויים שלך עוד לא פורסמו.',
    'Someone published a newer version since you started. Discard your changes to see it.':
        'מאז שהתחלת פורסמה גרסה חדשה יותר. כדי לראות אותה צריך למחוק את השינויים שלך.',
    'AUTO (seconds)': 'AUTO (שניות)',
    'Pause after it (seconds)': 'הפסקה אחרי ה-AUTO (שניות)',
    'Teleop (seconds)': 'Teleop (שניות)',
    'Endgame, the last part of it (seconds)': 'Endgame, סוף ה-Teleop (שניות)',
    'The game': 'משחק העונה',
    'Name of the game': 'שם המשחק',
    'No form for {year} yet': 'עדיין אין טופס ל־{year}',
    'Until you publish one, scouts get the form of {year}.':
        'עד שיפורסם טופס חדש, הסקאוטרים מקבלים את הטופס של {year}.',
    'Start from the form of {year}': 'להתחיל מהטופס של {year}',
    'Start an empty form': 'להתחיל מטופס ריק',
    'AUTO and Teleop apart': 'AUTO ו-Teleop בנפרד',
    'Follow-up question': 'שאלת המשך',
    'On the Data page': 'מופיעה בדף הנתונים',
    'Add a question': 'הוספת שאלה',
    'Questions of every team': 'השאלות המשותפות לכל הקבוצות',
    'Those with a blue * are the same for everyone.':
        'שאלות עם * כחולה זהות אצל כולם.',
    'Load from file': 'טעינה מקובץ',
    'Fix the file first': 'קודם צריך לתקן את הקובץ',
    'Replace your changes?': 'להחליף את השינויים שלך?',
    'You have changes that are not published yet. The file takes their place.':
        'יש לך שינויים שעדיין לא פורסמו. הקובץ יבוא במקומם.',
    'This file cannot be read.': 'אי אפשר לקרוא את הקובץ הזה.',
    'Some questions in this file cannot be read.':
        'אי אפשר לקרוא חלק מהשאלות בקובץ הזה.',
    "This file has one team's own questions.":
        'בקובץ הזה יש שאלות של קבוצה אחת בלבד.',
    'This file has no form of this kind.': 'בקובץ הזה אין טופס מהסוג הזה.',
    'This file is for {year}. Choose that season first.':
        'הקובץ הזה הוא של {year}. קודם צריך לבחור את העונה הזאת.',
    'This file has a question without a picture.':
        'בקובץ הזה יש שאלה בלי תמונה.',
    'Mark every place on the picture.': 'צריך לסמן כל מקום על התמונה.',
    'Mark this place: {name}': 'סמנו את המקום הזה: {name}',
    'Added': 'נוספו',
    'Changed': 'השתנו',
    'Removed': 'הוסרו',
    'The robot didn\'t show up?': 'הרובוט לא הגיע?',
    'The form will be sent without answers.': 'הטופס יישלח בלי תשובות.',
    'This was only a preview. Nothing was sent.':
        'זו הייתה רק תצוגה מקדימה. שום דבר לא נשלח.',
    'Back to the match': 'חזרה למשחק',
    'Start': 'התחלה',
    'Press when the match begins.': 'ללחוץ כשהמשחק מתחיל.',
    'Without the timer': 'בלי הטיימר',
    'Teleop started': 'ה-Teleop התחיל',
    'Still AUTO': 'עדיין AUTO',
    'Undo': 'ביטול',
    'Sent': 'נשלח',
    'Choose': 'בחירה',
    '1 question has no answer': 'שאלה אחת בלי תשובה',
    '{n} questions have no answer': '{n} שאלות בלי תשובה',
    'Go back and answer': 'לחזור ולענות',
    'I didn\'t see it, send anyway': 'לא ראיתי, לשלוח בכל זאת',
    'Now': 'עכשיו',
    'in {n} min': 'בעוד {n} דק׳',
    'Our matches are not in the schedule yet':
        'המשחקים שלנו עוד לא מופיעים בלוח',
    'They appear here when the schedule of the event is published.':
        'הם יופיעו כאן כשיפורסם לוח המשחקים של התחרות.',
    'Sort by our data again?': 'למיין שוב לפי הנתונים שלנו?',
    'The order you made is replaced for everyone. Notes and "do not pick" stay.':
        'הסדר שעשיתם יוחלף אצל כולם. ההערות והסימון ״לא לבחור״ נשארים.',
    'Sort again': 'למיין שוב',
    'Start alliance selection over?': 'להתחיל את בחירת הבריתות מחדש?',
    'Every team goes back to the list, for everyone.':
        'כל הקבוצות חוזרות לרשימה, אצל כולם.',
    'Start over': 'להתחיל מחדש',
    'No pick list yet': 'עדיין אין פיקליסט',
    'Our order': 'הסדר שלנו',
    'Our selected order': 'הסדר שבחרנו',
    'Tap a team below to add it.': 'לחיצה על קבוצה למטה מוסיפה אותה.',
    '{team} was added': '{team} נוספה',
    '{n} teams were added': '{n} קבוצות נוספו',
    'Start an empty list': 'להתחיל רשימה ריקה',
    'Start an empty list?': 'להתחיל רשימה ריקה?',
    'Every team leaves our order, for everyone. Notes and "do not pick" stay.':
        'כל הקבוצות יוצאות מהסדר שלנו, אצל כולם. ההערות והסימון ״לא לבחור״ נשארים.',
    'Alliance selection': 'בחירת בריתות',
    'No connection. Your changes are saved on this device and sent later.':
        'אין חיבור. השינויים שמורים במכשיר ויישלחו אחר כך.',
    'Tap a team when an alliance takes it.':
        'לוחצים על קבוצה כשברית בוחרת אותה.',
    'Shared live with the Strategy members and Leaders of your team.':
        'אנשי האסטרטגיה והמנהלים בקבוצה רואים כל שינוי מיד.',
    'More': 'עוד',
    'Sort by our data again': 'למיין שוב לפי הנתונים שלנו',
    'Best teams left': 'הקבוצות הכי טובות שנשארו',
    'Taken': 'נבחרו',
    'Not on the list': 'לא ברשימה',
    'Add all': 'להוסיף את כולן',
    'Team page': 'דף הקבוצה',
    'Compare': 'השוואה',
    'Hebrew': 'עברית',
    'English': 'אנגלית',
    'Write the question first.': 'קודם צריך לכתוב את השאלה.',
    'Write at least two answers.': 'צריך לכתוב לפחות שתי תשובות.',
    'Choose a picture of the field first.': 'קודם צריך לבחור תמונה של המגרש.',
    'Mark at least one place on the picture.':
        'צריך לסמן לפחות מקום אחד בתמונה.',
    'Choose at least one button.': 'צריך לבחור לפחות כפתור אחד.',
    'Remove this question?': 'להסיר את השאלה?',
    'New forms will not ask it. The answers that were already sent are kept.':
        'היא לא תופיע בטפסים חדשים. התשובות שכבר נשלחו נשמרות.',
    'Buttons': 'כפתורים',
    'What each button adds. Up to three.':
        'כמה כל כפתור מוסיף. אפשר לבחור עד שלושה כפתורים.',
    'Counting': 'ספירה',
    'Count AUTO and Teleop apart': 'לספור AUTO ו-Teleop בנפרד',
    'The timer decides which one a tap belongs to.':
        'הטיימר קובע לאן כל לחיצה נספרת.',
    'Points in AUTO': 'נקודות ב-AUTO',
    'Points in Teleop': 'נקודות ב-Teleop',
    'Points each': 'נקודות על כל אחד',
    'Part of the match': 'באיזה חלק של המשחק?',
    'The whole match': 'כל המשחק',
    'When the question is on the match screen.': 'מתי השאלה מופיעה במסך המשחק.',
    'Points for yes': 'נקודות אם התשובה כן',
    'What the levels mean': 'מה אומרת כל רמה',
    'Not required.': 'לא חובה.',
    'Another answer': 'תשובה נוספת',
    'For example: Did not play defense. Not required.':
        'למשל: לא שיחק הגנה. לא חובה.',
    'Answers': 'תשובות',
    'Add an answer': 'הוספת תשובה',
    'None of them': 'אף אחת מהן',
    'Which answer means it did not do it?':
        'איזו תשובה אומרת שהרובוט לא עשה את זה?',
    'Size of the box': 'גודל התיבה',
    'One line': 'שורה אחת',
    'A few lines': 'כמה שורות',
    'Big': 'גדולה',
    'Picture': 'תמונה',
    'Uploading...': 'מעלים...',
    'Choose a picture': 'בחירת תמונה',
    'Another picture': 'תמונה אחרת',
    'Show it on the Data page': 'להציג בדף הנתונים',
    'The team page then has an average of it.':
        'בדף הקבוצה יופיע הממוצע של התשובות.',
    'A team may leave it out': 'קבוצה יכולה להסיר את השאלה',
    'Each Leader decides for their own team.': 'המנהלים של כל קבוצה מחליטים.',
    'Something else': 'משהו אחר',
    'What is it about?': 'על מה השאלה?',
    'Always': 'תמיד',
    'Ask it only after': 'לשאול רק אחרי',
    'Any answer': 'כל תשובה',
    'When the answer is': 'כשהתשובה היא',
    'A line of explanation under the question': 'שורת הסבר מתחת לשאלה',
    'New question': 'שאלה חדשה',
    'Edit question': 'עריכת שאלה',
    'Question': 'שאלה',
    'One language is enough. Both are better.': 'מספיקה שפה אחת. עדיף בשתיהן.',
    'When is it asked?': 'מתי שואלים אותה?',
    'Add to the form': 'הוספה לטופס',
    'Every question is optional.': 'אפשר לדלג על כל שאלה.',
    'Unfinished form': 'טופס לא גמור',
    'Unfinished forms': 'טפסים לא גמורים',
    'Discard this form?': 'למחוק את הטופס הזה?',
    'The answers in it will be deleted from this device.':
        'התשובות שבו יימחקו מהמכשיר הזה.',
    'You can scout any match yourself.': 'אפשר לעשות סקאוטינג לכל משחק.',
    'After that': 'אחר כך',
    'My matches': 'המשחקים שלי',
    'Not sent yet': 'עוד לא נשלחו',
    'Our next match': 'המשחק הבא שלנו',
    'All the matches here were played.': 'כל המשחקים כאן כבר שוחקו.',
    'We played all our matches here.': 'סיימנו את כל המשחקים שלנו בתחרות.',
    'Whole list': 'כל הרשימה',
    'Missing forms': 'טפסים חסרים',
    'Nobody has matches to scout yet.': 'עוד לא שובצו משחקים לאף אחד.',
    'Everyone sent their forms.': 'כולם שלחו את הטפסים שלהם.',
    'These matches were played. A form can still wait on the phone of the scout for internet.':
        'המשחקים האלה כבר שוחקו. יכול להיות שטופס עוד מחכה לאינטרנט בטלפון של הסקאוטר.',
    'No more matches here': 'לא נשארו לקבוצה משחקים',
    'Nobody scouted them yet': 'קבוצות שעוד לא נצפו',
    'Every team has at least one form.': 'לכל קבוצה יש לפחות טופס אחד.',
    'Show all ({n})': 'הצגת הכול ({n})',
    'You choose the robot when you start.': 'בוחרים את הרובוט כשמתחילים.',
    'The match was played': 'המשחק כבר נגמר',
    'The form you started stays on this device, for when you sign in again.':
        'הטופס שהתחלת נשמר במכשיר ויחכה לך בכניסה הבאה.',
    'Our estimate of the points the robot scores in a match, from the answers in the forms. Not an official score.':
        'הערכה שלנו לכמה נקודות הרובוט צובר במשחק, לפי התשובות בטפסים. זה לא ניקוד רשמי.',
    'Our estimate of the points the robot scores in a match, from the answers in the forms. Not an official score. A Hive tip belongs to the whole alliance, so a robot gets the part that its own balls can do: about one tip for 8 balls.':
        'הערכה שלנו לכמה נקודות הרובוט צובר במשחק, לפי התשובות בטפסים. זה לא ניקוד רשמי. הטיה של ה-Hive שייכת לכל הברית, ולכן רובוט מקבל את החלק שהכדורים שלו יכולים לעשות: בערך הטיה אחת על כל 8 כדורים.',
    'Average per match, from the forms.': 'ממוצע למשחק, לפי הטפסים.',
    'In how many of its matches it did this.':
        'בכמה מהמשחקים שלו הרובוט עשה את זה.',
    'From 1 to 5, as the scouts saw.': 'בין 1 ל־5, לפי מה שהסקאוטרים ראו.',
    'Nobody saw it yet': 'אף אחד עוד לא ראה את זה',
    // V2.3
    'Strong in': 'חוזקות',
    'Everything except': 'כל תשובה מלבד',
    // V2.3
    'Already played': 'כבר שוחקו',
    // V2.3
    'The pick list of your team opens here once there is internet.':
        'הפיקליסט של הקבוצה ייפתח כאן כשיהיה אינטרנט.',
    'The limit was reached: too many pictures or versions.':
        'אי אפשר להוסיף עוד: יש כבר יותר מדי תמונות או גרסאות.',
    // V2.3
    // V2.3
    'Practice matches': 'Practice',
    'Time': 'שעה',
    'Result': 'תוצאה',
    // V3 forms
    'No connection. Try again when you are online.':
        'אין חיבור. אפשר לנסות שוב כשיש אינטרנט.',
    'Could not add the competition: {error}':
        'לא ניתן להוסיף את התחרות: {error}',
    'Competition created with {n} matches': 'התחרות נוצרה עם {n} משחקים',
    'The competition was added, but its matches were not saved ({error}). Generate them from the Event tab.':
        'התחרות נוספה, אבל המשחקים שלה לא נשמרו ({error}). אפשר ליצור אותם בלשונית תחרות.',
    'Enter a name.': 'יש להזין שם.',
    'Choose the teams yourself': 'בחירת קבוצות ידנית',
    'This event has not started yet': 'התחרות עוד לא התחילה',
    'You can scout here from {date}.': 'אפשר למלא כאן טפסים החל מ-{date}.',
    'Choose another event': 'בחירת תחרות אחרת',
    'Select event': 'בחירת תחרות',
    'All matches, shown on the red side.': 'כל המשחקים, מוצגים בצד האדום.',
    'Starting position': 'עמדת התחלה',
    'Drag the robot on a picture': 'גרירת הרובוט על תמונה',
    'Alliance wall': 'קיר הברית',
    'Left wall': 'הקיר השמאלי',
    'Right wall': 'הקיר הימני',
    'The FRC match form of 2026 is the same for every team. Each team can add its own questions to it.':
        'טופס המשחק של FRC לשנת 2026 זהה לכל הקבוצות. כל קבוצה יכולה להוסיף לו שאלות משלה.',
    'Drag the robot to where it starts.':
        'יש לגרור את הרובוט לעמדת ההתחלה שלו.',
    'Choose the alliance of the robot first.':
        'קודם יש לבחור את הברית של הרובוט.',
    '{event} (practice)': '{event} (Practice)',
    'Practice with the teams and matches of a real event, or with teams you choose. The forms stay apart from the real events.':
        'Practice עם הקבוצות והמשחקים של אירוע אמיתי, או עם קבוצות לבחירתכם. הטפסים נשמרים בנפרד מהאירועים האמיתיים.',
    'Could not load the matches of this event.':
        'לא ניתן לטעון את המשחקים של האירוע.',
    'This event has {n} teams. A practice competition needs at least {min}.':
        'באירוע יש {n} קבוצות. לתחרות Practice צריך לפחות {min}.',
    '{n} teams. The event has no matches yet, so the app draws them.':
        '{n} קבוצות. לאירוע עוד אין משחקים, ולכן האפליקציה תגריל אותם.',
    '{n} teams, {m} qualification matches':
        '{n} קבוצות, {m} משחקי Qualification',
    'Picture of the robot': 'תמונת הרובוט',
    'The camera could not be opened.': 'לא ניתן לפתוח את המצלמה.',
    'The picture could not be opened.': 'לא ניתן לפתוח את התמונה.',
    'Take the robot only, without people.': 'יש לצלם רק את הרובוט, בלי אנשים.',
    'Saved on this device. It is sent when there is internet.':
        'נשמרה במכשיר הזה ותישלח כשיהיה אינטרנט.',
    'Take a picture': 'צילום תמונה',
    'Take a new picture': 'צילום תמונה חדשה',
    'The questions of Super Scouting will be added here.':
        'שאלות הסופר סקאוטינג יתווספו כאן.',
    'The questions of Pit Scouting will be added here.':
        'שאלות הפיט סקאוטינג יתווספו כאן.',
    // V3 forms end
    // V3 menu
    'Person filling out the form: {name}': 'הטופס מולא על ידי: {name}',
    'Light mode': 'מצב בהיר',
    "Super Scouting, the answers of Pit Scouting, the names of your scouts and your team's assignments.":
        'סופר סקאוטינג, התשובות של פיט סקאוטינג, שמות הסקאוטרים והשיבוצים של הקבוצה.',
    'The robot picture from Pit Scouting is seen by the teams that share.':
        'את התמונה של הרובוט מפיט סקאוטינג רואות הקבוצות שמשתפות.',
    "Saved on this phone or computer: your team's forms, the forms of other teams that you may see, and forms of yours that are not finished or not sent yet.":
        'מה שמור בטלפון או במחשב הזה: הטפסים של הקבוצה, הטפסים של קבוצות אחרות שמותר לך לראות, וטפסים שלך שלא סיימת למלא או שעוד לא נשלחו.',
    'They are saved so the app also works without internet.':
        'הם שמורים כאן כדי שהאפליקציה תעבוד גם בלי אינטרנט.',
    'Logging out removes the forms of other teams from this device.':
        'יציאה מהחשבון מוחקת מהמכשיר את הטפסים של הקבוצות האחרות.',
    "Your team's forms stay here. Forms you did not finish or that were not sent yet also stay, and wait until you sign in again with the same account.":
        'הטפסים של הקבוצה נשארים במכשיר. גם טפסים שלא סיימת למלא או שעוד לא נשלחו נשארים, ומחכים לכניסה הבאה עם אותו חשבון.',
    'Save as image': 'שמירה כתמונה',
    'Saved in Downloads': 'נשמר בתיקיית ההורדות',
    'Saved to the pictures on this phone': 'נשמר בתמונות של הטלפון',
    // V3 menu end
    // V3 sign-in
    'Sign up with Google': 'הרשמה עם Google',
    'With Google you do not need a password.': 'עם Google אין צורך בסיסמה.',
    'Team data and alliance picks.': 'נתוני קבוצות ובחירת בריתות',
    'The access code is not the right one for this team and role.':
        'קוד הגישה לא מתאים לקבוצה ולתפקיד שנבחרו.',
    'This name is already taken. Choose another name, or log in.':
        'השם כבר תפוס. אפשר לבחור שם אחר, או להתחבר.',
    'This Google account is already linked to an account. Log in with Google instead':
        'חשבון ה־Google הזה כבר מקושר לחשבון. אפשר להתחבר עם Google.',
    'No account is linked to this Google account yet. Create an account first: you can do that with Google too.':
        'עדיין אין חשבון שמקושר לחשבון ה־Google הזה. קודם יוצרים חשבון, ואפשר לעשות גם את זה עם Google.',
    'Google sign-in was not finished. Try again.':
        'ההתחברות עם Google לא הושלמה. אפשר לנסות שוב.',
    // V3 sign-in end
  };

  String? _translateDynamic(String value) {
    final v123 = _translateDynamicV123(value);
    if (v123 != null) return v123;
    final newAssignments = RegExp(r'^(\d+) new assignments$').firstMatch(value);
    if (newAssignments != null) {
      return '${newAssignments.group(1)} שיבוצים חדשים';
    }
    final savedAssignments =
        RegExp(r'^(\d+) assignments saved\.$').firstMatch(value);
    if (savedAssignments != null) {
      return '${savedAssignments.group(1)} שיבוצים נשמרו.';
    }
    final perRobot = RegExp(r'^(\d+)(?: \+ (\d+))? per robot: (\d+) matches$')
        .firstMatch(value);
    if (perRobot != null) {
      final both = [1, 2].map(perRobot.group).nonNulls.join(' + ');
      return '$both לכל רובוט: '
          '${perRobot.group(3)} משחקים';
    }
    final replaceAsk =
        RegExp(r'^Replace (\d+) current assignments\?$').firstMatch(value);
    if (replaceAsk != null) {
      return 'להחליף ${replaceAsk.group(1)} שיבוצים נוכחיים?';
    }
    final clearAsk =
        RegExp(r'^Clear (\d+) assignments(\?)?$').firstMatch(value);
    if (clearAsk != null) {
      return 'לנקות ${clearAsk.group(1)} שיבוצים${clearAsk.group(2) ?? ''}';
    }
    final unsent = RegExp(
      r'^(\d+) of your forms could not be sent and will be lost\. '
      r'Delete the account anyway\?$',
    ).firstMatch(value);
    if (unsent != null) {
      return '${unsent.group(1)} מהטפסים שלך לא נשלחו ויאבדו. '
          'למחוק את החשבון בכל זאת?';
    }
    final cleared = RegExp(r'^(\d+) assignments cleared\.$').firstMatch(value);
    if (cleared != null) return '${cleared.group(1)} שיבוצים נוקו.';
    final clearIntro = RegExp(
      r"^Removes your team's assignments in the (\d+) matches that have not "
      r'started yet\. Played matches and their forms stay\.$',
    ).firstMatch(value);
    if (clearIntro != null) {
      return 'מוחק את השיבוצים של הקבוצה ב-${clearIntro.group(1)} המשחקים שעוד לא התחילו. '
          'משחקים ששוחקו והטפסים שלהם נשארים.';
    }
    final presentPeople = RegExp(
      r'^Not enough people for 1 \+ 1 on all 6 robots \(12 people, 6 of them '
      r'Strategy or Leaders\)\. Here: (\d+) people, (\d+) of them Strategy or Leaders\.$',
    ).firstMatch(value);
    if (presentPeople != null) {
      return 'אין מספיק אנשים ל-1 + 1 על כל 6 הרובוטים (12 אנשים, 6 מהם אנשי אסטרטגיה או מנהלים). '
          'כאן: ${presentPeople.group(1)} אנשים, ${presentPeople.group(2)} מהם אנשי אסטרטגיה או מנהלים.';
    }
    final presentFtc = RegExp(
      r'^Not enough people for 1 \+ 1 on all 4 robots \(8 people, 4 of them '
      r'Strategy or Leaders\)\. Here: (\d+) people, (\d+) of them '
      r'Strategy or Leaders\.$',
    ).firstMatch(value);
    if (presentFtc != null) {
      return 'אין מספיק אנשים ל-1 + 1 על כל 4 הרובוטים (8 אנשים, 4 מהם אנשי אסטרטגיה או מנהלים). '
          'כאן: ${presentFtc.group(1)} אנשים, ${presentFtc.group(2)} מהם אנשי אסטרטגיה או מנהלים.';
    }
    final shortScouts = RegExp(
      r'^Not enough people: (\d+) match scout spots stay empty\.$',
    ).firstMatch(value);
    if (shortScouts != null) {
      return 'אין מספיק אנשים: ${shortScouts.group(1)} מקומות של סקאוטרים נשארים ריקים.';
    }
    final shortSupers = RegExp(
      r'^Not enough Strategy members: (\d+) Super Scout spots stay empty\.$',
    ).firstMatch(value);
    if (shortSupers != null) {
      return 'אין מספיק אנשי אסטרטגיה: ${shortSupers.group(1)} מקומות בסופר סקאוטינג נשארים ריקים.';
    }
    final outside = RegExp(
      r'^Team (\d+) is not an Israel District team\. '
      r'Only Israel District teams can be scouted\.$',
    ).firstMatch(value);
    if (outside != null) {
      return 'קבוצה ${outside.group(1)} לא בדיסטריקט הישראלי. '
          'אפשר לסקוט רק קבוצות מהדיסטריקט הישראלי.';
    }
    final unlisted = RegExp(r'^Team (\d+) \(not in list\)$').firstMatch(value);
    if (unlisted != null) {
      return 'קבוצה ${unlisted.group(1)} (לא ברשימה)';
    }
    final pitForms = RegExp(r'^(\d+) pit forms?$').firstMatch(value);
    if (pitForms != null) {
      return pitForms.group(1) == '1'
          ? 'טופס פיט אחד'
          : '${pitForms.group(1)} טפסי פיט';
    }
    final pitSummary = RegExp(r'^(\d+) of (\d+) teams scouted • (\d+) forms?$')
        .firstMatch(value);
    if (pitSummary != null) {
      return '${pitSummary.group(1)} מתוך ${pitSummary.group(2)} קבוצות '
          'נסרקו • ${pitSummary.group(3)} טפסים';
    }
    final selectedTeams =
        RegExp(r'^(\d+) of (\d+) teams selected$').firstMatch(value);
    if (selectedTeams != null) {
      return '${selectedTeams.group(1)} מתוך ${selectedTeams.group(2)} '
          'קבוצות נבחרו';
    }
    final createButton =
        RegExp(r'^Create competition \((\d+) teams?\)$').firstMatch(value);
    if (createButton != null) {
      return 'יצירת תחרות (${createButton.group(1)} קבוצות)';
    }
    final createFailed =
        RegExp(r'^Could not create the competition: (.*)$').firstMatch(value);
    if (createFailed != null) {
      return 'לא ניתן ליצור את התחרות: ${createFailed.group(1)}';
    }
    final pit = RegExp(r'^Pit Scouting • Team (\d+)$').firstMatch(value);
    if (pit != null) return 'פיט סקאוטינג • קבוצה ${pit.group(1)}';
    final practice = RegExp(r'^Practice (\d+)$').firstMatch(value);
    if (practice != null) return 'Practice ${practice.group(1)}';
    final qualification = RegExp(r'^Qualification (\d+)$').firstMatch(value);
    if (qualification != null) {
      return 'Qualification ${qualification.group(1)}';
    }
    final teamsRegistered =
        RegExp(r'^(\d+) registered teams$').firstMatch(value);
    if (teamsRegistered != null) {
      return '${teamsRegistered.group(1)} קבוצות רשומות';
    }
    final allianceScores = RegExp(
      r'^Red: (.*)  •  Blue: (.*?)(?:\nAssigned robot: (\d+))?$',
    ).firstMatch(value);
    if (allianceScores != null) {
      final assigned = allianceScores.group(3);
      return 'אדום: ${allianceScores.group(1)}  •  '
          'כחול: ${allianceScores.group(2)}'
          '${assigned == null ? '' : '\nהרובוט ששובץ: $assigned'}';
    }
    final assignedRobot = RegExp(r'^Assigned robot: (\d+)$').firstMatch(value);
    if (assignedRobot != null) {
      return 'הרובוט ששובץ: ${assignedRobot.group(1)}';
    }
    final rating = RegExp(r'^(.+) pts$').firstMatch(value);
    if (rating != null) return '${rating.group(1)} נק׳';
    final createAccount =
        RegExp(r'^Create (Scouter|Strategy|Leader) Account$').firstMatch(value);
    if (createAccount != null) {
      return 'יצירת חשבון ${_he[createAccount.group(1)]}';
    }
    final role = RegExp(r'^Role: (Scouter|Strategy|Leader)$').firstMatch(value);
    if (role != null) return 'תפקיד: ${_he[role.group(1)]}';
    final accessCode =
        RegExp(r'^(Scouter|Strategy|Leader) access code$').firstMatch(value);
    if (accessCode != null) {
      return 'קוד גישה ל${_he[accessCode.group(1)]}';
    }
    final count = RegExp(r'^(\d+) teams$').firstMatch(value);
    if (count != null) return '${count.group(1)} קבוצות';
    final fuels = RegExp(r'^(\d+) fuels?$').firstMatch(value);
    if (fuels != null) return '${fuels.group(1)} Fuel';
    final cycles = RegExp(r'^(\d+) cycles? completed$').firstMatch(value);
    if (cycles != null) {
      return cycles.group(1) == '1'
          ? 'סייקל אחד הושלם'
          : '${cycles.group(1)} סייקלים הושלמו';
    }
    for (final role in ['Scouter', 'Strategy', 'Leader']) {
      final prefix = '$role • ';
      if (value.startsWith(prefix)) {
        return '${_he[role]} • ${value.substring(prefix.length)}';
      }
    }
    final teamMatch = RegExp(r'^Team (\d+)(?: \((.*)\))?$').firstMatch(value);
    if (teamMatch != null) {
      final name = teamMatch.group(2);
      return name == null
          ? 'קבוצה ${teamMatch.group(1)}'
          : 'קבוצה ${teamMatch.group(1)} ($name)';
    }
    final quals = RegExp(r'^Quals (\d+)$').firstMatch(value);
    if (quals != null) return 'Qualification ${quals.group(1)}';
    final scouts = RegExp(r'^Scouts (\d+)$').firstMatch(value);
    if (scouts != null) return 'סקאוטינג ל-${scouts.group(1)}';
    final phase = RegExp(r'^Phase (\d) · (Active|Inactive)(?: · (.+))?$')
        .firstMatch(value);
    if (phase != null) {
      final head = 'שיפט ${phase.group(1)} · ${_he[phase.group(2)]}';
      final rest = phase.group(3);
      return rest == null ? head : '$head · ${text(rest)}';
    }
    final signInAs = RegExp(r'^Sign in as (.+)$').firstMatch(value);
    if (signInAs != null) return 'התחברות בתור ${signInAs.group(1)}';
    final teleopRow = RegExp(r'^Teleop · (Hub active|Hub inactive) · (.+)$')
        .firstMatch(value);
    if (teleopRow != null) {
      return 'Teleop · ${_he[teleopRow.group(1)]} · ${text(teleopRow.group(2)!)}';
    }
    final transitionRow = RegExp(r'^Transition · (.+)$').firstMatch(value);
    if (transitionRow != null) {
      return '${_he['Transition']} · ${text(transitionRow.group(1)!)}';
    }
    final foulsRow = RegExp(r'^Fouls · (.+)$').firstMatch(value);
    if (foulsRow != null) {
      return '${_he['Fouls']} · ${text(foulsRow.group(1)!)}';
    }
    final superScouts = RegExp(r'^Super Scouts (\d+)$').firstMatch(value);
    if (superScouts != null) {
      return 'סופר סקאוטינג ל-${superScouts.group(1)}';
    }
    final submitted =
        RegExp(r'^Already submitted \((\d+)\)$').firstMatch(value);
    if (submitted != null) return 'כבר נשלחו (${submitted.group(1)})';
    final endgameRow = RegExp(r'^Endgame · (.+)$').firstMatch(value);
    if (endgameRow != null) {
      return '${_he['Endgame']} · ${text(endgameRow.group(1)!)}';
    }
    final match = RegExp(r'^Match (\d+)$').firstMatch(value);
    if (match != null) return 'משחק ${match.group(1)}';
    return null;
  }

  /// V1.2.3 messages built with interpolation. Captured match titles,
  /// competition names and errors go through [text] as well.
  String? _translateDynamicV123(String value) {
    RegExpMatch? m(String pattern) => RegExp(pattern).firstMatch(value);

    // Sign-up steps (V1.2.4).
    final step = m(r'^Step (\d+) of (\d+)$');
    if (step != null) return 'שלב ${step.group(1)} מתוך ${step.group(2)}';

    // Sync badge.
    final badge = m(r'^(Offline|Problem|Syncing) \((\d+)\)$');
    if (badge != null) {
      const labels = {
        'Offline': 'לא מקוון',
        'Problem': 'בעיה',
        'Syncing': 'מסנכרן'
      };
      return '${labels[badge.group(1)]} (${badge.group(2)})';
    }
    final syncError = RegExp(
      r'^([\s\S]*)\n\nYour forms are safe on this device and will upload '
      r'automatically once this is fixed\.$',
    ).firstMatch(value);
    if (syncError != null) {
      return '${text(syncError.group(1)!)}\n\n'
          'הטפסים שלך שמורים במכשיר ויועלו אוטומטית ברגע שהבעיה תיפתר.';
    }

    // Form titles.
    final allForms = m(r'^All Submitted Forms \((\d+)\)$');
    if (allForms != null) return 'כל הטפסים שנשלחו (${allForms.group(1)})';
    // "Practice 2 • Team 1937": the match by its phase and number (V3.1.4).
    final named = m(r'^((?:Practice|Qualification) \d+|[A-Z]+ \d+-\d+)'
        r' • Team (\d+)( submitted & synced!)?$');
    if (named != null) {
      return '${text(named.group(1)!)} • קבוצה ${named.group(2)}'
          '${named.group(3) == null ? '' : ' נשלח וסונכרן!'}';
    }
    final matchTeam = m(r'^Match (\d+) • Team (\d+)$');
    if (matchTeam != null) {
      return 'משחק ${matchTeam.group(1)} • קבוצה ${matchTeam.group(2)}';
    }
    const formKinds = {
      'Super Scouting': 'סופר סקאוטינג',
      'Super scouting': 'סופר סקאוטינג',
      'Match scouting': 'סקאוטינג משחק',
      'Pit scouting': 'פיט סקאוטינג',
      'Pit Scouting': 'פיט סקאוטינג',
    };
    final kindTeam = m(
      r'^(Super Scouting|Super scouting|Match scouting|Pit scouting|'
      r'Pit Scouting) • Team (\d+)$',
    );
    if (kindTeam != null) {
      return '${formKinds[kindTeam.group(1)]} • קבוצה ${kindTeam.group(2)}';
    }
    final kindRow = m(r'^(Match|Super scouting|Pit scouting) • (.+)$');
    if (kindRow != null) {
      final head =
          kindRow.group(1) == 'Match' ? 'משחק' : formKinds[kindRow.group(1)];
      return '$head • ${kindRow.group(2)}';
    }
    final latest = m(r'^Team (\d+) • latest report$');
    if (latest != null) return 'קבוצה ${latest.group(1)} • הדוח האחרון';
    final leaderRow = m(r'^\[Match (\d+)\] Team (\d+) — (.*)$');
    if (leaderRow != null) {
      return '[משחק ${leaderRow.group(1)}] קבוצה ${leaderRow.group(2)} — '
          '${leaderRow.group(3)}';
    }
    final leaderSuperRow = m(r'^\[Super\] Team (\d+) — (.*)$');
    if (leaderSuperRow != null) {
      return '[סופר] קבוצה ${leaderSuperRow.group(1)} — '
          '${leaderSuperRow.group(2)}';
    }
    final leaderRowStats = m(
      r'^AUTO scored (.*); alliance fuels (.*) \| '
      r'Teleop scored (.*); alliance fuels (.*?)(?: \| (\d+)s)?$',
    );
    if (leaderRowStats != null) {
      final seconds = leaderRowStats.group(5);
      return 'AUTO: ניקוד ${leaderRowStats.group(1)}; '
          'לברית ${leaderRowStats.group(2)} | '
          'Teleop: ניקוד ${leaderRowStats.group(3)}; '
          'לברית ${leaderRowStats.group(4)}'
          '${seconds == null ? '' : ' | $seconds שנ׳'}';
    }
    final bps = m(r'^BPS (.*) \| Miss (.*)$');
    if (bps != null) return 'BPS ${bps.group(1)} | החטאות ${bps.group(2)}';

    // Match scouting.
    final resubmit = m(
      r'^You already submitted this match for Team (\d+)\. '
      r'Submitting again replaces your earlier form\.$',
    );
    if (resubmit != null) {
      return 'כבר שלחת את המשחק הזה עבור קבוצה ${resubmit.group(1)}. '
          'שליחה נוספת תחליף את הטופס הקודם.';
    }
    final rescouted = m(
      r'^You already scouted Team (\d+) in match (\d+)\. '
      r'Replace your earlier form\?$',
    );
    if (rescouted != null) {
      return 'כבר עשית סקאוטינג לקבוצה ${rescouted.group(1)} '
          'במשחק ${rescouted.group(2)}. להחליף את הטופס הקודם?';
    }
    final submitted = m(r'^Match (\d+) • Team (\d+) submitted & synced!$');
    if (submitted != null) {
      return 'משחק ${submitted.group(1)} • קבוצה ${submitted.group(2)} '
          'נשלח וסונכרן!';
    }
    final todo = m(r'^(\d+) matches are on your to-do list$');
    if (todo != null) {
      return todo.group(1) == '1'
          ? 'משחק אחד שצריך לעשות עליו סקאוט'
          : '${todo.group(1)} משחקים שצריך לעשות עליהם סקאוט';
    }
    final upNext = m(r'^Up next: (.+)$');
    if (upNext != null) return 'הבא בתור: ${text(upNext.group(1)!)}';
    final scouted = m(r'^(\d+) scouted$');
    if (scouted != null) return '${scouted.group(1)} נסרקו';

    // Super Scouting.
    final superExists = m(
      r'^You already wrote a Super Scouting report for Team (\d+) in (.+)\. '
      r'Replace it\?$',
    );
    if (superExists != null) {
      return 'כבר כתבת דוח סופר סקאוטינג לקבוצה ${superExists.group(1)} '
          'ב־${text(superExists.group(2)!)}. להחליף אותו?';
    }
    final superSaved =
        m(r'^Super Scouting for Team (\d+) \((.+)\) saved & synced!$');
    if (superSaved != null) {
      return 'הסופר סקאוטינג לקבוצה ${superSaved.group(1)} '
          '(${text(superSaved.group(2)!)}) נשמר וסונכרן!';
    }

    // Analytics.
    final teamLine2 = m(r'^Matches (\d+) • Driver (.+)/10$');
    if (teamLine2 != null) {
      return 'משחקים ${teamLine2.group(1)} • נהג ${teamLine2.group(2)}/10';
    }
    final teamLine = m(r'^Matches (\d+) • Super (\d+) • Driver (.+)/10$');
    if (teamLine != null) {
      return 'משחקים ${teamLine.group(1)} • סופר ${teamLine.group(2)} • '
          'נהג ${teamLine.group(3)}/10';
    }

    // Competitions.
    final needTeams = m(
      r'^A competition needs at least (\d+) teams \((\d+) chosen\)\.$',
    );
    if (needTeams != null) {
      return 'תחרות צריכה לפחות ${needTeams.group(1)} קבוצות '
          '(נבחרו ${needTeams.group(2)}).';
    }
    final chooseTeams = m(r'^Choose at least (\d+) teams \((\d+) chosen\)$');
    if (chooseTeams != null) {
      return 'בחרו לפחות ${chooseTeams.group(1)} קבוצות '
          '(נבחרו ${chooseTeams.group(2)})';
    }
    final saveChanges = m(r'^Save changes \((\d+) teams?\)$');
    if (saveChanges != null) {
      return 'שמירת השינויים (${saveChanges.group(1)} קבוצות)';
    }
    final createQuals =
        m(r'^Create competition \((\d+) teams?, (\d+) quals?\)$');
    if (createQuals != null) {
      return 'יצירת תחרות (${createQuals.group(1)} קבוצות, '
          '${createQuals.group(2)} משחקי Qualification)';
    }
    final created =
        m(r'^Competition created with (\d+) qualification matches$');
    if (created != null) {
      return 'התחרות נוצרה עם ${created.group(1)} משחקי Qualification';
    }
    final createdNoQuals = m(
      r'^Competition created, but the quals could not be generated \((.*)\)\. '
      r'Generate them from the Event tab\.$',
    );
    if (createdNoQuals != null) {
      return 'התחרות נוצרה, אבל לא הצלחנו ליצור את משחקי ה-Qualification '
          '(${text(createdNoQuals.group(1)!)}). צרו אותם מלשונית התחרות.';
    }
    final updated = m(
      r'^Competition updated\. The teams changed, so (\d+) new qualification '
      r'matches were generated$',
    );
    if (updated != null) {
      return 'התחרות עודכנה. הקבוצות השתנו, ולכן נוצרו '
          '${updated.group(1)} משחקי Qualification חדשים';
    }
    final updatedNoQuals = m(
      r'^Competition updated, but new quals could not be generated \((.*)\)\. '
      r'Generate them from the Event tab\.$',
    );
    if (updatedNoQuals != null) {
      return 'התחרות עודכנה, אבל לא הצלחנו ליצור משחקי Qualification חדשים '
          '(${text(updatedNoQuals.group(1)!)}). צרו אותם מלשונית התחרות.';
    }
    final competitionError =
        m(r'^Could not (create|update|delete) the competition: ([\s\S]*)$');
    if (competitionError != null) {
      const verbs = {'create': 'ליצור', 'update': 'לעדכן', 'delete': 'למחוק'};
      return 'לא ניתן ${verbs[competitionError.group(1)]} את התחרות: '
          '${text(competitionError.group(2)!)}';
    }
    final roleCodes = m(r'^Update (.+) \((\d+)\) role codes\.$');
    if (roleCodes != null) {
      return 'עדכון קודי התפקידים של ${roleCodes.group(1)} '
          '(${roleCodes.group(2)}).';
    }

    // Schedule.
    final replaceQuals = m(
      r"^This replaces all (\d+) qualification matches with a new random "
      r"schedule and removes your team's quals assignments for this "
      r'competition\. Forms already submitted are kept\.$',
    );
    if (replaceQuals != null) {
      return 'פעולה זו מחליפה את כל ${replaceQuals.group(1)} משחקי ה-Qualification '
          'בלוח אקראי חדש ומסירה את שיבוצי משחקי ה-Qualification של הקבוצה שלך בתחרות '
          'הזו. טפסים שכבר נשלחו נשמרים.';
    }
    final generated = m(r'^(\d+) qualification matches generated$');
    if (generated != null)
      return 'נוצרו ${generated.group(1)} משחקי Qualification';

    // Generic delete confirmation, last so it never hides a fuller pattern.
    final delete = m(r'^Delete (.+)\?$');
    if (delete != null) return 'למחוק את ${text(delete.group(1)!)}?';
    return null;
  }
}

/// Goes to the other language, and names it: "ENG" in Hebrew, "עבר" in
/// English.
class LocaleSwitchButton extends StatelessWidget {
  const LocaleSwitchButton({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: LocaleService.instance,
        builder: (context, _) {
          final service = LocaleService.instance;
          return IconButton(
            tooltip: service.text('Language'),
            onPressed: () => service.setLocale(
              service.isHebrew ? const Locale('en') : const Locale('he'),
            ),
            icon: Builder(
              builder: (context) => Row(
                mainAxisSize: MainAxisSize.min,
                textDirection: TextDirection.ltr,
                children: [
                  const Icon(Icons.language_rounded, size: 20),
                  const SizedBox(width: 3),
                  Text(
                    service.isHebrew ? 'ENG' : 'עבר',
                    maxLines: 1,
                    // It has to fit next to the event name.
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: IconTheme.of(context).color,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
}

/// Texts in one line, such as "Autonomous 16 · Passed 42".
extension InLine on Iterable<String> {
  /// In Hebrew every part is kept together (V3.2): English words and numbers
  /// next to each other would trade places.
  String inLine([String between = ' · ']) => LocaleService.instance.isHebrew
      ? [
          for (final part in this)
            '${RegExp('[\u0590-\u05FF]').hasMatch(part) ? '\u2067' : '\u2066'}'
                '$part\u2069',
        ].join(between)
      : join(between);
}
