import 'models/items.dart';

/// One day's result in the pay-by-norm trial. Same rules as the dashboard's
/// dashboard/norm_pay.js, which is where the month's pay is worked out.
class DayNorm {
  /// 1.0 = 100%. Null for a CM day, which does not count.
  final double? percent;

  /// Items entered that day that have no norm yet (they count 0).
  final List<String> itemsWithoutNorm;

  const DayNorm(this.percent, [this.itemsWithoutNorm = const []]);

  /// Rules for a working day:
  ///   CM                → no %
  ///   manual % (Călcat) → that %, final
  ///   8 excused hours   → 100%
  ///   otherwise         → Σ pieces ÷ norm, ÷ (1 − excused hours ÷ 8)
  /// On a day not marked as a working day ([workingDay] false) the result is
  /// a bonus: the same, except that excused hours never scale it up.
  factory DayNorm.of({
    required Map<String, int> quantities,
    required List<Item> items,
    required int excusedHours,
    int? manualPercent,
    bool medicalLeave = false,
    bool workingDay = true,
  }) {
    if (medicalLeave) return const DayNorm(null);
    if (manualPercent != null) return DayNorm(manualPercent / 100);

    final byId = {for (final i in items) i.id: i};
    var points = 0.0;
    final missing = <String>[];
    quantities.forEach((id, qty) {
      final item = byId[id];
      if (item == null || item.averagePerDay <= 0) {
        missing.add(item?.name ?? '?');
      } else {
        points += qty / item.averagePerDay;
      }
    });

    if (!workingDay) return DayNorm(points, missing);

    final hours = excusedHours.clamp(0, 8);
    if (hours >= 8) return DayNorm(1, missing);
    return DayNorm(points / (1 - hours / 8), missing);
  }

  /// "95%", or "112,5%" when it is not a whole number.
  String get label {
    final p = percent;
    if (p == null) return '-';
    final v = p * 100;
    final rounded = (v * 10).round() / 10;
    return rounded == rounded.roundToDouble()
        ? '${rounded.round()}%'
        : '${rounded.toStringAsFixed(1).replaceAll('.', ',')}%';
  }
}
