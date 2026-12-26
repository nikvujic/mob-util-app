import 'package:flutter/material.dart';
import 'package:the_app/core/theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:the_app/models/heart.dart';
import 'package:the_app/models/hub_tool.dart';
import 'package:the_app/pages/hub/heart.dart';
import 'package:the_app/pages/hub/heart_visuals.dart';
import 'package:the_app/providers/heart_provider.dart';
import 'package:the_app/providers/section_data_provider.dart';

import '../helpers.dart';

/// The Heart page (spec `docs/HEART_SPEC.md`): its banner and days, the
/// form's saving rules, a measurement's page, History, Clear data.
void main() {
  late ProviderContainer container;
  late DateTime now;

  Future<void> start(WidgetTester tester,
      {List<HeartReading> readings = const [], bool moving = false}) async {
    // The heart beats on for ever: still, but where a test looks at it.
    if (!moving) {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    }
    now = DateTime(2026, 12, 24, 13, 20, 40);
    container = await pumpApp(tester, clock: () => now);
    container.read(heartProvider.notifier).replaceAll(HeartBook(readings));
    await openTab(tester, 'Hub');
    await tester.ensureVisible(find.byTooltip('Heart'));
    await tester.tap(find.byTooltip('Heart'));
    await tester.pumpAndSettle();
  }

  List<HeartReading> saved() => container.read(heartProvider).readings;

  Future<void> add(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Add a measurement'));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String field, String text) async {
    await tester.enterText(find.byKey(Key(field)), text);
    await tester.pumpAndSettle();
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  bool focused(WidgetTester tester, String field) =>
      tester.widget<TextField>(find.byKey(Key(field))).focusNode!.hasFocus;

  final morning = HeartReading(
      id: 'm', at: DateTime(2026, 12, 24, 8, 5), upper: 118, lower: 76);
  final evening = HeartReading(
      id: 'e',
      at: DateTime(2026, 12, 23, 21, 30),
      upper: 142,
      lower: 88,
      pulse: 104,
      palpitations: true,
      note: 'Coffee');

  testWidgets('empty; a new one is saved as typed, the time now',
      (tester) async {
    await start(tester);
    expect(find.text('No measurements'), findsOneWidget);
    await add(tester);
    expect(focused(tester, 'heartUpper'), isTrue);
    await type(tester, 'heartUpper', '128');
    expect(focused(tester, 'heartLower'), isTrue, reason: 'on by itself');
    expect(saved(), isEmpty, reason: 'half a blood pressure');
    await type(tester, 'heartLower', '7');
    expect(focused(tester, 'heartLower'), isTrue);
    await type(tester, 'heartLower', '78');
    expect(focused(tester, 'heartPulse'), isTrue);
    await type(tester, 'heartPulse', '72');
    final r = saved().single;
    expect((r.upper, r.lower, r.pulse), (128, 78, 72));
    expect(r.at, DateTime(2026, 12, 24, 13, 20), reason: 'to the minute');
    expect(find.textContaining('Elevated', findRichText: true), findsOneWidget);

    await pressBack(tester);
    expect(find.text('Save new measurement?'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.byKey(Key('reading-${r.id}')), findsOneWidget);
    expect(find.text('Last: 128/78 · 72 bpm, just now', findRichText: true),
        findsOneWidget);
  });

  testWidgets('pulse alone is enough; Discard drops a new one', (tester) async {
    await start(tester);
    await add(tester);
    await type(tester, 'heartPulse', '48');
    expect(saved().single.hasPressure, isFalse);
    await pressBack(tester);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(saved(), isEmpty);
    // Nothing entered: just leaves.
    await add(tester);
    await pressBack(tester);
    expect(appBarTitle('Heart'), findsOneWidget);
  });

  testWidgets('half a blood pressure, or only a note: back says so',
      (tester) async {
    await start(tester);
    await add(tester);
    await type(tester, 'heartUpper', '128');
    expect(find.text('Missing'), findsNothing, reason: 'still in the lower');
    await type(tester, 'heartPulse', '72');
    expect(find.text('Missing'), findsOneWidget);
    await pressBack(tester);
    expect(find.textContaining('The lower number is missing.'), findsOneWidget);
    expect(find.textContaining('72 bpm'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    await type(tester, 'heartLower', '130');
    expect(find.text('Must be under the upper'), findsOneWidget);
    expect(saved().single.hasPressure, isFalse);
    await pressBack(tester);
    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();
    expect(saved().single.pulse, 72);

    await add(tester);
    await type(tester, 'heartNote', 'Dizzy');
    await pressBack(tester);
    expect(find.textContaining('It needs a blood pressure or a pulse.'),
        findsOneWidget);
    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();
    expect(saved(), hasLength(1));
  });

  testWidgets('a number out of range is said, and what was saved stays',
      (tester) async {
    await start(tester, readings: [evening]);
    await tester.tap(find.byKey(const Key('reading-e')));
    await tester.pumpAndSettle();
    expect(appBarTitle('Measurement'), findsOneWidget);
    await type(tester, 'heartUpper', '1');
    expect(saved().single, evening, reason: 'being typed again');
    await type(tester, 'heartUpper', '999');
    expect(find.text('50 to 300'), findsOneWidget);
    expect(saved().single, evening);
    await type(tester, 'heartUpper', '');
    await type(tester, 'heartLower', '');
    await type(tester, 'heartPulse', '');
    expect((saved().single.upper, saved().single.pulse), (null, 104),
        reason: 'the last number out would leave nothing');
    await type(tester, 'heartUpper', '150');
    await type(tester, 'heartLower', '90');
    expect(saved().single.upper, 150);
    await pressBack(tester);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(saved().single, evening, reason: 'as it was');
  });

  testWidgets('Round: to the nearest half hour and back; a time ahead is now',
      (tester) async {
    await start(tester);
    await add(tester);
    await type(tester, 'heartPulse', '70');
    await tapKey(tester, 'heartRound');
    expect(saved().single.at, DateTime(2026, 12, 24, 13, 30));
    expect(find.text('13:30'), findsOneWidget);
    await tapKey(tester, 'heartRound');
    expect(saved().single.at, DateTime(2026, 12, 24, 13, 20));
    await tapKey(tester, 'heartRound');

    // The time picker, by its keyboard: 18:00 hasn't come yet.
    await tapKey(tester, 'heartTime');
    await tester.tap(find.byIcon(Icons.keyboard_outlined));
    await tester.pumpAndSettle();
    final fields = find.descendant(
        of: find.byType(TimePickerDialog), matching: find.byType(TextField));
    await tester.enterText(fields.first, '18');
    await tester.enterText(fields.last, '00');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(saved().single.at, DateTime(2026, 12, 24, 13, 20));
    expect(find.textContaining('hasn\'t come yet'), findsOneWidget);

    await tapKey(tester, 'heartDay');
    await tester.tap(find.text('20'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(saved().single.at, DateTime(2026, 12, 20, 13, 20));
  });

  testWidgets('very high says what to do', (tester) async {
    await start(tester);
    await add(tester);
    await type(tester, 'heartUpper', '180');
    await type(tester, 'heartLower', '90');
    expect(find.byKey(const Key('veryHigh')), findsNothing);
    await type(tester, 'heartUpper', '181');
    expect(find.byKey(const Key('veryHigh')), findsOneWidget);
  });

  testWidgets('the banner: 7-day averages, against the week before',
      (tester) async {
    await start(tester, readings: [
      morning,
      evening,
      HeartReading(
          id: 'w',
          at: DateTime(2026, 12, 16, 9),
          upper: 134,
          lower: 80,
          pulse: 100),
    ]);
    Finder within(String key, String text) => find.descendant(
        of: find.byKey(Key(key)),
        matching: find.text(text, findRichText: true));
    expect(within('bannerPressure', '130/82 mmHg'), findsOneWidget);
    expect(within('bannerPressure', 'High, stage 1'), findsOneWidget);
    expect(within('bannerPressure', '↓ 4 from week before'), findsOneWidget);
    expect(within('bannerPulse', '104 bpm'), findsOneWidget);
    expect(within('bannerPulse', '↑ 4 from week before'), findsOneWidget);
    expect(find.text('Palpitations felt 1 time'), findsOneWidget);
    expect(find.text('TODAY'), findsOneWidget);
    expect(find.text('YESTERDAY'), findsOneWidget);
    // The last one, a tap away.
    expect(within('heartLast', 'Last: 118/76, today, 08:05'), findsOneWidget);
    await tester.tap(find.byKey(const Key('heartLast')));
    await tester.pumpAndSettle();
    expect(find.text('118'), findsOneWidget);
  });

  testWidgets('the banner: a circle a day, in its worst colour',
      (tester) async {
    await start(tester, readings: [
      morning,
      evening,
      // The same day as the evening, better: the worst stays.
      HeartReading(id: 'g', at: DateTime(2026, 12, 23, 9), pulse: 60),
      HeartReading(id: 'l', at: DateTime(2026, 12, 18, 9), pulse: 45),
    ]);
    Color? colour(int day) {
      final box = tester.widget<Container>(find
          .descendant(
              of: find.byKey(Key('dayMark-$day')),
              matching: find.byType(Container))
          .first);
      return (box.decoration! as BoxDecoration).color;
    }

    expect([
      for (var d = 18; d <= 24; d++) colour(d)
    ], [
      HeartColours.low,
      null,
      null,
      null,
      null,
      HeartColours.high,
      HeartColours.good,
    ]);
    expect(find.byKey(const Key('dayMark-17')), findsNothing);
  });

  testWidgets('nothing this week: the latest instead, a tap opens it',
      (tester) async {
    await start(tester, readings: [
      HeartReading(id: 'o', at: DateTime(2026, 12, 1, 9), pulse: 60),
    ]);
    expect(find.text('Nothing measured in the last 7 days'), findsOneWidget);
    expect(find.text('7-day average'), findsNothing);
    expect(find.text('Not measured yet'), findsOneWidget);
    expect(find.byKey(const Key('heartLast')), findsNothing);
    await tester.tap(find.byKey(const Key('bannerPulse')));
    await tester.pumpAndSettle();
    expect(appBarTitle('Measurement'), findsOneWidget);
  });

  testWidgets('"5 min ago" moves on while the page is open', (tester) async {
    await start(tester, readings: [
      HeartReading(id: 'p', at: DateTime(2026, 12, 24, 13, 15), pulse: 60),
    ]);
    Finder ago(int n) => find.textContaining('$n min ago', findRichText: true);
    expect(ago(5), findsOneWidget);
    now = now.add(const Duration(minutes: 2));
    await tester.pump(const Duration(seconds: 31));
    expect(ago(7), findsOneWidget);
  });

  Future<void> frames(WidgetTester tester, Duration time) async {
    const step = Duration(milliseconds: 20);
    for (var t = Duration.zero; t < time; t += step) {
      await tester.pump(step);
    }
  }

  testWidgets('the heart beats at the pulse; the gauge plays once entered',
      (tester) async {
    await start(tester, moving: true);
    await add(tester);
    await tester.enterText(find.byKey(const Key('heartPulse')), '120');
    await tester.pump();
    final heart = tester.state<BeatingHeartState>(find.byType(BeatingHeart));
    await frames(tester, const Duration(seconds: 10));
    expect(heart.beats, inInclusiveRange(19, 20));
    await tester.enterText(find.byKey(const Key('heartPulse')), '60');
    final before = heart.beats;
    await frames(tester, const Duration(seconds: 10));
    expect(heart.beats - before, inInclusiveRange(9, 11));

    await tester.enterText(find.byKey(const Key('heartUpper')), '128');
    await tester.enterText(find.byKey(const Key('heartLower')), '78');
    await tester.pump();
    final gauge = tester.state<CuffGaugeState>(find.byType(CuffGauge));
    expect(gauge.controller.isAnimating, isTrue);
    await frames(tester, const Duration(seconds: 6));
    expect(gauge.controller.value, 1);
    await tester.tap(find.byType(CuffGauge));
    await tester.pump();
    expect(gauge.controller.isAnimating, isTrue, reason: 'again');
  });

  testWidgets('opened, or with animations off, the gauge shows as read',
      (tester) async {
    await start(tester, moving: true, readings: [morning]);
    await tester.tap(find.byKey(const Key('reading-m')));
    await tester.pumpAndSettle();
    final gauge = tester.state<CuffGaugeState>(find.byType(CuffGauge));
    expect(gauge.controller.value, 1);

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.enterText(find.byKey(const Key('heartUpper')), '125');
    await tester.enterText(find.byKey(const Key('heartPulse')), '70');
    await tester.pumpAndSettle(); // settles: nothing moves
    expect(gauge.controller.value, 1);
    expect(find.byType(BeatingHeart), findsOneWidget);
  });

  group('stats', () {
    Future<void> open(WidgetTester tester, List<HeartReading> readings) async {
      tester.view.physicalSize = const Size(1200, 5400);
      addTearDown(tester.view.reset);
      await start(tester, readings: readings);
      await tapKey(tester, 'openStats');
    }

    Finder within(String key, String text) =>
        find.descendant(of: find.byKey(Key(key)), matching: find.text(text));

    Color? colour(WidgetTester tester, String day) =>
        (tester.widget<Container>(find.byKey(Key('heartDay-$day'))).decoration!
                as BoxDecoration)
            .color;

    /// Without scrolling to it, which would turn the calendar's page too.
    Future<void> tapDay(WidgetTester tester, String day) async {
      await tester.tap(find.byKey(Key('heartDay-$day')));
      await tester.pumpAndSettle();
    }

    testWidgets('open in the banner\'s place; the button or back closes them',
        (tester) async {
      await open(tester, [morning]);
      expect(find.byKey(const Key('heartStats')), findsOneWidget);
      expect(find.byKey(const Key('heartBanner')), findsNothing);
      await tapKey(tester, 'closeStats');
      expect(find.byKey(const Key('heartBanner')), findsOneWidget);
      await tapKey(tester, 'openStats');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('heartBanner')), findsOneWidget);
      expect(appBarTitle('Heart'), findsOneWidget, reason: 'still here');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(appBarTitle('Heart'), findsNothing);
    });

    testWidgets('closed from further down: back at the top', (tester) async {
      await start(tester, readings: [
        for (var i = 0; i < 30; i++)
          HeartReading(id: '$i', at: DateTime(2026, 12, 24 - i, 9), pulse: 60),
      ]);
      await tapKey(tester, 'openStats');
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byKey(const Key('heartBanner'))).dy,
          inInclusiveRange(56, 100));
    });

    testWidgets('the calendar: by what is shown; a day lists its own',
        (tester) async {
      await open(tester, [
        morning,
        evening,
        HeartReading(id: 'n', at: DateTime(2026, 11, 30, 9), pulse: 45),
      ]);
      expect(colour(tester, '2026-12-23'), HeartColours.high);
      expect(colour(tester, '2026-12-24'), HeartColours.good);
      await tapKey(tester, 'heartKind-pulse');
      expect(colour(tester, '2026-12-23'), HeartColours.raised);
      expect(colour(tester, '2026-12-24'), isNull, reason: 'no pulse');

      await tapDay(tester, '2026-12-23');
      expect(find.byKey(const Key('dayReading-e')), findsOneWidget);
      await tapDay(tester, '2026-12-23');
      expect(find.byKey(const Key('dayReading-e')), findsNothing);

      await tapKey(tester, 'heartOlder');
      expect(colour(tester, '2026-11-30'), HeartColours.low);
      expect(
          tester
              .widget<IconButton>(find.byKey(const Key('heartOlder')))
              .onPressed,
          isNull,
          reason: 'the first month');
      await tapDay(tester, '2026-11-30');
      await tapKey(tester, 'dayReading-n');
      expect(appBarTitle('Measurement'), findsOneWidget);
    });

    testWidgets('the graph and the numbers follow the time chosen',
        (tester) async {
      await open(tester, [
        morning,
        evening,
        HeartReading(
            id: 'o', at: DateTime(2026, 12, 4, 9), upper: 100, lower: 64),
      ]);
      expect(within('statAverage', '120/76'), findsOneWidget);
      expect(within('statLowest', '100/64'), findsOneWidget);
      expect(within('statHighest', '142/88'), findsOneWidget);
      expect(within('statMorning', '109/70'), findsOneWidget);
      expect(within('statEvening', '142/88'), findsOneWidget);
      expect(find.text('Normal: 2'), findsOneWidget);
      expect(find.text('High, stage 2: 1'), findsOneWidget);

      final graph = tester.getRect(find.byKey(const Key('heartGraph')));
      await tester.tapAt(graph.centerRight - const Offset(2, 0));
      await tester.pumpAndSettle();
      expect(find.textContaining('08:05: 118/76 mmHg, Normal'), findsOneWidget);

      await tapKey(tester, 'heartRange-week');
      expect(within('statLowest', '118/76'), findsOneWidget);
      expect(find.text('Each measurement'), findsOneWidget);
      await tapKey(tester, 'heartRange-year');
      expect(within('statLowest', '100/64'), findsOneWidget);
      await tester.tapAt(graph.centerRight - const Offset(2, 0));
      await tester.pumpAndSettle();
      expect(find.textContaining('Week from Mon, 21 Dec: 130/82 mmHg'),
          findsOneWidget);
      expect(find.textContaining('(average of 2)'), findsOneWidget);
    });

    testWidgets('only a pulse, long ago: pulse, and nothing this month',
        (tester) async {
      await open(tester,
          [HeartReading(id: 'o', at: DateTime(2026, 3, 1, 9), pulse: 60)]);
      expect(find.text('Pulse not measured in this time'), findsOneWidget);
      await tapKey(tester, 'heartRange-all');
      expect(within('statAverage', '60'), findsOneWidget);
      expect(within('statEvening', 'None'), findsOneWidget);
    });

    testWidgets('fits a narrow phone with large text', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.view.physicalSize = const Size(960, 6000);
      addTearDown(tester.view.reset);
      await start(tester, readings: [morning, evening]);
      await tapKey(tester, 'openStats');
      await tapDay(tester, '2026-12-23');
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('delete asks, and Undo brings it back', (tester) async {
    tester.view.physicalSize = const Size(2400, 3600);
    addTearDown(tester.view.reset);
    await start(tester, readings: [morning, evening]);
    await tester.tap(find.byKey(const Key('reading-e')));
    await tester.pumpAndSettle();
    await tapKey(tester, 'deleteReading');
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(saved(), [morning]);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(saved(), [morning, evening]);
  });

  testWidgets('years of measurements: only the days in view are built',
      (tester) async {
    await start(tester, readings: [
      for (var i = 0; i < 1000; i++)
        HeartReading(id: 'r$i', at: DateTime(2026, 12, 24 - i, 8), pulse: 60),
    ]);
    expect(find.byType(ReadingRow).evaluate().length, lessThan(30));
    await tester.tap(find.byTooltip('History'));
    await tester.pumpAndSettle();
    expect(find.byType(ReadingRow).evaluate().length, lessThan(30));
  });

  testWidgets('History: under months, filtered, a tap opens one',
      (tester) async {
    await start(tester, readings: [
      morning,
      evening,
      HeartReading(id: 'n', at: DateTime(2026, 11, 2, 7), pulse: 58),
    ]);
    await tester.tap(find.byTooltip('History'));
    await tester.pumpAndSettle();
    expect(find.text('DECEMBER 2026'), findsOneWidget);
    expect(find.text('NOVEMBER 2026'), findsOneWidget);
    Set<String> rows() => {
          for (final id in ['m', 'e', 'n'])
            if (find.byKey(Key('history-$id')).evaluate().isNotEmpty) id,
        };
    expect(rows(), {'m', 'e', 'n'});
    for (final (filter, ids) in [
      ('pressure', {'m', 'e'}),
      ('pulse', {'e', 'n'}),
      ('palpitations', {'e'}),
      ('note', {'e'}),
    ]) {
      await tapKey(tester, 'heartFilter-$filter');
      expect(rows(), ids, reason: filter);
    }
    await tester.tap(find.byKey(const Key('history-e')));
    await tester.pumpAndSettle();
    expect(appBarTitle('Measurement'), findsOneWidget);
  });

  testWidgets('History: hold one to pick several, delete them, Undo',
      (tester) async {
    await start(tester, readings: [
      morning,
      evening,
      HeartReading(id: 'n', at: DateTime(2026, 11, 2, 7), pulse: 58),
    ]);
    await tester.tap(find.byTooltip('History'));
    await tester.pumpAndSettle();
    Future<void> hold(String id) async {
      await tester.longPress(find.byKey(Key('history-$id')));
      await tester.pumpAndSettle();
    }

    await hold('m');
    expect(find.text('1 selected'), findsOneWidget);
    // Back only leaves it.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(appBarTitle('History'), findsOneWidget);

    await hold('m');
    await tapKey(tester, 'history-e');
    await tapKey(tester, 'history-n');
    expect(find.text('3 selected'), findsOneWidget);
    // One filtered away isn't picked any more.
    await tapKey(tester, 'heartFilter-pulse');
    expect(find.text('2 selected'), findsOneWidget);

    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete 2 measurements?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(saved(), hasLength(3));
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect([for (final r in saved()) r.id], ['m']);
    expect(appBarTitle('History'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(saved(), [
      morning,
      evening,
      HeartReading(id: 'n', at: DateTime(2026, 11, 2, 7), pulse: 58),
    ]);
  });

  testWidgets('History: Select all is of those shown', (tester) async {
    await start(tester, readings: [morning, evening]);
    await tester.tap(find.byTooltip('History'));
    await tester.pumpAndSettle();
    await tapKey(tester, 'heartFilter-pulse');
    await tester.longPress(find.byKey(const Key('history-e')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Deselect all'), findsOneWidget);
    await tapKey(tester, 'heartFilter-all');
    await tester.tap(find.byTooltip('Select all'));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);
  });

  group('backspace', () {
    TextEditingValue typedIn(WidgetTester tester) => tester
        .stateList<EditableTextState>(find.byType(EditableText))
        .singleWhere((e) => e.widget.focusNode.hasFocus)
        .textEditingValue;

    /// As the phone's keyboard does it: the character before the caret
    /// goes, nothing if there's none.
    Future<void> backspace(WidgetTester tester) async {
      final v = typedIn(tester);
      final text = v.text, at = v.selection.baseOffset;
      if (at < 1) return;
      tester.testTextInput.updateEditingValue(TextEditingValue(
        text: text.replaceRange(at - 1, at, ''),
        selection: TextSelection.collapsed(offset: at - 1),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> digits(WidgetTester tester, String typed) async {
      for (final d in typed.split('')) {
        final v = typedIn(tester);
        final text = v.text, at = v.selection.baseOffset;
        tester.testTextInput.updateEditingValue(TextEditingValue(
          text: text.replaceRange(at, at, d),
          selection: TextSelection.collapsed(offset: at + 1),
        ));
        await tester.pumpAndSettle();
      }
    }

    testWidgets('in an empty field goes to the one before', (tester) async {
      await start(tester);
      await add(tester);
      await digits(tester, '125');
      expect(focused(tester, 'heartLower'), isTrue);
      await backspace(tester);
      expect(focused(tester, 'heartUpper'), isTrue);
      expect(find.text('125'), findsOneWidget, reason: 'nothing deleted yet');
      // The wrong digit, and on again.
      await backspace(tester);
      await digits(tester, '8');
      expect(find.text('128'), findsOneWidget);
      expect(focused(tester, 'heartLower'), isTrue);

      await digits(tester, '78');
      expect(focused(tester, 'heartPulse'), isTrue);
      await digits(tester, '7');
      await backspace(tester);
      expect(focused(tester, 'heartPulse'), isTrue, reason: 'just emptied');
      await backspace(tester);
      expect(focused(tester, 'heartLower'), isTrue);
      await backspace(tester);
      await backspace(tester);
      expect(focused(tester, 'heartLower'), isTrue);
      await backspace(tester);
      expect(focused(tester, 'heartUpper'), isTrue);
      await backspace(tester);
      expect(focused(tester, 'heartUpper'), isTrue);
      expect(find.text('12'), findsOneWidget);
    });

    testWidgets('all of a number cleared at once: still in its field',
        (tester) async {
      await start(tester, readings: [evening]);
      await tester.tap(find.byKey(const Key('reading-e')));
      await tester.pumpAndSettle();
      await tester.showKeyboard(find.byKey(const Key('heartPulse')));
      tester.testTextInput.updateEditingValue(TextEditingValue.empty);
      await tester.pumpAndSettle();
      expect(focused(tester, 'heartPulse'), isTrue);
      await digits(tester, '1234');
      expect(saved().single.pulse, 123, reason: 'three at most');
    });
  });

  testWidgets('accessible: tap targets, labels, contrast', (tester) async {
    final semantics = tester.ensureSemantics();
    Future<void> check() async {
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    }

    await start(tester, readings: [
      morning,
      evening,
      HeartReading(
          id: 'l',
          at: DateTime(2026, 12, 22, 9),
          upper: 85,
          lower: 50,
          pulse: 130),
    ]);
    await check();
    await tester.tap(find.byKey(const Key('reading-e')));
    await tester.pumpAndSettle();
    await check();
    semantics.dispose();
  });

  testWidgets('large text fits; Clear data empties it', (tester) async {
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await start(tester, readings: [morning, evening]);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('History'));
    await tester.pumpAndSettle();
    await pressBack(tester);
    await add(tester);
    expect(tester.takeException(), isNull);
    final data = container.read(sectionDataProvider);
    expect(data.countOf(HubTool.heart), 2);
    data.clearOf(HubTool.heart);
    expect(saved(), isEmpty);
  });
}
