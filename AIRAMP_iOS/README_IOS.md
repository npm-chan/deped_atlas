# AIRA (AIRAMP) — iOS / iPhone App

Ito ang iOS na bersyon ng AIRAMP Flutter app. **Pareho ang lahat ng features** sa orihinal — walang tinanggal o binagong feature. Ang `ios/` folder at ang mga setting nito lang ang inayos para tumakbo at ma-install sa iPhone.

---

## Mahalagang paalala tungkol sa `.ipa`

Ang `.ipa` ay ang file na naka-install sa iPhone. Para makabuo ng `.ipa`, kailangan ng:

1. **macOS + Xcode** (para i-compile ang iOS app), at
2. **Apple account** (libreng Apple ID para sa sariling iPhone, o Apple Developer Program para sa TestFlight / App Store).

Ang machine na ginamit sa paggawa nito ay Linux, kaya **hindi ito mismo ang nag-compile ng `.ipa`**. Ang build ay ginawa sa macOS runner ng GitHub Actions (`Build iOS IPA (unsigned)`), at ang resulta ay nakalagay sa GitHub Releases.

---

## Naka-build na ang IPA

Ang `AIRA-1.0.0-unsigned.ipa` (28.9 MB) ay nakalista na sa GitHub Release:

**https://github.com/npm-chan/deped_atlas/releases/download/ios-v1.0.0/AIRA-1.0.0-unsigned.ipa**

- Bundle ID: `com.aral.airamp`
- App name sa iPhone: `AIRA`
- Version: 1.0.0 (build 2), minimum iOS 15.0
- Unsigned ito (walang Apple signature). **I-sign at i-install muna gamit ang Sideloadly o AltStore** (tingnan ang Paraan A sa ibaba) bago lumabas sa iPhone.

---

## Paraan A — Pag-install sa iPhone gamit ang Sideloadly / AltStore (Windows o Mac)

