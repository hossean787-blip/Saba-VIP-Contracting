import 'dart:io';
import 'dart:typed_data';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../data/attachment_store.dart';
import '../data/offline_store.dart';
import '../finance/attachment_model.dart';
import '../widgets/ui.dart';

/// Attachments are BLOBs inside the application SQLite database, therefore
/// the same file that is encrypted for backup already contains every document.
class AttachmentsScreen extends StatefulWidget {
  const AttachmentsScreen({
    super.key,
    required this.store,
    required this.companyId,
    required this.contractId,
    required this.entity,
    required this.entityId,
    required this.entityTitle,
  });
  final OfflineStore store;
  final int companyId;
  final int contractId;
  final AttachmentEntity entity;
  final int entityId;
  final String entityTitle;

  @override
  State<AttachmentsScreen> createState() => _AttachmentsScreenState();
}

class _AttachmentsScreenState extends State<AttachmentsScreen> {
  late Future<List<AttachmentRecord>> future;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    future = widget.store.attachments(
      companyId: widget.companyId,
      contractId: widget.contractId,
      entity: widget.entity,
      entityId: widget.entityId,
    );
  }

  void _refresh() => setState(_load);

  Future<void> _pick() async {
    if (busy) return;
    try {
      final selected = await openFile();
      if (selected == null) return;
      final length = await selected.length();
      if (length > attachmentMaxBytes) {
        throw const FormatException('حجم فایل بیش از ۱۰ مگابایت است.');
      }
      final bytes = await selected.readAsBytes();
      final mime = selected.mimeType ?? _mimeFor(selected.name);
      setState(() => busy = true);
      await widget.store.addAttachment(
        companyId: widget.companyId,
        contractId: widget.contractId,
        entity: widget.entity,
        entityId: widget.entityId,
        fileName: selected.name,
        mimeType: mime,
        content: Uint8List.fromList(bytes),
      );
      if (mounted) {
        _refresh();
        showFeedback(
            context, 'فایل پیوست شد و در پشتیبان رمزگذاری‌شده حفظ می‌شود.');
      }
    } catch (error) {
      if (mounted) {
        showFeedback(context, 'پیوست فایل انجام نشد: $error', error: true);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String _mimeFor(String name) {
    return switch (p.extension(name).toLowerCase()) {
      '.pdf' => 'application/pdf',
      '.jpg' || '.jpeg' => 'image/jpeg',
      '.png' => 'image/png',
      '.webp' => 'image/webp',
      '.doc' => 'application/msword',
      '.docx' =>
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      '.xls' => 'application/vnd.ms-excel',
      '.xlsx' =>
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      '.zip' => 'application/zip',
      '.txt' => 'text/plain',
      _ => 'application/octet-stream',
    };
  }

  Future<void> _share(AttachmentRecord record) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final bytes = await widget.store.attachmentContent(
        companyId: widget.companyId,
        contractId: widget.contractId,
        attachmentId: record.id,
      );
      final folder = await getTemporaryDirectory();
      final safeName = record.fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      final output = File(p.join(folder.path, 'saba_${record.id}_$safeName'));
      await output.writeAsBytes(bytes, flush: true);
      await Share.shareXFiles([XFile(output.path, mimeType: record.mimeType)],
          text: record.fileName);
    } catch (error) {
      if (mounted) {
        showFeedback(context, 'بازکردن فایل انجام نشد: $error', error: true);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _delete(AttachmentRecord record) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حذف پیوست'),
        content: Text(
            'فایل «${record.fileName}» از این سند و از پشتیبان‌های بعدی حذف '
            'می‌شود. این عملیات قابل بازگشت نیست.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('انصراف')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('حذف فایل')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => busy = true);
    try {
      await widget.store.deleteAttachment(
        companyId: widget.companyId,
        contractId: widget.contractId,
        attachmentId: record.id,
      );
      if (mounted) {
        _refresh();
        showFeedback(context, 'پیوست حذف شد.');
      }
    } catch (error) {
      if (mounted) {
        showFeedback(context, 'حذف پیوست انجام نشد: $error', error: true);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('مدارک ${widget.entity.label}')),
        body: Stack(children: [
          FutureBuilder<List<AttachmentRecord>>(
            future: future,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                    child: Text('خطا در خواندن پیوست‌ها: ${snapshot.error}'));
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final rows = snapshot.data!;
              return ListView(
                padding: const EdgeInsets.fromLTRB(18, 20, 18, 100),
                children: [
                  Text(widget.entityTitle,
                      style: const TextStyle(
                          color: ivory,
                          fontSize: 22,
                          fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  const Text(
                      'فایل‌ها داخل پایگاه داده برنامه ذخیره می‌شوند؛ بنابراین در فایل پشتیبان رمزگذاری‌شده .svb نیز وجود دارند.',
                      style: TextStyle(color: muted, height: 1.6)),
                  const SizedBox(height: 16),
                  VipCard(
                    child: Row(children: [
                      const Icon(Icons.attachment_rounded,
                          color: champagne, size: 30),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Text('${rows.length} فایل پیوست',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700))),
                      FilledButton.icon(
                        onPressed: busy ? null : _pick,
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('افزودن فایل'),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 18),
                  if (rows.isEmpty)
                    const EmptyView(
                        title: 'پیوستی ثبت نشده',
                        subtitle:
                            'قرارداد، فاکتور، صورت‌جلسه، عکس یا هر مدرک مرتبط را حداکثر تا ۱۰ مگابایت پیوست کنید.',
                        icon: Icons.folder_open_outlined)
                  else
                    for (final row in rows)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: VipCard(
                          padding: const EdgeInsets.all(13),
                          child: Row(children: [
                            const Icon(Icons.insert_drive_file_outlined,
                                color: champagne, size: 28),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(row.fileName,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w700)),
                                  const SizedBox(height: 4),
                                  Text(
                                      '${attachmentSizeLabel(row.byteSize)} • '
                                      '${jalaliLabel(row.createdAt.length >= 10 ? row.createdAt.substring(0, 10) : row.createdAt)}',
                                      style: const TextStyle(
                                          fontSize: 11, color: muted)),
                                  const SizedBox(height: 2),
                                  Text(
                                      'SHA-256: ${row.sha256.substring(0, 12)}…',
                                      style: const TextStyle(
                                          fontSize: 10, color: muted)),
                                ],
                              ),
                            ),
                            IconButton(
                                tooltip: 'بازکردن یا اشتراک',
                                onPressed: busy ? null : () => _share(row),
                                icon: const Icon(Icons.ios_share_rounded)),
                            IconButton(
                                tooltip: 'حذف پیوست',
                                onPressed: busy ? null : () => _delete(row),
                                icon: const Icon(Icons.delete_outline)),
                          ]),
                        ),
                      ),
                ],
              );
            },
          ),
          if (busy)
            const ColoredBox(
                color: Color(0x33101A24),
                child: Center(child: CircularProgressIndicator())),
        ]),
      );
}
