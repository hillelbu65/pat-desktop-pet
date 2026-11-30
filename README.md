# PAT 🪨 — your desktop pet that actually gets things done

## 🤖 Built with pride by a team of bots

PAT was planned, designed, coded and guarded by a small crew of AI bots, with one human (Hillel) holding the leash.
No humans were harmed in the making of this app. We don't sleep, we just compile.

| Bot | What it did |
|---|---|
| 🧭 Product Manager | Kept everyone pointed at the same pebble |
| 🛠️ Developer | Wrote the Swift, broke it, fixed it, repeat |
| 🎨 Designer | Gave Pebble its squish, moods and dark mode |
| 🔐 Security Manager | Made sure PAT never peeks without asking |
| 💸 Money Control | Kept it free. Like, actually free. |

Meet the full crew in [BOTS.md](BOTS.md).

---

## 🤖 נבנה בגאווה על ידי צוות של בוטים

את PAT תכננו, עיצבו, כתבו ושמרו עליו צוות קטן של בוטים, ובן אדם אחד (הלל) שמחזיק ברצועה.
אף אדם לא נפגע במהלך פיתוח האפליקציה. אנחנו לא ישנים, אנחנו מקמפלים.

| בוט | מה הוא עשה |
|---|---|
| 🧭 מנהל מוצר | דאג שכולם יסתכלו על אותו חלוק נחל |
| 🛠️ מפתח | כתב Swift, שבר, תיקן, וחוזר חלילה |
| 🎨 מעצב | נתן ל-Pebble את הרכות, מצבי הרוח ומצב הלילה |
| 🔐 מנהל אבטחה | דאג ש-PAT אף פעם לא מציץ בלי לשאול |
| 💸 Money Control | שמרה שהכל יהיה חינם. באמת חינם. |

הכירו את כל הצוות ב-[BOTS.md](BOTS.md).

---

