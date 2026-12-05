import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hangul_app/audio/speech_service.dart';
import 'package:hangul_app/app.dart';
import 'package:hangul_app/data/catalog.dart';
import 'package:hangul_app/logic/srs.dart';
import 'package:hangul_app/state/app_state.dart';
import 'package:hangul_app/storage/progress_data.dart';
import 'package:hangul_app/storage/progress_repository.dart';
import 'package:hangul_app/ui/sentence_review_page.dart';

void main() {
  final now = DateTime(2026, 10, 29, 12);

  /// 已學過指定文法點（看過文法卡）的紀錄。
  ProgressData learned(List<String> pointIds) => ProgressData(
        learnedItems: <String>{
          for (final id in pointIds) Catalog.grammarPointById(id)!.cardId,
        },
      );

  List<String> exampleIdsOf(String pointId) {
    final point = Catalog.grammarPointById(pointId)!;
    return <String>[
      for (var i = 0; i < point.examples.length; i++) point.exampleId(i),
    ];
  }

  group('句子練習：紀錄', () {
    test('往返後還在；沒有句子紀錄時不寫這一項；舊紀錄讀成空的', () {
      final id = exampleIdsOf('ieyo').first;
      final data = ProgressData(
        sentenceReviews: <String, ReviewState>{
          id: Srs.review(itemId: id, rating: ReviewRating.normal, now: now),
        },
      );
      final back = ProgressData.fromJson(data.toJson());
      expect(back.sentenceReviews[id]!.intervalDays, 1);
      expect(back.reviews, isEmpty);
      expect(back.reverseReviews, isEmpty);
      expect(back.unknownFields, isEmpty);
      expect(ProgressData().toJson().containsKey('sentenceReviews'), isFalse);
      expect(
        ProgressData.fromJson(
          <String, dynamic>{'version': 1, 'reviews': <dynamic>[]},
        ).sentenceReviews,
        isEmpty,
      );
    });

    test('重新啟動後句子練習的紀錄仍存在', () async {
      final repo = MemoryProgressRepository();
      final state = AppState(
        repository: repo,
        data: learned(<String>['ieyo']),
        clock: () => now,
      );
      final id = state.buildSentenceQueue().first;
      state.rateSentence(id, ReviewRating.familiar);
      await state.flush();

      final restarted = await AppState.load(repo, clock: () => now);
      expect(restarted.isNewSentence(id), isFalse);
      expect(restarted.passedSentenceCount, 1);
      expect(restarted.buildSentenceQueue(), isNot(contains(id)));
    });
  });

  group('句子練習：排程', () {
    test('沒有學過文法時沒有句子；學過後只出那個文法點的例句，依教材順序', () {
      final empty = AppState(
        repository: MemoryProgressRepository(),
        clock: () => now,
      );
      expect(empty.sentenceCardIds, isEmpty);
      expect(empty.buildSentenceQueue(), isEmpty);

      final state = AppState(
        repository: MemoryProgressRepository(),
        data: learned(<String>['ieyo']),
        clock: () => now,
      );
      expect(state.sentenceCardIds, exampleIdsOf('ieyo'));
      expect(state.buildSentenceQueue(), exampleIdsOf('ieyo'));
      for (final id in state.sentenceCardIds) {
        expect(Catalog.grammarExample(id), isNotNull);
      }
    });

    test('每天最多 newSentencesPerDay 句新句子；評過的當天不再出現', () {
      final state = AppState(
        repository: MemoryProgressRepository(),
        data: learned(<String>['ieyo', 'anieyo', 'itda_eopda']),
        clock: () => now,
      );
      expect(state.sentenceCardIds.length,
          greaterThan(AppState.newSentencesPerDay));
      final queue = state.buildSentenceQueue();
      expect(queue.length, AppState.newSentencesPerDay);

      for (final id in queue) {
        state.rateSentence(id, ReviewRating.familiar);
      }
      expect(state.newSentencesLearnedToday, AppState.newSentencesPerDay);
      expect(state.newSentencesLeftToday, 0);
      expect(state.buildSentenceQueue(), isEmpty);
      expect(state.unseenSentenceCount,
          state.sentenceCardIds.length - AppState.newSentencesPerDay);
    });

    test('答「不熟悉」：10 分鐘內在等待清單，之後到期再出現', () {
      var clock = now;
      final state = AppState(
        repository: MemoryProgressRepository(),
        data: learned(<String>['ieyo']),
        clock: () => clock,
      );
      final id = state.buildSentenceQueue().first;
      state.rateSentence(id, ReviewRating.unfamiliar);

      expect(state.relearningSentenceIds, <String>[id]);
      expect(state.sentenceDueCount, 0);
      expect(state.isNewSentence(id), isFalse);
      expect(state.passedSentenceCount, 0);

      clock = now.add(Srs.relearnDelay);
      expect(state.relearningSentenceIds, isEmpty);
      expect(state.sentenceDueCount, 1);
      expect(state.buildSentenceQueue().first, id);
    });

    test('句子練習不影響單字卡的額度與紀錄，活動紀錄分開記', () {
      final state = AppState(
        repository: MemoryProgressRepository(),
        data: learned(<String>['ieyo']),
        clock: () => now,
      );
      final wordsBefore = state.newWordsLeftToday;
      for (final id in state.buildSentenceQueue()) {
        state.rateSentence(id, ReviewRating.normal);
      }
      expect(state.newWordsLeftToday, wordsBefore);
      expect(state.dueCount, 0);
      expect(state.didToday('sentence_review'), isTrue);
      expect(state.didToday('review'), isFalse);
      final entry = state.recentActivity().first;
      expect(entry.type, 'sentence_review');
      expect(entry.count, exampleIdsOf('ieyo').length);
    });
  });

  group('句子練習：畫面', () {
    Future<AppState> pump(WidgetTester tester, ProgressData data) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final state = AppState(
        repository: MemoryProgressRepository(),
        data: data,
        clock: () => now,
      );
      await tester.pumpWidget(
        HangulApp(state: state, speech: const NoopSpeechService()),
      );
      await tester.pumpAndSettle();
      return state;
    }

    Future<void> openFromHome(WidgetTester tester) async {
      final button = find.text('去練習');
      await tester.scrollUntilVisible(
        button,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    testWidgets('從首頁打開：先看中文，顯示韓文後評分，進入下一句', (tester) async {
      final state = await pump(tester, learned(<String>['ieyo']));
      final firstId = state.buildSentenceQueue().first;
      final first = Catalog.grammarExample(firstId)!.example;

      await openFromHome(tester);
      expect(find.byType(SentenceReviewPage), findsOneWidget);
      expect(find.text(first.zh), findsOneWidget);
      expect(find.text(first.plain), findsNothing);

      await tester.tap(find.text('顯示韓文'));
      await tester.pumpAndSettle();
      expect(find.text(first.plain), findsOneWidget);

      final familiar = find.widgetWithText(FilledButton, '熟悉');
      await tester.ensureVisible(familiar);
      await tester.tap(familiar);
      await tester.pumpAndSettle();

      expect(state.isNewSentence(firstId), isFalse);
      expect(find.textContaining('第 2 /'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('還沒學過文法時，說明要先上文法課', (tester) async {
      await pump(tester, ProgressData());
      await openFromHome(tester);
      expect(find.text('還沒有可以練的句子。'), findsOneWidget);
      expect(find.textContaining('先到「課程」學一課文法'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
