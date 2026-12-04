# یادداشت تحویل — PhoneBridge

## هدف و دامنه
PhoneBridge قرار است پیامک و وضعیت/سابقهٔ تماس را بین iPhone بدون سیم‌کارت و Samsung Galaxy A17 4G (One UI 9 / Android 17 طبق اطلاعات فعلی) به‌صورت مستقیم و بدون سرور اینترنتی همگام کند. BLE برای کانال کنترل و همگام‌سازی است؛ برای صدای زنده، کد L2CAP و audio pipeline در هر دو اپ وجود دارد، اما کارکرد صدای PSTN روی دستگاه هدف هنوز اثبات نشده است.

## تصمیم‌های تثبیت‌شده
- ارتباط عادی مستقیم از طریق BLE و بدون سرور اینترنتی.
- جفت‌سازی با کلید مشترک و نشست احراز‌شده/رمزشده؛ کلید جفت‌سازی نباید از طریق Bluetooth ارسال شود.
- پیامک‌ها در رابط PhoneBridge برای iOS نمایش داده می‌شوند؛ اپ ثالث iOS نمی‌تواند پیامک‌ها را به برنامهٔ Messages وارد کند.
- Wireless debugging فقط گزینه‌ای برای راه‌اندازی helper محلی ADB است و باید اختیاری، با رضایت کاربر و محدود به دستورات لازم باشد؛ ADB مسیر انتقال صدای تماس نیست.
- `AudioRecord` با منابع معمولی مانند `MIC` یا `VOICE_COMMUNICATION` دسترسی قابل‌اتکا به صدای PSTN را تضمین نمی‌کند.
- مستندات Tether: https://github.com/amirwmr/tether ، به‌ویژه `docs/SETUP.md`، `docs/ARCHITECTURE.md` و `docs/devices/android-versions.md`. گزارش دستگاه Galaxy A54 روی Android 17، سازگاری Galaxy A17 4G را ثابت نمی‌کند.

## آنچه تا زمان توقف انجام شده
### Android
- `GattMessageFramer.kt`: قطعه‌بندی و بازسازی پیام‌های GATT متناسب با MTU.
- `SmsHistoryManager.kt`: خواندن پیامک‌های اخیر از SMS provider و آماده‌سازی chunkهای تاریخچه.
- `BLEPeripheralServer.kt`: صف و قطعه‌بندی اعلان‌های BLE، نگهداری رویدادها تا احراز هویت، درخواست/ارسال تاریخچهٔ SMS، نتیجهٔ تماس خروجی با `requestId`، شروع L2CAP و به‌روزرسانی هم‌زمان PSM؛ تلاش مجدد محدود برای اعلان‌های ردشده.
- `AudioBridgeManager.kt`: خواندن کامل فریم‌های ورودی از stream، چون read سوکت ممکن است فقط بخشی از header/frame را برگرداند.
- `security/PairingKeyStore.kt` و `security/SecureSession.kt`: ذخیرهٔ امن کلید و نشست رمزگذاری‌شدهٔ کنترل BLE.
- `audio/AudioBridgeManager.kt`, `AudioProcessing.kt` و `L2CAPChannelManager.kt`: اجزای ضبط/پخش، پردازش و انتقال صوت؛ وجود کد به معنی کارکرد صدای PSTN نیست.
- `SmsReceiver.kt`: شناسهٔ رویداد برای پیامک زنده و timestamp میلی‌ثانیه‌ای.
- `AndroidManifest.xml` به‌روزرسانی شده تا backup اپ غیرفعال باشد.

### iOS
- `GattMessageFramer.swift`: قطعه‌بندی و بازسازی پیام‌های GATT.
- `Bluetooth/SecureSession.swift`: نشست رمزگذاری‌شده و پاک‌سازی کلید از Keychain.
- `SMSStore.swift` و `SMSInboxView.swift`: نگهداری محلی پیامک‌ها، وضعیت sync، صف پیام‌های ارسالی، صندوق و نمای گفتگو.
- `BLEClient.swift`: handshake نشست، صف/قطعه‌بندی فرمان‌ها، درخواست تاریخچه، پردازش پاسخ SMS و تماس، اتصال L2CAP و handler رویداد `L2CAP_READY`.
- `Audio/AudioStreamManager.swift`, `AudioProcessing.swift` و `L2CAPChannelManager.swift`: اجزای stream صوت، پردازش و کانال L2CAP.
- `CallManager.swift`: مدیریت CallKit، تماس خروجی با UUID قابل‌تطبیق، شروع stream پس از `CALL_ACTIVE` و پایان تماس remote بدون ارسال hangup تکراری.
- `ContentView.swift`: نمایش صندوق پیامک و تنظیم/حذف کلید جفت‌سازی.
- `PhoneBridge.xcodeproj/project.pbxproj`: اضافه‌شدن فایل‌های Swift جدید به build target.

