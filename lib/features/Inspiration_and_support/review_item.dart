import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:al_sharif/features/Inspiration_and_support/review_media.dart';

/// A single row of `public.reviews`.
class ReviewItem {
  final int id;
  final String name;
  final int? rating;
  final String comment;
  final bool isPublished;
  final DateTime createdAt;

  /// Public URL of the image/video the owner attached, if any.
  final String? mediaUrl;

  /// `image`, `video` or null.
  final String? mediaType;

  const ReviewItem({
    required this.id,
    required this.name,
    required this.rating,
    required this.comment,
    required this.isPublished,
    required this.createdAt,
    this.mediaUrl,
    this.mediaType,
  });

  bool get hasMedia => mediaUrl != null && mediaUrl!.isNotEmpty;

  bool get isVideo => mediaType == 'video';

  bool get isImage => hasMedia && !isVideo;

  factory ReviewItem.fromMap(Map<String, dynamic> m) {
    final createdAtRaw = m['created_at'] as String?;
    final url = (m['media_url'] as String?)?.trim();
    final type = (m['media_type'] as String?)?.trim();
    return ReviewItem(
      id: (m['id'] as num).toInt(),
      name: (m['name'] as String?)?.trim() ?? '',
      rating: (m['rating'] as num?)?.toInt(),
      comment: (m['comment'] as String?)?.trim() ?? '',
      isPublished: (m['is_published'] as bool?) ?? true,
      createdAt: createdAtRaw == null
          ? DateTime.now()
          : DateTime.parse(createdAtRaw).toLocal(),
      mediaUrl: (url == null || url.isEmpty) ? null : url,
      mediaType: (type == null || type.isEmpty) ? null : type,
    );
  }
}

/// Read-only list of published reviews (stories) shown to app users.
class ReviewsList extends StatefulWidget {
  const ReviewsList({super.key});

  @override
  State<ReviewsList> createState() => _ReviewsListState();
}

class _ReviewsListState extends State<ReviewsList> {
  static const Color primaryTeal = Color(0xFF20A6A0);
  static const Color primaryNavy = Color(0xFF123653);

