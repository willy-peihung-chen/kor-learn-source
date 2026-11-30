import 'package:flutter_test/flutter_test.dart';
import 'package:hangul_app/data/catalog.dart';

void main() {
  group('同形字（寫法一樣、意思不同）', () {
    test('분「分鐘」與 분「位」互相列為同形字', () {
      final minute = Catalog.wordById('word:분#分')!;
      final person = Catalog.wordById('word:분#位')!;
      expect(Catalog.homographsOf(minute).map((w) => w.id), <String>['word:분#位']);
      expect(Catalog.homographsOf(person).map((w) => w.id), <String>['word:분#分']);
    });

    test('感嘆詞、副詞的同形字（2026-11-30 補）：各組都找得到', () {
      const groups = <String, List<String>>{
        '아이': <String>['word:아이#童', 'word:아이#嘆'],
        '뭐': <String>['word:뭐#什', 'word:뭐#嘆'],
        '어디': <String>['word:어디#哪', 'word:어디#嘆'],
        '보다': <String>['word:보다#看', 'word:보다#更'],
        '도로': <String>['word:도로#路', 'word:도로#回'],
        '저': <String>['word:저#我', 'word:저#遠', 'word:저#嘆'],
      };
      for (final entry in groups.entries) {
        final ids = Catalog.words
            .where((w) => w.hangul == entry.key)
            .map((w) => w.id)
            .toList();
        expect(ids, unorderedEquals(entry.value), reason: entry.key);
      }
    });

    test('所有單字：結果不含自己、寫法都相同，而且雙向成立', () {
      for (final word in Catalog.words) {
        final others = Catalog.homographsOf(word);
        for (final other in others) {
          expect(other.id, isNot(word.id));
          expect(other.hangul, word.hangul);
          expect(Catalog.homographsOf(other).map((w) => w.id), contains(word.id),
              reason: '${word.id} → ${other.id}');
        }
      }
    });

    test('寫法出現兩次以上的字一定有同形字，只出現一次的沒有', () {
      final counts = <String, int>{};
      for (final word in Catalog.words) {
        counts[word.hangul] = (counts[word.hangul] ?? 0) + 1;
      }
      for (final word in Catalog.words) {
        expect(Catalog.homographsOf(word).length, counts[word.hangul]! - 1,
            reason: word.id);
      }
    });

    test('同形字各自有 sense，意思寫法也不同（提示才分得出來）', () {
      for (final word in Catalog.words) {
        for (final other in Catalog.homographsOf(word)) {
          expect(word.sense, isNotNull, reason: word.id);
          expect(other.meaning, isNot(word.meaning),
              reason: '${word.id} 與 ${other.id}');
        }
      }
    });
  });
}
