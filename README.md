# Security Shield 0.7 (Beta)

שכבת הגנה אחודה ל-macOS. האפליקציה מציגה סטטוס של כל כלי ההגנה, סורקת קבצים חדשים בזמן אמת, ומעבירה איומים להסגר. הכול מקומי, בלי טלמטריה ובלי חשבון.

## מה כלול (שלב 1 + חלקים משלב 2)

- **Menu Bar**: אייקון מגן שמשתנה לפי מצב ההגנה, תפריט סטטוס לכל שכבה, כניסה ללוח הבקרה וסריקה מהירה.
- **לוח בקרה**: סטטוס חי של LuLu, BlockBlock, RansomWhere?, OverSight, KnockKnock, WhatsYourSign, ClamAV daemon וחומת האש של macOS. התקנה דרך Homebrew. עבור BlockBlock, ‏RansomWhere? ו-WhatsYourSign, האפליקציה מאמתת את חתימת Objective-See לפני שהיא פותחת את מתקין היצרן. המתקין מטפל בהרשאות ובהשלמת ההתקנה.
- **ניטור קבצים**: Security Shield מקבל אירועי FSEvents על קבצים חדשים ומשתנים ב-`~/Downloads`, ‏`~/Desktop` ו-`/Applications` (לפי הגדרה), כולל בתיקיות משנה ובחבילות אפליקציה. כש-macOS מדווח על אובדן אירועים, האפליקציה סורקת מחדש את התיקייה שהושפעה.
- **סריקה**: `clamdscan --fdpass` (או `clamscan` אם ה-daemon כבוי) ומנוע YARA עם תיקיית חוקים מקומית. יש חוק התחלתי לבדיקת EICAR.
- **הסגר**: קובץ שמנוע דיווח עליו כאיום מועבר לתיקיית הסגר פרטית באותו אמצעי אחסון. ההרשאות משתנות ל-`000`, והאפליקציה מנסה לעצור תהליכים של המשתמש הנוכחי שמריצים את אותו קובץ הפעלה. התוצאה נרשמת ביומן ומוצגת בהתראת macOS, לצד פעולות מחיקה, שחזור ובדיקת VirusTotal. קבצים עם מספר קישורים קשיחים דורשים טיפול ידני.
- **סריקה יזומה**: גרירה לתוך האפליקציה, בחירת קובץ או תיקייה, או סריקת תיקייה שלמה.
- **ניהול**: רשימת החרגות, יומן אירועים מקומי, עדכון חתימות אוטומטי (freshclam) ועדכון ידני. בהגדרות האפליקציה יש גם בדיקה ידנית ועדכון אוטומטי אופציונלי לגרסאות חתומות של Security Shield.
- **התקנה**: אשף Homebrew להתקנת כלים חסרים, הגדרת ClamAV והורדת מסד החתימות.

## בנייה והרצה

```bash
./build.sh            # build release and create build/Security Shield.app
open "build/Security Shield.app"
```

לבדיקות מהטרמינל:

```bash
BIN="build/Security Shield.app/Contents/MacOS/SecurityShield"
"$BIN" --status              # prints the state of every protection layer
"$BIN" --scan /path/to/file  # 0 = clean, 1 = threat, 2 = incomplete
```

הבנייה משתמשת ב-Xcode 26 כדי לקמפל את האייקון מ-Icon Composer. היא כוללת גם קובץ `.icns` עבור גרסאות macOS קודמות. בנייה מקומית נחתמת בחתימת ad-hoc. להפצה, הגדרו חתימת Developer ID והשלימו notarization לפני אריזת העדכון.

## פרסום עדכונים דרך GitHub

