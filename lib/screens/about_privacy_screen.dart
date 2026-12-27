import 'package:flutter/material.dart';
import '../core/brand.dart';
import '../core/theme.dart';
import '../data/offline_store.dart';
import '../widgets/ui.dart';

/// Honest offline data/privacy notice; not a substitute for publisher legal docs.
/// Text must stay consistent with PRIVACY.md and LEGAL.md in the repository.
class AboutPrivacyScreen extends StatefulWidget {
  const AboutPrivacyScreen({super.key, required this.store});
  final OfflineStore store;

  static const publisherFa = 'صبا گستر اراک';

  @override
  State<AboutPrivacyScreen> createState() => _AboutPrivacyScreenState();
}

class _AboutPrivacyScreenState extends State<AboutPrivacyScreen> {
  String? _operator;
  bool _loadingOperator = true;

  @override
  void initState() {
    super.initState();
    _loadOperator();
  }

  Future<void> _loadOperator() async {
    try {
      final name = await widget.store.operatorName();
      if (mounted) setState(() => _operator = name);
    } catch (_) {
      // Keep the section usable; the name is optional.
    } finally {
      if (mounted) setState(() => _loadingOperator = false);
    }
  }

  Future<void> _editOperator() async {
    final controller = TextEditingController(text: _operator ?? '');
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('نام کاربر انجام‌دهنده عملیات'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 120,
          decoration: const InputDecoration(
            hintText: 'مثلاً مریم رضایی',
            helperText: 'این نام در تاریخچه اسناد مالی ثبت می‌شود.',
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('انصراف')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, controller.text),
              child: const Text('ذخیره')),
        ],
      ),
    );
    controller.dispose();
    if (value == null || !mounted) return;
    try {
      await widget.store.setOperatorName(value);
      await _loadOperator();
      if (mounted) {
        showFeedback(
            context,
            value.trim().isEmpty
                ? 'نام کاربر پاک شد.'
                : 'نام کاربر در پایگاه داده رمزگذاری‌شده ذخیره شد.');
      }
    } catch (error) {
      if (mounted) {
        showFeedback(context, 'ذخیره نام کاربر انجام نشد: $error', error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('درباره برنامه و حریم خصوصی')),
        body: ListView(padding: const EdgeInsets.all(18), children: [
          ..._staticContent(),
          const SizedBox(height: 12),
          VipCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('نام کاربر انجام‌دهنده عملیات',
                    style: TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text(
                  _loadingOperator
                      ? 'در حال خواندن...'
                      : (_operator ??
                          'ثبت نشده — در تاریخچه اسناد مالی «سیستم» نوشته می‌شود.'),
                  style: const TextStyle(color: muted),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _loadingOperator ? null : _editOperator,
                    icon: const Icon(Icons.badge_outlined),
                    label: const Text('ثبت یا تغییر نام کاربر'),
                  ),
                ),
              ],
            ),
          ),
        ]));

  List<Widget> _staticContent() => const [
          VipCard(
              child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.verified_user_outlined, color: champagne, size: 36),
              SizedBox(height: 10),
              Text(productNameFa,
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
              SizedBox(height: 4),
              Text(
                  'نسخه $appVersionFa — قرارداد، متره و صورت‌وضعیت، هزینه و پرداخت و دریافت، بودجه، انبار و خرید، مناقصه، CRM، ریسک، حقوقی، ناوگان، فروش، دارایی ثابت، بیمه و مفاصاحساب، حقوق و HSE، دفتر کل و همگام‌سازی',
                  style: TextStyle(color: champagne)),
              SizedBox(height: 4),
              Text('ناشر: ${AboutPrivacyScreen.publisherFa}',
                  style: TextStyle(color: muted)),
              SizedBox(height: 12),
              Text(
                  'این برنامه برای ثبت قراردادها، متره، اسناد مالی و گزارش‌های '
                  'آفلاین طراحی شده است. محاسبات مالی و کنترل داده‌ها باید پیش از '
                  'استناد رسمی با اسناد همان قرارداد تطبیق داده شوند. برنامه سند '
                  'رسمی مالیاتی یا بیمه‌ای صادر نمی‌کند و امضای دیجیتال قانونی ندارد.',
                  style: TextStyle(height: 1.7)),
            ],
          )),
          SizedBox(height: 16),
          SectionHeading('حریم خصوصی و محل داده‌ها'),
          SizedBox(height: 10),
          VipCard(
              child: Text(
                  'اطلاعات قرارداد، مبالغ، اسناد مالی، پیوست مدارک و عکس‌های '
                  'گزارش میدانی در پایگاه‌داده SQLite داخل حافظه اختصاصی این دستگاه '
                  'ذخیره می‌شود. رکوردهای فروش/فاکتور، لیست حقوق، دارایی ثابت و حوادث '
                  'HSE از نسخه ۱۸ در پایگاه داده رمزگذاری‌شده ذخیره می‌شوند و '
                  'رکوردهای قدیمی فایل تنظیمات به‌طور خودکار به آن منتقل '
                  'می‌شوند.\n\n'
                  'برنامه برای کارکرد اصلی به حساب یا سرور اجباری متصل نیست و هیچ '
                  'ابزار تحلیلی، تبلیغاتی، گزارش خطا یا ردیابی ندارد. اگر کاربر '
                  'پرتال یا همگام‌سازی با سرور را فعال کند، داده‌های شرکت و قرارداد به '
                  'سروری که خودش نشانی آن را وارد کرده ارسال می‌شود. فایل گزارش یا '
                  'پشتیبان فقط با اقدام شما از طریق پنجره اشتراک‌گذاری دستگاه به '
                  'برنامه مقصد منتقل می‌شود.\n\n'
                  'پایگاه‌داده روی اندروید با SQLCipher رمزگذاری می‌شود و کلید تصادفی '
                  'آن در حافظه امن گوشی نگه داشته می‌شود. اگر کلید حذف شود (مثلاً با پاک '
                  'کردن داده‌های برنامه)، پایگاه‌داده باز نمی‌شود و فقط از پشتیبان قابل '
                  'بازیابی است. فایل تنظیمات برنامه (شرکت و قرارداد انتخابی و تنظیم '
                  'قفل ورود) رمزگذاری نمی‌شود؛ بنابراین قفل دستگاه، '
                  'به‌روزرسانی امنیتی و محافظت فیزیکی گوشی ضروری هستند. قفل اختیاری '
                  'برنامه (رمز، الگو یا اثر انگشت گوشی) صرفاً دسترسی از داخل رابط '
                  'کاربری را محدود می‌کند.\n\n'
                  'فایل‌های پیوست مدارک و عکس‌های میدانی نیز داخل همین پایگاه‌داده '
                  'ذخیره می‌شوند؛ بنابراین همراه آن رمزگذاری می‌شوند و در پشتیبان '
                  'رمزگذاری‌شده .svb حضور دارند.\n\n'
                  'پشتیبان‌های خروجی با رمز انتخابی کاربر (حداقل ۱۲ نویسه) و '
                  'AES-256-GCM محافظت می‌شوند؛ رمز را جدا از فایل و خارج از گوشی '
                  'نگهداری کنید. برنامه رمز را ذخیره نمی‌کند و اگر رمز گم شود، بازیابی '
                  'پشتیبان ممکن نیست. نسخه بازگشت اضطراری که پس از بازیابی ممکن است '
                  'روی دستگاه بماند هم مثل پایگاه‌داده اصلی رمزگذاری شده است و از صفحه '
                  'پشتیبان‌گیری قابل حذف است.\n\n'
                  'با پاک کردن داده‌های برنامه از تنظیمات گوشی یا حذف برنامه، پایگاه '
                  'داده، پیوست‌ها، عکس‌ها و تنظیمات روی آن گوشی پاک می‌شوند؛ پشتیبان‌هایی '
                  'که بیرون از برنامه نگه داشته‌اید پاک نمی‌شوند.',
                  style: TextStyle(height: 1.8))),
          SizedBox(height: 16),
          SectionHeading('محدودیت‌های انتشار'),
          SizedBox(height: 10),
          VipCard(
              child: Text(
                  'این نسخه بدون آزمون واقعی روی دستگاه‌های هدف و آزمون بازیابی با '
                  'داده نمونه نباید به‌عنوان محصول تجاری نهایی معرفی یا منتشر شود. '
                  'متن کامل حریم خصوصی و شرایط استفاده پیش از عرضه عمومی باید با '
                  'بازبینی حقوقی نهایی شود.\n\n'
                  'نرخ مالیات، ضرایب پیمان، کسورات و صورت‌وضعیت‌ها به اسناد و قوانین '
                  'حاکم بر هر قرارداد وابسته‌اند و برنامه جایگزین تأیید مالی و '
                  'فنی متخصص نیست.',
                  style: TextStyle(color: muted, height: 1.8))),
        ];
}
