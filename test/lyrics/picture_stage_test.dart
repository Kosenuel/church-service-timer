import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/lyrics/picture_stage.dart';
import 'package:church_service_timer/lyrics/slide_pictures.dart';
import 'package:church_service_timer/pairing/stage_surface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';
import '../support/pictures.dart';
import '../support/widget_setup.dart';

// Pictures on the screens: a picture of the Library with Fit (the soft copy
// on the empty sides) and Fill (round the point that stays in view), a
// Picture with caption slide, the Standby picture, and what a screen
// without the file draws. See docs/LYRICS-DESIGN.md, "Pictures as slides".

const wide = Size(960, 540),
    projector = Size(720, 540),
    upright = Size(270, 480);

/// The picture field a screen is sent for picture item [i].
Json field(LyricItem i) => {
  'v': 1,
  'key': '${i.id}:0:false',
  'kind': 'announcement',
  ...i.slides.single.toJson(),
  'bg': 'mountain_dusk',
  'dim': 70,
  'size': 'm',
  'align': 'center',
  'motion': false,
  'shadow': true,
};

Json screen(Json lyrics) => {
  'stageSharing': true,
  'displayIsTimer': true,
  'displayText': '12:34',
  'remaining': '12:34',
  'phase': 'active',
  'lyrics': lyrics,
};

Future<void> show(WidgetTester t, Json data, {Size size = wide}) async {
  setScreen(t, size);
  await t.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: Colors.black,
        body: StageSurface(data: data, stale: false),
      ),
    ),
  );
  await letPicturesDecode(t);
}

LyricItem item(String id, String title, SlidePicture p) =>
    LyricItem(id: id, kind: 'picture', title: title, picture: p);

/// Where the picture is drawn on the stage, as a rect of the stage.
Rect drawn(WidgetTester t) {
  final stage = t.getRect(find.byType(StageSurface));
  final r = t.getRect(find.byKey(const ValueKey('slide-picture-image')));
  return Rect.fromLTWH(
    (r.left - stage.left) / stage.width,
    (r.top - stage.top) / stage.height,
    r.width / stage.width,
    r.height / stage.height,
  );
}