  final SupabaseClient _client = Supabase.instance.client;
  bool _loading = true;
  List<ReviewItem> _items = [];

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    try {
      final data = await _client
          .from('reviews')
          .select()
          .eq('is_published', true)
          .order('created_at', ascending: false);
      if (!mounted) return;
      setState(() {
        _items = (data as List)
            .map((e) => ReviewItem.fromMap(e as Map<String, dynamic>))
            .toList();
        _loading = false;
      });
    } catch (e) {
      debugPrint('Reviews load error: $e');
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  /// المسودة بتفضل في الشاشة، فلو الفورم اتقفل بالغلط الكلام بيرجع.
  ReviewDraft _draft = const ReviewDraft();

  Future<void> _openSubmitSheet() async {
    final submitted = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      // السحب لتحت مش هيقفل الفورم، عشان الـ scroll ميضيّعش الكلام.
      enableDrag: false,
      builder: (_) => _SubmitReviewSheet(
        initialDraft: _draft,
        onDraftChanged: (draft) => _draft = draft,
      ),
    );
    if (!mounted) return;
    if (submitted == true) _draft = const ReviewDraft();
    if (submitted != true) return;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(
          Icons.check_circle_rounded,
          color: primaryTeal,
          size: 44,
        ),
        title: Text('تمت المشاركة'.tr()),
        content: Text('سيتم مراجعة تجربتك من قِبل المركز قبل نشرها'.tr()),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text('إغلاق'.tr()),
          ),
        ],
      ),
    );
  }

  void _openImage(String url) {
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _ImageViewer(url: url),
      ),
    );
  }

  Future<void> _openVideo(String url) async {
    final uri = Uri.parse(url);
    final ok = await canLaunchUrl(uri);
    if (ok) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر فتح الفيديو'.tr())),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    context.locale;

    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: primaryTeal));
    }

    if (_items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          _shareBanner(),
          const SizedBox(height: 100),
          Center(child: Text('لا توجد تجارب منشورة بعد'.tr())),
        ],
      );
    }

    return RefreshIndicator(
      color: primaryTeal,
      onRefresh: _fetch,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        itemCount: _items.length + 1,
        itemBuilder: (context, i) =>
            i == 0 ? _shareBanner() : _card(_items[i - 1]),
      ),
    );
  }

  /// دعوة المستخدم يشارك تجربته (تتحوّل للمراجعة قبل النشر).
  Widget _shareBanner() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: primaryNavy,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: _openSubmitSheet,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Row(
              children: [
                const Icon(Icons.edit_note_rounded, color: Colors.white),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'شارك تجربتك مع الآخرين'.tr(),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const Icon(Icons.chevron_left, color: Colors.white70),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(ReviewItem r) {
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      elevation: 3,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0x3320A6A0)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const CircleAvatar(
                  backgroundColor: primaryNavy,
                  child: Icon(Icons.person, color: Colors.white, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    r.name,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                ),
                Text(
                  DateFormat('yyyy/MM/dd').format(r.createdAt),
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
            ),
            if (r.rating != null) ...[
              const SizedBox(height: 8),
              Row(
                children: List.generate(
                  5,
                  (i) => Icon(
                    i < r.rating!
                        ? Icons.star_rounded
                        : Icons.star_border_rounded,
                    size: 18,
                    color: Colors.amber,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
            _ExpandableComment(text: r.comment),
            if (r.hasMedia) ...[
              const SizedBox(height: 12),
              _media(r),
            ],
          ],
        ),
      ),
    );
  }

  Widget _media(ReviewItem r) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: r.isVideo
          ? InkWell(
              onTap: () => _openVideo(r.mediaUrl!),
              child: Container(
                height: 170,
                width: double.infinity,
                color: primaryNavy,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.play_circle_fill_rounded,
                      color: Colors.white,
                      size: 52,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'شاهد الفيديو'.tr(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            )
          : InkWell(
              onTap: () => _openImage(r.mediaUrl!),
              child: Stack(
                children: [
                  Image.network(
                    r.mediaUrl!,
                    height: 200,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Container(
                      height: 120,
                      color: Colors.grey.shade200,
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.broken_image_outlined,
                        color: Colors.grey,
                      ),
                    ),
                  ),
                  // إشارة إن الصورة بتتكبر بالضغط
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: const BoxDecoration(
                        color: Colors.black54,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.zoom_out_map,
                        color: Colors.white,
                        size: 18,
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

/// شاشة كاملة بالأسود لعرض الصورة مع تكبير وسحب.
class _ImageViewer extends StatelessWidget {
  const _ImageViewer({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close),
          tooltip: 'إغلاق'.tr(),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: InteractiveViewer(
        minScale: 1,
        maxScale: 5,
        child: Center(
          child: Image.network(
            url,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => Center(
              child: Text(
                'تعذر تحميل الصورة'.tr(),
                style: const TextStyle(color: Colors.white70),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// نص التعليق: أول 3 سطور، والضغط عليه يفتحه كامل ويرجعه تاني.
class _ExpandableComment extends StatefulWidget {
  const _ExpandableComment({required this.text});

  final String text;

  @override
  State<_ExpandableComment> createState() => _ExpandableCommentState();
}

class _ExpandableCommentState extends State<_ExpandableComment> {
  static const int _collapsedLines = 3;
  static const TextStyle _style = TextStyle(fontSize: 14, height: 1.6);

  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: _style),
          maxLines: _collapsedLines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: constraints.maxWidth);
        final overflows = painter.didExceedMaxLines;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              onTap: overflows
                  ? () => setState(() => _expanded = !_expanded)
                  : null,
              child: AnimatedSize(
                duration: const Duration(milliseconds: 200),
                alignment: Alignment.topCenter,
                child: Text(
                  widget.text,
                  style: _style,
                  maxLines: _expanded ? null : _collapsedLines,
                  overflow: _expanded
                      ? TextOverflow.visible
                      : TextOverflow.ellipsis,
                ),
              ),
            ),
            if (overflows)
              GestureDetector(
                onTap: () => setState(() => _expanded = !_expanded),
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    _expanded ? 'عرض أقل'.tr() : 'عرض المزيد'.tr(),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF20A6A0),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// فورم بيبعتّه المستخدم لتجربته، ويتحفظ كمسودة لحد ما المركز يراجعها.
class _SubmitReviewSheet extends StatefulWidget {
  const _SubmitReviewSheet({this.initialDraft = const ReviewDraft(), this.onDraftChanged});

  final ReviewDraft initialDraft;
  final ValueChanged<ReviewDraft>? onDraftChanged;

  @override
  State<_SubmitReviewSheet> createState() => _SubmitReviewSheetState();
}

class _SubmitReviewSheetState extends State<_SubmitReviewSheet> {
  static const Color primaryTeal = Color(0xFF20A6A0);

  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _commentCtrl = TextEditingController();

  int _rating = 0;
  bool _saving = false;
  PickedReviewMedia? _picked;

  @override
  void initState() {
    super.initState();
    final draft = widget.initialDraft;
    _rating = draft.rating;
    _picked = draft.media;

    if (draft.name.isNotEmpty) {
      _nameCtrl.text = draft.name;
    } else {
      // نجهّز الاسم من حساب المستخدم لو متاح، ويقدر يعدّله.
      final meta = Supabase.instance.client.auth.currentUser?.userMetadata;
      final name = (meta?['full_name'] ?? meta?['name'] ?? '')
          .toString()
          .trim();
      if (name.isNotEmpty) _nameCtrl.text = name;
    }
    _commentCtrl.text = draft.comment;

    _nameCtrl.addListener(_notifyDraft);
    _commentCtrl.addListener(_notifyDraft);
  }

  /// بيبلّغ الشاشة الأم بأي تغيير عشان المسودة تفضل محفوظة.
  void _notifyDraft() {
    widget.onDraftChanged?.call(
      ReviewDraft(
        name: _nameCtrl.text,
        rating: _rating,
        comment: _commentCtrl.text,
        media: _picked,
      ),
    );
  }

  @override
  void dispose() {
    _nameCtrl.removeListener(_notifyDraft);
    _commentCtrl.removeListener(_notifyDraft);
    _nameCtrl.dispose();
    _commentCtrl.dispose();
    super.dispose();
  }

  void _showError(String message, {String? detail}) {
    final technical = detail?.trim() ?? '';
    final text = technical.isEmpty ? message.tr() : '${message.tr()}\n$technical';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: Colors.red,
        duration: const Duration(seconds: 6),
      ),
    );
  }

  Future<void> _pickMedia() async {
    try {
      final picked = await pickReviewMedia();
      if (picked == null || !mounted) return;
      setState(() => _picked = picked);
      _notifyDraft();
    } on ReviewMediaException catch (e) {
      if (!mounted) return;
      _showError(e.message, detail: e.detail);
    } catch (e) {
      if (!mounted) return;
      _showError('تعذر فتح الملف', detail: e.toString());
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_rating == 0) {
      _showError('من فضلك اختر التقييم');
      return;
    }

    setState(() => _saving = true);

    try {
      // لو فيه ميديا مختارة بنرفعها الأول وبعدها نحفظ الرابط مع التجربة.
      String? mediaUrl;
      String? mediaType;
      final picked = _picked;
      if (picked != null) {
        mediaUrl = await uploadReviewMedia(picked);
        mediaType = picked.mediaType;
      }

      await Supabase.instance.client.from('reviews').insert({
        'name': _nameCtrl.text.trim(),
        'comment': _commentCtrl.text.trim(),
        'rating': _rating,
        // مسودة: مش بتظهر للمستخدمين لحد ما المركز يوافق عليها.
        'is_published': false,
        if (mediaUrl != null) 'media_url': mediaUrl,
        if (mediaType != null) 'media_type': mediaType,
      });
      if (mounted) Navigator.pop(context, true);
    } on ReviewMediaException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showError(e.message, detail: e.detail);
    } on PostgrestException catch (e) {
      debugPrint('Review submit error: $e');
      if (!mounted) return;
      setState(() => _saving = false);
      _showError('تعذر إرسال التجربة', detail: e.message);
    } catch (e) {
      debugPrint('Review submit error: $e');
      if (!mounted) return;
      setState(() => _saving = false);
      _showError('تعذر إرسال التجربة', detail: e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    context.locale;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: bottomInset),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade400,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'شارك تجربتك'.tr(),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'إغلاق'.tr(),
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'سيتم مراجعة تجربتك من قِبل المركز قبل نشرها'.tr(),
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _nameCtrl,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: 'اسم صاحب التجربة'.tr(),
                  border: const OutlineInputBorder(),
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'من فضلك أدخل الاسم'.tr()
                    : null,
              ),
              const SizedBox(height: 16),
              Text('التقييم'.tr(), style: const TextStyle(fontSize: 14)),
              Row(
                children: [
                  for (var i = 1; i <= 5; i++)
                    IconButton(
                      onPressed: _saving
                          ? null
                          : () {
                              setState(
                                () => _rating = _rating == i ? 0 : i,
                              );
                              _notifyDraft();
                            },
                      icon: Icon(
                        i <= _rating
                            ? Icons.star_rounded
                            : Icons.star_border_rounded,
                        color: Colors.amber,
                        size: 30,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              TextFormField(
                controller: _commentCtrl,
                maxLines: 6,
                minLines: 4,
                decoration: InputDecoration(
                  labelText: 'التجربة'.tr(),
                  alignLabelWithHint: true,
                  border: const OutlineInputBorder(),
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'من فضلك اكتب التجربة'.tr()
                    : null,
              ),
              const SizedBox(height: 16),
              Text(
                'صورة أو فيديو للتجربة'.tr(),
                style: const TextStyle(fontSize: 14),
              ),
              const SizedBox(height: 8),
              if (_picked == null)
                OutlinedButton.icon(
                  onPressed: _saving ? null : _pickMedia,
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: Text('اختيار صورة أو فيديو'.tr()),
                )
              else
                ReviewMediaPreview(
                  media: _picked!,
                  onRemove: _saving
                      ? null
                      : () {
                          setState(() => _picked = null);
                          _notifyDraft();
                        },
                ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primaryTeal,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text('أرسل التجربة'.tr()),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
