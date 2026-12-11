# صيد الضبان — لعبة iOS مستقلة

لعبة ثلاثية الأبعاد أصلية بـ SwiftUI + SceneKit، بدون أي مكتبات خارجية.
تتجوّل في الصحراء، تتبّع الضبان، وتتصيّدها بالشبكة قبل ما تهرب لجحورها.
فيها مستويات، كومبو، ضب ذهبي نادر، عملات وترقيات (سرعة / شبكة / وقت)،
وحفظ لأفضل نتيجة.

> ملاحظة مهمة: هذا المشروع انبنى على بيئة Linux بدون Xcode، فملف الـ IPA
> **ما انبنى هنا**. أول بناء سحابي (أو على Mac) هو اختبار التجميع الحقيقي.
> إذا طلع لك أي خطأ في البناء، انسخه وارسله ونصلّحه.

## كيف تحصل على ملف IPA غير موقّع؟

### الطريقة الأولى: GitHub Actions (بدون Mac)

1. أنشئ مستودعاً جديداً في GitHub.
2. ارفع **محتويات** مجلد `DhabHunt` (مو المجلد نفسه) إلى جذر المستودع،
   بحيث يكون `project.yml` و`.github` في الجذر مباشرة.
3. ادخل تبويب **Actions** في المستودع. البناء يشتغل تلقائياً عند الرفع
   على فرع `main`، أو شغّله يدوياً من workflow اسمه **Build unsigned IPA**.
4. بعد ما ينجح البناء، ادخل صفحة التشغيل وحمّل الـ artifact
   **DhabHunt-unsigned-ipa** — داخله ملف `DhabHunt-unsigned.ipa`.
5. وقّع الملف وثبّته بطريقتك الخاصة.

### الطريقة الثانية: على Mac

```bash
brew install xcodegen
./build-unsigned-ipa.sh
```

ينتج ملف `DhabHunt-unsigned.ipa` في مجلد المشروع، ثم وقّعه بطريقتك.

## التوقيع

الملف الناتج **غير موقّع** عمداً (`CODE_SIGNING_ALLOWED=NO`) عشان توقّعه أنت.
انتبه إن التوقيع بحساب Apple ID مجاني له حدود معروفة حسب أداة التوقيع
اللي تستخدمها (مثل انتهاء التثبيت بعد 7 أيام وحد لعدد التطبيقات/الأجهزة)،
وهذي حدود من Apple مو من اللعبة.

## بنية المشروع

- `project.yml` — تعريف مشروع XcodeGen (يولّد `DhabHunt.xcodeproj`)
- `DhabHunt/DhabHuntApp.swift` — نقطة دخول التطبيق
- `DhabHunt/ContentView.swift` — واجهة SwiftUI: HUD، عصا تحكم، قوائم
- `DhabHunt/GameController.swift` — حلقة اللعب ومنطق الصيد والنقاط
- `DhabHunt/SceneBuilder.swift` — بناء المشهد ثلاثي الأبعاد والنماذج
- `DhabHunt/Models.swift` — نماذج ومساعدات
- `.github/workflows/build-unsigned-ipa.yml` — بناء سحابي للـ IPA
- `build-unsigned-ipa.sh` — بناء محلي على Mac

المتطلبات: iOS 16+، Swift 5.9+، Bundle ID: `com.waleed.dhabhunt`
(تقدر تغيّره من `project.yml` إذا أداة التوقيع طلبت غيره).
