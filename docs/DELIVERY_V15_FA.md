# تحویل نسخه ۱۵ — بیمه، تسویه نهایی، حقوق و HSE

تاریخ: ۲۰۲۶-۱۲-۰۵

## تکمیل و آزموده‌شده

| قابلیت | شاهد |
| --- | --- |
| پرونده بیمه قرارداد | جدول `insurance_profiles` با کنترل شرکت/قرارداد در SQLite |
| موتور محاسبه بیمه | `insurance_rates` نسخه‌دار با `source_ref`، `effective_from/to` و `base_mode`؛ بدون نرخ معتبر خطا می‌دهد |
| پرسنل بیمه | `insurance_personnel` با کنترل دامنه قرارداد |
| گردش مفاصاحساب | `insurance_clearance_requests` + `insurance_clearance_events` با تاریخ/وضعیت/کاربر |
| ثبت مفاصاحساب | `insurance_certificates` با شماره یکتا، SHA-256 اختیاری و وضعیت تأیید |
| آزادسازی سپرده بیمه | فقط با مفاصاحساب `VERIFIED` |
| تسویه نهایی | `contract_closeout_stages`، `final_statements`، `final_statement_lines` |
| سپرده‌ها | `contract_retentions` + `retention_releases` با کنترل مانده |
| گزارش تسویه | `finalSettlementReport` با تعهدات باز و `canClose` |
| حقوق | `employees`، `payroll_runs`، `payroll_lines` با محاسبه و تأیید |
| HSE | `hse_incidents` متصل به قرارداد |
| تدارکات | `purchase_requests` + تبدیل به سفارش خرید با بهای واحد اجباری |

## آزمون‌ها

- `flutter analyze`: بدون ایراد
- `flutter test`: ۱۴۶/۱۴۶
- `python3 -m unittest discover -s tests_python`: ۱۷۷/۱۷۷
- `tool/specialist_checks.py`: ۹/۹

## وابستگی خارجی / باقی‌مانده

- اتصال رسمی به تأمین اجتماعی، مالیات یا بانک وجود ندارد و ادعا نمی‌شود.
- اتصال خودکار اسناد بیمه/حقوق/سپرده به دفتر کل انجام نشده؛ دفتر کل دستی موجود است.
- فروش/فاکتور، دارایی ثابت کامل، بایگانی مکاتبات، بودجه/بستن دوره و RBAC چندکاربره باقی است.
- ساخت APK، امضا و آزمون دستگاه واقعی در این محیط ممکن نیست.
- SQLCipher و رمزگذاری کل پایگاه داده فعال نشده؛ پشتیبان رمزگذاری‌شده موجود است.
