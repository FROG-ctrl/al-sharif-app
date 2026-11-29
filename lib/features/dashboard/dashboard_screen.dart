import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:al_sharif/core/routes/app_routes.dart';
import 'package:al_sharif/features/Inspiration_and_support/review_item.dart';
import 'package:al_sharif/features/Inspiration_and_support/review_media.dart';
import 'package:al_sharif/features/booking/booking_common.dart';

enum _Period { today, week, month, year }

enum _ChartKind { bar, line }

/// صف من جدول `appointments` مع بيانات المستخدم المرتبط به.
class BookingItem {
  final int id;
  final String name;
  final String phone;
  final bool isHome;
  final String service;
  final String? address;
  final String? notes;
  final String status;
  final DateTime createdAt;
  final DateTime? bookingDate;

  const BookingItem({
    required this.id,
    required this.name,
    required this.phone,
    required this.isHome,
    required this.service,
    required this.address,
    required this.notes,
    required this.status,
    required this.createdAt,
    required this.bookingDate,
  });

  /// التاريخ المستخدم في كل العدّ والرسوم.
  DateTime get statDate => createdAt;

  factory BookingItem.fromMap(Map<String, dynamic> m) {
    final u = m['user'] as Map<String, dynamic>?;
    final bookingAddress = (m['address'] as String?)?.trim();
    final userAddress = (u?['address'] as String?)?.trim();
    final notes = (m['notes'] as String?)?.trim();

    final dateStr = m['appointment_date'] as String?;
    final timeStr = (m['appointment_time'] as String?) ?? '00:00:00';
    final appointment = dateStr == null
        ? null
        : DateTime.tryParse('${dateStr}T$timeStr');

    return BookingItem(
      id: (m['id'] as num).toInt(),
      name: (u?['name'] as String?) ?? '-',
      phone: (u?['phone'] as String?) ?? '-',
      isHome: m['visit_type'] == 'home',
      service: (m['service'] as String?) ?? '',
      address: (bookingAddress != null && bookingAddress.isNotEmpty)
          ? bookingAddress
          : userAddress,
      notes: (notes == null || notes.isEmpty) ? null : notes,
      status: (m['status'] as String?) ?? 'pending',
      createdAt: DateTime.parse(m['created_at'] as String).toLocal(),
      bookingDate: appointment,
    );
  }
}

/// شريحة واحدة في الرسم البياني.
class _Bucket {
  const _Bucket(this.label, this.start, this.end);

  final String label;
  final DateTime start;
  final DateTime end;