1. צרו מפתח Ed25519 עבור Security Shield בעזרת `generate_keys` של Sparkle. שמרו את המפתח הפרטי ב-Keychain של המפרסם.
2. הגדירו `SHIELD_GITHUB_REPOSITORY` לערך `owner/repo`, את `SHIELD_UPDATE_PUBLIC_KEY` למפתח הציבורי ש-Sparkle הדפיס, ואת `SHIELD_SIGNING_IDENTITY` לשם אישור ה-Developer ID להפצה. הריצו `./build.sh`. כשהמאגר או המפתח חסרים, בנו בלי שתי הגדרות העדכון כדי להפיק גרסה מקומית ללא ערוץ עדכונים.
3. בכל גרסה הגדילו את `CFBundleVersion` המספרי ועדכנו את `CFBundleShortVersionString`. ארזו את האפליקציה החתומה לאחר notarization כ-ZIP, ופרסמו אותה כנכס של GitHub Release.
4. השתמשו ב-`generate_appcast` של Sparkle כדי לחתום על ה-ZIP ולהפיק `appcast.xml` חתום שמפנה לכתובת הנכס ב-GitHub Releases. אפשר להשתמש ב-`--download-url-prefix` עם כתובת ה-Release. פרסמו את הקובץ החתום בשורש הענף `main` באותו מאגר ציבורי. אם משתמשים בקובצי הערות גרסה נפרדים, פרסמו גם את הקבצים ש-Sparkle חתם עליהם. [הוראות הפרסום של Sparkle](https://sparkle-project.org/documentation/publishing/)

ב-**Settings → App updates** כפתור **Check for Updates…** בודק ידנית. **Install updates automatically** כבוי כברירת מחדל. כשהוא מופעל, Sparkle בודק ברקע ויכול להתקין עדכון כשהאפליקציה נסגרת. Sparkle מאמת את חתימת רשימת העדכונים ואת חתימת הארכיון לפני החילוץ.

## דרישות והרשאות

- macOS 14 ומעלה, Apple Silicon או Intel.
- Homebrew (אופציונלי, נדרש להתקנה מתוך האפליקציה): <https://brew.sh>.
- בפעם הראשונה macOS מבקש אישור לגשת לתיקיית Downloads או Desktop. זה נדרש לניטור. אפשר לאשר רק את התיקיות שרוצים לנטר בהגדרות.
- ClamAV דורש הגדרה חד-פעמית: כפתור **Set Up ClamAV** בהגדרות יוצר `freshclam.conf` ו-`clamd.conf`, מוריד את מסד החתימות ומפעיל את השירות. ההורדה הראשונה גדולה.
- האפליקציה אינה דורשת הרשאת Endpoint Security או Network Extension בעצמה. כלים חיצוניים שומרים על ההרשאות שלהם.

## ארכיטקטורה

```
Sources/SecurityShield/
  App.swift                 MenuBarExtra + חלון ראשי, מצב CLI
  Core/
    AppState.swift          מודל ראשי, תיאום סריקות והסגר
    ProtectionDetector.swift סטטוס כל השכבות בקריאת shell אחת
    FolderWatcher.swift     ניטור אירועי קבצים עם FSEvents
    ScanEngine.swift        ClamAV + YARA, ניתוח פלט
    QuarantineStore.swift   העברה, שחזור ומחיקה של קבצים בהסגר
    ThreatProcessResponse.swift עצירת תהליכים שמריצים קובץ שהועבר להסגר
    Notifier.swift          התראות macOS עם פעולות
    Installer.swift         Homebrew, ClamAV, חומת אש
    AuditLog.swift          יומן מקומי (JSON)
    Settings.swift          העדפות ורשימת החרגות
  Views/                    SwiftUI, עיצוב מקורי של macOS
Resources/Info.plist        Menu bar app, ללא Dock
```

הכלים החיצוניים מורצים כתהליכים נפרדים. האפליקציה לא מקמפלת אותם ולא מחליפה את הרישיונות שלהם: ClamAV הוא GPLv2, כלי Objective-See הם GPLv3, והמעטפת הזו משוחררת תחת GPLv3.

## מגבלות ידועות

- ClamAV לא מוכן עד שמסד החתימות הורד. עד אז סריקות ClamAV מדווחות על שגיאה, ו-YARA ממשיך לעבוד.
- אירועי FSEvents מתקבלים אחרי שינוי בקובץ. חסימת הרצה מראש דורשת שכבת הגנה נוספת של macOS.
- קבצים שמנוע סריקה דילג עליהם או דיווח על תקלה מוצגים כסריקה חלקית. גם כשהמגבלה של Security Shield כבויה, ל-ClamAV יש מגבלות פנימיות משלו והדיווח עליהן תלוי בהגדרות ה-daemon.
- עצירה אוטומטית דורשת התאמה בין הקובץ בהסגר לקובץ ההפעלה הראשי של תהליך המשתמש הנוכחי. סקריפטים שרצים דרך מפרש ותהליכים של משתמש אחר או של המערכת דורשים טיפול נפרד.
- מצב כלי Objective-See בלוח הבקרה מבוסס על נוכחותם ועל שמות התהליכים. הוא אינו מאמת שהרשאות והגדרות היצרן הושלמו.
