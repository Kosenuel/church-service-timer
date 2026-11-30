import 'package:church_service_timer/domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';

/// The references read, as the search box writes them back.
List<String> read(String text) => [
  for (final l in parseReferenceList(text))
    l.reference == null ? '!${l.text}' : referenceText(l.reference!),
];

void main() {
  group('a pasted list of references', () {
    test('semicolons, commas and new lines separate them, in order', () {
      expect(read('John 3:16; Rom 8:28-30, Ps 23'), [
        'John 3:16',
        'Romans 8:28-30',
        'Psalms 23',
      ]);
      expect(read('John 3:16\nRomans 8:28-30\r\nPsalm 23\n\n'), [
        'John 3:16',
        'Romans 8:28-30',
        'Psalms 23',
      ]);
    });

    test('abbreviations, full stops and spelling as the search reads them', () {
      expect(read('1 Cor. 13:4-7; 2Tim 3:16; Jn 3 16; Phil 4.13; Jhon 1:1'), [
        '1 Corinthians 13:4-7',
        '2 Timothy 3:16',
        'John 3:16',
        'Philippians 4:13',
        'John 1:1',
      ]);
    });

    test(
      'v. and vv. give verses; a comma between numbers is chapter and verse',
      () {
        expect(read('John 3 v. 16; Rom 8 vv. 28-30; Ps 23,4'), [
          'John 3:16',
          'Romans 8:28-30',
          'Psalms 23:4',
        ]);
      },
    );

    test('a piece of only numbers carries on from the one before', () {
      expect(read('John 3:16, 18'), ['John 3:16', 'John 3:18']);
      expect(read('John 3:16; v. 18-20'), ['John 3:16', 'John 3:18-20']);
      expect(read('Rom 8:28; 4:1-3'), ['Romans 8:28', 'Romans 4:1-3']);
      expect(read('Psalm 23, 24'), ['Psalms 23', 'Psalms 24']);
      expect(read('Romans 8:28-30, 31-39'), [
        'Romans 8:28-30',
        'Romans 8:31-39',
      ]);
    });

    test(
      'a translation, a bullet, a number and "ff" are not the reference',
      () {
        expect(
          read('- John 3:16 (KJV)\n• Rom 8:28 NIV\n1. Ps 23\n2) 1 John 4:8'),
          ['John 3:16', 'Romans 8:28', 'Psalms 23', '1 John 4:8'],
        );
        expect(read('John 3:16ff'), ['John 3:16']);
        expect(read('John 3:16, KJV; Rom 8:28'), ['John 3:16', 'Romans 8:28']);
      },
    );

    test(
      'what is not a reference says what to fix, and the rest still reads',
      () {
        final lines = parseReferenceList(
          'John 3:16; the sermon is on love; 12; Mark 99',
        );
        expect(lines, hasLength(4));
        expect(lines[0].understood, isTrue);
        expect(lines[1].understood, isFalse);
        expect(lines[1].text, 'the sermon is on love');
        expect(lines[1].problem, isNotEmpty);
        // A lone number with nothing before it to carry on from.
        expect(lines[2].problem, isNotEmpty);
        // Whether the chapter exists is for the Bible to say, not the parser.
        expect(lines[3].understood, isTrue);
      },
    );

    test('a book that could be several is a line not understood', () {
      final line = parseReferenceList('Jo 3:16').single;
      expect(line.problem, startsWith('Which book?'));
    });

    test('empty text and stray separators give nothing', () {
      expect(parseReferenceList(''), isEmpty);
      expect(parseReferenceList(' ; ,\n ; '), isEmpty);
    });

    test('only the first sixty are taken', () {
      final lines = parseReferenceList(
        [for (var i = 1; i <= 100; i++) 'Psalm $i'].join('\n'),
      );
      expect(lines, hasLength(referenceListLimit));
    });
  });
}