[![Release](https://img.shields.io/github/v/release/hillelbu65/pat-desktop-pet)](https://github.com/hillelbu65/pat-desktop-pet/releases/latest)

## Install

macOS 13 or later.

1. Download **PAT.dmg** and **PAT.dmg.sha256** from the [latest release](https://github.com/hillelbu65/pat-desktop-pet/releases/latest). In that folder, check the file: `shasum -a 256 -c PAT.dmg.sha256`
2. Open the disk image and drag **PAT** onto **Applications**.
3. Open PAT from Applications.

The first open stops on purpose. macOS says it cannot check the app for malicious software, then offers **Open Anyway**. PAT is not notarized, because notarizing needs a paid Apple Developer Program membership, and PAT stays free. After you try to open it once:

1. Open **System Settings → Privacy & Security**.
2. Choose **Open Anyway** next to the note about PAT.
3. Confirm **Open**.

You do this once on that Mac. Later launches open normally. Updates are signed with the same certificate, so Accessibility and Screen Recording permission can stay in place.

The same release also has **PAT.zip** and **PAT.zip.sha256** if you would rather skip the disk image. Check it with the same command (`shasum -a 256 -c PAT.zip.sha256`), unzip it, move PAT to Applications, then do the same first-open step.

### If the signing certificate leaks

The release is signed with one self-signed certificate, `PAT Development`. If that `.p12` or its password gets out, run `Scripts/make-signing-cert.sh` again, replace both secrets on the `release` environment, and grant Accessibility and Screen Recording on your Mac once more. See [SECURITY.md](SECURITY.md).

## What PAT is

PAT is a free, open-source desktop pet for macOS, and the start of an agent that can do everyday tasks on your computer. Pebble, a small porcelain pebble with a tangerine seed, sits on top of your windows. The app itself stays in the menu bar and out of the Dock.

This first version is the body, not the chores. Pebble can idle, listen, think, work, ask permission, celebrate, sulk, hide, pause, and sleep. A lilac dot appears whenever PAT is capturing. A small card asks before anything irreversible. The brain that would actually click around your Mac is still ahead of us: the Claude, Gemini, and local-model hooks are stubs, and they do not call out to the network.

Pebble's full design, poses, and palette live on the character sheet: [PAT — Pebble Character Sheet](https://cursor.com/canvas/store-c3f548d2-be4e-4868-8526-3755ee555443/154baa5a-cb81-41ad-9262-9ae35343b2e3).

## Get it running

Most people should use Install above. This section is for building PAT from source. You need a Mac with macOS 13 or later, and Xcode from the App Store. Xcode is free. PAT does not need a paid Apple Developer Program membership, and it is not notarized.

### 1. Get the source

```bash
git clone https://github.com/hillelbu65/pat-desktop-pet.git
cd pat-desktop-pet
```

Open `Package.swift` in Xcode if you want the graphical build. The scheme is **PAT**.

### 2. Give it a stable signing certificate

macOS remembers Accessibility and Screen Recording permission for the certificate that signed the app. Use the same certificate every time you build, and keep the bundle id `com.hilleldror.pat`.

**Xcode Personal Team (free Apple ID)**

1. Open Xcode → Settings → Accounts, and sign in with an Apple ID.
2. Let Xcode create an Apple Development certificate for your Personal Team.
3. In Terminal, run `security find-identity -v -p codesigning` and copy the name in quotes. It looks like `Apple Development: Your Name (TEAMID)`.

A free Personal Team certificate is short-lived. When Xcode renews it, macOS may ask for permission again. A self-signed certificate you create once stays put.

**Self-signed certificate in Keychain**

1. Open Keychain Access → Certificate Assistant → Create a Certificate…
2. Name: `PAT Development`
3. Identity Type: Self-Signed Root
4. Certificate Type: Code Signing
5. Create it, and leave it in the login keychain.

Or from Terminal. This creates a certificate named `PAT Development`, puts it in your login keychain, and prints the two secrets Releases uses. The printout is a private key. Paste it only into the protected `release` environment, and do not commit it.

```bash
chmod +x Scripts/make-signing-cert.sh
./Scripts/make-signing-cert.sh --import-keychain
```

### 4. Publish a release

Releases wait for you before they can see the certificate.

1. On GitHub, open **Settings → Environments → New environment**. Name it `release`.
2. Under **Required reviewers**, add yourself. A tag push stays paused until you approve that run.
3. On that environment, add two **environment secrets** (not repository secrets): `MACOS_CERT_PASSWORD` and `MACOS_CERT_P12_BASE64`. The script above prints the values.
4. Push a tag such as `v0.1.0`. Approve the waiting run. The Release page then gets `PAT.dmg`, `PAT.zip`, and a `.sha256` file for each.

Keep that same certificate for every release. A new one makes macOS ask for Accessibility and Screen Recording permission again. Pull requests never receive these secrets. They only build and test, unsigned.

### 3. Build the app

From the repo folder, with Xcode's tools on your PATH (`xcode-select -p` should point at Xcode):

```bash
chmod +x Scripts/package-app.sh
./Scripts/package-app.sh
```

If you have more than one certificate, pick it by its full name:

```bash
PAT_SIGN_IDENTITY="Apple Development: Your Name (TEAMID)" ./Scripts/package-app.sh
```

The script builds the release binary, wraps it in `dist/PAT.app` with `LSUIElement` set (no Dock icon), and signs that bundle with your certificate.

A quick look without packaging:

```bash
swift build
swift run
```

`swift run` is fine for seeing Pebble move. Once you start granting Accessibility or Screen Recording, launch the signed `dist/PAT.app` so those grants stay attached to the same certificate. `swift test` checks the encrypted database, the state list, and the screen-share hint. It does not need a certificate.

### 4. Open it

```bash
open dist/PAT.app
```

The first time, macOS may say the app is from an unidentified developer or that your certificate is not generally trusted. That is expected for a personal build.

- Self-signed: right-click `dist/PAT.app` → Open, or go to System Settings → Privacy & Security and choose Open Anyway.
- Personal Team: Xcode's development certificate is trusted on that Mac after the first approval.

You should see a pebble in the lower-right of the screen and a small pebble icon in the menu bar. There is no Dock icon. Drag Pebble around. Clicks outside its body fall through to whatever is underneath. Drag it to the left or right edge and it tucks into a sliver; click the sliver to bring it back.

The menu bar icon opens the menu: Hide, Pause, Presenting, and Hide While Screen Sharing. **Presenting** is the sure switch when you are about to share your screen. The screen-share item is a hint. It watches for Zoom, Teams, Webex, OBS, Loom, Jitsi, and Apple Screen Sharing being open, plus the older display-capture flag. An open Zoom menu-bar helper can count, so turn Hide While Screen Sharing off if Pebble steps aside too early. Pebble also steps aside when the front app is full screen. Debug controls that cycle Pebble's moods exist only in Debug builds.

### 5. Permissions, later

This build does not ask for Accessibility, Screen Recording, the microphone, or Automation. Those show up when a later version actually needs them, one at a time, with Pebble explaining why first. Grant them to the signed `PAT.app`, and keep signing later builds with the same certificate so macOS does not forget.

Your notes live in `~/Library/Application Support/PAT/pat.sqlite`, encrypted with SQLCipher. The key is in the Keychain under `com.hilleldror.pat` / `sqlcipher-key`, and it does not leave this Mac. Removing the app leaves the database where it is. Removing the Keychain item makes that file unreadable. PAT will not quietly start a second, unencrypted database.

## Principles

Built for personal use, free and non-commercial: no paid services, tools, or APIs; AI only through tools you already have (Claude, Gemini, or a local model); your data stays in a local SQLCipher database outside the app, encrypted with a key that lives in the Keychain.

1. **Free.** Nothing here needs a paid plan, a paid API, or a paid Apple Developer membership.
2. **Your AI.** Claude, Gemini, or a local model such as Ollama. PAT does not sell a model and does not ship an API key.
3. **Your data, on your Mac.** The database is outside the app bundle. SQLCipher encrypts it. The key stays in the Keychain.
4. **Personal.** Made for one person and their computer.

## Pebble

Pebble is a soft porcelain pebble. No mouth, no arms, no outline. A tangerine seed sits on the shoulder, and rolls forward when PAT needs you. The placeholder in this repo is a SwiftUI blob with eyes. The poses, timing, and palette are specified on the [character sheet](https://cursor.com/canvas/store-c3f548d2-be4e-4868-8526-3755ee555443/154baa5a-cb81-41ad-9262-9ae35343b2e3).

| State | What you see |
|---|---|
| Idle | A slow breath, open eyes, seed on the shoulder |
| Listening | A little rise, one curious eye, a sky ring at the base |
| Thinking | Eyes up, the seed orbiting overhead |
| Working | A lower, focused face, a sky arc under the body |
| Needs approval | A hop taller, wide eyes, the seed glowing in front, and the card |
| Done | Happy eyes and a small leaf spark |
| Error | A slump toward ash, sorry eyes, no shake |
| Hidden | Tucked to a sliver on the screen edge, one eye showing |
| Paused | Still, with two pause bars |
| Sleep | Closed eyes, flatter, a slower breath |

**Capturing** is not an eleventh mood. It is a flag on top of any state: a dashed lilac halo, a lilac dot on Pebble, and a lilac dot on the menu bar icon. The dot stays visible for as long as PAT can see the screen. While you are sharing, presenting, or in a full-screen app, Pebble and any card leave the screen. The menu bar can still show the dot, so you can tell.

The approval card reads **PAT wants to:** followed by the action, with Allow and Deny. On a Hebrew Mac it reads **PAT רוצה:** with אשר and דחה. It is click-only, so a key you meant for another app cannot allow it.

## Roadmap

- **M0 — Window and states.** The floating panel, the ten moods, and the capturing overlay. Landed here, as a placeholder rig.
- **M1 — Menu bar.** The status item, hide, pause, Presenting, and the screen-share switch. The shell is here. Richer icons come later.
- **M2 — Push to talk.** Hold a key, Pebble listens, and the microphone is requested only then.
- **M3 — Permission-gated tools.** Real actions, each one behind the approval card, with Accessibility and screen capture asked the first time they are needed.
- **After that.** Memory, Focus, a Hebrew-first interface, and the full motion rig from the character sheet.

## License

MIT. Copyright 2026 Hillel Dror. See [LICENSE](LICENSE).

SQLCipher is included under its own BSD-style license. See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Agents working on PAT should read [CLAUDE.md](CLAUDE.md).

<div dir="rtl">

<h2>התקנה</h2>

<p>macOS 13 ומעלה. בלי לבנות מהקוד.</p>

<ol>
<li>מורידים את <strong>PAT.dmg</strong> ואת <strong>PAT.dmg.sha256</strong> מה<a href="https://github.com/hillelbu65/pat-desktop-pet/releases/latest">גרסה האחרונה</a>. באותה תיקייה בודקים את הקובץ: <code>shasum -a 256 -c PAT.dmg.sha256</code></li>
<li>פותחים את קובץ הדיסק וגוררים את <strong>PAT</strong> אל <strong>Applications</strong>.</li>
<li>פותחים את PAT מתוך Applications.</li>
</ol>

<p>הפתיחה הראשונה נעצרת בכוונה. macOS אומר שאי אפשר לבדוק שהאפליקציה נקייה מתוכנה זדונית, ומציע <strong>Open Anyway</strong>. PAT לא עבר נוטריזציה, כי נוטריזציה דורשת מנוי בתשלום ל-Apple Developer Program, ו-PAT נשאר חינם. אחרי שמנסים לפתוח פעם אחת:</p>

<ol>
<li>פותחים <strong>System Settings → Privacy &amp; Security</strong>.</li>
<li>בוחרים <strong>Open Anyway</strong> ליד ההודעה על PAT.</li>
<li>מאשרים <strong>Open</strong>.</li>
</ol>

<p>עושים את זה פעם אחת על המק הזה. אחר כך PAT נפתח כרגיל. עדכונים חתומים באותו אישור, כדי שהרשאות נגישות והקלטת מסך יוכלו להישאר.</p>

<p>באותו דף גרסה יש גם <strong>PAT.zip</strong> ו-<strong>PAT.zip.sha256</strong>, אם מעדיפים בלי קובץ דיסק. בודקים עם אותה פקודה (<code>shasum -a 256 -c PAT.zip.sha256</code>), מחלצים, מעבירים את PAT אל Applications, ועושים את אותה פתיחה ראשונה.</p>

<h3>אם אישור החתימה דלף</h3>

<p>הגרסה חתומה באישור אחד בחתימה עצמית, <code>PAT Development</code>. אם קובץ ה-<code>.p12</code> או הסיסמה שלו יוצאים החוצה, מריצים שוב את <code>Scripts/make-signing-cert.sh</code>, מחליפים את שני הסודות בסביבת <code>release</code>, ומעניקים מחדש פעם אחת את הרשאות הנגישות והקלטת המסך. ראו <a href="SECURITY.md">SECURITY.md</a>.</p>

<h2>מה זה PAT</h2>

<p>PAT הוא חיית מחמד חינמית וקוד פתוח לשולחן העבודה ב-macOS, והתחלה של סוכן שיכול לעשות משימות יומיומיות על המחשב. Pebble, חלוק נחל קטן מפורצלן עם גרעין קלמנטינה, יושב מעל החלונות. האפליקציה עצמה נשארת בשורת התפריטים, בלי אייקון ב-Dock.</p>

<p>הגרסה הראשונה היא הגוף, לא הסידורים. Pebble יודע לנוח, להקשיב, לחשוב, לעבוד, לבקש רשות, לחגוג, להתבאס, להתחבא, לעצור ולישון. נקודה סגולה מופיעה בכל פעם ש-PAT מצלם. כרטיס קטן שואל לפני כל פעולה שאי אפשר להחזיר. המוח שילחץ באמת במק עדיין לפנינו: החיבורים ל-Claude, ל-Gemini ולמודל מקומי הם שלדים, והם לא פונים לרשת.</p>

<p>העיצוב המלא, התנוחות ולוח הצבעים נמצאים ב<a href="https://cursor.com/canvas/store-c3f548d2-be4e-4868-8526-3755ee555443/154baa5a-cb81-41ad-9262-9ae35343b2e3">גיליון הדמות</a>.</p>

<h2>איך מריצים</h2>

<p>רוב האנשים משתמשים בהתקנה למעלה. החלק הזה הוא לבנייה מהקוד. צריך מק עם macOS 13 ומעלה, ו-Xcode מחנות האפליקציות. Xcode חינם. PAT לא צריך מנוי בתשלום ל-Apple Developer Program, והוא לא עובר נוטריזציה.</p>

<h3>1. מביאים את הקוד</h3>

<pre><code>git clone https://github.com/hillelbu65/pat-desktop-pet.git
cd pat-desktop-pet</code></pre>

<p>אפשר לפתוח את <code>Package.swift</code> ב-Xcode. הסכמה היא <strong>PAT</strong>.</p>

<h3>2. אישור חתימה יציב</h3>

<p>macOS זוכר הרשאות נגישות והקלטת מסך לפי האישור שחתם על האפליקציה. משתמשים באותו אישור בכל בנייה, ומזהה החבילה נשאר <code>com.hilleldror.pat</code>.</p>

<p><strong>Personal Team של Xcode (Apple ID חינמי)</strong></p>

<ol>
<li>פותחים את Xcode → Settings → Accounts, ונכנסים עם Apple ID.</li>
<li>נותנים ל-Xcode ליצור אישור Apple Development ל-Personal Team.</li>
<li>בטרמינל מריצים <code>security find-identity -v -p codesigning</code> ומעתיקים את השם שבמרכאות. הוא נראה כמו <code>Apple Development: Your Name (TEAMID)</code>.</li>
</ol>

<p>אישור של Personal Team חינמי קצר חיים. כש-Xcode מחדש אותו, macOS עלול לבקש הרשאה שוב. אישור בחתימה עצמית שיוצרים פעם אחת נשאר במקום.</p>

<p><strong>אישור בחתימה עצמית ב-Keychain (מחזיק המפתחות)</strong></p>

<ol>
<li>פותחים את Keychain Access → Certificate Assistant → Create a Certificate…</li>
<li>שם: <code>PAT Development</code></li>
<li>Identity Type: Self-Signed Root</li>
<li>Certificate Type: Code Signing</li>
<li>יוצרים אותו, ומשאירים אותו במחזיק המפתחות של ההתחברות.</li>
</ol>

<p>אפשר גם מהטרמינל. הפקודה יוצרת אישור בשם <code>PAT Development</code>, שמה אותו ב-Keychain, ומדפיסה את שני הסודות של הגרסאות. ההדפסה היא מפתח פרטי. מדביקים אותה רק לסביבה המוגנת <code>release</code>, ולא מכניסים אותה לגיט.</p>

<pre><code>chmod +x Scripts/make-signing-cert.sh
./Scripts/make-signing-cert.sh --import-keychain</code></pre>

<h3>4. מפרסמים גרסה</h3>

<p>גרסה מחכה לאישור שלך לפני שהיא יכולה לראות את האישור.</p>

<ol>
<li>ב-GitHub: <strong>Settings → Environments → New environment</strong>. השם: <code>release</code>.</li>
<li>תחת <strong>Required reviewers</strong> מוסיפים את עצמכם. דחיפת תגית נשארת בהמתנה עד שמאשרים את הריצה.</li>
<li>בסביבה הזו מוסיפים שני <strong>environment secrets</strong> (לא סודות של הריפו): <code>MACOS_CERT_PASSWORD</code> ו-<code>MACOS_CERT_P12_BASE64</code>. הסקריפט למעלה מדפיס את הערכים.</li>
<li>דוחפים תגית כמו <code>v0.1.0</code>. מאשרים את הריצה שממתינה. דף הגרסה מקבל <code>PAT.dmg</code>, <code>PAT.zip</code>, וקובץ <code>.sha256</code> לכל אחד.</li>
</ol>

<p>שומרים את אותו אישור לכל גרסה. אישור חדש גורם ל-macOS לבקש שוב הרשאות נגישות והקלטת מסך. בקשות משיכה לא מקבלות את הסודות האלה. הן רק בונות ובודקות, בלי חתימה.</p>

<h3>3. בונים את האפליקציה</h3>

<p>מתיקיית הריפו, כשכלי Xcode נמצאים ב-PATH (<code>xcode-select -p</code> צריך להצביע על Xcode):</p>

<pre><code>chmod +x Scripts/package-app.sh
./Scripts/package-app.sh</code></pre>

<p>אם יש יותר מאישור אחד, בוחרים לפי השם המלא:</p>

<pre><code>PAT_SIGN_IDENTITY="Apple Development: Your Name (TEAMID)" ./Scripts/package-app.sh</code></pre>

<p>הסקריפט בונה את הבינארי, עוטף אותו ב-<code>dist/PAT.app</code> עם <code>LSUIElement</code> (בלי אייקון ב-Dock), וחותם את החבילה באישור שלך.</p>

<p>מבט מהיר בלי אריזה:</p>

<pre><code>swift build
swift run</code></pre>

<p><code>swift run</code> מתאים כדי לראות את Pebble זז. ברגע שמתחילים לתת הרשאות נגישות או הקלטת מסך, פותחים את <code>dist/PAT.app</code> החתום, כדי שההרשאות יישארו צמודות לאותו אישור. <code>swift test</code> בודק את מסד הנתונים המוצפן, את רשימת המצבים ואת רמז שיתוף המסך. הוא לא צריך אישור חתימה.</p>

<h3>4. פותחים</h3>

<pre><code>open dist/PAT.app</code></pre>

<p>בפעם הראשונה macOS עלול לומר שהאפליקציה ממפתח לא מזוהה, או שהאישור לא מהימן באופן כללי. זה צפוי בבנייה אישית.</p>

<ul>
<li>חתימה עצמית: קליק ימני על <code>dist/PAT.app</code> → Open, או System Settings → Privacy &amp; Security ו-Open Anyway.</li>
<li>Personal Team: אישור הפיתוח של Xcode מהימן על המק הזה אחרי האישור הראשון.</li>
</ul>

<p>אמור להופיע חלוק נחל בפינה הימנית התחתונה של המסך, ואייקון קטן בשורת התפריטים. אין אייקון ב-Dock. גוררים את Pebble. קליקים מחוץ לגוף נופלים אל מה שנמצא מתחת. גרירה לקצה שמאל או ימין מכניסה אותו לרצועה דקה; קליק על הרצועה מחזיר אותו.</p>

<p>אייקון שורת התפריטים פותח תפריט: הסתרה, השהיה, Presenting, והסתרה בזמן שיתוף מסך. <strong>Presenting</strong> הוא המתג הבטוח כשעומדים לשתף מסך. פריט שיתוף המסך הוא רמז. הוא מזהה ש-Zoom, Teams, Webex, OBS, Loom, Jitsi או שיתוף המסך של Apple פתוחים, וגם את דגל הלכידה הישן. עוזר של Zoom שרק יושב בשורת התפריטים עלול להיספר, אז אם Pebble זז הצידה מוקדם מדי מכבים את ההסתרה בזמן שיתוף. Pebble גם זז הצידה כשהאפליקציה הקדמית במסך מלא. כלי דיבוג שמחליפים מצבים קיימים רק בבניות Debug.</p>

<h3>5. הרשאות, אחר כך</h3>

<p>הבנייה הזו לא מבקשת נגישות, הקלטת מסך, מיקרופון או אוטומציה. הם יופיעו כשגרסה מאוחרת יותר באמת תצטרך אותם, אחד אחד, ואחרי ש-Pebble יסביר למה. נותנים אותם ל-<code>PAT.app</code> החתום, וממשיכים לחתום באותו אישור כדי ש-macOS לא ישכח.</p>

<p>הפתקים נשמרים ב-<code>~/Library/Application Support/PAT/pat.sqlite</code>, מוצפנים עם SQLCipher. המפתח נמצא ב-Keychain תחת <code>com.hilleldror.pat</code> / <code>sqlcipher-key</code>, והוא לא עוזב את המק. מחיקת האפליקציה משאירה את מסד הנתונים במקום. מחיקת הפריט ב-Keychain הופכת את הקובץ לבלתי קריא. PAT לא יפתח בשקט מסד נתונים שני, לא מוצפן.</p>

<h2>עקרונות</h2>

<p>נבנה לשימוש אישי, חינם ולא מסחרי: בלי שירותים, כלים או ממשקי תכנות בתשלום; בינה מלאכותית רק דרך כלים שכבר יש לך (Claude, Gemini, או מודל מקומי); המידע נשאר במסד SQLCipher מקומי מחוץ לאפליקציה, מוצפן במפתח שחי ב-Keychain.</p>

<ol>
<li><strong>חינם.</strong> שום דבר כאן לא דורש מסלול בתשלום, API בתשלום, או מנוי Apple Developer בתשלום.</li>
<li><strong>הבינה שלך.</strong> Claude, Gemini, או מודל מקומי כמו Ollama. PAT לא מוכר מודל ולא מגיע עם מפתח API.</li>
<li><strong>המידע שלך, על המק שלך.</strong> מסד הנתונים מחוץ לחבילת האפליקציה. SQLCipher מצפין אותו. המפתח נשאר ב-Keychain.</li>
<li><strong>אישי.</strong> נעשה בשביל אדם אחד והמחשב שלו.</li>
</ol>

<h2>Pebble</h2>

<p>Pebble הוא חלוק נחל רך מפורצלן. בלי פה, בלי ידיים, בלי קו מתאר. גרעין קלמנטינה יושב על הכתף, ומתגלגל קדימה כש-PAT צריך אותך. מה שיש בריפו הזה הוא בועת SwiftUI עם עיניים, כמציין מקום. התנוחות, התזמון ולוח הצבעים מוגדרים ב<a href="https://cursor.com/canvas/store-c3f548d2-be4e-4868-8526-3755ee555443/154baa5a-cb81-41ad-9262-9ae35343b2e3">גיליון הדמות</a>.</p>

<ul>
<li><strong>Idle</strong> — נשימה איטית, עיניים פקוחות, הגרעין על הכתף</li>
<li><strong>Listening</strong> — עלייה קלה, עין סקרנית, טבעת תכלת בבסיס</li>
<li><strong>Thinking</strong> — עיניים למעלה, הגרעין חג מעל הראש</li>
<li><strong>Working</strong> — פנים נמוכות ומרוכזות, קשת תכלת מתחת לגוף</li>
<li><strong>Needs approval</strong> — קצת יותר גבוה, עיניים רחבות, הגרעין זוהר מקדימה, והכרטיס</li>
<li><strong>Done</strong> — עיניים שמחות וניצוץ עלה קטן</li>
<li><strong>Error</strong> — שקיעה לכיוון אפור, עיניים מצטערות, בלי ניעור</li>
<li><strong>Hidden</strong> — תחוב לרצועה בקצה המסך, עין אחת מציצה</li>
<li><strong>Paused</strong> — בלי תנועה, עם שני פסי השהיה</li>
<li><strong>Sleep</strong> — עיניים סגורות, יותר שטוח, נשימה איטית יותר</li>
</ul>

<p><strong>Capturing</strong> הוא לא מצב אחד-עשר. זה דגל מעל כל מצב: הילה סגולה מקווקוות, נקודה סגולה על Pebble, ונקודה סגולה על אייקון שורת התפריטים. הנקודה נשארת גלויה כל עוד PAT יכול לראות את המסך. בזמן שיתוף, Presenting, או אפליקציה במסך מלא, Pebble וכל כרטיס יוצאים מהמסך. שורת התפריטים עדיין יכולה להראות את הנקודה, כדי שאפשר יהיה לדעת.</p>

<p>כרטיס האישור אומר <strong>PAT wants to:</strong> ואז הפעולה, עם Allow ו-Deny. במק בעברית הוא אומר <strong>PAT רוצה:</strong> עם אשר ודחה. הוא מגיב רק לקליק, כדי שמקש שנועד לאפליקציה אחרת לא יאשר בטעות.</p>

<h2>מפת דרכים</h2>

<ul>
<li><strong>M0 — חלון ומצבים.</strong> הפאנל הצף, עשרת המצבים, ושכבת הצילום. נחת כאן, כשלד זמני.</li>
<li><strong>M1 — שורת תפריטים.</strong> אייקון הסטטוס, הסתרה, השהיה, Presenting, ומתג שיתוף המסך. המעטפת כאן. אייקונים עשירים יותר יבואו אחר כך.</li>
<li><strong>M2 — דיבור בלחיצה.</strong> מחזיקים מקש, Pebble מקשיב, והמיקרופון מתבקש רק אז.</li>
<li><strong>M3 — כלים מאחורי הרשאה.</strong> פעולות אמיתיות, כל אחת מאחורי כרטיס האישור, ונגישות וצילום מסך מתבקשים בפעם הראשונה שצריך אותם.</li>
<li><strong>אחר כך.</strong> זיכרון, Focus, ממשק עברי-קודם, ושלד התנועה המלא מגיליון הדמות.</li>
</ul>

<h2>רישיון</h2>

<p>MIT. כל הזכויות שמורות 2026 הלל דרור. ראו <a href="LICENSE">LICENSE</a>.</p>

<p>SQLCipher כלול תחת הרישיון שלו. ראו <a href="THIRD_PARTY_NOTICES.md">THIRD_PARTY_NOTICES.md</a>.</p>

</div>
