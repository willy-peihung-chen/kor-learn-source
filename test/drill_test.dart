import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hangul_app/app.dart';
import 'package:hangul_app/audio/speech_service.dart';
import 'package:hangul_app/data/catalog.dart';
import 'package:hangul_app/data/content_models.dart';
import 'package:hangul_app/logic/srs.dart';
import 'package:hangul_app/state/app_state.dart';
import 'package:hangul_app/storage/progress_data.dart';
import 'package:hangul_app/storage/progress_repository.dart';
import 'package:hangul_app/ui/drill_page.dart';

void main() {
  final now = DateTime(2026, 10, 29, 12);

  /// 學過 [drill] 需要的全部文法點（看過文法卡）的紀錄。
  ProgressData learnedFor(PatternDrill drill) => ProgressData(
        learnedItems: <String>{
          for (final id in drill.requiredPointIds)
            Catalog.grammarPointById(id)!.cardId,
        },
      );

  final goPlace = Catalog.drillById('go_place')!;

  group('句型練習：教材', () {
    test('每組都有 3 步以上、文法點都存在、id 不重複', () {
      expect(Catalog.drills, isNotEmpty);
      final ids = Catalog.drills.map((d) => d.id).toList();
      expect(ids.toSet().length, ids.length);
      for (final drill in Catalog.drills) {
        expect(drill.steps.length, greaterThanOrEqualTo(3), reason: drill.id);
        expect(drill.requiredPointIds, isNotEmpty, reason: drill.id);
        for (final id in drill.requiredPointIds) {
          expect(Catalog.grammarPointById(id), isNotNull, reason: '${drill.id} $id');
        }
        for (final step in drill.steps) {
          expect(step.zh, isNot(matches(RegExp(r'[가-힣]'))), reason: step.zh);
          expect(step.ko, matches(RegExp(r'[가-힣]')), reason: step.ko);
        }
        expect(Catalog.drillById(drill.id), same(drill));
      }
    });
  });

  group('句型練習：開放與排程', () {
    test('沒學過文法時全部鎖住，並列出要先學的文法點；學完就開放', () {
      final empty = AppState(repository: MemoryProgressRepository(), clock: () => now);
      expect(empty.unlockedDrills, isEmpty);
      expect(
        empty.missingPointsOf(goPlace).map((p) => p.id),
        goPlace.requiredPointIds,
      );

      final state = AppState(
        repository: MemoryProgressRepository(),
        data: learnedFor(goPlace),
        clock: () => now,
      );
      expect(state.isDrillUnlocked(goPlace), isTrue);
      expect(state.missingPointsOf(goPlace), isEmpty);
      expect(state.newDrillCount, state.unlockedDrills.length);
      expect(state.dueDrillCount, 0);
    });

    test('評分後不再是新的、當天不到期；活動紀錄另記一筆；不影響單字額度', () {
      var clock = now;
      final state = AppState(
        repository: MemoryProgressRepository(),
        data: learnedFor(goPlace),
        clock: () => clock,
      );
      final wordsBefore = state.newWordsLeftToday;
      state.rateDrill(goPlace.id, ReviewRating.normal);

      expect(state.isNewDrill(goPlace.id), isFalse);
      expect(state.isDrillDue(goPlace.id), isFalse);
      expect(state.drillAvailableAt(goPlace.id), isNotNull);
      expect(state.didToday('drill'), isTrue);
      expect(state.didToday('review'), isFalse);
      expect(state.recentActivity().first.type, 'drill');
      expect(state.newWordsLeftToday, wordsBefore);

      // 普通：1 天後到期。
      clock = now.add(const Duration(days: 1));
      expect(state.isDrillDue(goPlace.id), isTrue);
      expect(state.dueDrillCount, 1);
    });

    test('紀錄往返與重新啟動後仍存在；沒有紀錄時不寫這一項', () async {
      final repo = MemoryProgressRepository();
      final state = AppState(
        repository: repo,
        data: learnedFor(goPlace),
        clock: () => now,
      );
      state.rateDrill(goPlace.id, ReviewRating.familiar);
      await state.flush();

      final restarted = await AppState.load(repo, clock: () => now);
      expect(restarted.isNewDrill(goPlace.id), isFalse);
      expect(ProgressData().toJson().containsKey('drillReviews'), isFalse);
      final back = ProgressData.fromJson(
        ProgressData(
          drillReviews: <String, ReviewState>{
            'x': Srs.review(itemId: 'x', rating: ReviewRating.normal, now: now),
          },
        ).toJson(),
      );
      expect(back.drillReviews['x']!.intervalDays, 1);
      expect(back.unknownFields, isEmpty);
    });
  });

  group('句型練習：畫面', () {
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
      final button = find.text('去練句型');
      await tester.scrollUntilVisible(
        button,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.byType(DrillListPage), findsOneWidget);
      return state;
    }

    Future<void> tapVisible(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    testWidgets('沒學過文法：列表顯示要先學什麼，點了不會打開', (tester) async {
      await pump(tester, ProgressData());
      expect(find.textContaining('要先學：'), findsWidgets);
      await tapVisible(tester, find.text(goPlace.title));
      expect(find.byType(DrillSessionPage), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('一步一步說完、評分；再練一次不重新評分', (tester) async {
      final state = await pump(tester, learnedFor(goPlace));
      await tapVisible(tester, find.text(goPlace.title));
      expect(find.byType(DrillSessionPage), findsOneWidget);

      Future<void> runAllSteps() async {
        for (var i = 0; i < goPlace.steps.length; i++) {
          final step = goPlace.steps[i];
          expect(find.text(step.zh), findsOneWidget);
          expect(find.text(step.ko), findsNothing);
          if (i > 0) {
            // 上一句的韓文要顯示出來，讓使用者在上面改。
            expect(find.text(goPlace.steps[i - 1].ko), findsOneWidget);
          }
          await tapVisible(tester, find.text('顯示韓文'));
          expect(find.text(step.ko), findsOneWidget);
          final next = i == goPlace.steps.length - 1
              ? find.textContaining('說完了')
              : find.text('下一步');
          await tapVisible(tester, next);
        }
      }

      await runAllSteps();
      expect(find.text('這一組說得怎麼樣？'), findsOneWidget);
      expect(state.isNewDrill(goPlace.id), isTrue);
      await tapVisible(tester, find.widgetWithText(FilledButton, '普通'));
      expect(state.isNewDrill(goPlace.id), isFalse);
      final scheduled = state.drillAvailableAt(goPlace.id);
      expect(find.textContaining('評為「普通」'), findsOneWidget);

      await tapVisible(tester, find.text('從頭再練一次'));
      await runAllSteps();
      expect(find.text('這一組說得怎麼樣？'), findsNothing);
      expect(find.textContaining('額外練習完成'), findsOneWidget);
      expect(state.drillAvailableAt(goPlace.id), scheduled);

      // 回到列表再打開同一組（還沒到期）：只練習，不能再評分。
      await tapVisible(tester, find.text('回到列表'));
      expect(find.byType(DrillListPage), findsOneWidget);
      await tapVisible(tester, find.text(goPlace.title));
      expect(find.textContaining('這組還沒到期'), findsOneWidget);
      await runAllSteps();
      expect(find.text('這一組說得怎麼樣？'), findsNothing);
      expect(find.textContaining('還沒到期，不評分'), findsOneWidget);
      expect(state.drillAvailableAt(goPlace.id), scheduled);
      expect(tester.takeException(), isNull);
    });
  });
}
