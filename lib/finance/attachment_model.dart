/// File attachments are stored inside the encrypted SQLite database itself.
/// This guarantees the password-protected .svb backup always contains them.
enum AttachmentEntity {
  contract('contract', 'قرارداد'),
  expense('expense', 'هزینه'),
  statement('statement', 'صورت‌وضعیت');

  const AttachmentEntity(this.code, this.label);
  final String code;
  final String label;

  String get table => switch (this) {
        AttachmentEntity.contract => 'contracts',
        AttachmentEntity.expense => 'expenses',
        AttachmentEntity.statement => 'statements',
      };
}

const attachmentMaxBytes = 10 * 1024 * 1024;

String? validateAttachment({
  required AttachmentEntity entity,
  required String fileName,
  required String mimeType,
  required int byteLength,
}) {
  final name = fileName.trim();
  if (name.isEmpty || name.length > 200) {
    return 'نام فایل باید بین ۱ تا ۲۰۰ نویسه باشد.';
  }
  if (name.contains('/') || name.contains('\\') || name.contains('..')) {
    return 'نام فایل شامل مسیر یا نویسه غیرمجاز است.';
  }
  final mime = mimeType.trim();
  if (mime.isEmpty || mime.length > 120 || !mime.contains('/')) {
    return 'نوع فایل (MIME) معتبر نیست.';
  }
  if (byteLength <= 0) return 'فایل خالی قابل پیوست نیست.';
  if (byteLength > attachmentMaxBytes) {
    return 'حجم فایل بیش از ۱۰ مگابایت است.';
  }
  if (!AttachmentEntity.values.contains(entity)) {
    return 'نوع سند پیوست معتبر نیست.';
  }
  return null;
}

String attachmentSizeLabel(int bytes) {
  if (bytes < 1024) return '$bytes بایت';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} کیلوبایت';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} مگابایت';
}