1. I-download ang `AIRA-1.0.0-unsigned.ipa` mula sa link sa itaas.
2. I-install ang **Sideloadly** (https://sideloadly.io) o **AltStore** (https://altstore.io) sa computer.
3. Ikabit ang iPhone sa computer.
4. I-drop ang `.ipa` sa Sideloadly, ilagay ang iyong Apple ID at password, tapos pindutin ang **Start**.
5. Sa iPhone: **Settings → General → VPN & Device Management** → i-trust ang developer.
   Sa iOS 16 pataas, buksan muna ang **Settings → Privacy & Security → Developer Mode** kung hihilingin ito, tapos i-restart ang iPhone.

Paalala para sa libreng Apple ID:
- 7 araw lang ang bisa ng app, tapos i-install ulit gamit ang Sideloadly.
- May limit ang Apple sa bilang ng apps na naka-sign gamit ang libreng Apple ID.

### Kung gusto mong mag-build muli (GitHub Actions)

1. I-push ang pagbabago sa `AIRAMP_iOS` (o pindutin ang **Run workflow** sa Actions tab).
2. Buksan ang **Actions** → **Build iOS IPA (unsigned)** → hintayin ang job na `macos-26-intel` o `macos-15-intel`.
3. I-download ang artifact **AIRA-unsigned-ipa-<runner>**.
4. Awtomatikong tatakbo ang **Publish iOS IPA release** kapag tapos na ang build at may IPA artifact; lalabas ang bagong `.ipa` sa GitHub Release. Puwede ring patakbuhin nang mano-mano: **Actions** → **Publish iOS IPA release** → **Run workflow**, o mag-push ng tag na `ios-publish-*`. Puwede ring maglagay ng `build_run_id` at `release_tag` kung gusto ng tiyak na build o tag.

---

## Paraan B — May Mac (Xcode + Flutter)

Kailangan: macOS, Xcode, Flutter 3.50.4 (o mas bago), at CocoaPods (`sudo gem install cocoapods` — kailangan ito ng 3 plugins: `flutter_local_notifications`, `flutter_tts`, `path_provider_foundation`; kusa nang gagawa ng Podfile ang Flutter). Sa GitHub Actions runner, naka-install na ang CocoaPods.

```bash
cd AIRAMP_iOS
flutter pub get
./scripts/build_ios_ipa.sh --unsigned
```

Lalabas ang file sa: `dist/AIRA-1.0.0-unsigned.ipa`.

Para direktang ilagay sa naka-kabit na iPhone (libreng Apple ID, Personal Team):

```bash
open ios/Runner.xcworkspace
```

Sa Xcode:
1. Piliin ang **Runner** sa kaliwa.
2. Buksan ang **Signing & Capabilities**.
3. Sa **Team**, piliin ang iyong Apple ID (Personal Team).
4. Piliin ang naka-kabit na iPhone sa taas, tapos pindutin ang **Run** (▶).

---

## Paraan C — Signed `.ipa` / TestFlight / App Store (bayad na Apple Developer, galing sa Mac)

Kailangan ng Apple Developer Program ($99/taon) at **Team ID** (makikita sa https://developer.apple.com/account → Membership details). Naka-sign in ka dapat sa Xcode (Settings → Accounts), o gumamit ng App Store Connect API key (tingnan ang Paraan D).

```bash
cd AIRAMP_iOS

# Ad-hoc (para sa mga iPhone na nakarehistro sa developer account)
TEAM_ID=XXXXXXXXXX ./scripts/build_ios_ipa.sh --signed --method ad-hoc

# TestFlight / App Store
TEAM_ID=XXXXXXXXXX ./scripts/build_ios_ipa.sh --signed --method testflight --build-number 3
```

Ang `.ipa` ay lalabas sa `dist/` (`AIRA-1.0.0-testflight.ipa` o `AIRA-1.0.0-ad-hoc.ipa`). Para sa TestFlight/App Store, i-upload ito gamit ang **Transporter** app o ang **Xcode → Organizer → Distribute App**.

Ang script ay gumagawa ng `ios/Flutter/Team.xcconfig` (hindi kasama sa git) para sa Team ID. Puwede ring direktang i-set ang Team sa Xcode → Signing & Capabilities.

---

## Paraan D — Signed build sa GitHub Actions (TestFlight o ad-hoc)

Dito hindi na kailangan ng Sideloadly. Nasa workflow na `.github/workflows/build-ios-ipa-signed.yml` ang buong signed build: kusa itong humihingi sa Apple ng distribution certificate at provisioning profile (automatic signing), gumagawa ng signed `.ipa`, at puwedeng mag-upload sa TestFlight.

### 1. Gumawa ng App Store Connect API key

1. Buksan ang https://appstoreconnect.apple.com → **Users and Access** → **Integrations** → **App Store Connect API** → **Team Keys** → **+**.
2. Pangalanan (hal. `github-actions`) at bigyan ng role na **Admin** (kailangan ito para makagawa ng distribution certificate ang `xcodebuild`).
3. I-download ang `AuthKey_XXXXXXXXXX.p8` (isang beses lang ito makikita).
4. Kopyahin ang **Key ID** at ang **Issuer ID** (nasa itaas ng listahan).

### 2. Ilagay ang secrets sa GitHub

Sa repo: **Settings → Secrets and variables → Actions → New repository secret**:

| Secret | Halaga |
|---|---|
| `IOS_TEAM_ID` | Team ID sa https://developer.apple.com/account → Membership details |
| `APPSTORE_API_KEY_ID` | Key ID ng API key |
| `APPSTORE_API_ISSUER_ID` | Issuer ID |
| `APPSTORE_API_PRIVATE_KEY` | Buong nilalaman ng `AuthKey_XXXXXXXXXX.p8` (kasama ang `-----BEGIN PRIVATE KEY-----` at `-----END PRIVATE KEY-----`) |

Paalala: para sa TestFlight, kailangan may app record na sa App Store Connect na may bundle ID `com.aral.airamp` (My Apps → + → New App). Kung ad-hoc, irehistro muna ang UDID ng iPhone sa https://developer.apple.com/account → Devices.

### 3. Patakbuhin ang workflow

1. Buksan ang **Actions** → **Build signed iOS IPA (TestFlight / ad-hoc)** → **Run workflow**.
2. Piliin ang **Build type**: `testflight` o `ad-hoc`.
3. Kusa nang itinatakda ang build number sa GitHub run number para laging bago ang upload sa TestFlight. Puwede ring maglagay ng sariling `build_number` (mas mataas dapat kaysa sa huling na-upload).
4. Pagkatapos: nasa artifact **AIRA-signed-ipa-testflight** o **AIRA-signed-ipa-ad-hoc** ang signed `.ipa`.
   - `testflight`: naka-upload na sa App Store Connect kung naka-on ang **Upload to TestFlight**; hintayin ang processing (mga ilang minuto) bago lumabas sa TestFlight. Puwede ring i-upload nang manwal ang `.ipa` gamit ang **Transporter**.
   - `ad-hoc`: i-install ang `.ipa` sa mga nakarehistrong iPhone gamit ang Apple Configurator, Xcode, o install link (hal. Diawi).

---

## Mga iOS setup na naidagdag

| Bahagi | Detalye |
|---|---|
| Bundle ID | `com.aral.airamp` (palitan sa Xcode → Runner → Signing & Capabilities kung iba ang gusto; irehistro din sa Apple Developer at Firebase kung gagamitin) |
| App name sa home screen | `AIRA` |
| Minimum iOS | iOS 15.0 (kailangan ng Firebase iOS SDK) |
| App icon | AIRA mascot, kumpleto ang lahat ng iOS sizes (20×20 hanggang 1024×1024) |
| Launch screen | Dark navy (`#0A1420`) na may AIRA mascot |
| Permissions (Info.plist) | Camera (QR scan), Photo Library (pag-upload ng profile photo, files, submissions), Photo Library Add (pag-save ng documents) |
| Notifications | Naka-set ang notification delegate sa `AppDelegate.swift` para lumabas ang local alerts habang bukas ang app |
| Pag-open ng na-download na file | Gumagamit ng `open_filex` sa iPhone (nasa dependencies na ito dati) |
| Export compliance | `ITSAppUsesNonExemptEncryption = false` |
| Swift Package Manager | Naka-enable (default ng Flutter 3.44+); 15 iOS plugins ang kasama |

### Tungkol sa Firebase sa iOS

Ang `lib/firebase_options.dart` ay may config para sa **web** at **android** lang (gaya ng orihinal). Sa iPhone, dinaanan nito ang web config. Ang **Supabase** pa rin ang pangunahing database at realtime chat, kaya gumagana ang app kahit hindi pa nakarehistro ang iOS app sa Firebase.

Kung gusto mong gumana rin ang Firebase iOS SDK (hal. Firebase Auth / Firestore SDK) sa iPhone:

1. Buksan ang Firebase Console → project `aira-demo-live` → **Add app** → **iOS**.
2. Ilagay ang bundle ID: `com.aral.airamp`.
3. I-download ang `GoogleService-Info.plist` at ilagay sa `ios/Runner/`.
4. Idagdag ang `ios` na `FirebaseOptions` (mula sa `GoogleService-Info.plist`) sa `lib/firebase_options.dart` at idagdag ang `case TargetPlatform.iOS: return ios;`.

---

## Mga file na mahalaga

```
AIRAMP_iOS/
├── lib/                      # Dart code (pareho sa orihinal, plus iOS file-open fix)
├── assets/                   # Images at audio
├── ios/                      # Xcode project (naka-configure na)
│   ├── Runner.xcodeproj/
│   ├── Runner/Info.plist     # Permissions, app name, display settings
│   ├── Runner/AppDelegate.swift
│   └── Runner/Assets.xcassets/  # App icon at launch image
├── scripts/build_ios_ipa.sh  # Build script para sa macOS
├── .github/workflows/build-ios-ipa.yml  # Libreng macOS build sa GitHub Actions (unsigned)
├── .github/workflows/build-ios-ipa-signed.yml  # Signed build (TestFlight / ad-hoc)
├── .github/workflows/publish-ios-ipa.yml  # Release sa GitHub Releases
├── pubspec.yaml
└── pubspec.lock
```
