# طمني عليك – المرحلة 1 (Flutter + Supabase)

## 1) إعداد Supabase (مرة واحدة)
1. أنشئ حساباً ومشروعاً جديداً على https://supabase.com (احفظ كلمة سر قاعدة البيانات).
2. من القائمة: **SQL Editor ← New query** ← ألصق محتوى `supabase_schema.sql` كاملاً ← **Run**.
   يجب أن تظهر رسالة Success بدون أخطاء.
3. **Authentication ← Sign In / Providers ← Email**: تأكد أنه مفعّل، وأوقف خيار
   **Confirm email** أثناء التجربة (وإلا سيطلب تأكيد البريد قبل الدخول).
4. **Project Settings ← API**: انسخ `Project URL` و `anon public key`
   وضعهما في `lib/config.dart`.

## 2) إعداد Flutter
1. ثبّت Flutter (https://docs.flutter.dev/get-started/install) وتأكد بـ `flutter doctor`.
2. داخل هذا المجلد نفّذ: `flutter create --org com.tammeny .`
   (يضيف مجلدي android وios ولا يمس ملفاتك).
3. أندرويد: افتح `android/app/src/main/AndroidManifest.xml` وأضف قبل وسم `<application`:
   `<uses-permission android:name="android.permission.INTERNET"/>`
   (ضروري لنسخة release، ويعمل debug بدونه).
4. `flutter pub get` ثم وصّل الهاتف (تفعيل USB debugging) و`flutter run`.
5. آيفون: يحتاج Mac وXcode: `cd ios && pod install` ثم `flutter run`.

## 3) سيناريو التجربة
1. هاتف 1: «إنشاء حساب جديد» ← ولي أمر ← «إضافة ابن» ← يظهر كود.
2. هاتف 2: حساب «ابن» ← أدخل الكود ← يظهر الابن عند ولي الأمر فوراً.
3. كود خاطئ 5 مرات ← يُقفل الابن 10 دقائق.
4. كود مستخدم أو مضى عليه 15 دقيقة ← يُرفض.
5. ولي الأمر يلغي الربط ← الابن يعود لشاشة الكود فوراً.
6. أنشئ ولي أمر ثانياً: لا يرى أبناء الأول (عزل العائلات عبر RLS).

## ملاحظات
- المشروع المجاني على Supabase يتوقف بعد أسبوع بلا استخدام؛ يُعاد تشغيله من اللوحة.
- مفتاح `anon` مصمم ليكون داخل التطبيق، والحماية الفعلية من سياسات RLS. لا تضع مفتاح `service_role` في التطبيق أبداً.