## وضعیت ناتمام و محدودیت‌ها
- Build کامل محلی ممکن نبود: JDK نصب/قابل‌شناسایی نیست و `xcodebuild` در دسترس نیست چون developer directory روی Command Line Tools است، نه Xcode. Swift syntax parse و اعتبارسنجی `project.pbxproj` با `plutil` موفق شدند؛ تست اجرایی انجام نشده است.
- فایل `.agents/tasks/audio-protocol-investigation.md` گزارش بررسی قبلی است و لزوماً وضعیت فعلی را منعکس نمی‌کند. در کد فعلی `hasConnectedDevices()`، به‌روزرسانی هم‌زمان PSM، handler رویداد `L2CAP_READY` و تطبیق `DIAL_RESULT` با `requestId` دیده می‌شوند؛ یافته‌های گزارش دربارهٔ این موارد باید با نسخهٔ فعلی دوباره سنجیده شوند. گزارش همچنین تعارض SCO را ذکر می‌کند، اما در جست‌وجوی پیاده‌سازی فعلی فراخوانی `startBluetoothSco()` پیدا نشد.
- هنوز باید با build و تست تأیید شود پیام‌های `SMS_HISTORY_*` و `CALL_HISTORY_*` به storeهای iOS می‌رسند، `SMS_SEND_RESULT` و `DIAL_RESULT` درست تطبیق داده می‌شوند و payloadهای بزرگ در GATT به‌درستی قطعه‌بندی/بازسازی می‌شوند.
- `SmsSender.kt` هنوز از sent-intent برای تأیید ارسال اپراتور استفاده نمی‌کند؛ نتیجهٔ فعلی صرفاً پذیرش درخواست توسط Android را نشان می‌دهد، نه تحویل پیامک.
- helper محلی Wireless debugging/ADB پیاده‌سازی نشده است.
- صوت از طریق L2CAP پیاده‌سازی شده، ولی دسترسی به صدای واقعی سلولی در Android با `AudioRecord`/`AudioTrack` تضمین نمی‌شود و تزریق صدا به تماس ممکن است محدودیت سیستمی/سازنده داشته باشد. هنوز روی Galaxy A17 4G آزمایش نشده است.
- نشست امن فعلی برای پیام‌های کنترل BLE است؛ امنیت کانال صوتی L2CAP جداگانه احراز/رمزگذاری نشده است. صدای حساس را از این کانال تا افزودن محافظت مناسب امن فرض نکن.

## ترتیب پیشنهادی ادامهٔ کار
1. از `android-gateway` اجرا شود: `./gradlew :app:compileDebugKotlin`؛ خطاهای کامپایل را پیش از تغییرات تازه اصلاح کن.
2. پروژهٔ `ios-client/PhoneBridge/PhoneBridge.xcodeproj` با scheme `PhoneBridge` build شود و خطاهای واقعی رفع شوند.
3. پس از build، قرارداد `protocol/SPECIFICATION.md` را با پیاده‌سازی دو سمت تطبیق بده؛ تست framing، ordering/chunk loss، نتیجه‌های request-based و تاریخچه را اجرا یا اضافه کن.
4. روی دو دستگاه واقعی، pairing، reconnect، تاریخچه و پیامک زنده، SMS خروجی، تماس ورودی/خروجی و حالت‌های قطع ارتباط آزمایش شوند.
5. صدا را جداگانه بررسی کن: دسترسی واقعی به صدای PSTN و امکان تزریق، زمان‌بندی CallKit/L2CAP، codec و بازیابی اتصال؛ سپس احراز هویت/رمزگذاری کانال صوتی؛ در نهایت تست سازگاری A17 4G. تا قبل از این تست‌ها، قابلیت صدای PSTN را کامل یا امن اعلام نکن.

## وضعیت Git پیش از commit/push نهایی
- در snapshot پیش از این درخواست، شاخه `main` طبق آخرین fetch با `origin/main` همگام بود و تغییرات feature هنوز commit نشده بودند.
- چند فایل مستندات و فایل‌های طراحی/نیازمندی از قبل در وضعیت حذف محلی بودند. این حذف‌ها جدا از کد نهایی نگه داشته شده‌اند؛ قبل از stage یا بازگردانی‌شان باید با کاربر هماهنگ شود.
- `HANDOFF.md` یادداشت تحویل این پیاده‌سازی است.
