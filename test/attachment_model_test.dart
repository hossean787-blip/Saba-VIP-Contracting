import 'package:flutter_test/flutter_test.dart';
import 'package:saba_vip_contracting/finance/attachment_model.dart';

void main() {
  test('valid document is accepted for every supported entity', () {
    for (final entity in AttachmentEntity.values) {
      expect(
          validateAttachment(
            entity: entity,
            fileName: 'قرارداد-امضا.pdf',
            mimeType: 'application/pdf',
            byteLength: 1024,
          ),
          isNull);
    }
  });

  test('empty, path-like and oversized names are rejected', () {
    expect(
        validateAttachment(
            entity: AttachmentEntity.contract,
            fileName: '   ',
            mimeType: 'application/pdf',
            byteLength: 10),
        isNotNull);
    expect(
        validateAttachment(
            entity: AttachmentEntity.contract,
            fileName: '../secret.pdf',
            mimeType: 'application/pdf',
            byteLength: 10),
        isNotNull);
  });

  test('empty and oversized payloads are rejected', () {
    expect(
        validateAttachment(
            entity: AttachmentEntity.expense,
            fileName: 'a.pdf',
            mimeType: 'application/pdf',
            byteLength: 0),
        isNotNull);
    expect(
        validateAttachment(
            entity: AttachmentEntity.statement,
            fileName: 'a.pdf',
            mimeType: 'application/pdf',
            byteLength: attachmentMaxBytes + 1),
        contains('۱۰ مگابایت'));
  });

  test('invalid MIME type is rejected', () {
    expect(
        validateAttachment(
            entity: AttachmentEntity.expense,
            fileName: 'a.pdf',
            mimeType: 'pdf',
            byteLength: 10),
        isNotNull);
  });

  test('size labels are human readable', () {
    expect(attachmentSizeLabel(512), '512 بایت');
    expect(attachmentSizeLabel(2048), '2.0 کیلوبایت');
    expect(attachmentSizeLabel(2 * 1024 * 1024), '2.0 مگابایت');
  });
}
