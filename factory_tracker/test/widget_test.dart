import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:factory_tracker/models/employee.dart';
import 'package:factory_tracker/models/items.dart';
import 'package:factory_tracker/norm.dart';
import 'package:factory_tracker/ro.dart';
import 'package:factory_tracker/screens/date_selection_screen.dart';
import 'package:factory_tracker/screens/excused_hours_screen.dart';
import 'package:factory_tracker/screens/manual_percent_screen.dart';
import 'package:factory_tracker/screens/review_screen.dart';
import 'package:factory_tracker/screens/quantity_entry_screen.dart';
import 'package:factory_tracker/services/local_db.dart';
import 'package:factory_tracker/services/submission_service.dart';

void main() {
  Future<TextEditingController> pumpRow(WidgetTester tester) async {
    final controller = TextEditingController();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ItemRow(
          item: Item(id: 'a', name: 'Clape', rate: 1.25, averagePerDay: 333),
          controller: controller,
          onHide: () {},
        ),
      ),
    ));
    return controller;
  }

  testWidgets('a quantity field starts empty, so typing 5 gives 5, not 50',
      (tester) async {
    final controller = await pumpRow(tester);
    expect(controller.text, isEmpty);

    // What the keyboard does: insert "5" wherever the cursor is.
    await tester.showKeyboard(find.byType(TextField));
    tester.testTextInput.enterText('5');
    await tester.pump();
    expect(controller.text, '5');
  });

  testWidgets('a quantity field keeps digits only', (tester) async {
    final controller = await pumpRow(tester);

    await tester.enterText(find.byType(TextField), '12,5');
    expect(controller.text, '125');

    await tester.enterText(find.byType(TextField), '-3.');
    expect(controller.text, '3');

    await tester.enterText(find.byType(TextField), '12345678');
    expect(controller.text.length, lessThanOrEqualTo(6));
  });

  Widget romanianApp(Widget home) => MaterialApp(
        locale: const Locale('ro'),
        supportedLocales: const [Locale('ro')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: home,
      );

  testWidgets('the date picker is in Romanian', (tester) async {
    await tester.pumpWidget(romanianApp(DateSelectionScreen(
        employee: Employee(id: 'e', name: 'Ana', company: 'Marecom'))));
    await tester.tap(find.byIcon(Icons.calendar_today));
    await tester.pumpAndSettle();

    final cancel = MaterialLocalizations.of(
            tester.element(find.byType(DatePickerDialog)))
        .cancelButtonLabel;
    expect(cancel, isNot('Cancel'));
    expect(find.text(cancel), findsOneWidget);
    expect(find.text('Cancel'), findsNothing);
    expect(find.text('Select date'), findsNothing);
  });

  testWidgets('all nine excused-hours buttons fit on a small phone',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(romanianApp(ExcusedHoursScreen(
        employee: Employee(id: 'e', name: 'Ana', company: 'Marecom'),
        date: DateTime(2026, 11, 14))));
    await tester.pumpAndSettle();

    final continueTop = tester.getTopLeft(find.text('Continuă')).dy;
    for (final label in ['Niciuna', '1h', '2h', '3h', '4h', '5h', '6h', '7h', '8h']) {
      expect(find.text(label), findsOneWidget);
      expect(tester.getBottomLeft(find.text(label)).dy, lessThan(continueTop),
          reason: '$label must be above the Continue button');
    }

    // CM sits above the hour buttons.
    expect(tester.getTopLeft(find.text('CM – concediu medical')).dy,
        lessThan(tester.getTopLeft(find.text('Niciuna')).dy));

    // No deduction is shown any more.
    await tester.tap(find.text('8h'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Reținere'), findsNothing);
    expect(find.textContaining('RON'), findsNothing);

    // CM shows its note, without overflowing the screen.
    await tester.tap(find.text('CM – concediu medical'));
    await tester.pumpAndSettle();
    expect(find.textContaining('nu a fost la lucru'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CM goes straight to review, with no items and no total',
      (tester) async {
    await tester.pumpWidget(romanianApp(ExcusedHoursScreen(
        employee: Employee(id: 'e', name: 'Ana', company: 'Marecom'),
        date: DateTime(2026, 11, 14))));
    await tester.tap(find.text('CM – concediu medical'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continuă'));
    await tester.pumpAndSettle();

    expect(find.byType(ReviewScreen), findsOneWidget);
    expect(find.byType(QuantityEntryScreen), findsNothing);
    expect(find.text('Concediu medical (CM)'), findsOneWidget);
    expect(find.text('Total'), findsNothing);
  });

  testWidgets('review notes excused hours without deducting anything',
      (tester) async {
    final item = Item(id: 'a', name: 'Clape', rate: 1.25, averagePerDay: 300);
    await tester.pumpWidget(romanianApp(ReviewScreen(
        employee: Employee(id: 'e', name: 'Ana', company: 'Marecom'),
        date: DateTime(2026, 11, 14),
        quantities: const {'a': 100},
        items: [item],
        excusedHours: 3,
        workDayLookup: (_) async => true)));
    expect(find.textContaining('Ore învoite: 3h'), findsOneWidget);
    expect(find.text('125.00 RON'), findsNWidgets(2)); // the line and the total
  });

  // ── Pay by norm (trial) ──────────────────────────────────────────────────
  final item1 = Item(id: 'i1', name: 'Item 1', rate: 1, averagePerDay: 100);
  final item2 = Item(id: 'i2', name: 'Item 2', rate: 1, averagePerDay: 40);
  final noNorm = Item(id: 'nx', name: 'Fără normă', rate: 1, averagePerDay: 0);
  double? pct(Map<String, int> q, {int excused = 0, int? manual, bool cm = false}) =>
      DayNorm.of(
        quantities: q,
        items: [item1, item2, noNorm],
        excusedHours: excused,
        manualPercent: manual,
        medicalLeave: cm,
      ).percent;

  test('day norm: the agreed rules', () {
    expect(pct({'i1': 110}), closeTo(1.10, 1e-9));
    expect(pct({'i1': 25, 'i2': 28}), closeTo(0.95, 1e-9));
    expect(pct({'i1': 75}, excused: 2), closeTo(1.0, 1e-9)); // 6 of 8 hours
    expect(pct({}, excused: 8), 1.0);
    expect(pct({}, cm: true), isNull);
    expect(pct({}, manual: 90), closeTo(0.9, 1e-9));
    expect(pct({}, manual: 90, excused: 4), closeTo(0.9, 1e-9)); // final
  });

  test('day norm: an item without a norm counts 0 and is named', () {
    final n = DayNorm.of(
        quantities: const {'i1': 50, 'nx': 30},
        items: [item1, noNorm],
        excusedHours: 0);
    expect(n.percent, closeTo(0.5, 1e-9));
    expect(n.itemsWithoutNorm, ['Fără normă']);
  });

  test('day norm label', () {
    expect(const DayNorm(0.95).label, '95%');
    expect(const DayNorm(1.125).label, '112,5%');
    expect(const DayNorm(null).label, '-');
  });

  testWidgets('a Călcat employee gets the % screen instead of items',
      (tester) async {
    await tester.pumpWidget(romanianApp(ExcusedHoursScreen(
        employee: Employee(id: 'e', name: 'Ion', company: 'Marecom', calcat: true),
        date: DateTime(2026, 12, 1))));
    await tester.tap(find.text('Continuă'));
    await tester.pumpAndSettle();
    expect(find.byType(ManualPercentScreen), findsOneWidget);
    expect(find.byType(QuantityEntryScreen), findsNothing);
  });

  testWidgets('the % screen starts at 100 and stays between 0 and 200',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(romanianApp(ManualPercentScreen(
        employee: Employee(id: 'e', name: 'Ion', company: 'Marecom', calcat: true),
        date: DateTime(2026, 12, 1),
        excusedHours: 0)));
    String shown() =>
        tester.widget<Text>(find.byKey(const Key('manual-percent'))).data!;
    expect(shown(), '100%');
    expect(tester.takeException(), isNull); // fits a small phone

    await tester.tap(find.text('-10'));
    await tester.tap(find.text('-5'));
    await tester.pump();
    expect(shown(), '85%');

    for (var i = 0; i < 20; i++) {
      await tester.tap(find.text('+10'));
    }
    await tester.pump();
    expect(shown(), '200%');
    await tester.tap(find.text('+5'));
    await tester.pump();
    expect(shown(), '200%');

    for (var i = 0; i < 25; i++) {
      await tester.tap(find.text('-10'));
    }
    await tester.pump();
    expect(shown(), '0%');

    await tester.tap(find.text('+5'));
    await tester.pump();
    await tester.tap(find.text('Continuă'));
    await tester.pumpAndSettle();
    expect(find.byType(ReviewScreen), findsOneWidget);
    expect(find.text('5%'), findsOneWidget);
    expect(find.text('Total'), findsNothing);
  });

  testWidgets('review shows the day % of the norm', (tester) async {
    await tester.pumpWidget(romanianApp(ReviewScreen(
        employee: Employee(id: 'e', name: 'Ana', company: 'Marecom'),
        date: DateTime(2026, 12, 1),
        quantities: const {'i1': 25, 'i2': 28, 'nx': 3},
        items: [item1, item2, noNorm],
        excusedHours: 0,
        workDayLookup: (_) async => true)));
    expect(find.text('Normă realizată: 95%'), findsOneWidget);
    expect(find.textContaining('Fără normă (contează 0)'), findsOneWidget);
  });

  test('day norm on a day not marked as working is a bonus, never scaled', () {
    double? bonus(Map<String, int> q, {int excused = 0, int? manual, bool cm = false}) =>
        DayNorm.of(
          quantities: q,
          items: [item1, item2],
          excusedHours: excused,
          manualPercent: manual,
          medicalLeave: cm,
          workingDay: false,
        ).percent;
    expect(bonus({'i1': 50}, excused: 4), closeTo(0.5, 1e-9));
    expect(bonus({}, excused: 8), 0);
    expect(bonus({}, manual: 120), closeTo(1.2, 1e-9));
    expect(bonus({}, cm: true), isNull);
  });

  Future<void> pumpReview(WidgetTester tester, bool? isWorkDay) =>
      tester.pumpWidget(romanianApp(ReviewScreen(
          key: ValueKey(isWorkDay), // a fresh screen for each answer
          employee: Employee(id: 'e', name: 'Ana', company: 'Marecom'),
          date: DateTime(2026, 6, 6),
          quantities: const {'i1': 50},
          items: [item1],
          excusedHours: 4,
          workDayLookup: (_) async => isWorkDay)));

  testWidgets('review shows a bonus on a day not marked as working',
      (tester) async {
    await pumpReview(tester, false);
    await tester.pump();
    expect(find.text('Zi nelucrătoare – bonus: 50%'), findsOneWidget);
    expect(find.textContaining('Normă realizată'), findsNothing);
  });

  testWidgets('review shows a working day when the calendar says so, or is empty',
      (tester) async {
    await pumpReview(tester, true);
    await tester.pump();
    expect(find.text('Normă realizată: 100%'), findsOneWidget); // 50 in 4 of 8 h

    await pumpReview(tester, null);
    await tester.pump();
    expect(find.text('Normă realizată: 100%'), findsOneWidget);
  });

  test('work dates are stored as YYYY-MM-DD in local time', () {
    expect(LocalDb.isoDay(DateTime(2026, 3, 7, 23, 59)), '2026-03-07');
    expect(LocalDb.isoDay(DateTime(2026, 11, 14)), '2026-11-14');
  });

  test('submission ids are distinct, valid v4 UUIDs', () {
    final a = SubmissionService.newId();
    final b = SubmissionService.newId();
    final v4 = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');
    expect(a, matches(v4));
    expect(b, matches(v4));
    expect(a, isNot(b));
  });

  test('Romanian count phrases', () {
    expect(roCount(1, 'articol', 'articole'), '1 articol');
    expect(roCount(3, 'articol', 'articole'), '3 articole');
    expect(roCount(19, 'articol', 'articole'), '19 articole');
    expect(roCount(20, 'articol', 'articole'), '20 de articole');
    expect(roCount(100, 'bucată', 'bucăți'), '100 de bucăți');
    expect(roCount(101, 'bucată', 'bucăți'), '101 bucăți');
    expect(roCount(120, 'bucată', 'bucăți'), '120 de bucăți');
  });
}
