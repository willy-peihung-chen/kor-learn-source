import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hangul_app/app.dart';
import 'package:hangul_app/audio/speech_service.dart';
import 'package:hangul_app/data/catalog.dart';
import 'package:hangul_app/data/lessons.dart';
import 'package:hangul_app/data/word_levels.dart';
import 'package:hangul_app/state/app_state.dart';
import 'package:hangul_app/logic/meaning_tokens.dart';
import 'package:hangul_app/logic/srs.dart';
import 'package:hangul_app/storage/progress_data.dart';
import 'package:hangul_app/storage/progress_repository.dart';
import 'package:hangul_app/ui/about_page.dart';
import 'package:hangul_app/ui/app_shell.dart';
import 'package:hangul_app/ui/review_page.dart';
import 'package:hangul_app/ui/lesson_page.dart';
import 'package:hangul_app/ui/progress_page.dart';

const List<Size> _sizes = <Size>[
  Size(360, 740), // 手機
  Size(820, 1180), // 平板直向
  Size(1280, 800), // 電腦
];

/// 記下被要求朗讀的文字，不會真的發聲。
class FakeSpeechService implements SpeechService {
  FakeSpeechService({this.available = true});

  final bool available;
  final List<String> spoken = <String>[];

  @override
  Future<bool> speak(String text) async {
    spoken.add(text);
    return available;
  }

  @override
  Future<void> stop() async {}
}

