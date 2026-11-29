import 'dart:typed_data';

import 'package:easy_localization/easy_localization.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// اسم الـ bucket في Supabase Storage اللي بيتحفظ فيه ميديا التجارب.
const String kReviewMediaBucket = 'reviews';

/// أقصى حجم مسموح للملف الواحد (50 ميجابايت).
const int kReviewMediaMaxBytes = 50 * 1024 * 1024;

/// ملف اتختار من الجهاز ولسه ما اترفعش.
class PickedReviewMedia {
  const PickedReviewMedia({
    required this.bytes,
    required this.fileName,
    required this.mediaType,
  });

  final Uint8List bytes;
  final String fileName;

  /// `image` أو `video`.
  final String mediaType;

  bool get isVideo => mediaType == 'video';
}

String _extensionOf(String fileName) {
  final dot = fileName.lastIndexOf('.');
  if (dot <= 0 || dot == fileName.length - 1) return '';
  return fileName.substring(dot + 1).toLowerCase();
}

const List<String> _videoExt = [
  'mp4',
  'mov',
  'm4v',
  'avi',
  'mkv',
  'webm',
  '3gp',
];

String? contentTypeOf(String fileName, String mediaType) {
  final ext = _extensionOf(fileName);
  switch (ext) {
    case 'jpg':
    case 'jpeg':
      return 'image/jpeg';
    case 'png':
      return 'image/png';
    case 'gif':
      return 'image/gif';
    case 'webp':
      return 'image/webp';
    case 'heic':
      return 'image/heic';
    case 'mp4':
      return 'video/mp4';
    case 'mov':
      return 'video/quicktime';
    case 'webm':
      return 'video/webm';
    case 'mkv':
      return 'video/x-matroska';
    default:
      return mediaType == 'video' ? 'video/mp4' : 'image/jpeg';
  }
}

/// يفتح نافذة اختيار ملف (صورة أو فيديو) ويرجع الملف، أو null لو المستخدم قفل.
///
/// بيرمي [ReviewMediaException] لو الملف كبير أو مقدرناش نقراه.
Future<PickedReviewMedia?> pickReviewMedia() async {
  final PlatformFile? file;
  try {
    file = await FilePicker.pickFile(type: FileType.media);
  } catch (e) {
    throw ReviewMediaException('تعذر فتح الملف', detail: e.toString());
  }
  if (file == null) return null;

  final size = await file.length();
  if (size != null && size > kReviewMediaMaxBytes) {
    throw const ReviewMediaException('حجم الملف أكبر من 50 ميجابايت');
  }

  final bytes = await file.readAsBytes();
  if (bytes.length > kReviewMediaMaxBytes) {
    throw const ReviewMediaException('حجم الملف أكبر من 50 ميجابايت');
  }

  final name = file.name.isEmpty ? 'file' : file.name;
  final ext = _extensionOf(name);
  final isVideo =
      _videoExt.contains(ext) ||
      (file.extension ?? '').toLowerCase() == 'mp4';

  return PickedReviewMedia(
    bytes: bytes,
    fileName: name,
    mediaType: isVideo ? 'video' : 'image',
  );
}

/// يرفع الملف على bucket الميديا ويرجع الرابط العام.
Future<String> uploadReviewMedia(PickedReviewMedia media) async {
  final stamp = DateTime.now().millisecondsSinceEpoch;
  final ext = _extensionOf(media.fileName);
  final path = ext.isEmpty ? '${stamp}_media' : '${stamp}_media.$ext';

  final storage = Supabase.instance.client.storage.from(kReviewMediaBucket);
  try {
    await storage.uploadBinary(
      path,
      media.bytes,
      fileOptions: FileOptions(
        contentType: contentTypeOf(media.fileName, media.mediaType),
        upsert: false,
      ),
    );
  } on StorageException catch (e) {
    throw ReviewMediaException(
      'تعذر رفع الملف. تأكد من إعداد التخزين في Supabase',
      detail: e.message,
    );
  }
  return storage.getPublicUrl(path);
}

/// مسودة فورم التجربة، عشان الكلام يفضل موجود لو اتقفل الفورم بالغلط.
class ReviewDraft {
  const ReviewDraft({
    this.name = '',
    this.rating = 0,
    this.comment = '',
    this.media,
  });

  final String name;
  final int rating;
  final String comment;
  final PickedReviewMedia? media;

  ReviewDraft copyWith({
    String? name,
    int? rating,
    String? comment,
    PickedReviewMedia? media,
    bool clearMedia = false,
  }) {
    return ReviewDraft(
      name: name ?? this.name,
      rating: rating ?? this.rating,
      comment: comment ?? this.comment,
      media: clearMedia ? null : (media ?? this.media),
    );
  }

  bool get isEmpty =>
      name.trim().isEmpty &&
      comment.trim().isEmpty &&
      rating == 0 &&
      media == null;
}

/// خطأ واضح للمستخدم في التعامل مع الميديا.
class ReviewMediaException implements Exception {
  const ReviewMediaException(this.message, {this.detail});

  /// مفتاح ترجمة (عربي).
  final String message;
  final String? detail;

  @override
  String toString() => detail == null ? message : '$message ($detail)';
}

/// سطر معاينة الملف المختار قبل الحفظ.
class ReviewMediaPreview extends StatelessWidget {
  const ReviewMediaPreview({
    super.key,
    required this.media,
    this.onRemove,
    this.uploading = false,
  });

  final PickedReviewMedia media;
  final VoidCallback? onRemove;
  final bool uploading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sizeText = '${(media.bytes.length / (1024 * 1024)).toStringAsFixed(1)} MB';

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: media.isVideo
                ? Container(
                    width: 48,
                    height: 48,
                    color: const Color(0xFF123653),
                    child: const Icon(
                      Icons.play_arrow_rounded,
                      color: Colors.white,
                    ),
                  )
                : Image.memory(
                    media.bytes,
                    width: 48,
                    height: 48,
                    fit: BoxFit.cover,
                  ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  media.isVideo ? 'فيديو'.tr() : 'صورة'.tr(),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  sizeText,
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
            ),
          ),
          if (uploading)
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else if (onRemove != null)
            IconButton(
              onPressed: onRemove,
              tooltip: 'إزالة الوسائط'.tr(),
              icon: const Icon(Icons.close_rounded, size: 20),
            ),
        ],
      ),
    );
  }
}
