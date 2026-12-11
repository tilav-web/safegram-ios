# 🛡️ SafeGram iOS (`v13.5 Emerald Edition`) — Texnik Hujjat va Yig‘ish Qo‘llanmasi

Ushbu katalogda rasmiy **Telegram-iOS 13.5** ustiga qurilgan **SafeGram iOS** manba kodi joylashgan.

---

## 1. Qo‘shilgan Modullar va Arxitektura

* **`build-system/safegram-configuration.json` va `Telegram/Telegram-iOS/Config-Fork.xcconfig`:**
  * `bundle_id`: `org.safegram.tilav`
  * `api_id`: `36565785` (`my.telegram.org` rasmiy SafeGram kaliti)
  * `app_specific_url_scheme`: `safegram`
  * `Info.plist` / `InfoBazel.plist`: O‘zbekiston bank ilovalari (`clickup`, `payme`, `uzumbank`, `anorbank`, `tbcbank`, `kapitalbank`, `iym`, `nbu`, `agrobank`, `xalqbank`, `paynet`, `zoomrad`) `LSApplicationQueriesSchemes` ro‘yxatiga kiritilgan.
* **Zumrad-Yashil (Emerald) Dizayn (`submodules/TelegramPresentationData` + `AppIcons.xcassets`):**
  * Kunduzgi urg‘u: `#10B981`, Tungi urg‘u: `#34D399`, Chiquvchi pufakchalar: `#0D7A56` / `#1E5948`.
  * Barcha 45 ta iPhone va iPad piktogrammalari SafeGram brendiga almashtirilgan.
* **`submodules/SafegramCore` (Xavfsizlik va Maxfiylik Yadrosi):**
  * `SafegramConfig.swift`: Ghost Mode, Anti-Delete, Edit History, View-Once sozlamalari; bu to‘rttasi barcha buildlarda, App Store ham, mavjud (`stealthFeaturesAvailable`; `-DSAFEGRAM_APPSTORE_SAFE` endi ularni o‘chirmaydi). Tahdid chorasini tanlash yo‘q: xavfli kiruvchi fayl har doim faqat shu qurilmada zararsizlantiriladi (fayl olib tashlanadi, matn ogohlantirishga almashtiriladi) va ilova ichida ogohlantirish chiqadi. Serverda yoki suhbatdoshda hech narsa o‘chirilmaydi, jo‘natuvchi bloklanmaydi, tahdid haqida backendga hech narsa yuborilmaydi.
  * `SafegramFileShield.swift`:
    * **iOS Maxsus Profil/Sertifikat Blokirovkasi:** `.mobileconfig`, `.mobileprovision` (MDM/VPN/DNS o‘g‘irlovchi profillar), `.cer`/`.crt`/`.p12` (soxta SSL sertifikatlar), `.ipa`/`.tipa` va fishing `.ics` taqvim fayllari (Magic Bytes bilan!).
    * **Hujjat va nom aldovlari:** Unicode RTL belgili fayl nomlari, iOS xavfli kengaytmali ikki qavatli nomlar (`Jarima.pdf.mobileconfig`, `.jpg.ipa`), JavaScript/Launch'li PDF, skriptli SVG, fishing HTML, makroli Office, ZipSlip va ichida iOS profili/`.ipa` bo‘lgan arxivlar, SHA-256 qora ro‘yxat.
    * Android/Windows fayllari (`.apk`, `.dex`, `.exe`, MZ) iOS'da tekshirilmaydi: APK/EXE qalqoni va uzatish himoyasi olib tashlangan.
  * `SafegramLinkSecurity.swift`: `777000` login kodini (OTP) 15 daqiqa davomida begona chat/botlarga yuborish yoki forward qilishni bloklaydi + fishing domenlar (`openbudget`, `click`, `uzum`, `payme`, IP-serverlar, Punycode) qalqoni.
  * `SafegramBankManager.swift`: 45+ O‘zbekiston banklari BIN bazasi (`Uzcard 8600/5614/6262`, `Humo 9860`), Luhn Mod-10 tekshiruvi va o‘rnatilgan bank ilovalarini aniqlash.
  * `SafegramPhotoShield.swift`: Apple **`Vision` (`VNRecognizeTextRequest`)** orqali 0 MB qo‘shimcha model yuklamasdan oflayn rasm OCR + 5 toifali o‘zbek/rus/ingliz firibgarlik detektori + **`ImageIO` EXIF GPS** tekshiruvchisi.
  * `SafegramVaultAndHistory.swift`: Face ID / Touch ID (`LocalAuthentication`) bilan yashirin chatlar hamda tahrirlangan/o‘chirilgan xabarlar xotirasi. Yashirin chatlarga kirish faqat ochiq yo‘l bilan: Safegram sozlamalari → «Yashirin chatlar» yoki pastdagi «Chatlar» tugmasini bosib turganda chiqadigan menyudagi «Yashirin chatlar» (`openSafegramHiddenChats`, App Store 2.3.1: yashirin trigger yo‘q). Soxta (decoy) parol o‘rnatilgan bo‘lsa, Face ID o‘tkazib yuboriladi va faqat parol so‘raladi.
* **`submodules/SafegramUI`:**
  * `SafegramSettingsController.swift`: Asosiy sozlamalar (`PeerInfoSettingsItems.swift`) ichiga ulangan to‘liq SafeGram boshqaruv paneli va **5-soniyalik `SafegramPaymentGuard` to‘lov qalqoni**.
* **Bepul Chat Tarjimoni (`submodules/TranslateUI`):** Telegram Premiumsiz chatlarni avtomatik tarjima qilish yoqilgan.

---

## 2. macOS yoki Cloud CI'da Yig‘ish (Build) va Testlash

### A. `SafegramCore` Unit Testlarini Ishga Tushirish (macOS)
```bash
cd ios
./build-input/bazel-9.2.0-darwin-arm64 test //submodules/SafegramCore:SafegramCoreTests --test_output=all
```

### B. iPhone Simulator Uchun Yig‘ish (`Make.py`)
```bash
cd ios
git submodule update --init --recursive --depth 1
python3 build-system/Make/Make.py \
  --overrideXcodeVersion \
  --cacheDir ~/telegram-bazel-cache \
  build \
  --configurationPath build-system/safegram-configuration.json \
  --codesigningInformationPath build-system/fake-codesigning \
  --buildNumber=1350 \
  --configuration=debug_sim_arm64
```

### C. TestFlight / App Store Uchun `.ipa` Yig‘ish
Apple Developer Program akkountingizdagi `team_id` ni `build-system/safegram-configuration.json` ga kiriting va Provisioning Profile'lar bilan quyidagi buyruqni bering:
```bash
python3 build-system/Make/Make.py \
  --cacheDir ~/telegram-bazel-cache \
  build \
  --configurationPath build-system/safegram-configuration.json \
  --codesigningInformationPath /path/to/your-codesigning-profiles \
  --buildNumber=1350 \
  --configuration=release_arm64
```
