import 'dart:convert';
import 'dart:io';

import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/scripture_search.dart';
import 'package:church_service_timer/lyrics/todays_plan.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/widget_setup.dart';
import 'lyrics_page_test.dart' show openLyrics, settle;
import 'todays_plan_test.dart' show k;

// The message at the foot of the page after adding to the plan, clearing it
// or changing the Library, which has an Undo. Flutter keeps a message with
// an action up until it is tapped; these leave by themselves.

late BibleSearchIndex index;

Finder get snack => find.byType(SnackBar);

/// Lets [by] of fake time pass in steps, as frames would.
Future<void> wait(WidgetTester t, Duration by) async {
  for (
    var left = by;
    left > Duration.zero;
    left -= const Duration(seconds: 1)
  ) {
    await t.pump(const Duration(seconds: 1));
  }
}

void main() {
  setUpAll(() async {
    await loadAppFonts();
    final text = utf8.decode(
      gzip.decode(File('assets/bible/kjv.txt.gz').readAsBytesSync()),
    );
    index = BibleSearchIndex.build(Bible.parse(text));
  });

  Future<void> open(WidgetTester t) async {
    ScriptureIndex.useForTest(index);
    TodaysPlan.bibleLoader = (_) async => index.bible;
    await openLyrics(t, running: false);
  }

  testWidgets('adding to the plan: Undo is offered, and it goes by itself', (
    t,
  ) async {
    await open(t);
    await t.tap(find.byKey(k('lyrics-item-plan-amazing')));
    await settle(t);
    expect(snack, findsOneWidget);
    expect(find.byKey(k('plan-undo')), findsOneWidget);
    await wait(t, const Duration(seconds: 4));
    expect(snack, findsOneWidget);
    await wait(t, const Duration(seconds: 3));
    expect(snack, findsNothing);
  });

  testWidgets('clearing the plan: the same', (t) async {
    await open(t);
    await t.tap(find.byKey(k('lyrics-item-plan-amazing')));
    await settle(t);
    await wait(t, const Duration(seconds: 8));
    expect(snack, findsNothing);
    await t.tap(find.byKey(k('plan-menu')));
    await settle(t);
    await t.tap(find.byKey(k('plan-clear')));
    await settle(t);
    expect(find.text('The plan is cleared.'), findsOneWidget);
    expect(find.byKey(k('plan-undo')), findsOneWidget);
    await wait(t, const Duration(seconds: 4));
    expect(find.text('The plan is cleared.'), findsOneWidget);
    await wait(t, const Duration(seconds: 3));
    expect(snack, findsNothing);
  });

  testWidgets('a Library change with Undo goes by itself too', (t) async {
    await open(t);
    await t.tap(find.byKey(k('lyrics-select')));
    await settle(t);
    await t.tap(find.byKey(k('lyrics-item-amazing')));
    await settle(t);
    await t.tap(find.byKey(k('lyrics-bulk-archive')));
    await settle(t);
    expect(find.byKey(k('plan-undo')), findsOneWidget);
    await wait(t, const Duration(seconds: 7));
    expect(snack, findsNothing);
  });

  testWidgets('it has a close button, and a newer message replaces it', (
    t,
  ) async {
    await open(t);
    await t.tap(find.byKey(k('lyrics-item-plan-amazing')));
    await settle(t);
    expect(
      find.descendant(of: snack, matching: find.byIcon(Icons.close)),
      findsOneWidget,
    );
    // A second message does not wait behind the first.
    await t.tap(find.byKey(k('lyrics-item-plan-holy')));
    await settle(t);
    expect(snack, findsOneWidget);
    // The close button puts it away at once.
    await t.tap(find.descendant(of: snack, matching: find.byIcon(Icons.close)));
    await settle(t);
    expect(snack, findsNothing);
  });
}
