# آمادگی تجاری — نقشه ۸ فاز

این سند وضعیت واقعی هر فاز را نشان می‌دهد. «تکمیل و آزموده‌شده» فقط برای
بخش‌هایی است که در همین مخزن کد و آزمون دارند.

| فاز | وضعیت | شاهد / محدودیت |
|---|---|---|
| ۱. زیرساخت سرور | اسکلت تقویت‌شده | `server/bin/server.dart` با `/health`، `/auth/register`، `/auth/login`، `/contracts`، `/sync/field-report` و `/sync/pending`؛ PBKDF2 + JWT HMAC، TLS optional (env TLS_CERT/TLS_KEY)، RBAC (role در token)، ذخیره JSON persistent. برای تولید نیاز به DB مشترک و گواهینامه TLS واقعی دارد. |
| ۲. همگام‌سازی آفلاین | تکمیل و آزموده‌شده (صف + conflict resolution) | `lib/data/sync_service.dart` + جدول `field_sync_queue` + کلید یکتای کلاینت؛ `resolveConflicts()` و `syncAll()` (Last-Write-Wins) اضافه شد. آزمون سناریو ۱۰. |
| ۳. امنیت داده | تکمیل و آزموده‌شده (رمزنگاری فایل) | `lib/security/at_rest_encryption.dart` با AES-256-GCM و PBKDF2؛ پشتیبان رمزگذاری‌شده قبلی حفظ شده. رمزگذاری خودکار SQLite با SQLCipher نیازمند بسته بومی است. |
| ۴. ماژول‌های داخلی | حداقل تجاری + HSE | صفحه `lib/screens/commercial_modules_screen.dart` برای فاکتور فروش، حقوق، دارایی ثابت و HSE (حوادث/ایمنی) با ذخیره محلی. `transferStock` و `returnPurchaseOrder` در `InventoryStore` اضافه شد. |
| ۵. هوش مصنوعی | آماده اتصال | `lib/ai/ai_client.dart` با endpoint/key از `--dart-define`؛ به‌صورت پیش‌فرض خاموش. نیازمند کلید و سرویس مدل. |
| ۶. کیفیت و CI | تکمیل و آزموده‌شده | `.github/workflows/flutter.yml` شامل format، analyze، تست Flutter، تست Python و دروازه‌های تخصصی. |
| ۷. انتشار و عملیات | اسکریپت آماده | `tool/build_release.sh` برای APK/AAB؛ کلید امضا و حساب فروشگاه بیرونی است. |
| ۸. حقوقی و تجاری | قالب آماده | `LEGAL.md`، `PRIVACY.md` و `COMMERCIAL.md`؛ نیازمند اطلاعات واقعی ناشر و بازبینی حقوقی. |

## گام بعدی پیشنهادی
1. اتصال `server/bin/server.dart` به SQLite و هش رمز واقعی.
2. افزودن SQLCipher یا رمزگذاری کل پایگاه داده.
3. تکمیل حواله انبار، برگشت خرید و HSE.
4. تست روی دستگاه واقعی و امضای APK.
