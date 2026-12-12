# Security Shield — A Unified Protection Layer for macOS (Beta)

גרסה: **Beta 0.7** (`CFBundleShortVersionString` 0.7, `CFBundleVersion` 7).

## מה הפרויקט עושה

Security Shield מציג במקום אחד את מצב ההגנה של המחשב שלך.
הוא נועד להראות מהר מה פעיל ומה כבוי, לסרוק קבצים חדשים, ולהעביר איומים להסגר.
הכול רץ על המחשב שלך. אין טלמטריה ואין צורך בחשבון.

האפליקציה עצמה היא שכבת ניהול. היא מריצה כלים חיצוניים כתהליכים נפרדים:

- כלי Objective-See: LuLu, BlockBlock, RansomWhere?, OverSight, KnockKnock, WhatsYourSign.
- ClamAV לבדיקת קבצים.
- YARA לחוקים מקומיים.
- חומת האש של macOS.

## למי זה מיועד

- למשתמשי macOS שרוצים לראות את כל שכבות ההגנה שלהן במסך אחד.
- למי שכבר משתמש בכלי Objective-See ו-ClamAV ורוצה לנהל אותם ממקום אחד.
- למי שמעדיף כלים מקומיים בלי שירות ענן.

## דרישות מערכת

- macOS 14 ומעלה, על Apple Silicon או Intel.
- Xcode או כלי הפיתוח של Apple, כדי להריץ `swift build` וליצור את האייקון.
- Homebrew. הוא נדרש כדי להתקין את הכלים מתוך האפליקציה. אפשר להתקין אותו מ-<https://brew.sh>.
- הרשאה לתיקיות Downloads ו-Desktop. macOS מבקש אותה בפעם הראשונה, והיא נדרשת לניטור קבצים.
- סיסמת מנהל כדי להפעיל את חומת האש של macOS.

## התקנה

1. שכפל את המאגר ועבור לתיקייה שלו.
2. הרץ:

   ```bash
   ./build.sh
   ```

   הסקריפט בונה את האפליקציה וכותב אותה אל `build/Security Shield.app`.

3. אם macOS חוסם את הפתיחה הראשונה, לחץ ימני על האפליקציה ובחר **Open**.
   אפשר גם להסיר את סימן ההסגר:

   ```bash
   xattr -dr com.apple.quarantine "build/Security Shield.app"
   ```

4. פתח את האפליקציה, ואשר את בקשת ההרשאה לתיקיות שבהן אתה רוצה ניטור.
5. בהגדרות לחץ **Set Up ClamAV**. הפעולה הראשונה יוצרת את קובצי ההגדרות, מורידה את מסד החתימות ומפעילה את השירות. ההורדה הראשונה גדולה.

## הרצה

```bash
open "build/Security Shield.app"
```

האפליקציה רצה בסרגל התפריטים. אין לה אייקון ב-Dock.
האייקון משתנה לפי מצב ההגנה, ומהתפריט נפתחים לוח הבקרה, הסריקה המהירה וההגדרות.

## שימוש בסיסי

- **לוח בקרה**: כאן רואים את מצב כל שכבה. לכל שכבה יש כפתור התקנה, הפעלה, עצירה או השהיה.
- **ניטור**: קבצים חדשים ומשתנים ב-`~/Downloads`, ב-`~/Desktop` וב-`/Applications` נסרקים אוטומטית. אפשר לבחור את התיקיות בהגדרות.
- **סריקה יזומה**: גרור קובץ או תיקייה לחלון, או בחר אותם ידנית. אפשר לסרוק תיקייה שלמה.
- **הסגר**: קובץ שסומן כאיום עובר לתיקיית הסגר, וההרשאות שלו משתנות ל-`000`. מהמסך אפשר למחוק, לשחזר או לבדוק ב-VirusTotal.
- **החרגות ויומן**: רשימת החרגות ויומן אירועים מקומי נמצאים בהגדרות.
- **הפעלה בהתחברות**: בהגדרות, בקטע Startup, אפשר להפעיל את האפליקציה אוטומטית בכניסה.
- **עדכונים**: כפתור **Check for Updates…** ב-Settings → App updates בודק עדכון ידנית.

### בדיקה מהטרמינל

```bash
BIN="build/Security Shield.app/Contents/MacOS/SecurityShield"
"$BIN" --status              # מדפיס את מצב כל שכבה
"$BIN" --scan /path/to/file  # 0 = נקי, 1 = איום, 2 = סריקה חלקית
```

