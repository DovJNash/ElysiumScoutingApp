import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LocaleService extends ChangeNotifier {
  LocaleService._();
  static final instance = LocaleService._();

  static const String _prefsKey = 'elysium_locale';
  Locale _locale = const Locale('he');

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

  bool get _isHebrew => _locale.languageCode == 'he';

  static const Map<String, String> _he = {
    'Your sign-in has expired. Log out and log in again.':
        'פג תוקף ההתחברות. יש להתנתק ולהתחבר שוב.',
    'Your sign-in has expired. Log out and log in again':
        'פג תוקף ההתחברות. יש להתנתק ולהתחבר שוב.',
    'Only a Leader can do this.':
        'רק מנהל יכול לעשות את זה.',
    'Only a Leader can generate quals.':
        'רק מנהל יכול ליצור קוואלים.',
    'At least 5 characters, no spaces':
        'לפחות 5 תווים, בלי רווחים',
    'The password must be at least 5 characters.':
        'הסיסמה חייבת להכיל לפחות 5 תווים.',
    'The password cannot contain spaces.':
        'הסיסמה לא יכולה להכיל רווחים.',
    'Enter the access code your team Leader gave you.':
        'יש להזין את קוד הגישה שקיבלתם מראש הצוות.',
    'Leave a code empty to keep it. Scouters can only sign up once the Scouter code is set.':
        'השאירו קוד ריק כדי לא לשנות אותו. סקאוטרים יכולים להירשם רק אחרי שנקבע קוד סקאוטר.',
    'New Scouter code':
        'קוד סקאוטר חדש',
    'Codes are stored only on the server and are never bundled in the app.':
        'הקודים נשמרים רק בשרת ולעולם לא נכללים באפליקציה.',
    'Edit competition':
        'עריכת תחרות',
    'Delete competition':
        'מחיקת תחרות',
    'Edit or delete this competition':
        'עריכה או מחיקה של התחרות',
    'Competition updated':
        'התחרות עודכנה',
    'Competition deleted':
        'התחרות נמחקה',
    'Delete':
        'מחיקה',
    'Find a match or team number':
        'חיפוש לפי מספר משחק או קבוצה',
    'Hide matches I already scouted':
        'הסתרת משחקים שכבר עשיתי להם סקאוטינג',
    'No matches match your search.':
        'אין משחקים שמתאימים לחיפוש.',
    'Scouted':
        'בוצע',
    'You already scouted this robot':
        'כבר עשית סקאוטינג לרובוט הזה',
    'Choose the robot you are scouting':
        'בחרו את הרובוט שאתם עושים לו סקאוטינג',
    'No match schedule is available for this competition yet. Choose the robot and type the match number instead.':
        'עדיין אין לוח משחקים לתחרות הזו. בחרו את הרובוט והקלידו את מספר המשחק.',
    'The match after the last one you scouted':
        'המשחק שאחרי האחרון שעשית לו סקאוטינג',
    '1 match is on your to-do list':
        'משחק אחד ברשימת המשימות שלך',
    'Change robot':
        'החלפת רובוט',
    'Could not save the form. Check your answers and try again.':
        'לא הצלחנו לשמור את הטופס. בדקו את התשובות ונסו שוב.',
    'No competitions in this season yet.':
        'עדיין אין תחרויות בעונה הזו.',
    'Season':
        'עונה',
    'Show password':
        'הצגת הסיסמה',
    'Hide password':
        'הסתרת הסיסמה',
    'Submitted forms':
        'טפסים שנשלחו',
    'My Submitted Forms':
        'הטפסים ששלחתי',
    'Choose a match myself':
        'לבחור משחק בעצמי',
    'My to-do list':
        'רשימת המשימות שלי',
    'Choose a match myself: pick any competition, then the match and the robot.':
        'בחירת משחק בעצמי: בחרו תחרות, ואז את המשחק ואת הרובוט.',
    'Scout a match that is not on my list':
        'סקאוטינג למשחק שלא ברשימה שלי',
    'Continue with Google':
        'המשך עם Google',
    'Sign in faster next time?':
        'להתחבר מהר יותר בפעם הבאה?',
    'Your account is ready. You can also sign in with Google or with your fingerprint or face. You can change this later in your profile.':
        'החשבון שלך מוכן. אפשר גם להתחבר עם Google או עם טביעת אצבע או זיהוי פנים. אפשר לשנות את זה אחר כך בפרופיל.',
    'Not now':
        'לא עכשיו',
    'Fingerprint / face':
        'טביעת אצבע / פנים',
    'Link Google':
        'קישור Google',
    'Fingerprint / face sign-in is on':
        'ההתחברות עם טביעת אצבע / פנים הופעלה',
    'Link my Google account':
        'קישור חשבון ה־Google שלי',
    'Sign-in':
        'התחברות',
    'Sign in with fingerprint or face':
        'התחברות עם טביעת אצבע או פנים',
    'Uses the fingerprint or face already saved on this device.':
        'משתמש בטביעת האצבע או בזיהוי הפנים שכבר שמורים במכשיר.',
    'Nothing to set up on this device.':
        'אין מה להגדיר במכשיר הזה.',
    'Google account linked. You can now log in with Google.':
        'חשבון ה־Google קושר. אפשר להתחבר עכשיו עם Google.',
    'No account is linked to this Google account yet. Log in with your name and password, then link Google from your profile.':
        'עדיין אין חשבון שמקושר לחשבון ה־Google הזה. התחברו עם שם וסיסמה, ואז קשרו את Google מהפרופיל.',
    'Enter your name first.':
        'יש להזין קודם את השם.',
    'Transition':
        'מעבר',
    'Transition · Hub active for both alliances':
        'מעבר · ההאב פעיל לשתי הבריתות',
    'Did the robot play defense while the Hub was active?':
        'האם הרובוט שיחק הגנה כשההאב היה פעיל?',
    'Played defense':
        'שיחק הגנה',
    'Fouls':
        'עבירות',
    'Did the robot commit any fouls?':
        'האם הרובוט ביצע עבירות?',
    'Unsure':
        'לא בטוח',
    'Describe the fouls':
        'תיאור העבירות',
    'In a sentence: what happened and when...':
        'במשפט: מה קרה ומתי...',
    'Briefly describe the fouls.':
        'יש לתאר בקצרה את העבירות.',
    'Description':
        'תיאור',
    'To-do list':
        'רשימת משימות',
    'All done! Every assigned match has been submitted.':
        'הכול הושלם! כל המשחקים שהוקצו לך נשלחו.',
    'Match scouting':
        'סקאוטינג משחק',
    'This Strategy member can do match scouting or Super Scouting. Choose the type, then tap a robot.':
        'חבר אסטרטגיה יכול לבצע סקאוטינג משחק או סקאוטינג מתקדם. יש לבחור את הסוג ואז ללחוץ על רובוט.',
    'Official data comes from The Blue Alliance, so it is only available for TBA events, not for competitions created in the app.':
        'הנתונים הרשמיים מגיעים מ-The Blue Alliance, ולכן הם זמינים רק לאירועי TBA ולא לתחרויות שנוצרו באפליקציה.',
    'Choose the match you are watching':
        'בחירת המשחק שבו צופים',
    'Your assigned matches':
        'המשחקים שהוקצו לך',
    'All matches':
        'כל המשחקים',
    'Choose the robot to Super Scout':
        'בחירת הרובוט לסקאוטינג מתקדם',
    'Red alliance':
        'הברית האדומה',
    'Blue alliance':
        'הברית הכחולה',
    'Your assigned robot':
        'הרובוט שהוקצה לך',
    'Surrogate':
        'מחליף',
    'Match not listed? Enter its number':
        'המשחק לא ברשימה? הזינו את מספרו',
    'No match schedule is available for this competition yet.':
        'עדיין אין לוח משחקים לתחרות הזו.',
    'Qualification match number':
        'מספר משחק קוואל',
    'Generate quals':
        'יצירת קוואלים',
    'Regenerate quals':
        'יצירת קוואלים מחדש',
    'Generating quals...':
        'יוצר קוואלים...',
    'Regenerate quals?':
        'ליצור קוואלים מחדש?',
    'Regenerate':
        'יצירה מחדש',
    'No qualification matches generated yet.':
        'עדיין לא נוצרו משחקי קוואל.',
    '* surrogate: plays to fill the match, the result does not count for that team.':
        '* מחליף: משחק כדי להשלים את המשחק, והתוצאה לא נספרת לקבוצה הזו.',
    'SCOUTING SYSTEM': 'מערכת סקאוטינג',
    'LOG IN': 'כניסה',
    'SIGN UP': 'הרשמה',
    'Choose your team': 'בחירת הקבוצה שלך',
    'Israeli FRC teams — 2027 season': 'קבוצות FRC בישראל — עונת 2027',
    'Loading teams...': 'טוען קבוצות...',
    'No teams found. Try again later.': 'לא נמצאו קבוצות. נסו שוב מאוחר יותר.',
    'Team number': 'מספר קבוצה',
    'Team name': 'שם הקבוצה',
    'Team name (optional)': 'שם הקבוצה (לא חובה)',
    'Enter a valid team number.': 'יש להזין מספר קבוצה תקין.',
    'Continue with this team': 'המשך עם הקבוצה הזו',
    'Back to team list': 'חזרה לרשימת הקבוצות',
    'Can’t load or find your team? Enter it manually':
        'הקבוצה לא נטענת או לא נמצאה? הזן אותה ידנית',
    'e.g. 1937': 'לדוגמה, 1937',
    'e.g. Elysium': 'לדוגמה, אליסיום',
    'Team name could not be found. Please enter it manually.':
        'לא נמצא שם הקבוצה. יש להזין אותו ידנית.',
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
    'Live match data collection (access code)': 'איסוף נתונים בזמן משחק (נדרש קוד)',
    'Super scouting & analytics (access code)':
        'סקאוטינג מתקדם וניתוח נתונים (נדרש קוד)',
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
        'יש לבקש ממוביל הקבוצה את הקוד הייעודי לקבוצה',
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
    'Enter a valid match number first.': 'יש להזין תחילה מספר משחק תקין.',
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
    'Pit': 'סקאוטינג פיט',
    'Super Scouting': 'סקאוטינג מתקדם',
    'Match Scouting': 'סקאוטינג משחק',
    'My Submissions': 'הטפסים שלי',
    'My Reports': 'הדוחות שלי',
    'Log Out': 'יציאה',
    'Competition': 'תחרות',
    'Select Competition': 'בחירת תחרות',
    'Select Competition for Super Scouting': 'בחירת תחרות לסקאוטינג מתקדם',
    'Select Competition for Pit Scouting': 'בחירת תחרות לסקאוטינג פיט',
    'Search team number or name': 'חיפוש לפי מספר קבוצה או שם',
    'Competitions': 'תחרויות',
    'Next': 'הבא',
    'Submit': 'שליחה',
    'Submitting...': 'שולח...',
    'Change Team': 'החלפת קבוצה',
    'Match Setup': 'הגדרת משחק',
    'Autonomous': 'אוטונומי',
    'Teleop & Zones': 'טלאופ ואזורים',
    'Left': 'שמאל',
    'Center': 'מרכז',
    'Right': 'ימין',
    'No Show': 'לא הופיע',
    'Left Lane': 'מסלול שמאלי',
    'Center Lane': 'מסלול מרכזי',
    'Right Lane': 'מסלול ימני',
    'Did Not Exit': 'לא יצא',
    'Starting Position': 'עמדת התחלה',
    'Left bump': 'באמפ ימין',
    'Right bump': 'באמפ שמאל',
    'Exit Path': 'מסלול יציאה',
    'AUTONOMOUS PERIOD': 'שלב אוטונומי',
    'Auto Game Pieces Scored': 'משחקים שנצברו באוטונומי',
    'How Many Fuels Passed to Alliance Zone':
        'כמה פיולים הרובוט העביר לאזור הברית',
    'Teleop Game Pieces Scored': 'משחקים שנצברו בטלאופ',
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
    'Auto vs Teleop Scoring (top teams)':
        'ניקוד אוטונומי וטלאופ (קבוצות מובילות)',
    'Overall Rating (top 10)': 'דירוג כללי (10 המובילות)',
    'Scoring & Alliance-Zone Fuel Telemetry (averages)':
        'נתוני ניקוד והעברת פיול לאזור הברית (ממוצעים)',
    'Shooting rate (BPS)': 'קצב ירי (כדורים לשנייה)',
    'Shooting mechanics': 'מנגנון ירי',
    'Missed shots': 'החטאות',
    'Fuel passing to alliance zone': 'העברת פיול לאזור הברית',
    'Driver skills': 'מיומנות נהג',
    'Driving technique': 'טכניקת נהיגה',
    'Defensive style': 'סגנון הגנה',
    'Autonomous Operation & Routine': 'פעולה ושגרה אוטונומית',
    'Estimated Shooting Rate (Balls Per Second)':
        'קצב ירי משוער (כדורים לשנייה)',
    'Shooting Mechanics & Capabilities': 'מנגנון ירי ויכולות',
    'Percentage of Missed Shots (%)': 'אחוז החטאות (%)',
    'Fuel Passing / Alliance Zone Mechanism': 'העברת פיול / מנגנון אזור הברית',
    'Robot Storage Capacity': 'קיבולת אחסון הרובוט',
    'Robot Limitations / Constraints': 'מגבלות הרובוט',
    'Driver Skill Assessment (Strengths & Weaknesses)':
        'הערכת מיומנות הנהג (חוזקות וחולשות)',
    'Penalties & Foul Tendencies': 'עבירות ונטייה לעבירות',
    'Speed When Crossing the "Bump"': 'מהירות במעבר מעל המכשול',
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
    'No cross-competition team data yet.':
        'עדיין אין נתוני קבוצות מכל התחרויות.',
    'No forms for this event.': 'אין טפסים לתחרות זו.',
    'No scouted matches for this competition yet.':
        'עדיין לא נסרקו משחקים בתחרות זו.',
    'No Super Scouting reports for this competition yet.':
        'אין עדיין דוחות סקאוטינג מתקדם לתחרות זו.',
    'Scout Performance Rankings': 'דירוג ביצועי סקאוטרים',
    'Overall Team Rankings': 'דירוג קבוצות כללי',
    'All Submitted Forms': 'כל הטפסים שנשלחו',
    'Delete form': 'מחיקת טופס',
    'Delete this form?': 'למחוק את הטופס?',
    'It will be removed for everyone.': 'הטופס יימחק עבור כולם.',
    'Close': 'סגירה',
    'Retry now': 'ניסיון נוסף',
    'Sync problem': 'בעיה בסנכרון',
    'Team': 'קבוצה',
    'Auto Shot': 'קליעות אוטונומיות',
    'Auto Fuel': 'פיול אוטונומי',
    'Tele Shot': 'קליעות טלאופ',
    'Tele Fuel': 'פיול טלאופ',
    'Est BPS': 'קצב ירי משוער',
    'Miss %': 'אחוז החטאות',
    'Alliance': 'ברית',
    'Neutral': 'ניטרלי',
    'Opponent': 'יריב',
    'Doing Def': 'הגנה',
    'Stand Def': 'עמידות בהגנה',
    'Driver': 'נהג',
    'Capacity': 'קיבולת',
    'Bump': 'מעבר מכשול',
    'Defense': 'הגנה',
    'Limitations': 'מגבלות',
    'Penalties': 'עבירות',
    'Load': 'טעינה',
    'No schedule loaded': 'לוח המשחקים לא נטען',
    'Pit Scouting': 'סקאוטינג פיט',
    'Autonomous types': 'סוגי אוטונומי',
    'What the team does well': 'החוזקות של הקבוצה',
    'What is difficult for the team': 'האתגרים של הקבוצה',
    'How the team plays defense': 'סגנון ההגנה של הקבוצה',
    'How is the team different': 'במה הקבוצה מיוחדת',
    'Other notes': 'הערות נוספות',
    'Submit Pit Scouting': 'שליחת סקאוטינג פיט',
    'Submit Super Scouting': 'שליחת סקאוטינג מתקדם',
    'Select another team': 'בחירת קבוצה אחרת',
    'Replace': 'החלפה',
    'Already submitted': 'כבר נשלח',
    'Report already exists': 'הדוח כבר קיים',
    'Form time': 'משך מילוי הטופס',
    'Synced': 'מסונכרן',
    'Waiting for internet': 'ממתין לחיבור לאינטרנט',
    'Match Schedule': 'לוח משחקים',
    'Qualification': 'קוואל',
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
    'Pit scouting data': 'נתוני סקאוטינג פיט',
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
        'סיסמה חדשה (השאר ריק כדי לשמור על הקיימת)',
    'Save changes': 'שמירת שינויים',
    'Profile updated': 'הפרופיל עודכן',
    'App preferences': 'העדפות היישום',
    'Dark mode': 'מצב כהה',
    'App language': 'שפת היישום',
    'Log out': 'יציאה',
    'Your submitted forms': 'הטפסים ששלחת',
    'No forms submitted yet.': 'עדיין לא נשלחו טפסים.',
    'Delete account': 'מחיקת חשבון',
    'This permanently deletes your account and all scouting forms you submitted. This cannot be undone.':
        'פעולה זו מוחקת לצמיתות את החשבון ואת כל טפסי הסקאוטינג ששלחת. אי אפשר לבטל אותה.',
    'Did the robot show up to the match?': 'האם הרובוט הגיע למשחק?',
    'Yes': 'כן',
    'No': 'לא',
    'Selecting No will submit this match with empty gameplay values and a note that the robot did not show up.':
        'בחירה ב״לא״ תשלח את הטופס עם שדות משחק ריקים והערה שהרובוט לא הגיע.',
    'Robot exit path': 'מסלול יציאת הרובוט',
    'Tap where the robot exited the blue alliance zone.':
        'יש לבחור היכן הרובוט יצא מאזור הברית הכחולה.',
    'Tap the robot starting location in the blue alliance zone.':
        'יש לבחור את נקודת ההתחלה של הרובוט באזור הברית הכחולה.',
    'No selection': 'לא נבחר',
    'Field photo missing; showing schematic.':
        'תמונת המגרש חסרה; מוצגת סכימה חלופית.',
    'Left trench': 'טראנצ שמאל',
    'Hub': 'האב',
    'Right trench': 'טראנצ ימין',
    'None': 'ללא',
    'How many fuels did the robot shoot?': 'כמה פיולים הרובוט ירה?',
    'How many fuels did the robot shoot? (range)':
        'כמה פיולים הרובוט ירה? (טווח)',
    'How many cycles did the robot do?': 'כמה סייקלים הרובוט ביצע?',
    'How many fuels did the robot deliver?': 'כמה פיולים הרובוט העביר?',
    'How many fuels did the robot deliver? (range)':
        'כמה פיולים הרובוט העביר? (טווח)',
    'How fast was the robot intake?': 'מה הייתה מהירות איסוף הפיולים?',
    'How fast was the intake?': 'מה הייתה מהירות האיסוף?',
    'Autonomous fuels shot (range)': 'טווח כמות הפיולים שנורו באוטונומי',
    'Autonomous fuels delivered (range)': 'טווח כמות הפיולים שהועברו באוטונומי',
    'Climb time (seconds)': 'זמן טיפוס (בשניות)',
    'Autonomous Exit Path': 'מסלול יציאה באוטונומי',
    'Shooting While Moving': 'ירי תוך כדי תנועה',
    'Climb Capability': 'יכולת טיפוס',
    'Overall autonomous performance': 'ביצועי האוטונומי הכלליים',
    'Can the robot shoot while moving?': 'האם הרובוט יכול לירות תוך כדי תנועה?',
    'How accurate is the robot shooting?': 'מה דיוק הירי של הרובוט?',
    'Overall teleop performance': 'ביצועי הטלאופ הכלליים',
    'Did the robot play defense?': 'האם הרובוט שיחק הגנה?',
    'How good was the robot in defense?': 'עד כמה הרובוט היה טוב בהגנה?',
    'Did the robot deal with defense?': 'האם הרובוט התמודד עם הגנה?',
    'How good was the robot at dealing with defense?':
        'עד כמה הרובוט התמודד היטב עם הגנה?',
    'How good was the driver?': 'עד כמה הנהג היה טוב?',
    'Did the robot climb?': 'האם הרובוט טיפס?',
    'Climb level': 'רמת טיפוס',
    'How many seconds did the robot take to climb?':
        'כמה שניות נדרשו לרובוט לטפס?',
    'Notes about the match': 'הערות על המשחק',
    'Add notes about the robot or match...':
        'הוספת הערות על הרובוט או המשחק...',
    '0–19 fuels; use this lowest band for roughly 10 or fewer.':
        '0–19 פיולים; יש לבחור בטווח הנמוך הזה עבור כ-10 פיולים או פחות.',
    '20–49 fuels (20+).': '20–49 פיולים (20 ומעלה).',
    '50–74 fuels (50+).': '50–74 פיולים (50 ומעלה).',
    '75–99 fuels.': '75–99 פיולים.',
    '100–124 fuels.': '100–124 פיולים.',
    '125–149 fuels.': '125–149 פיולים.',
    '150–174 fuels.': '150–174 פיולים.',
    '175–199 fuels.': '175–199 פיולים.',
    '200–224 fuels.': '200–224 פיולים.',
    '225–249 fuels.': '225–249 פיולים.',
    '250 or more fuels.': '250 פיולים או יותר.',
    'Over 6 seconds per fuel from first contact to secured; frequent misses or driver resets.':
        'מעל 6 שניות ממגע בפיול ועד קליטתו; יש החטאות רבות או איפוסי נהג.',
    '5–6 seconds per fuel; usually needs a pause or reposition before the next pickup.':
        '5–6 שניות לפיול; לרוב נדרשת עצירה או התאמה מחדש לפני האיסוף הבא.',
    '4–5 seconds per fuel; pickup succeeds, but the robot often slows its route.':
        '4–5 שניות לפיול; האיסוף מצליח אך הרובוט מאט לעיתים קרובות.',
    '3–4 seconds per fuel; steady pickup with occasional hesitation or a missed piece.':
        '3–4 שניות לפיול; איסוף יציב עם היסוס או החטאה מדי פעם.',
    '2–3 seconds per fuel; consistent pickup while maintaining a controlled route.':
        '2–3 שניות לפיול; איסוף עקבי תוך שמירה על מסלול מבוקר.',
    '1.5–2 seconds per fuel; quick pickup with only brief alignment corrections.':
        '1.5–2 שניות לפיול; איסוף מהיר עם תיקוני יישור קצרים בלבד.',
    '1–1.5 seconds per fuel; fast pickup with little interruption to the cycle.':
        '1–1.5 שניות לפיול; איסוף מהיר עם הפרעה מועטה לסייקל.',
    '0.75–1 second per fuel; very rapid pickup, usually without stopping.':
        '0.75–1 שנייה לפיול; איסוף מהיר מאוד, בדרך כלל ללא עצירה.',
    '0.5–0.75 seconds per fuel; near-continuous intake with rare hesitation.':
        '0.5–0.75 שניות לפיול; איסוף כמעט רציף עם היסוס נדיר.',
    'Under 0.5 seconds per fuel; fuel is secured almost immediately on contact.':
        'פחות מ-0.5 שניות לפיול; הפיול נקלט כמעט מיד במגע.',
    'No useful teleop contribution; no reliable scoring or field task was observed.':
        'אין תרומה שימושית בטלאופ; לא נצפו ניקוד אמין או ביצוע משימה.',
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
    '1. Pre-Match':
        '1. לפני המשחק',
    '2. Autonomous':
        '2. אוטונומי',
    '3. Teleop + Endgame':
        '3. טלאופ + אנדגיים',
    'Right Trench':
        'טראנצ ימין',
    'Left Trench':
        'טראנצ שמאל',
    'Right Bump':
        'באמפ ימין',
    'Left Bump':
        'באמפ שמאל',
    'Outpost':
        'אאוטפוסט',
    'Depot':
        'דיפו',
    'Delivery':
        'העברה',
    'Collected balls only':
        'רק איסוף פיולים',
    'Nothing':
        'כלום',
    'Inactive':
        'לא פעיל',
    'Active':
        'פעיל',
    'Endgame':
        'אנדגיים',
    'Transition, Inactive, Active, Inactive, Active, Endgame':
        'מעבר, לא פעיל, פעיל, לא פעיל, פעיל, אנדגיים',
    'Transition, Active, Inactive, Active, Inactive, Endgame':
        'מעבר, פעיל, לא פעיל, פעיל, לא פעיל, אנדגיים',
    'Field image could not be loaded.':
        'לא ניתן לטעון את תמונת המגרש.',
    'Tap the area where the robot started the match.':
        'יש ללחוץ על האזור שבו הרובוט התחיל את המשחק.',
    'Tap the robot starting position on the field image.':
        'יש לבחור את עמדת ההתחלה של הרובוט בתמונת המגרש.',
    'Did the robot alliance win the autonomous period?':
        'האם הברית של הרובוט ניצחה בשלב האוטונומי?',
    'Did the robot move during the autonomous period?':
        'האם הרובוט זז במהלך שלב האוטונומי?',
    'Number of cycles':
        'מספר סייקלים',
    'Number of balls shot by the robot':
        'מספר הפיולים שהרובוט ירה',
    'Did the robot collect balls during the autonomous period?':
        'האם הרובוט אסף פיולים במהלך שלב האוטונומי?',
    'Where did the robot collect balls from?':
        'מאיפה הרובוט אסף פיולים?',
    'Select all that apply.':
        'ניתן לבחור כמה אפשרויות.',
    'Alliance won autonomous: the order is':
        'הברית ניצחה באוטונומי: סדר השלבים הוא',
    'Alliance did not win autonomous: the order is':
        'הברית לא ניצחה באוטונומי: סדר השלבים הוא',
    'Did the robot score during this phase?':
        'האם הרובוט הבקיע בשלב הזה?',
    'How many balls were shot?':
        'כמה פיולים נורו?',
    'Where were the balls collected from?':
        'מאיפה נאספו הפיולים?',
    'Did the robot face defense?':
        'האם הרובוט התמודד עם הגנה?',
    'How well did the robot handle the defense?':
        'עד כמה הרובוט התמודד טוב עם ההגנה?',
    'What did the robot do during this phase?':
        'מה הרובוט עשה בשלב הזה?',
    'How effective was the defense?':
        'עד כמה ההגנה הייתה אפקטיבית?',
    'How many balls were delivered?':
        'כמה פיולים הועברו?',
    'What did the robot do during the Endgame?':
        'מה הרובוט עשה באנדגיים?',
    'Shot balls':
        'ירי פיולים',
    'Alliance won autonomous':
        'הברית ניצחה באוטונומי',
    'Teleop order':
        'סדר שלבי הטלאופ',
    'Auto: robot moved':
        'אוטונומי: הרובוט זז',
    'Auto: cycles':
        'אוטונומי: סייקלים',
    'Auto: balls shot':
        'אוטונומי: פיולים שנורו',
    'Auto: collected balls':
        'אוטונומי: איסוף פיולים',
    'Auto: collected from':
        'אוטונומי: נאסף מ',
    'Auto: climbed':
        'אוטונומי: טיפוס',
    'Auto: climb level':
        'אוטונומי: רמת טיפוס',
    'Scored':
        'הבקיע',
    'Balls shot':
        'פיולים שנורו',
    'Collected from':
        'נאסף מ',
    'Faced defense':
        'התמודד עם הגנה',
    'Handling of defense':
        'התמודדות עם הגנה',
    'Action':
        'פעולה',
    'Defense effectiveness':
        'אפקטיביות ההגנה',
    'Balls delivered':
        'פיולים שהועברו',
    'Climbed':
        'טיפס',
    'Choose a match, then tap the robot this person should scout in it. Unassigned matches stay hidden from that account.':
        'בחרו משחק ואז לחצו על הרובוט שהאדם הזה צריך לסקאוטל בו. משחקים שלא הוקצו נשארים מוסתרים מהחשבון.',
    'Assigned (no robot)':
        'הוקצה (ללא רובוט)',
    'Tap to choose a robot':
        'לחצו כדי לבחור רובוט',
    'The match schedule is not available yet.':
        'לוח המשחקים עדיין לא זמין.',
    'Which robot do you scout?':
        'איזה רובוט אתם מסקאוטים?',
    'Tap a match to start scouting the outlined robot.':
        'לחצו על משחק כדי להתחיל לסקאוטל את הרובוט המסומן.',
    'No matches have been assigned to you in this competition.':
        'לא הוקצו לכם משחקים בתחרות הזו.',
    'Does the robot shoot?':
        'האם הרובוט יורה?',
    'Shooting rate (balls per second)':
        'קצב ירי (פיולים בשנייה)',
    'Shooting accuracy':
        'דיוק ירי',
    'Shooting while moving':
        'ירי בתנועה',
    'Shooting details (optional)':
        'פרטי ירי (אופציונלי)',
    'In a sentence: mechanism, range, anything unusual...':
        'במשפט: מנגנון, טווח, כל דבר חריג...',
    'Collection speed':
        'מהירות איסוף',
    'Does the robot climb?':
        'האם הרובוט מטפס?',
    'Times the robot emptied its container':
        'כמה פעמים הרובוט רוקן את המכל',
    'Does the robot switch to a defensive role?':
        'האם הרובוט עובר לתפקיד הגנה?',
    'How does it play defense?':
        'איך הוא משחק הגנה?',
    'In a sentence or two: when it switches and how effective it is...':
        'במשפט או שניים: מתי הוא עובר ומה היעילות שלו...',
    'Does the robot face defense?':
        'האם הרובוט מתמודד עם הגנה?',
    'How does it deal with defense?':
        'איך הוא מתמודד עם הגנה?',
    'In a sentence or two: does it get stuck, escape, adapt...':
        'במשפט או שניים: האם הוא נתקע, מתחמק, מסתגל...',
    'How is the robot driving?':
        'איך הנהיגה של הרובוט?',
    'Did the robot break?':
        'האם הרובוט התקלקל?',
    'What broke?':
        'מה התקלקל?',
    'In a sentence: what failed and when...':
        'במשפט: מה נכשל ומתי...',
    'Slow: about 2–5 balls per second.':
        'איטי: כ-2–5 פיולים בשנייה.',
    'Moderate: about 5–8 balls per second.':
        'בינוני: כ-5–8 פיולים בשנייה.',
    'Good: about 8–11 balls per second.':
        'טוב: כ-8–11 פיולים בשנייה.',
    'Fast: about 11–14 balls per second.':
        'מהיר: כ-11–14 פיולים בשנייה.',
    'Very fast: 14 or more balls per second.':
        'מהיר מאוד: 14 פיולים בשנייה ומעלה.',
    'Rarely scores: most shots miss (under about 20% go in).':
        'כמעט לא קולע: רוב הירי מחטיא (פחות מכ-20% נכנסים).',
    'Low accuracy: about 20–40% of the shots go in.':
        'דיוק נמוך: כ-20–40% מהירי נכנס.',
    'Mixed: about 40–60% of the shots go in.':
        'מעורב: כ-40–60% מהירי נכנס.',
    'Good: about 60–80% of the shots go in.':
        'טוב: כ-60–80% מהירי נכנס.',
    'Excellent: more than 80% of the shots go in.':
        'מצוין: מעל 80% מהירי נכנס.',
    'Cannot shoot while moving: it has to stop first.':
        'לא יכול לירות בתנועה: חייב לעצור קודם.',
    'Tries to shoot while moving but almost always misses.':
        'מנסה לירות בתנועה אבל כמעט תמיד מחטיא.',
    'Hits some shots while driving slowly.':
        'קולע חלק מהירי בנסיעה איטית.',
    'Reliable shots while driving at a moderate speed.':
        'ירי אמין בנסיעה במהירות בינונית.',
    'Accurate even while driving at full speed.':
        'מדויק גם בנסיעה במהירות מלאה.',
    'Very slow: takes a long time to pick up even a few balls.':
        'איטי מאוד: לוקח הרבה זמן לאסוף אפילו כמה פיולים.',
    'Slow: needs several seconds and good positioning to fill up.':
        'איטי: צריך כמה שניות ומיקום טוב כדי להתמלא.',
    'Average: picks balls up steadily without losing much time.':
        'ממוצע: אוסף פיולים בקצב יציב בלי לבזבז הרבה זמן.',
    'Fast: fills up quickly while driving through the balls.':
        'מהיר: מתמלא מהר תוך כדי נסיעה דרך הפיולים.',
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
    'Shooting':
        'ירי',
    'Shooting details':
        'פרטי ירי',
    'Climbing':
        'טיפוס',
    'Times the container was emptied':
        'כמה פעמים המכל רוקן',
    'Switches to a defensive role':
        'עובר לתפקיד הגנה',
    'Defensive role details':
        'פרטי תפקיד ההגנה',
    'Faces defense':
        'מתמודד עם הגנה',
    'Facing defense details':
        'פרטי ההתמודדות עם הגנה',
    'Driving':
        'נהיגה',
    'Robot broke':
        'הרובוט התקלקל',
    'Breakage details':
        'פרטי התקלה',
    'Number of balls in the container':
        'מספר הפיולים במכל',
    'How many balls the container holds, and how they are loaded...':
        'כמה פיולים המכל מחזיק ואיך הם נטענים...',
    'BPS (balls per second)':
        'BPS (פיולים בשנייה)',
    'How fast the robot shoots, burst and sustained...':
        'כמה מהר הרובוט יורה, בפרץ וברצף...',
    'How accurate the robot is, and how it was measured...':
        'כמה הרובוט מדויק ואיך זה נמדד...',
    'Shooting accuracy: distance':
        'דיוק ירי: מרחק',
    'From which distances it shoots, and how accurate it is from each...':
        'מאילו מרחקים הוא יורה ומה הדיוק מכל מרחק...',
    'Shooting accuracy: while moving':
        'דיוק ירי: בתנועה',
    'Whether it shoots while driving, and how accurate it is...':
        'האם הוא יורה תוך כדי נסיעה ומה הדיוק...',
    'Climbing (which stages)':
        'טיפוס (אילו שלבים)',
    'Which levels it can climb (L1, L2, L3) and how reliably...':
        'אילו רמות הוא מטפס (L1, L2, L3) ובאיזו אמינות...',
    'Crossing the bump / trench':
        'חציית הבאמפ / הטראנצ׳',
    'Which of them it can cross, how fast, and any risk...':
        'איזה מהם הוא יכול לחצות, באיזו מהירות ואם יש סיכון...',
    'Autonomous type':
        'סוג אוטונומי',
    'Describe the autonomous routines, paths and reliability...':
        'תארו את שגרות האוטונומי, המסלולים והאמינות...',
    'Scouting data':
        'נתוני סקאוטינג',
    'Official data':
        'נתונים רשמיים',
    'Official ranking':
        'דירוג רשמי',
    'Source: The Blue Alliance':
        'מקור: The Blue Alliance',
    'Showing the last saved copy.':
        'מוצג העותק האחרון ששמור.',
    '* Extra statistic reported by The Blue Alliance.':
        '* נתון נוסף שמדווח על ידי The Blue Alliance.',
    'Retry':
        'נסו שוב',
    'The Blue Alliance has no ranking for this competition yet.':
        'ל-The Blue Alliance אין עדיין דירוג לתחרות הזו.',
    'Could not load the official ranking. Check your internet connection.':
        'לא ניתן לטעון את הדירוג הרשמי. בדקו את החיבור לאינטרנט.',
    'The official ranking is not available yet. It appears once qualification matches have been played.':
        'הדירוג הרשמי עדיין לא זמין. הוא מופיע לאחר שמשחקי הקוואל נערכו.',
    'Home':
        'בית',
    'Refresh TBA data':
        'רענון נתוני TBA',
    'TBA data refreshed.':
        'נתוני TBA רועננו.',
    'Could not reach The Blue Alliance. Showing the saved data.':
        'לא ניתן להתחבר ל-The Blue Alliance. מוצגים הנתונים השמורים.',
    'Leave this form?':
        'לעזוב את הטופס?',
    'The answers you entered for this match will be lost.':
        'התשובות שהזנתם למשחק הזה יאבדו.',
    'Leave':
        'עזיבה',
    'Go back to the start?':
        'לחזור להתחלה?',
    'A form you have not submitted yet will be lost.':
        'טופס שעוד לא נשלח יאבד.',
    'Go back':
        'חזרה',
    'No competitions found for this season.':
        'לא נמצאו תחרויות לעונה הזו.',
    'Choose another season to see its data.':
        'בחרו עונה אחרת כדי לראות את הנתונים שלה.',
    'Loading...':
        'טוען...',
    'Drive type':
        'סוג הנעה',
    'Tank':
        'טנק',
    'Swerve':
        'סוורב',
    'Which swerve type?':
        'איזה סוג סוורב?',
    'Module or brand, for example MK4i, MAXSwerve...':
        'מודול או יצרן, למשל MK4i, MAXSwerve...',
    'Drive motors':
        'מנועי הנעה',
    'Kraken':
        'קראקן',
    'NEO':
        'NEO',
    'Falcon':
        'פלקון',
    'Intake locations':
        'מיקומי איסוף',
    'Floor':
        'רצפה',
    'Shooter type':
        'סוג מערכת ירי',
    'Single':
        'יחיד',
    'Double':
        'כפול',
    'Wide':
        'רחב',
    'Turret':
        'צריחון',
    'Conveyance / transport mechanism':
        'מנגנון העברה / הובלה',
    'Spindle':
        'ספינדל',
    'Rollers':
        'רולרים',
    'Belts':
        'רצועות',
    'Conveyance details':
        'פרטי מנגנון ההעברה',
    'Other mechanisms, how it is built...':
        'מנגנונים נוספים, איך הוא בנוי...',
    'Can cross the bump':
        'יכול לעבור על הבאמפ',
    'Can pass under the trench':
        'יכול לעבור מתחת לטראנצ׳',
  };

  String? _translateDynamic(String value) {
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
    if (pit != null) return 'סקאוטינג פיט • קבוצה ${pit.group(1)}';
    final qualification = RegExp(r'^Qualification (\d+)$').firstMatch(value);
    if (qualification != null) {
      return 'קוואל ${qualification.group(1)}';
    }
    final teamsRegistered =
        RegExp(r'^(\d+) registered teams$').firstMatch(value);
    if (teamsRegistered != null) {
      return '${teamsRegistered.group(1)} קבוצות רשומות';
    }
    final formStats = RegExp(
      r'^Sessions (\d+) • Accuracy ([^•]+) • Avg (\d+)s(.*)$',
    ).firstMatch(value);
    if (formStats != null) {
      return 'מפגשים ${formStats.group(1)} • דיוק ${formStats.group(2)} • '
          'ממוצע ${formStats.group(3)} שנ׳${formStats.group(4)}';
    }
    final allianceScores =
        RegExp(r'^Red: (.*)  •  Blue: (.*)$').firstMatch(value);
    if (allianceScores != null) {
      return 'אדום: ${allianceScores.group(1)}  •  כחול: ${allianceScores.group(2)}';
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
    if (fuels != null) return '${fuels.group(1)} פיולים';
    final cycles = RegExp(r'^(\d+) cycles completed$').firstMatch(value);
    if (cycles != null) return '${cycles.group(1)} סייקלים הושלמו';
    final matches =
        RegExp(r'^(\d+) matches across competitions$').firstMatch(value);
    if (matches != null) {
      return '${matches.group(1)} משחקים מכל התחרויות';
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
    if (quals != null) return 'קוואל ${quals.group(1)}';
    final scouts = RegExp(r'^Scouts (\d+)$').firstMatch(value);
    if (scouts != null) return 'סקאוטינג ל-${scouts.group(1)}';
    final phase =
        RegExp(r'^Phase (\d) · (Active|Inactive)(?: · (.+))?$').firstMatch(value);
    if (phase != null) {
      final head = 'שלב ${phase.group(1)} · ${_he[phase.group(2)]}';
      final rest = phase.group(3);
      return rest == null ? head : '$head · ${text(rest)}';
    }
    final signInAs = RegExp(r'^Sign in as (.+)$').firstMatch(value);
    if (signInAs != null) return 'התחברות בתור ${signInAs.group(1)}';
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
      return 'סקאוטינג מתקדם ל-${superScouts.group(1)}';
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
}

class LocaleSwitchButton extends StatelessWidget {
  const LocaleSwitchButton({super.key});

  @override
  Widget build(BuildContext context) {
    final service = LocaleService.instance;
    return IconButton(
      tooltip: service.text('Language'),
      onPressed: () => service.setLocale(
        service.isHebrew ? const Locale('en') : const Locale('he'),
      ),
      icon: const Icon(Icons.language_rounded),
    );
  }
}
