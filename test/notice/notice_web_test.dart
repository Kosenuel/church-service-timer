import 'dart:convert';
import 'dart:io';

import 'package:church_service_timer/app/controller.dart';
import 'package:church_service_timer/domain/domain.dart';
import 'package:church_service_timer/web_stage/web_page.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_port.dart';

/// The scrolling notice on web screens, through the host's own web server.
void main() {
  late HttpClient client;
  setUp(() => client = HttpClient());
  tearDown(() => client.close(force: true));

  test('the page gets the notice, with only known values', () async {
    final c = AppController(FakePort());
    await c.initialize(startTicker: false);
    await c.act(
      'load',
      value: Timeline('Sunday', const [
        Segment('Worship', 20),
      ], DisplaySettings()),
    );
    await c.act('start');
    await c.webStage.start('127.0.0.1');
    addTearDown(() async {
      await c.webStage.stop();
      c.dispose();
    });
    Future<Json> get(String path, [Json? body]) async {
      final uri = Uri.parse('http://127.0.0.1:${c.webStage.port}$path');
      final req = body == null
          ? await client.getUrl(uri)
          : await client.postUrl(uri);
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      }
      final res = await req.close();
      return jsonDecode(await res.transform(utf8.decoder).join()) as Json;
    }

    final join = await get('/api/join', {
      'code': c.webStage.teamCode,
      'role': 'stage',
    });
    final token = join['token'] as String;
    var state = await get('/api/state?token=$token');
    expect(state.containsKey('notice'), isFalse);
    c.notice
      ..setText('Lost child at the <b>desk</b>')
      ..show();
    state = await get('/api/state?token=$token');
    final notice = state['notice'] as Map;
    expect(notice['text'], 'Lost child at the <b>desk</b>');
    expect(notice['speed'], 'normal');
    expect(notice['id'], isNotNull);
    expect(notice.keys.toSet(), {'id', 'text', 'speed'});
    // Off for that group: nothing is sent to the page.
    c.notice.stop();
    await c.screens.setNotices('web', false);
    c.notice
      ..setText('Gate open')
      ..show();
    state = await get('/api/state?token=$token');
    expect(state.containsKey('notice'), isFalse);
    c.notice.tick('web', true);
    c.notice.show();
    state = await get('/api/state?token=$token');
    expect((state['notice'] as Map)['text'], 'Gate open');
    c.notice.stop();
    state = await get('/api/state?token=$token');
    expect(state.containsKey('notice'), isFalse);
  });

  test(
    'the page animates, respects reduced motion and runs above a cue band',
    () {
      final page = webStagePage;
      expect(page, contains('id="notice"'));
      expect(page, contains('@keyframes nscroll'));
      expect(page, contains("matchMedia('(prefers-reduced-motion: reduce)')"));
      expect(page, contains('function noticeChunks'));
      // Over a cue band along the bottom the notice sits a band higher.
      expect(
        page,
        contains("band.style.bottom = cue && cue !== 'top' ? '20vh' : '0'"),
      );
      // With the live note across the top of a screen facing the stage, the
      // pictures leave room for both: the note at the top (--ln), the
      // notice at the bottom (--nb).
      for (final layer in const ['#lyr', '#cm']) {
        final rule = RegExp('^$layer \\{[^}]*\\}', multiLine: true)
            .firstMatch(page)!
            .group(0)!;
        expect(rule, contains('top:var(--ln, 0px)'), reason: layer);
        expect(rule, contains('bottom:var(--nb, 0px)'), reason: layer);
      }
      expect(page, contains('h = innerH() - liveNoteH'));
    },
  );
}