void main() {
  setUpAll(loadAppFonts);
  tearDown(forgetTestPictures);

  group('where a picture goes on a screen', () {
    test('Fit shows the whole picture, centred, never stretched', () {
      // An upright 2:3 picture on a 16:9 screen: full height, in the middle.
      final p = slidePicturePlace(2 / 3, 16 / 9, fill: false);
      expect(p.height, 1);
      expect(p.width, closeTo((2 / 3) / (16 / 9), 1e-9));
      expect(p.left, closeTo((1 - p.width) / 2, 1e-9));
      expect(p.top, 0);
      // A wide picture on an upright phone: full width.
      final q = slidePicturePlace(3 / 2, 9 / 16, fill: false);
      expect(q.width, 1);
      expect(q.top, closeTo((1 - q.height) / 2, 1e-9));
      // The focus point means nothing with Fit.
      expect(
        slidePicturePlace(3 / 2, 16 / 9, fill: false, fx: 0, fy: 0),
        slidePicturePlace(3 / 2, 16 / 9, fill: false),
      );
    });

    test('Fill covers the screen and keeps the point in view', () {
      // A 3:2 picture on a 16:9 screen: full width, taller than the
      // screen; the top kept with the point at the top.
      final top = slidePicturePlace(3 / 2, 16 / 9, fill: true, fy: 0);
      expect(top.width, 1);
      expect(top.height, greaterThan(1));
      expect(top.top, 0);
      final bottom = slidePicturePlace(3 / 2, 16 / 9, fill: true, fy: 1);
      expect(bottom.top + bottom.height, closeTo(1, 1e-9));
      // On an upright phone the sides are cut; the point chooses which.
      final left = slidePicturePlace(3 / 2, 9 / 16, fill: true, fx: 0);
      expect(left.left, 0);
      expect(left.width, greaterThan(1));
      final right = slidePicturePlace(3 / 2, 9 / 16, fill: true, fx: 1);
      expect(right.left + right.width, closeTo(1, 1e-9));
      // The same sums as CSS's object-position: the middle is the middle.
      final mid = slidePicturePlace(3 / 2, 9 / 16, fill: true);
      expect(mid.left, closeTo((1 - mid.width) / 2, 1e-9));
    });

    test('a picture is decoded at about the size it is drawn', () {
      expect(slidePictureDecodeSize(150), 256);
      expect(slidePictureDecodeSize(300), 512);
      expect(slidePictureDecodeSize(960), 1024);
      expect(slidePictureDecodeSize(1920), 2048);
      expect(slidePictureDecodeSize(4000), 2048);
    });
  });

  testWidgets('Fit: an upright picture with its soft copy on the sides', (
    t,
  ) async {
    final p = (await t.runAsync(() => keepTestPictures(FakePort())))!;
    final pastor = item('pastor', 'Pastor Samuel', p.pastor);
    for (final (size, name) in [
      (wide, '16x9'),
      (projector, '4x3'),
      (upright, 'upright-phone'),
    ]) {
      await show(t, screen(field(pastor)), size: size);
      expect(t.takeException(), isNull);
      // The whole picture, its own shape, in the middle.
      final r = drawn(t);
      final place = slidePicturePlace(
        2 / 3,
        size.width / size.height,
        fill: false,
      );
      expect(r.width, closeTo(place.width, .01));
      expect(r.height, closeTo(place.height, .01));
      expect(r.left, closeTo(place.left, .01));
      // The sides are the soft copy, where there are sides.
      expect(find.byKey(const ValueKey('slide-picture-soft')), findsOneWidget);
      // No words over the picture, and not dimmed.
      expect(find.text('Pastor Samuel'), findsNothing);
      await expectLater(
        find.byType(StageSurface),
        matchesGoldenFile('../goldens/picture-fit-$name.png'),
      );
    }
  });

  testWidgets('Fill: a wide picture cut round the point that stays in view', (
    t,
  ) async {
    final p = (await t.runAsync(() => keepTestPictures(FakePort())))!;
    final church = item(
      'church',
      'Church front',
      p.church.copyWith(fit: 'fill', fx: .62, fy: .25),
    );
    for (final (size, name) in [
      (wide, '16x9'),
      (projector, '4x3'),
      (upright, 'upright-phone'),
    ]) {
      await show(t, screen(field(church)), size: size);
      expect(t.takeException(), isNull);
      final r = drawn(t);
      final place = slidePicturePlace(
        3 / 2,
        size.width / size.height,
        fill: true,
        fx: .62,
        fy: .25,
      );
      expect(r.left, closeTo(place.left, .01));
      expect(r.top, closeTo(place.top, .01));
      // It covers the screen: no sides, so no soft copy.
      expect(r.left, lessThanOrEqualTo(0.001));
      expect(r.right, greaterThanOrEqualTo(.999));
      expect(find.byKey(const ValueKey('slide-picture-soft')), findsNothing);
      await expectLater(
        find.byType(StageSurface),
        matchesGoldenFile('../goldens/picture-fill-$name.png'),
      );
    }
  });

  testWidgets('Fit with black sides draws no soft copy', (t) async {
    final p = (await t.runAsync(() => keepTestPictures(FakePort())))!;
    final poster = item(
      'poster',
      'Youth camp poster',
      p.poster.copyWith(sides: 'black'),
    );
    await show(t, screen(field(poster)));
    expect(find.byKey(const ValueKey('slide-picture-soft')), findsNothing);
    expect(find.byKey(const ValueKey('slide-picture-image')), findsOneWidget);
    await expectLater(
      find.byType(StageSurface),
      matchesGoldenFile('../goldens/picture-fit-black-16x9.png'),
    );
  });

  testWidgets('the soft copy is a small picture made once, never blurred '
      'on the screen', (t) async {
    final port = FakePort();
    final p = (await t.runAsync(() => keepTestPictures(port)))!;
    final soft = await port.loadPictureFile(slidePictureSoftFile(p.pastor.id));
    final kept = await port.loadPictureFile(slidePictureFile(p.pastor.id));
    expect(soft, isNotNull);
    expect(soft!.length, lessThan(kept!.length));
    await show(t, screen(field(item('pastor', 'Pastor', p.pastor))));
    // What draws it: two images, no filter or blur of any kind.
    expect(find.byType(ImageFiltered), findsNothing);
    expect(find.byType(BackdropFilter), findsNothing);
    final images = t.widgetList<Image>(find.byType(Image)).toList();
    expect(images, hasLength(2));
  });

  testWidgets('a screen without the file draws the name instead', (t) async {
    // An id no screen has: as a paired phone before the picture arrives,
    // or a file lost from the data folder.
    const missing = SlidePicture(
      id: 'p0123456789abcdef',
      width: 1200,
      height: 800,
    );
    await show(t, screen(field(item('gone', 'Church front', missing))));
    expect(find.byKey(const ValueKey('slide-picture-image')), findsNothing);
    expect(find.text('Church front'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('a paired phone draws the picture when its copy arrives', (
    t,
  ) async {
    final p = (await t.runAsync(() => keepTestPictures(FakePort())))!;
    final bytes = SlidePictureImages.memory[slidePictureFile(p.church.id)]!;
    final soft = SlidePictureImages.memory[slidePictureSoftFile(p.church.id)];
    // A phone holds none of the host's files.
    forgetTestPictures();
    await show(
      t,
      screen(field(item('church', 'Church front', p.church))),
      size: upright,
    );
    expect(find.text('Church front'), findsOneWidget);
    SlidePictureImages.receive(p.church.id, bytes, soft);
    await letPicturesDecode(t);
    expect(find.text('Church front'), findsNothing);
    expect(find.byKey(const ValueKey('slide-picture-image')), findsOneWidget);
  });

  testWidgets('a Picture with caption slide: the picture in its box', (
    t,
  ) async {
    final p = (await t.runAsync(() => keepTestPictures(FakePort())))!;
    final s = LyricItem(
      id: 'hall',
      kind: 'sermon',
      title: 'The Good Shepherd',
      deck: [
        DeckSlide(
          layout: 'picture',
          heading: 'Our new hall, opened in May',
          picture: p.church,
        ),
      ],
    ).slides.single;
    Json f() => {
      'v': 1,
      'key': 'hall:0:false',
      'kind': s.kind,
      ...s.toJson(),
      'bg': 'mountain_dusk',
      'dim': 40,
      'size': 'm',
      'align': 'center',
      'motion': false,
      'shadow': true,
    };
    for (final (size, name) in [
      (wide, '16x9'),
      (projector, '4x3'),
      (upright, 'upright-phone'),
    ]) {
      await show(t, screen(f()), size: size);
      expect(t.takeException(), isNull);
      expect(find.byKey(const ValueKey('deck-picture-box')), findsOneWidget);
      expect(find.text('Our new hall, opened in May'), findsOneWidget);
      await expectLater(
        find.byType(StageSurface),
        matchesGoldenFile('../goldens/deck-picture-chosen-$name.png'),
      );
    }
  });

  testWidgets('the Standby picture, and Welcome where it is not here', (
    t,
  ) async {
    final p = (await t.runAsync(() => keepTestPictures(FakePort())))!;
    Json standby(SlidePicture pic) => {
      'stageSharing': true,
      'displayIsTimer': true,
      'displayText': '12:34',
      'remaining': '12:34',
      'phase': 'active',
      'standby': {
        'v': 1,
        'kind': 'welcome',
        'church': 'Grace Chapel Kampala',
        'pic': pic.toJson(),
        'bg': 'mountain_dusk',
        'dim': 70,
        'size': 'm',
        'align': 'center',
        'motion': false,
      },
    };
    await show(t, standby(p.poster));
    expect(find.byKey(const ValueKey('slide-picture-image')), findsOneWidget);
    expect(find.text('Grace Chapel Kampala'), findsNothing);
    await expectLater(
      find.byType(StageSurface),
      matchesGoldenFile('../goldens/standby-picture-stage.png'),
    );
    // A screen that has not got it shows Welcome, never an empty screen.
    await show(
      t,
      standby(
        const SlidePicture(id: 'p0123456789abcdef', width: 10, height: 10),
      ),
    );
    expect(find.text('Grace Chapel Kampala'), findsOneWidget);
    expect(find.text('Welcome to'), findsOneWidget);
  });
}