## מבנה הפרויקט

```
Package.swift                 הגדרת Swift Package, פלטפורמה macOS 14 ותלות ב-Sparkle
build.sh                      בנייה ועטיפת הקובץ הרציף ב-build/Security Shield.app
release.sh                    בנייה, אריזה ל-ZIP וכתיבת appcast.xml חתום
appcast.xml                   עדכון העדכונים שקריאה Sparkle
Resources/Info.plist          הגדרות האפליקציה: מספר גרסה, סרגל תפריטים בלבד
security shield.icon          מקור האייקון ל-Icon Composer
Sources/SecurityShield/
  App.swift                   MenuBarExtra, החלון הראשי ומצב שורת פקודה
  Core/
    AppState.swift            המודל הראשי, תיאום סריקות והסגר
    ProtectionDetector.swift  תמונת מצב של כל השכבות
    ProtectionModule.swift    רשימת השכבות והמצבים
    ClamAVService.swift       מיקום ClamAV, הגדרות, יומן ומצב השירות
    Installer.swift           Homebrew, ClamAV וחומת אש
    FirewallProtection.swift  קריאה ושינוי של מצב חומת האש
    VendorProtection.swift    שליטה בכלי Objective-See
    FolderWatcher.swift       ניטור קבצים עם FSEvents
    ScanEngine.swift          ClamAV ו-YARA, ניתוח הפלט
    QuarantineStore.swift     העברה, שחזור ומחיקה של קבצים בהסגר
    ThreatProcessResponse.swift  עצירת תהליכים שמריצים קובץ בהסגר
    Notifier.swift            התראות macOS עם פעולות
    AuditLog.swift            יומן מקומי בפורמט JSON
    Settings.swift            העדפות ורשימת החרגות
    LaunchAtLogin.swift       הפעלה בהתחברות
    AppUpdater.swift          עדכונים חתומים דרך Sparkle
    Seed.swift, Shell.swift, FileIdentity.swift   עזר פנימי
  Design/Theme.swift          צבעים וסגנון
  Views/                      מסכי SwiftUI
```

## הרצת בדיקות

לפרויקט אין עדיין חבילת בדיקות אוטומטיות.
בדוק שינוי כך:

1. בנה: `./build.sh`.
2. בדוק את מצב השכבות: `"$BIN" --status`.
3. בדוק סריקה עם קובץ הבדיקה של EICAR, או עם קובץ נקי. התוצאה חייבת להיות 1 לאיום ו-0 לקובץ נקי.
4. בדוק שהאפליקציה עולה מהסרגל, ושהמסכים מציגים את המצב הנכון.

## פתרון תקלות

**macOS חוסם את הפתיחה הראשונה.** לחץ ימני על האפליקציה ובחר **Open**, פעם אחת. או הרץ את פקודת `xattr -dr com.apple.quarantine` שלמעלה.

**ClamAV לא מגיב.** הרץ **Set Up ClamAV** בהגדרות. אם השירות לא עולה, פתח את פרטי ClamAV בלוח הבקרה וקרא את היומן. הנתיב מופיע שם.

**סריקות ClamAV מדווחות על שגיאה.** מסד החתימות כנראה חסר. הרץ **Update signatures** בהגדרות, או המתן לסיום ההורדה הראשונה. עד אז YARA ממשיך לעבוד.

**אין ניטור קבצים.** אשר את ההרשאה לתיקיות ב-System Settings → Privacy & Security. ודא שהתיקייה מסומנת לניטור בהגדרות האפליקציה.

**עדכון לא מופיע.** הכפתור מציג עדכון רק כשה-`CFBundleVersion` ב-`appcast.xml` גדול מהמספר שבאפליקציה שמותקנת.

**אין הרשאת מנהל לחומת האש.** אשר את בקשת הסיסמה של macOS. אם ביטלת אותה, נסה שוב מלוח הבקרה.

**קובץ בהסגר לא נמחק.** ייתכן שיש לו קישורים קשיחים. קבצים כאלה דורשים טיפול ידני.

## רישיון ומגבלות

הפרויקט משוחרר תחת GPLv3. ClamAV הוא GPLv2, וכלי Objective-See הם GPLv3. האפליקציה מריצה אותם כתהליכים נפרדים ואינה מחליפה את הרישיונות שלהם.

זהו עדיין שלב Beta. אירועי FSEvents מגיעים אחרי שינוי בקובץ, ולכן אין חסימת הרצה מראש.