  bool contains(DateTime d) => !d.isBefore(start) && d.isBefore(end);
}

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen>
    with SingleTickerProviderStateMixin {
  static const Color primaryNavy = Color(0xFF123653);
  static const Color primaryTeal = Color(0xFF20A6A0);

  static const List<String> _weekShort = [
    'إث',
    'ثل',
    'أر',
    'خم',
    'جم',
    'سب',
    'أح',
  ];
  static const List<String> _monthShort = [
    'ينا',
    'فبر',
    'مار',
    'أبر',
    'ماي',
    'يون',
    'يول',
    'أغس',
    'سبت',
    'أكت',
    'نوف',
    'ديس',
  ];

  final SupabaseClient _client = Supabase.instance.client;
  late final TabController _tabController;

  bool _loading = true;
  bool _isAdmin = false;
  String? _error;
  List<BookingItem> _all = [];

  bool _reviewsLoading = true;
  List<ReviewItem> _reviews = [];

  int _tabIndex = 0;
  int _reviewFilter = 0; // 0 = بانتظار المراجعة، 1 = المنشورة

  _Period _period = _Period.week;
  _ChartKind _chartKind = _ChartKind.bar;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(() {
      if (_tabController.index != _tabIndex && mounted) {
        setState(() => _tabIndex = _tabController.index);
      }
    });
    _load();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final admin = await _client.rpc('is_admin');
      final isAdmin = admin == true;

      final rows = await _client
          .from('appointments')
          .select('*, user:users(name, phone, address)')
          .order('created_at', ascending: false);

      final bookings = (rows as List)
          .map((e) => BookingItem.fromMap(e as Map<String, dynamic>))
          .toList();

      if (!mounted) return;
      setState(() {
        _isAdmin = isAdmin;
        _all = bookings;
        _loading = false;
      });

      if (isAdmin) await _fetchReviews();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _fetchReviews() async {
    setState(() => _reviewsLoading = true);
    try {
      final rows = await _client
          .from('reviews')
          .select()
          .order('created_at', ascending: false);
      if (!mounted) return;
      setState(() {
        _reviews = (rows as List)
            .map((e) => ReviewItem.fromMap(e as Map<String, dynamic>))
            .toList();
        _reviewsLoading = false;
      });
    } catch (e) {
      debugPrint('Reviews load error: $e');
      if (!mounted) return;
      setState(() => _reviewsLoading = false);
      _toast('تعذر تحميل التقييمات'.tr(), error: true);
    }
  }

  Future<void> _logout() async {
    await _client.auth.signOut();
    if (!mounted) return;
    Navigator.of(context)
        .pushNamedAndRemoveUntil(AppRoutes.signin, (route) => false);
  }

  void _toast(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? Colors.red : primaryTeal,
      ),
    );
  }

  // =====================================================
  // الحجوزات
  // =====================================================

  Future<void> _updateBookingStatus(BookingItem booking, String status) async {
    try {
      await _client
          .from('appointments')
          .update({'status': status}).eq('id', booking.id);
      if (!mounted) return;
      setState(() {
        _all = _all
            .map(
              (b) => b.id == booking.id
                  ? BookingItem(
                      id: b.id,
                      name: b.name,
                      phone: b.phone,
                      isHome: b.isHome,
                      service: b.service,
                      address: b.address,
                      notes: b.notes,
                      status: status,
                      createdAt: b.createdAt,
                      bookingDate: b.bookingDate,
                    )
                  : b,
            )
            .toList();
      });
      _toast('تم تحديث حالة الحجز'.tr());
    } catch (e) {
      debugPrint('Update booking error: $e');
      _toast('تعذر تحديث الحجز'.tr(), error: true);
    }
  }

  // =====================================================
  // التقييمات
  // =====================================================

  List<ReviewItem> get _pendingReviews =>
      _reviews.where((r) => !r.isPublished).toList();

  List<ReviewItem> get _publishedReviews =>
      _reviews.where((r) => r.isPublished).toList();

  /// مسودة فورم الإضافة، عشان الكلام ميتوهش لو الفورم اتقفل بالغلط.
  ReviewDraft _newReviewDraft = const ReviewDraft();

  Future<void> _openReviewSheet({ReviewItem? review}) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      // السحب لتحت مش هيقفل الفورم زي ما المستخدم مش عايز.
      enableDrag: false,
      builder: (_) => _ReviewSheet(
        review: review,
        initialDraft: _newReviewDraft,
        onDraftChanged: review == null
            ? (draft) => _newReviewDraft = draft
            : null,
      ),
    );
    if (saved == true) {
      if (review == null) _newReviewDraft = const ReviewDraft();
      await _fetchReviews();
    }
  }

  Future<void> _publishReview(ReviewItem review) async {
    try {
      await _client
          .from('reviews')
          .update({'is_published': true}).eq('id', review.id);
      await _fetchReviews();
      _toast('تم نشر التجربة'.tr());
    } catch (e) {
      debugPrint('Publish review error: $e');
      _toast('تعذر حفظ التقييم'.tr(), error: true);
    }
  }

  Future<void> _deleteReview(ReviewItem review, {required bool rejected}) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(rejected ? 'رفض الطلب'.tr() : 'حذف التقييم'.tr()),
        content: Text(
          rejected
              ? 'هل تريد رفض هذه التجربة؟ سيتم حذفها نهائيًا.'.tr()
              : 'هل أنت متأكد من حذف هذا التقييم؟'.tr(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text('إلغاء'.tr()),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              (rejected ? 'رفض' : 'حذف').tr(),
              style: const TextStyle(color: Colors.red),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await _client.from('reviews').delete().eq('id', review.id);
      await _fetchReviews();
      _toast(rejected ? 'تم رفض الطلب'.tr() : 'تم حذف التقييم'.tr());
    } catch (e) {
      debugPrint('Delete review error: $e');
      _toast('تعذر حذف التقييم'.tr(), error: true);
    }
  }

  // =====================================================
  // الإحصائيات
  // =====================================================

  DateTime get _periodStart {
    final now = DateTime.now();
    switch (_period) {
      case _Period.today:
        return DateTime(now.year, now.month, now.day);
      case _Period.week:
        final today = DateTime(now.year, now.month, now.day);
        return today.subtract(const Duration(days: 6));
      case _Period.month:
        return now.subtract(const Duration(days: 30));
      case _Period.year:
        return DateTime(now.year, 1, 1);
    }
  }

  List<BookingItem> get _periodBookings =>
      _all.where((b) => !b.statDate.isBefore(_periodStart)).toList();

  List<_Bucket> get _buckets {
    final now = DateTime.now();
    switch (_period) {
      case _Period.today:
        final today = DateTime(now.year, now.month, now.day);
        return List.generate(6, (i) {
          final start = today.add(Duration(hours: i * 4));
          return _Bucket(
            '${(i * 4).toString().padLeft(2, '0')}',
            start,
            start.add(const Duration(hours: 4)),
          );
        });
      case _Period.week:
        final today = DateTime(now.year, now.month, now.day);
        return List.generate(7, (i) {
          final start = today.subtract(Duration(days: 6 - i));
          final weekday = start.weekday; // 1 = الاثنين
          return _Bucket(
            _weekShort[weekday - 1],
            start,
            start.add(const Duration(days: 1)),
          );
        });
      case _Period.month:
        final today = DateTime(now.year, now.month, now.day);
        return List.generate(5, (i) {
          final start = today.subtract(Duration(days: (4 - i) * 6 + 5));
          return _Bucket('${i + 1}', start, start.add(const Duration(days: 6)));
        });
      case _Period.year:
        return List.generate(12, (i) {
          final start = DateTime(now.year, i + 1);
          final end = DateTime(now.year, i + 2);
          return _Bucket(_monthShort[i], start, end);
        });
    }
  }

  // =====================================================
  // البناء
  // =====================================================

  @override
  Widget build(BuildContext context) {
    context.locale;

    return Scaffold(
      appBar: AppBar(
        title: Text('لوحة التحكم'.tr()),
        actions: [
          IconButton(
            tooltip: 'إعادة تحميل'.tr(),
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            tooltip: 'تسجيل الخروج'.tr(),
            onPressed: _logout,
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: [
            Tab(icon: const Icon(Icons.insights_rounded), text: 'نظرة عامة'.tr()),
            Tab(
              icon: const Icon(Icons.event_note_rounded),
              text: 'الحجوزات'.tr(),
            ),
            Tab(
              icon: const Icon(Icons.rate_review_rounded),
              text: 'التقييمات'.tr(),
            ),
          ],
        ),
      ),
      body: _buildBody(),
      floatingActionButton: _isAdmin && _tabIndex == 2
          ? FloatingActionButton.extended(
              backgroundColor: primaryTeal,
              foregroundColor: Colors.white,
              onPressed: () => _openReviewSheet(),
              icon: const Icon(Icons.add_rounded),
              label: Text('إضافة تجربة'.tr()),
            )
          : null,
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: primaryTeal));
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_rounded, size: 44, color: Colors.grey),
              const SizedBox(height: 12),
              Text(
                'حدث خطأ أثناء تحميل البيانات: {}'.tr(args: [_error!]),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton.tonal(
                onPressed: _load,
                child: Text('إعادة المحاولة'.tr()),
              ),
            ],
          ),
        ),
      );
    }
    if (!_isAdmin) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.lock_outline_rounded,
                size: 48,
                color: Colors.grey,
              ),
              const SizedBox(height: 12),
              Text('ليس لديك صلاحية الدخول'.tr(), textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: primaryNavy),
                onPressed: _logout,
                child: Text('تسجيل الخروج'.tr()),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        if (_tabIndex == 0) _buildPeriodChips(),
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [_buildOverview(), _buildBookings(), _buildReviews()],
          ),
        ),
      ],
    );
  }

  // -----------------------------------------------------
  // 1) نظرة عامة
  // -----------------------------------------------------

  Widget _buildPeriodChips() {
    const labels = [
      (_Period.today, 'اليوم'),
      (_Period.week, 'آخر 7 أيام'),
      (_Period.month, 'آخر 30 يوم'),
      (_Period.year, 'هذه السنة'),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final entry in labels) ...[
              ChoiceChip(
                label: Text(entry.$2.tr()),
                selected: _period == entry.$1,
                selectedColor: primaryTeal,
                labelStyle: TextStyle(
                  color: _period == entry.$1 ? Colors.white : null,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
                onSelected: (_) => setState(() => _period = entry.$1),
              ),
              const SizedBox(width: 8),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildOverview() {
    final bookings = _periodBookings;
    final pending = bookings.where((b) => b.status == 'pending').length;
    final confirmed = bookings.where((b) => b.status == 'confirmed').length;
    final completed = bookings.where((b) => b.status == 'completed').length;
    final home = bookings.where((b) => b.isHome).length;

    return RefreshIndicator(
      color: primaryTeal,
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              _statCard(
                'إجمالي الحجوزات'.tr(),
                '${bookings.length}',
                Icons.event_available_rounded,
                primaryNavy,
              ),
              const SizedBox(width: 12),
              _statCard(
                'قيد الانتظار'.tr(),
                '$pending',
                Icons.hourglass_bottom_rounded,
                Colors.orange,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _statCard(
                'مؤكد'.tr(),
                '$confirmed',
                Icons.verified_rounded,
                Colors.green,
              ),
              const SizedBox(width: 12),
              _statCard(
                'مكتمل'.tr(),
                '$completed',
                Icons.done_all_rounded,
                primaryTeal,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _statCard(
                'زيارات منزلية'.tr(),
                '$home',
                Icons.home_rounded,
                const Color(0xFF8E6CD1),
              ),
              const SizedBox(width: 12),
              _statCard(
                'في المركز'.tr(),
                '${bookings.length - home}',
                Icons.local_hospital_rounded,
                primaryNavy,
              ),
            ],
          ),
          const SizedBox(height: 20),
          _buildChartCard(),
        ],
      ),
    );
  }

  Widget _statCard(String label, String value, IconData icon, Color color) {
    final theme = Theme.of(context);
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: theme.cardColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: theme.dividerColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(height: 10),
            Text(
              value,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChartCard() {
    final theme = Theme.of(context);
    final buckets = _buckets;
    final counts = <int>[];
    for (final bucket in buckets) {
      counts.add(
        _periodBookings.where((b) => bucket.contains(b.statDate)).length,
      );
    }
    final maxCount = counts.isEmpty
        ? 1
        : counts.reduce((a, b) => a > b ? a : b);
    final maxY = (maxCount < 4 ? 4 : maxCount + 1).toDouble();

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'الحجوزات خلال الفترة'.tr(),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'أعمدة'.tr(),
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() => _chartKind = _ChartKind.bar),
                icon: Icon(
                  Icons.bar_chart_rounded,
                  color: _chartKind == _ChartKind.bar ? primaryTeal : Colors.grey,
                ),
              ),
              IconButton(
                tooltip: 'خط'.tr(),
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() => _chartKind = _ChartKind.line),
                icon: Icon(
                  Icons.show_chart_rounded,
                  color: _chartKind == _ChartKind.line
                      ? primaryTeal
                      : Colors.grey,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 220,
            child: _chartKind == _ChartKind.bar
                ? _barChart(counts, buckets, maxY)
                : _lineChart(counts, buckets, maxY),
          ),
        ],
      ),
    );
  }

  Widget _barChart(List<int> counts, List<_Bucket> buckets, double maxY) {
    return BarChart(
      BarChartData(
        maxY: maxY,
        alignment: BarChartAlignment.spaceAround,
        borderData: FlBorderData(show: false),
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: (maxY / 4).ceilToDouble(),
          getDrawingHorizontalLine: (_) =>
              FlLine(color: Colors.grey.withValues(alpha: 0.2), strokeWidth: 1),
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 28,
              interval: (maxY / 4).ceilToDouble(),
              getTitlesWidget: (value, meta) => Text(
                value.toInt().toString(),
                style: const TextStyle(fontSize: 10, color: Colors.grey),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 26,
              getTitlesWidget: (value, meta) {
                final index = value.toInt();
                if (index < 0 || index >= buckets.length) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    buckets[index].label,
                    style: const TextStyle(fontSize: 10, color: Colors.grey),
                  ),
                );
              },
            ),
          ),
        ),
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipItem: (group, groupIndex, rod, rodIndex) =>
                BarTooltipItem(
                  '${rod.toY.toInt()}',
                  const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
          ),
        ),
        barGroups: [
          for (var i = 0; i < counts.length; i++)
            BarChartGroupData(
              x: i,
              barRods: [
                BarChartRodData(
                  toY: counts[i].toDouble(),
                  width: 16,
                  borderRadius: BorderRadius.circular(6),
                  color: primaryTeal,
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _lineChart(List<int> counts, List<_Bucket> buckets, double maxY) {
    return LineChart(
      LineChartData(
        maxY: maxY,
        minY: 0,
        borderData: FlBorderData(show: false),
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: (maxY / 4).ceilToDouble(),
          getDrawingHorizontalLine: (_) =>
              FlLine(color: Colors.grey.withValues(alpha: 0.2), strokeWidth: 1),
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 28,
              interval: (maxY / 4).ceilToDouble(),
              getTitlesWidget: (value, meta) => Text(
                value.toInt().toString(),
                style: const TextStyle(fontSize: 10, color: Colors.grey),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 26,
              interval: 1,
              getTitlesWidget: (value, meta) {
                final index = value.toInt();
                if (index < 0 || index >= buckets.length) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    buckets[index].label,
                    style: const TextStyle(fontSize: 10, color: Colors.grey),
                  ),
                );
              },
            ),
          ),
        ),
        lineTouchData: const LineTouchData(enabled: true),
        lineBarsData: [
          LineChartBarData(
            spots: [
              for (var i = 0; i < counts.length; i++)
                FlSpot(i.toDouble(), counts[i].toDouble()),
            ],
            isCurved: true,
            color: primaryTeal,
            barWidth: 3,
            dotData: const FlDotData(show: true),
            belowBarData: BarAreaData(
              show: true,
              color: primaryTeal.withValues(alpha: 0.15),
            ),
          ),
        ],
      ),
    );
  }

  // -----------------------------------------------------
  // 2) الحجوزات
  // -----------------------------------------------------

  Widget _buildBookings() {
    if (_all.isEmpty) {
      return RefreshIndicator(
        color: primaryTeal,
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const SizedBox(height: 100),
            Center(
              child: Text(
                'لا توجد حجوزات'.tr(),
                style: const TextStyle(color: Colors.grey),
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      color: primaryTeal,
      onRefresh: _load,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        itemCount: _all.length,
        itemBuilder: (context, i) => _buildBookingCard(_all[i]),
      ),
    );
  }

  Widget _buildBookingCard(BookingItem b) {
    final theme = Theme.of(context);
    final color = statusColor(b.status);
    final serviceLabel = serviceLabels[b.service] ?? b.service;
    final date = b.bookingDate;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: primaryNavy,
                child: Text(
                  b.name.trim().isEmpty ? '?' : b.name.trim().substring(0, 1),
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      b.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      serviceLabel.isEmpty ? '' : serviceLabel.tr(),
                      style: TextStyle(
                        fontSize: 12,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  (statusLabels[b.status] ?? b.status).tr(),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'تغيير حالة الحجز'.tr(),
                icon: const Icon(Icons.more_vert, size: 20),
                onSelected: (status) => _updateBookingStatus(b, status),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'pending',
                    child: Text('قيد المراجعة'.tr()),
                  ),
                  PopupMenuItem(
                    value: 'confirmed',
                    child: Text('مؤكد'.tr()),
                  ),
                  PopupMenuItem(
                    value: 'completed',
                    child: Text('مكتمل'.tr()),
                  ),
                  PopupMenuItem(
                    value: 'cancelled',
                    child: Text('ملغي'.tr()),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                b.isHome
                    ? Icons.home_outlined
                    : Icons.local_hospital_outlined,
                size: 16,
                color: primaryTeal,
              ),
              const SizedBox(width: 6),
              Text(
                b.isHome ? 'زيارة منزلية'.tr() : 'في المركز'.tr(),
                style: const TextStyle(fontSize: 12),
              ),
              if (date != null) ...[
                const SizedBox(width: 12),
                const Icon(
                  Icons.schedule_rounded,
                  size: 16,
                  color: Colors.grey,
                ),
                const SizedBox(width: 4),
                Text(formatDate(date), style: const TextStyle(fontSize: 12)),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(Icons.phone_rounded, size: 15, color: Colors.grey),
              const SizedBox(width: 6),
              Directionality(
                textDirection: ui.TextDirection.ltr,
                child: Text(b.phone, style: const TextStyle(fontSize: 12)),
              ),
            ],
          ),
          if (b.isHome && (b.address ?? '').isNotEmpty) ...[
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.location_on_outlined,
                  size: 15,
                  color: Colors.grey,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    b.address!,
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ),
              ],
            ),
          ],
          if (b.notes != null) ...[
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.sticky_note_2_outlined,
                  size: 15,
                  color: Colors.grey,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    b.notes!,
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // -----------------------------------------------------
  // 3) التقييمات
  // -----------------------------------------------------

  Widget _buildReviews() {
    if (_reviewsLoading) {
      return const Center(child: CircularProgressIndicator(color: primaryTeal));
    }

    final pending = _pendingReviews;
    final published = _publishedReviews;
    final items = _reviewFilter == 0 ? pending : published;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<int>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: 0,
                  label: Text(
                    '${'طلبات بانتظار المراجعة'.tr()} (${pending.length})',
                  ),
                ),
                ButtonSegment(
                  value: 1,
                  label: Text(
                    '${'المنشورة'.tr()} (${published.length})',
                  ),
                ),
              ],
              selected: {_reviewFilter},
              onSelectionChanged: (s) =>
                  setState(() => _reviewFilter = s.first),
              style: ButtonStyle(
                backgroundColor: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.selected)
                      ? primaryTeal
                      : null,
                ),
                foregroundColor: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.selected)
                      ? Colors.white
                      : null,
                ),
                textStyle: const WidgetStatePropertyAll(
                  TextStyle(fontSize: 12),
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            color: primaryTeal,
            onRefresh: _fetchReviews,
            child: items.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      const SizedBox(height: 90),
                      Center(
                        child: Text(
                          _reviewFilter == 0
                              ? 'لا توجد طلبات بانتظار المراجعة'.tr()
                              : 'لا توجد تجارب منشورة بعد'.tr(),
                          style: const TextStyle(color: Colors.grey),
                        ),
                      ),
                    ],
                  )
                : ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                    itemCount: items.length,
                    itemBuilder: (context, i) => _buildReviewCard(items[i]),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildReviewCard(ReviewItem r) {
    final theme = Theme.of(context);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: r.isPublished
              ? theme.dividerColor
              : Colors.orange.withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const CircleAvatar(
                radius: 16,
                backgroundColor: primaryNavy,
                child: Icon(Icons.person, color: Colors.white, size: 16),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  r.name,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ),
              Text(
                DateFormat('yyyy/MM/dd').format(r.createdAt),
                style: const TextStyle(fontSize: 10, color: Colors.grey),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              for (var i = 0; i < 5; i++)
                Icon(
                  i < (r.rating ?? 0)
                      ? Icons.star_rounded
                      : Icons.star_border_rounded,
                  size: 16,
                  color: Colors.amber,
                ),
              const Spacer(),
              if (!r.isPublished)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.orange.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'بانتظار المراجعة'.tr(),
                    style: const TextStyle(
                      fontSize: 10,
                      color: Colors.orange,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(r.comment, style: const TextStyle(fontSize: 13, height: 1.5)),
          if (r.hasMedia) ...[
            const SizedBox(height: 10),
            _reviewMediaThumb(r),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              if (!r.isPublished)
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: primaryTeal,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => _publishReview(r),
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: Text(
                      'موافقة ونشر'.tr(),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
              if (!r.isPublished) const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.red,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () =>
                      _deleteReview(r, rejected: !r.isPublished),
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: Text(
                    (r.isPublished ? 'حذف' : 'رفض').tr(),
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'تعديل'.tr(),
                visualDensity: VisualDensity.compact,
                onPressed: () => _openReviewSheet(review: r),
                icon: const Icon(Icons.edit_outlined, size: 20),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _reviewMediaThumb(ReviewItem r) {
    if (r.isVideo) {
      return Row(
        children: [
          const Icon(Icons.play_circle_fill_rounded, color: primaryTeal),
          const SizedBox(width: 6),
          Text('فيديو'.tr(), style: const TextStyle(fontSize: 12)),
        ],
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Image.network(
        r.mediaUrl!,
        height: 120,
        width: double.infinity,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Container(
          height: 80,
          color: Colors.grey.shade200,
          alignment: Alignment.center,
          child: const Icon(Icons.broken_image_outlined, color: Colors.grey),
        ),
      ),
    );
  }
}

// =====================================================
// فورم إضافة / تعديل تجربة (للمالك)
// =====================================================

class _ReviewSheet extends StatefulWidget {
  const _ReviewSheet({
    this.review,
    this.initialDraft = const ReviewDraft(),
    this.onDraftChanged,
  });

  final ReviewItem? review;
  final ReviewDraft initialDraft;
  final ValueChanged<ReviewDraft>? onDraftChanged;

  @override
  State<_ReviewSheet> createState() => _ReviewSheetState();
}

class _ReviewSheetState extends State<_ReviewSheet> {
  static const Color primaryTeal = Color(0xFF20A6A0);

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _commentCtrl;

  int _rating = 5;
  bool _saving = false;
  PickedReviewMedia? _picked;
  bool _removeExisting = false;

  bool get _isEditing => widget.review != null;

  @override
  void initState() {
    super.initState();
    final review = widget.review;
    final draft = widget.initialDraft;

    _nameCtrl = TextEditingController(text: review?.name ?? draft.name);
    _commentCtrl = TextEditingController(
      text: review?.comment ?? draft.comment,
    );
    _rating = review?.rating ?? (draft.rating == 0 ? 5 : draft.rating);
    _picked = draft.media;

    _nameCtrl.addListener(_notifyDraft);
    _commentCtrl.addListener(_notifyDraft);
  }

  /// بيبلّغ الداش بورد بأي تغيير عشان المسودة تفضل موجودة.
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
    final text = (detail == null || detail.trim().isEmpty)
        ? message.tr()
        : '${message.tr()}\n$detail';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), backgroundColor: Colors.red),
    );
  }

  Future<void> _pickMedia() async {
    try {
      final picked = await pickReviewMedia();
      if (picked == null || !mounted) return;
      setState(() {
        _picked = picked;
        _removeExisting = false;
      });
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

    setState(() => _saving = true);
    try {
      String? mediaUrl = _removeExisting ? null : widget.review?.mediaUrl;
      String? mediaType = _removeExisting ? null : widget.review?.mediaType;

      final picked = _picked;
      if (picked != null) {
        mediaUrl = await uploadReviewMedia(picked);
        mediaType = picked.mediaType;
      }

      final payload = <String, dynamic>{
        'name': _nameCtrl.text.trim(),
        'comment': _commentCtrl.text.trim(),
        'rating': _rating,
        'media_url': mediaUrl,
        'media_type': mediaType,
      };

      if (_isEditing) {
        await Supabase.instance.client
            .from('reviews')
            .update(payload)
            .eq('id', widget.review!.id);
      } else {
        // اللي بيضيفه المالك بيتنشر على طول.
        await Supabase.instance.client
            .from('reviews')
            .insert({...payload, 'is_published': true});
      }

      if (mounted) Navigator.pop(context, true);
    } on ReviewMediaException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showError(e.message, detail: e.detail);
    } catch (e) {
      debugPrint('Save review error: $e');
      if (!mounted) return;
      setState(() => _saving = false);
      _showError('تعذر حفظ التقييم', detail: e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    context.locale;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final existingUrl = _removeExisting ? null : widget.review?.mediaUrl;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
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
                      (_isEditing ? 'تعديل التقييم' : 'إضافة تقييم').tr(),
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
                              setState(() => _rating = i);
                              _notifyDraft();
                            },
                      icon: Icon(
                        i <= _rating
                            ? Icons.star_rounded
                            : Icons.star_border_rounded,
                        color: Colors.amber,
                        size: 28,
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
              if (_picked != null)
                ReviewMediaPreview(
                  media: _picked!,
                  onRemove: _saving
                      ? null
                      : () {
                          setState(() => _picked = null);
                          _notifyDraft();
                        },
                )
              else if (existingUrl != null)
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Theme.of(context).cardColor,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Theme.of(context).dividerColor),
                  ),
                  child: Row(
                    children: [
                      if (widget.review!.isVideo)
                        const Icon(
                          Icons.play_circle_fill_rounded,
                          color: primaryTeal,
                          size: 32,
                        )
                      else
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.network(
                            existingUrl,
                            width: 48,
                            height: 48,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => const Icon(
                              Icons.broken_image_outlined,
                              size: 32,
                            ),
                          ),
                        ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          widget.review!.isVideo ? 'فيديو'.tr() : 'صورة'.tr(),
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                      IconButton(
                        tooltip: 'إزالة الوسائط'.tr(),
                        onPressed: _saving
                            ? null
                            : () {
                                setState(() => _removeExisting = true);
                                _notifyDraft();
                              },
                        icon: const Icon(Icons.delete_outline, size: 20),
                      ),
                    ],
                  ),
                )
              else
                OutlinedButton.icon(
                  onPressed: _saving ? null : _pickMedia,
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: Text('اختيار صورة أو فيديو'.tr()),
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
                      : Text('حفظ'.tr()),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