Future<AppState> _pumpApp(
  WidgetTester tester,
  Size size, {
  SpeechService? speech,
  ProgressData? data,
  DateTime Function()? clock,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final state = AppState(
    repository: MemoryProgressRepository(),
    data: data,
    clock: clock ?? (() => DateTime(2026, 10, 29, 12)),
  );
  await tester.pumpWidget(
    HangulApp(
      state: state,
      speech: speech ?? const NoopSpeechService(),
    ),
  );
  await tester.pumpAndSettle();
  return state;
}

Future<void> _openTab(WidgetTester tester, Size size, String label) async {
  final navigation = size.width >= 860
      ? find.byType(NavigationRail)
      : find.byType(NavigationBar);
  await tester.tap(
    find.descendant(of: navigation, matching: find.text(label)),
  );
  await tester.pumpAndSettle();
}

/// 複習畫面：翻開目前這張，評 [rating]（按鈕可能在畫面外，先捲到看得見）。
Future<void> _revealAndRate(WidgetTester tester, String rating) async {
  final reveal = find.text('顯示意思');
  await tester.ensureVisible(reveal);
  await tester.tap(reveal);
  await tester.pumpAndSettle();
  // 用按鈕找，不用純文字：單字意思剛好是「普通」之類時才不會找到兩個。
  final button = find.widgetWithText(FilledButton, rating);
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

/// 進入「單字」頁籤，按下「開始複習」，進到單字複習畫面。
Future<void> _openReview(WidgetTester tester, Size size) async {
  await _openTab(tester, size, '單字');
  await tester.tap(find.text('開始複習'));
  await tester.pumpAndSettle();
}

void main() {
  for (final size in _sizes) {
    final name = '${size.width.toInt()}x${size.height.toInt()}';

    testWidgets('首頁在 $name 可正常顯示，沒有版面例外', (tester) async {
      await _pumpApp(tester, size);
      expect(find.text('今日學習'), findsOneWidget);
      expect(find.text('開始學習'), findsOneWidget);
      expect(find.text('今日課程'), findsOneWidget);
      expect(find.text('舊知識複習'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('三個主要頁面在 $name 都能開啟，沒有版面例外', (tester) async {
      await _pumpApp(tester, size);

      await _openTab(tester, size, '課程');
      expect(find.text(Lessons.all.first.title), findsOneWidget);
      expect(tester.takeException(), isNull);

      await _openTab(tester, size, '單字');
      expect(find.text(Catalog.topics.first.title), findsOneWidget);
      expect(find.text('開始複習'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await _openTab(tester, size, '首頁');
      expect(find.text('今日學習'), findsOneWidget);
    });

    testWidgets('學習進度頁在 $name 從頭捲到尾，沒有版面例外', (tester) async {
      await _pumpApp(tester, size);
      openProgress(tester.element(find.byType(AppShell)));
      await tester.pumpAndSettle();
      expect(find.text('今天的新單字'), findsOneWidget);
      final scrollable = find
          .descendant(
            of: find.byType(ProgressPage),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('最近學習紀錄'),
        300,
        scrollable: scrollable,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('完成第一課：學習紀錄寫入狀態，首頁數字隨之更新', (tester) async {
    const size = Size(360, 740);
    final state = await _pumpApp(tester, size);
    final lesson = Lessons.all.first;

    await _openTab(tester, size, '課程');
    await tester.tap(find.text(lesson.title));
    await tester.pumpAndSettle();

    for (var i = 0; i < lesson.cards.length - 1; i++) {
      await tester.tap(find.text('下一個'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('完成本課'));
    await tester.pumpAndSettle();

    expect(find.text('已完成本課'), findsOneWidget);
    expect(find.text('做課後小測驗'), findsOneWidget);
    expect(state.isLessonCompleted(lesson.id), isTrue);
    expect(state.learnedCardCount(lesson), lesson.cards.length);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('回到課程列表'));
    await tester.pumpAndSettle();
    expect(find.text('已完成'), findsOneWidget);
  });

  testWidgets('單字複習：顯示意思後可以評估，並進入下一張', (tester) async {
    const size = Size(360, 740);
    final state = await _pumpApp(tester, size);

    final first = Catalog.wordById(state.buildReviewQueue().first)!;
    await _openReview(tester, size);
    expect(find.text(first.hangul), findsOneWidget);

    await tester.tap(find.text('顯示意思'));
    await tester.pumpAndSettle();
    expect(find.text(first.meaning), findsOneWidget);
    expect(find.text(first.example), findsOneWidget);

    await tester.tap(find.text('熟悉'));
    await tester.pumpAndSettle();

    expect(state.isNewWord(first.id), isFalse);
    expect(find.textContaining('第 2 /'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('單字複習：評「不熟悉」的卡排到這一輪最後再出現一次', (tester) async {
    const size = Size(360, 740);
    final state = await _pumpApp(tester, size);
    final queue = state.buildReviewQueue();
    final first = Catalog.wordById(queue.first)!;

    await _openReview(tester, size);
    await tester.tap(find.text('顯示意思'));
    await tester.pumpAndSettle();
    // 自評標準說明顯示在按鈕下面。
    expect(find.textContaining('想不起來或想錯'), findsOneWidget);
    await tester.tap(find.text('不熟悉'));
    await tester.pumpAndSettle();
    // 張數多一張：第 2 / (原本張數 + 1) 張。
    expect(find.textContaining('第 2 / ${queue.length + 1} 張'), findsOneWidget);

    // 其餘的卡都評「普通」，最後一張應該是剛才答錯的字，標示「再練一次」。
    for (var i = 1; i < queue.length; i++) {
      await tester.tap(find.text('顯示意思'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('普通'));
      await tester.pumpAndSettle();
    }
    expect(find.text(first.hangul), findsOneWidget);
    expect(find.textContaining('再練一次'), findsOneWidget);
    await tester.tap(find.text('顯示意思'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('熟悉'));
    await tester.pumpAndSettle();

    expect(find.textContaining('本輪完成，共複習 ${queue.length} 個單字'),
        findsOneWidget);
    expect(find.textContaining('共評 ${queue.length + 1} 次'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('朗讀：單字與例句的按鈕會把正確的韓文交給語音服務', (tester) async {
    const size = Size(360, 740);
    final speech = FakeSpeechService();
    final state = await _pumpApp(tester, size, speech: speech);

    final first = Catalog.wordById(state.buildReviewQueue().first)!;
    await _openReview(tester, size);

    // 還沒翻開：只有單字的朗讀按鈕。
    expect(find.byTooltip('朗讀單字'), findsOneWidget);
    expect(find.byTooltip('朗讀例句'), findsNothing);
    await tester.tap(find.byTooltip('朗讀單字'));
    await tester.pumpAndSettle();
    expect(speech.spoken, <String>[first.hangul]);

    // 翻開後：例句也有朗讀按鈕。
    await tester.tap(find.text('顯示意思'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('朗讀例句'));
    await tester.pumpAndSettle();
    expect(speech.spoken, <String>[first.hangul, first.example]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('朗讀：裝置無法朗讀時顯示提示，而不是默默沒聲音', (tester) async {
    const size = Size(360, 740);
    final speech = FakeSpeechService(available: false);
    await _pumpApp(tester, size, speech: speech);

    await _openReview(tester, size);
    await tester.tap(find.byTooltip('朗讀單字'));
    await tester.pumpAndSettle();

    expect(find.textContaining('找不到韓文語音'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('朗讀：一輪複習的每個單字與例句都能交給語音服務', (tester) async {
    const size = Size(360, 740);
    final speech = FakeSpeechService();
    final state = await _pumpApp(tester, size, speech: speech);
    final queue = state.buildReviewQueue();
    await _openReview(tester, size);

    // 一張一張評分，把整輪單字走完，每張都按單字與例句的朗讀按鈕。
    final expected = <String>[];
    expect(queue.length, AppState.newWordsPerDay);
    for (var i = 0; i < queue.length; i++) {
      final word = Catalog.wordById(queue[i])!;
      await tester.tap(find.byTooltip('朗讀單字'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('顯示意思'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('朗讀例句'));
      await tester.pumpAndSettle();
      expected..add(word.hangul)..add(word.example);
      await tester.tap(find.text('普通'));
      await tester.pumpAndSettle();
    }
    expect(speech.spoken, expected);
    expect(tester.takeException(), isNull);
  });

  testWidgets('單字複習：最後一張答錯可以現在繼續練；新字額度用完後可以「今天再多學」', (tester) async {
    const size = Size(360, 740);
    final state = await _pumpApp(tester, size);
    final queue = state.buildReviewQueue();
    expect(queue.length, AppState.newWordsPerDay);
    await _openReview(tester, size);

    for (var i = 0; i < queue.length; i++) {
      await tester.tap(find.text('顯示意思'));
      await tester.pumpAndSettle();
      final last = i == queue.length - 1;
      await tester.tap(find.text(last ? '不熟悉' : '普通'));
      await tester.pumpAndSettle();
    }
    // 最後一張答錯：不馬上重出，結束畫面說明在等的卡，並可以選擇馬上繼續練
    // （有等待中的卡時，不再另外重複顯示「是這一輪的最後一張」那段）。
    expect(find.textContaining('本輪完成，共複習 ${queue.length} 個單字'),
        findsOneWidget);
    expect(find.textContaining('還有 1 張剛答錯的卡在等'), findsOneWidget);
    expect(find.textContaining('是這一輪的最後一張'), findsNothing);
    expect(find.textContaining('今天的 ${AppState.newWordsPerDay} 個新單字額度已經用完'),
        findsOneWidget);
    expect(state.newWordsLeftToday, 0);

    // 不想等 10 分鐘：按「現在繼續練」，用那一張卡開一輪新的。
    await tester.ensureVisible(find.text('現在繼續練'));
    await tester.tap(find.text('現在繼續練'));
    await tester.pumpAndSettle();
    expect(find.textContaining('第 1 / 1 張'), findsOneWidget);
    await tester.tap(find.text('顯示意思'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('普通'));
    await tester.pumpAndSettle();
    expect(find.textContaining('本輪完成，共複習 1 個單字'), findsOneWidget);
    expect(find.text('現在繼續練'), findsNothing);

    await tester.tap(find.text('今天再多學 ${AppState.extraNewWordsStep} 個'));
    await tester.pumpAndSettle();
    expect(state.newWordsQuotaToday,
        AppState.newWordsPerDay + AppState.extraNewWordsStep);
    expect(find.textContaining('第 1 / ${AppState.extraNewWordsStep} 張'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('已學 N 個：只評過「不熟悉」的字不算，評過普通或熟悉的才算', (tester) async {
    const size = Size(360, 740);
    final now = DateTime(2026, 10, 29, 12);
    final failed = Catalog.words[0].id;
    final passed = Catalog.words[1].id;
    final data = ProgressData(reviews: <String, ReviewState>{
      failed: Srs.review(
          itemId: failed, rating: ReviewRating.unfamiliar, now: now),
      passed:
          Srs.review(itemId: passed, rating: ReviewRating.normal, now: now),
    });
    final state = await _pumpApp(tester, size, data: data);
    expect(state.learnedWordIds, <String>[passed]);
    await _openTab(tester, size, '單字');
    expect(find.textContaining('已學 1 / ${Catalog.words.length} 個'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('結束畫面停超過 10 分鐘才按「現在繼續練」：卡已到期，改組新的一輪照樣練到', (tester) async {
    const size = Size(360, 740);
    var clock = DateTime(2026, 10, 29, 12);
    final state = await _pumpApp(tester, size, clock: () => clock);
    final queue = state.buildReviewQueue();
    expect(queue.length, AppState.newWordsPerDay);
    await _openReview(tester, size);

    for (var i = 0; i < queue.length; i++) {
      await _revealAndRate(tester, i == queue.length - 1 ? '不熟悉' : '普通');
    }
    expect(find.textContaining('還有 1 張剛答錯的卡在等'), findsOneWidget);
    expect(find.text('現在繼續練'), findsOneWidget);
    expect(find.text('再來一輪'), findsNothing);

    // 停在結束畫面 11 分鐘（畫面不會自己更新，按鈕還在），那張卡已經到期。
    clock = clock.add(const Duration(minutes: 11));
    expect(state.relearningCardIds(), isEmpty);
    expect(state.buildReviewQueue(), <String>[queue.last]);

    await tester.ensureVisible(find.text('現在繼續練'));
    await tester.tap(find.text('現在繼續練'));
    await tester.pumpAndSettle();
    // 照到期卡組一輪：只有那一張，標成一般複習。
    expect(find.textContaining('第 1 / 1 張・複習'), findsOneWidget);
    expect(find.text(Catalog.wordById(queue.last)!.hangul), findsOneWidget);

    await _revealAndRate(tester, '普通');
    expect(find.textContaining('本輪完成，共複習 1 個單字'), findsOneWidget);
    expect(find.text('現在繼續練'), findsNothing);
    expect(find.text('再來一輪'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('結束畫面同時有「再來一輪」與「現在繼續練」：兩個都能用', (tester) async {
    const size = Size(360, 740);
    final now = DateTime(2026, 10, 29, 12);
    final ids = Catalog.words.map((w) => w.id).toList();
    final dueTotal = AppState.dueCardsPerRound + 1;
    final data = ProgressData(reviews: <String, ReviewState>{
      // 比一輪上限多一張的到期卡。
      for (final id in ids.take(dueTotal))
        id: ReviewState(
          itemId: id,
          repetitions: 1,
          intervalDays: 1,
          ease: 2.3,
          lapses: 0,
          dueAt: now.subtract(const Duration(days: 1)),
          lastReviewedAt: now.subtract(const Duration(days: 2)),
          firstReviewedAt: now.subtract(const Duration(days: 2)),
        ),
      // 今天已經學了 10 個新字（額度用完），還沒到期，也還不能開啟中文→韓文卡。
      for (final id in ids.skip(dueTotal).take(AppState.newWordsPerDay))
        id: ReviewState(
          itemId: id,
          repetitions: 1,
          intervalDays: 1,
          ease: 2.3,
          lapses: 0,
          dueAt: now.add(const Duration(days: 1)),
          lastReviewedAt: now.subtract(const Duration(hours: 1)),
          firstReviewedAt: now.subtract(const Duration(hours: 1)),
        ),
    });
    final state = await _pumpApp(tester, size, data: data);
    expect(state.newWordsLeftToday, 0);
    expect(state.dueCount, dueTotal);
    final queue = state.buildReviewQueue();
    expect(queue.length, AppState.dueCardsPerRound);
    await _openReview(tester, size);

    for (var i = 0; i < queue.length; i++) {
      await _revealAndRate(tester, i == queue.length - 1 ? '不熟悉' : '普通');
    }
    final leftover = state.buildReviewQueue();
    expect(leftover.length, 1);
    expect(leftover, isNot(contains(queue.last)));
    expect(find.textContaining('還有 1 張到期，按「再來一輪」繼續'), findsOneWidget);
    expect(find.textContaining('還有 1 張剛答錯的卡在等'), findsOneWidget);
    expect(find.text('再來一輪'), findsOneWidget);
    expect(find.text('現在繼續練'), findsOneWidget);

    // 先按「再來一輪」：只出剩下的那張到期卡，剛答錯的卡還在等，不會混進來。
    await tester.ensureVisible(find.text('再來一輪'));
    await tester.tap(find.text('再來一輪'));
    await tester.pumpAndSettle();
    expect(find.textContaining('第 1 / 1 張・複習'), findsOneWidget);
    expect(find.text(Catalog.wordById(leftover.single)!.hangul), findsOneWidget);
    await _revealAndRate(tester, '普通');

    // 到期卡做完：只剩「現在繼續練」。
    expect(find.text('再來一輪'), findsNothing);
    expect(find.text('現在繼續練'), findsOneWidget);
    await tester.ensureVisible(find.text('現在繼續練'));
    await tester.tap(find.text('現在繼續練'));
    await tester.pumpAndSettle();
    expect(find.textContaining('第 1 / 1 張'), findsOneWidget);
    expect(find.text(Catalog.wordById(queue.last)!.hangul), findsOneWidget);
    await _revealAndRate(tester, '普通');
    expect(find.text('現在繼續練'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('難記的字：複習時標示，翻開後用法說明在例句前面；進度頁列出來', (tester) async {
    const size = Size(360, 740);
    final word = Catalog.words.firstWhere((w) => w.note != null);
    final now = DateTime(2026, 10, 29, 12);
    final state = await _pumpApp(
      tester,
      size,
      data: ProgressData(reviews: <String, ReviewState>{
        word.id: ReviewState(
          itemId: word.id,
          repetitions: 0,
          intervalDays: 0,
          ease: 1.5,
          lapses: AppState.hardWordLapses,
          dueAt: now.subtract(const Duration(hours: 1)),
          lastReviewedAt: now.subtract(const Duration(days: 1)),
        ),
      }),
    );
    expect(state.isHardWord(word.id), isTrue);

    await _openReview(tester, size);
    expect(find.text(word.hangul), findsOneWidget);
    expect(find.textContaining('難記的字'), findsOneWidget);
    await tester.tap(find.text('顯示意思'));
    await tester.pumpAndSettle();
    final noteLabel = find.textContaining('先看這裡');
    expect(noteLabel, findsOneWidget);
    expect(
      tester.getTopLeft(noteLabel).dy,
      lessThan(tester.getTopLeft(find.textContaining('例句（')).dy),
    );

    openProgress(tester.element(find.byType(ReviewSessionPage)));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('不熟悉 ${AppState.hardWordLapses} 次'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(ProgressPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('不熟悉 ${AppState.hardWordLapses} 次'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('同形字：翻開前給韓文例句當線索，翻開後提示另一個意思', (tester) async {
    const size = Size(360, 740);
    final word = Catalog.wordById('word:분#分')!;
    final now = DateTime(2026, 10, 29, 12);
    await _pumpApp(
      tester,
      size,
      data: ProgressData(reviews: <String, ReviewState>{
        word.id: ReviewState(
          itemId: word.id,
          repetitions: 1,
          intervalDays: 1,
          ease: 2.5,
          lapses: 0,
          dueAt: now.subtract(const Duration(hours: 1)),
          lastReviewedAt: now.subtract(const Duration(days: 1)),
        ),
      }),
    );

    await _openReview(tester, size);
    expect(find.text(word.hangul), findsOneWidget);
    expect(find.text('這個寫法在本 App 收了 2 個意思，請照例句想是哪一個'), findsOneWidget);
    expect(find.text(word.example), findsOneWidget);
    expect(find.text(word.meaning), findsNothing);

    await tester.tap(find.text('顯示意思'));
    await tester.pumpAndSettle();
    expect(find.text('這個寫法在本 App 收了 2 個意思，請照例句想是哪一個'), findsNothing);
    expect(find.textContaining('同形字（寫法一樣、意思不同）', findRichText: true),
        findsOneWidget);
    expect(find.textContaining('位（敬稱）', findRichText: true), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('首頁的「學習進度」連結可以打開進度頁', (tester) async {
    const size = Size(360, 740);
    await _pumpApp(tester, size);
    await tester.scrollUntilVisible(
      find.textContaining('學習進度（'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.textContaining('學習進度（'));
    await tester.pumpAndSettle();
    expect(find.text('今天的新單字'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('難記的字'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(ProgressPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('難記的字'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('單字分頁：所有單字依主題放在一起，點主題看到單字', (tester) async {
    const size = Size(360, 740);
    await _pumpApp(tester, size);
    await _openTab(tester, size, '單字');

    final topic = Catalog.topics.first;
    await tester.tap(find.text(topic.title));
    await tester.pumpAndSettle();
    // 頁面上最先看到的是第一段的第一個單字（依等級分段）。
    final shown = levelGroupsOf(topic).first.words.first;
    expect(find.text(shown.hangul), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('單字列：點單字列會朗讀', (tester) async {
    const size = Size(360, 740);
    final speech = FakeSpeechService();
    await _pumpApp(tester, size, speech: speech);
    await _openTab(tester, size, '單字');

    final topic = Catalog.topics.first;
    await tester.tap(find.text(topic.title));
    await tester.pumpAndSettle();

    final first = levelGroupsOf(topic).first.words.first;
    await tester.tap(find.text(first.hangul).first);
    await tester.pumpAndSettle();
    expect(speech.spoken, <String>[first.hangul]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('複習這個主題：只出該主題的單字', (tester) async {
    const size = Size(360, 740);
    await _pumpApp(tester, size);
    await _openTab(tester, size, '單字');

    // 單字頁的第二個主題（禮貌與敬語），在小螢幕上不用捲動就看得到。
    final topic = Catalog.topicById('polite')!;
    await tester.tap(find.text(topic.title));
    await tester.pumpAndSettle();
    await tester.tap(find.text('複習這個主題'));
    await tester.pumpAndSettle();

    // 複習的第一張是主題頁畫面上的第一個字。
    expect(find.text(studyOrderOf(topic).first.hangul), findsOneWidget);
    expect(find.textContaining(topic.title), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('字母課：點發音方塊會朗讀完整音節，不是單獨的字母', (tester) async {
    const size = Size(360, 740);
    final speech = FakeSpeechService();
    await _pumpApp(tester, size, speech: speech);

    openLesson(tester.element(find.byType(AppShell)), Lessons.hangul.first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('下一個'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('ㅏ').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('ㅓ').first);
    await tester.pumpAndSettle();
    expect(speech.spoken, <String>['아', '어']);
    expect(tester.takeException(), isNull);
  });

  for (final size in _sizes) {
    final name = '${size.width.toInt()}x${size.height.toInt()}';

    testWidgets('文法課程在 $name 逐張看完，沒有版面例外，並可進入課後小測驗', (tester) async {
      final state = await _pumpApp(tester, size);
      final lesson = Lessons.grammar.first;

      openLesson(tester.element(find.byType(AppShell)), lesson);
      await tester.pumpAndSettle();

      for (var i = 0; i < lesson.cards.length - 1; i++) {
        await tester.tap(find.text('下一個'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '第 ${i + 2} 張卡片');
      }
      await tester.tap(find.text('完成本課'));
      await tester.pumpAndSettle();
      expect(find.text('已完成本課'), findsOneWidget);
      expect(state.isLessonCompleted(lesson.id), isTrue);

      await tester.tap(find.text('做課後小測驗'));
      await tester.pumpAndSettle();
      final total =
          lesson.quizSeeds.length < 8 ? lesson.quizSeeds.length : 8;
      expect(find.textContaining('第 1 / $total 題'), findsOneWidget);
      expect(find.textContaining('____'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('教材說明頁在 $name 可顯示', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const MaterialApp(home: AboutContentPage()));
      await tester.pumpAndSettle();
      expect(find.text('教材說明'), findsOneWidget);
      expect(find.text('目前的教材量'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  ProgressData reverseReady(String wordId) {
    final now = DateTime(2026, 10, 29, 12);
    return ProgressData(reviews: <String, ReviewState>{
      wordId: ReviewState(
        itemId: wordId,
        repetitions: 2,
        intervalDays: TwoWayQueue.unlockIntervalDays,
        ease: 2.3,
        lapses: 0,
        dueAt: now.add(const Duration(days: 2)),
        lastReviewedAt: now.subtract(const Duration(days: 1)),
      ),
    });
  }

  testWidgets('中文→韓文卡：先看中文，翻開後才有韓文與朗讀；評分記在反向紀錄', (tester) async {
    const size = Size(360, 740);
    final word = Catalog.words.firstWhere(
      (w) => w.note == null && w.hanja == null && sameMeaningWords(w).isEmpty,
      orElse: () => throw StateError('找不到沒有 note、漢字、近義字的字，請換測試用字'),
    );
    final speech = FakeSpeechService();
    final state = await _pumpApp(
      tester,
      size,
      speech: speech,
      data: reverseReady(word.id),
    );
    final rev = CardId.reverse(word.id);
    expect(state.buildReviewQueue().first, rev);

    await _openReview(tester, size);
    expect(find.textContaining('中文→韓文'), findsOneWidget);
    expect(find.text('韓文怎麼說？'), findsOneWidget);
    expect(find.text(word.meaning), findsOneWidget);
    expect(find.text(word.hangul), findsNothing);
    expect(find.byTooltip('朗讀單字'), findsNothing);
    expect(find.byTooltip('朗讀例句'), findsNothing);

    await tester.tap(find.text('顯示韓文'));
    await tester.pumpAndSettle();
    expect(find.text(word.hangul), findsOneWidget);
    expect(find.text(word.example), findsOneWidget);
    await tester.tap(find.byTooltip('朗讀單字'));
    await tester.pumpAndSettle();
    expect(speech.spoken, <String>[word.hangul]);

    final normal = find.text('普通');
    await tester.scrollUntilVisible(
      normal,
      200,
      scrollable: find
          .descendant(
            of: find.byType(ReviewSessionPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.textContaining('說不出來或說錯'), findsOneWidget);
    await tester.tap(normal);
    await tester.pumpAndSettle();

    expect(state.isNewCard(rev), isFalse);
    expect(state.reverseLearnedWordCount, 1);
    expect(state.newWordsLearnedToday, 0);
    expect(tester.takeException(), isNull);
  });

  for (final size in _sizes) {
    final name = '${size.width.toInt()}x${size.height.toInt()}';
    testWidgets('中文→韓文卡（有意思相近的字）在 $name 翻開後沒有版面例外', (tester) async {
      final similar =
          Catalog.words.where((w) => sameMeaningWords(w).isNotEmpty).toList();
      final word = similar.firstWhere(
        (w) => w.note != null,
        orElse: () => similar.first,
      );
      await _pumpApp(tester, size, data: reverseReady(word.id));
      await _openReview(tester, size);
      expect(find.textContaining('意思和這個相近'), findsOneWidget);
      await tester.tap(find.text('顯示韓文'));
      await tester.pumpAndSettle();
      expect(find.text(word.hangul), findsOneWidget);
      expect(find.text('意思相近的字'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
