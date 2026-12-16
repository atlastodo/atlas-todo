// AT-1…4: the task detail's attachments (after the mobile app's AttachmentsSection.tsx): add a
// file, see each one's name and size, open it (images in a viewer, other files saved where the
// person picks), and delete with Undo.

import 'package:flutter/foundation.dart' show Uint8List;
import 'package:material_ui/material_ui.dart';

import '../../core/attachments.dart';
import '../../core/strings.dart';
import '../../data/attachments.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../file_io.dart';
import '../theme.dart';
import 'common.dart';
import 'sheet.dart' show openOnce;

class TaskAttachmentsSection extends StatelessWidget {
  const TaskAttachmentsSection({super.key, required this.task});
  final Task task;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final service = store.attachmentService;
    if (service == null) return const SizedBox.shrink();
    final c = context.c;
    final list = store.attachmentsOn(task.id);
    return Column(
      key: const ValueKey('attachments'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                tr('Attachments'),
                style: TextStyle(color: c.muted, fontSize: 13),
              ),
            ),
            IconBtn(
              key: const ValueKey('attachment-add'),
              icon: Icons.attach_file,
              size: 18,
              tooltip: tr('Add attachment'),
              onTap: () => addAttachment(context, task),
            ),
          ],
        ),
        for (final a in list) _AttachmentRow(attachment: a, service: service),
      ],
    );
  }
}

/// AT-1: picks a file and attaches it to [task].
Future<void> addAttachment(BuildContext context, Task task) async {
  final store = context.readStore;
  final service = store.attachmentService;
  if (service == null) return;
  final ({String name, List<int> bytes, String? mime})? file;
  try {
    file = await fileIo.openAny();
  } on UnsupportedError {
    if (context.mounted) {
      toast(context, tr('Opening files is not available here.'));
    }
    return;
  }
  if (file == null) return;
  try {
    await service.add(store, task, file.name, file.bytes, mime: file.mime);
  } on AttachmentTooLarge catch (e) {
    if (context.mounted) {
      toast(
        context,
        tr('Too large to attach. The limit is {{size}}.', {
          'size': formatBytes(e.maxBytes),
        }),
      );
    }
  } on Object {
    if (context.mounted) toast(context, tr('Could not add the attachment.'));
  }
}

class _AttachmentRow extends StatelessWidget {
  const _AttachmentRow({required this.attachment, required this.service});
  final Attachment attachment;
  final AttachmentService service;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final a = attachment;
    return FutureBuilder<AttachmentMeta?>(
      initialData: service.cachedMeta(a),
      future: service.metaOf(a),
      builder: (context, snap) {
        final meta = snap.data;
        final name = meta == null || meta.filename.isEmpty
            ? tr('Attachment')
            : meta.filename;
        final status = [
          formatBytes(a.blobSize),
          if (service.refused(a))
            tr('Failed')
          else if (!a.released && context.store.actorId != null)
            tr('Pending…'),
        ].join(' · ');
        return InkWell(
          key: ValueKey('attachment-${a.id}'),
          onTap: () => openAttachment(context, a, name, meta),
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Icon(_iconOf(meta?.mime ?? ''), size: 20, color: c.muted),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text(
                        status,
                        style: TextStyle(color: c.faint, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                IconBtn(
                  icon: Icons.close,
                  size: 16,
                  tooltip: tr('Delete attachment'),
                  onTap: () {
                    final store = context.readStore;
                    store.deleteAttachment(a);
                    toast(
                      context,
                      tr('Attachment deleted'),
                      action: tr('Undo'),
                      onAction: () => store.deleteAttachment(a, deleted: false),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  IconData _iconOf(String mime) {
    if (mime.startsWith('image/')) return Icons.image_outlined;
    if (mime == 'application/pdf') return Icons.picture_as_pdf_outlined;
    if (mime.startsWith('audio/')) return Icons.audiotrack_outlined;
    if (mime.startsWith('video/')) return Icons.movie_outlined;
    return Icons.insert_drive_file_outlined;
  }
}

/// AT-4: an image opens in a viewer; any other file is saved where the person picks.
Future<void> openAttachment(
  BuildContext context,
  Attachment a,
  String name,
  AttachmentMeta? meta,
) async {
  final service = context.readStore.attachmentService!;
  final List<int> bytes;
  try {
    bytes = await service.load(a);
  } on AttachmentUnavailable {
    if (context.mounted) {
      toast(context, tr('Unavailable — the file never reached the server.'));
    }
    return;
  } on Object {
    if (context.mounted) toast(context, tr('Could not open the attachment.'));
    return;
  }
  if (!context.mounted) return;
  final mime = meta?.mime ?? mimeOfName(name);
  Future<void> save() async {
    try {
      await fileIo.saveBytes(name, bytes, mime);
    } on Object {
      if (context.mounted) {
        toast(context, tr('Could not open the attachment.'));
      }
    }
  }

  if (!mime.startsWith('image/') || mime == 'image/svg+xml') return save();
  await openOnce(
    context,
    'attachment-viewer',
    () => showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        key: const ValueKey('attachment-viewer'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconBtn(
                    icon: Icons.download_outlined,
                    tooltip: tr('Save'),
                    onTap: save,
                  ),
                  IconBtn(
                    icon: Icons.close,
                    tooltip: tr('Close'),
                    onTap: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            ),
            Flexible(
              child: InteractiveViewer(
                child: Image.memory(
                  Uint8List.fromList(bytes),
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(tr('Could not open the attachment.')),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
