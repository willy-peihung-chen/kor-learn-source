import 'package:flutter/foundation.dart';

import '../data/catalog.dart';
import '../data/content_models.dart';
import '../data/lessons.dart';
import '../data/quiz_types.dart';
import '../data/word_levels.dart';
import '../logic/progress_stats.dart';
import '../logic/quiz_generator.dart';
import '../logic/srs.dart';
import '../storage/progress_data.dart';
import '../storage/progress_repository.dart';
import '../util/format.dart';

/// App 的唯一狀態來源：把學習紀錄、排程邏輯與儲存接在一起。
/// UI 只讀取這裡的資料並呼叫這裡的方法。
class AppState extends ChangeNotifier {
  AppState({
    required ProgressRepository repository,
    ProgressData? data,
    DateTime Function()? clock,
    QuizGenerator? quizGenerator,
  })  : _repository = repository,
        _data = data ?? ProgressData(),
        _clock = clock ?? DateTime.now,
        quiz = quizGenerator ??
            QuizGenerator(wordPoolFor: Lessons.unitWordPoolFor);

  /// 從儲存讀回紀錄後建立狀態（App 重新啟動時走這條路）。
  static Future<AppState> load(
    ProgressRepository repository, {
    DateTime Function()? clock,
    QuizGenerator? quizGenerator,
  }) async {
    final data = await repository.load();
    return AppState(
      repository: repository,
      data: data,
      clock: clock,
      quizGenerator: quizGenerator,
    );
  }

  final ProgressRepository _repository;
  final ProgressData _data;
  final DateTime Function() _clock;
  final QuizGenerator quiz;

  // ---- 單字複習的額度（全 App 共用；單字頁與主題頁都從這裡算） ----

  /// 每天的新單字數（第一次評分的那天算一個，不分評什麼；
  /// 和「已學」的算法不同，見 [isLearnedWord]）。
  static const int newWordsPerDay = 10;

  /// 按「今天再多學」一次增加的新單字數。
  static const int extraNewWordsStep = 10;

  /// 每一輪最多出的到期卡張數（不設每天上限，做完一輪可以再來一輪）。
  static const int dueCardsPerRound = 20;

  /// 到期卡超過這個數字時，暫停加新單字，先把積壓的複習做完。
  static const int backlogPauseThreshold = 100;

  /// 答「不熟悉」累計達到這個次數，標成「難記的字」（兩個方向合計）。
  static const int hardWordLapses = 4;

  /// 每天新開啟的中文→韓文卡張數（第一次評分的那天算一張）。
  /// 不受「今天再多學」影響；到期卡積壓時和新單字一起暫停。
  static const int newReverseCardsPerDay = 10;

  Future<void> _saveChain = Future<void>.value();

  DateTime get now => _clock();

  /// 等待目前所有儲存動作完成（測試與關閉前使用）。
  Future<void> flush() => _saveChain;

  /// 最近一次存檔是否失敗；失敗時畫面上方會顯示提醒，下次存檔成功後自動消失。
  bool get saveFailed => _saveFailed;
  bool _saveFailed = false;

  // ---- 課程 ----

  bool isLessonCompleted(String lessonId) =>
      _data.completedLessons.contains(lessonId);

  int get completedLessonCount =>
      Lessons.all.where((l) => isLessonCompleted(l.id)).length;

  /// 第一個尚未完成的課程；全部完成時為 null。
  Lesson? get nextLesson {
    for (final lesson in Lessons.all) {
      if (!isLessonCompleted(lesson.id)) {
        return lesson;
      }
    }
    return null;
  }

  int learnedCardCount(Lesson lesson) =>
      lesson.cards.where((c) => _data.learnedItems.contains(c.id)).length;

  void markLearned(String itemId) {
    if (_data.learnedItems.add(itemId)) {
      _commit();
    }
  }

  void completeLesson(Lesson lesson) {
    _data.learnedItems.addAll(lesson.cards.map((c) => c.id));
    _data.completedLessons.add(lesson.id);
    _data.activity.add(
      ActivityEntry(type: 'lesson_completed', label: lesson.title, at: now),
    );
    _commit();
  }

  // ---- 單字複習 ----

  List<String> get _wordIds => Catalog.words.map((w) => w.id).toList();

  /// 指定主題（null 代表全部主題）的單字 id，順序依教材排列。
  List<String> _wordIdsOf(String? topicId) {
    if (topicId == null) {
      return _wordIds;
    }
    final topic = Catalog.topicById(topicId);
    return topic == null
        ? <String>[]
        : topic.words.map((w) => w.id).toList();
  }

  /// 全部主題學新字的順序（依等級，基本用語先）；只算一次。
  late final List<String> _globalStudyIds =
      globalStudyOrder(Catalog.topics).map((w) => w.id).toList();

  /// 複習時新單字的出現順序：全部時依 [globalStudyOrder]，
  /// 單一主題時和主題頁畫面的順序相同（[studyOrderOf]）。
  List<String> _studyIdsOf(String? topicId) {
    if (topicId == null) {
      return _globalStudyIds;
    }
    final topic = Catalog.topicById(topicId);
    return topic == null
        ? <String>[]
        : studyOrderOf(topic).map((w) => w.id).toList();
  }

  /// 新單字依學習順序排好、還沒評過的 id（全部或單一主題）。
  /// 一輪實際出幾個由 [newWordsAvailable] 決定，這裡不限數量。
  List<String> newWordIdsInOrder({String? topicId}) =>
      ReviewQueue.newIds(itemIds: _studyIdsOf(topicId), states: _data.reviews);

  /// 組一輪複習（回傳卡片 id，見 [CardId]）：到期卡（兩個方向合計，
  /// 最早到期的先，最多 [dueCardsPerRound] 張）→ 今天還能開啟的中文→韓文卡
  /// （[newReverseAvailable]）→ 今天還能學的新單字（[newWordsAvailable]）。
  List<String> buildReviewQueue({String? topicId}) => TwoWayQueue.build(
        wordIds: _studyIdsOf(topicId),
        forward: _data.reviews,
        reverse: _data.reverseReviews,
        now: now,
        newWordLimit: newWordsAvailable,
        newReverseLimit: newReverseAvailable,
        dueLimit: dueCardsPerRound,
      );

  /// 今天第一次評分的單字數（同一個字重做不重複算；跨過午夜重新計算）。
  int get newWordsLearnedToday {
    final today = now;
    return _data.reviews.values
        .where((r) =>
            r.firstReviewedAt != null && isSameDay(r.firstReviewedAt!, today))
        .length;
  }

  /// 今天按「今天再多學」加上的額度。
  int get extraNewWordsToday =>
      _data.extraNewWordsDate == dayKey(now) ? _data.extraNewWords : 0;

  /// 今天的新單字總額度（每天固定額度＋今天加的）。
  int get newWordsQuotaToday => newWordsPerDay + extraNewWordsToday;

  /// 今天的新單字額度還剩幾個（不管有沒有暫停）。
  int get newWordsLeftToday {
    final left = newWordsQuotaToday - newWordsLearnedToday;
    return left < 0 ? 0 : left;
  }

  /// 到期卡積壓太多，暫停新單字。
  bool get newWordsPaused => dueCount > backlogPauseThreshold;

  /// 現在一輪可以加入的新單字數（額度用完或暫停時為 0）。
  int get newWordsAvailable => newWordsPaused ? 0 : newWordsLeftToday;

  // ---- 中文→韓文卡 ----

  /// 今天第一次評分的中文→韓文卡張數。
  int get newReverseLearnedToday {
    final today = now;
    return _data.reverseReviews.values
        .where((r) =>
            r.firstReviewedAt != null && isSameDay(r.firstReviewedAt!, today))
        .length;
  }

  /// 今天的中文→韓文新卡還剩幾張（不管有沒有暫停）。
  int get newReverseLeftToday {
    final left = newReverseCardsPerDay - newReverseLearnedToday;
    return left < 0 ? 0 : left;
  }

  /// 現在一輪可以加入的中文→韓文新卡張數（額度用完或暫停時為 0）。
  int get newReverseAvailable => newWordsPaused ? 0 : newReverseLeftToday;

  /// 指定主題（null 代表全部）現在可以開啟、還沒練過的中文→韓文卡。
  List<String> unlockableReverseCardIds({String? topicId}) =>
      TwoWayQueue.newReverseCardIds(
        wordIds: _studyIdsOf(topicId),
        forward: _data.reviews,
        reverse: _data.reverseReviews,
        now: now,
      );

  /// 現在一輪實際能加入的中文→韓文新卡張數（全部主題）。
  int get newReverseReadyCount {
    final ready = unlockableReverseCardIds().length;
    return ready < newReverseAvailable ? ready : newReverseAvailable;
  }

  /// 練過中文→韓文的單字數。
  int get reverseLearnedWordCount => _wordIds
      .where((id) => _data.reverseReviews.containsKey(id))
      .length;

  /// 可以按「今天再多學」：額度用完、沒有暫停、而且還有沒學過的字。
  bool get canAddExtraNewWords => canAddExtraNewWordsOf(null);

  /// 同上，但只看指定主題（null 代表全部）還有沒有沒學過的字。
  bool canAddExtraNewWordsOf(String? topicId) =>
      !newWordsPaused &&
      newWordsLeftToday == 0 &&
      newWordIdsInOrder(topicId: topicId).isNotEmpty;

  /// 今天的新單字額度再加 [extraNewWordsStep] 個。
  void addExtraNewWordsToday() {
    final key = dayKey(now);
    _data.extraNewWords =
        (_data.extraNewWordsDate == key ? _data.extraNewWords : 0) +
            extraNewWordsStep;
    _data.extraNewWordsDate = key;
    _commit();
  }

  int get dueCount => dueCountOf(null);

  /// 指定主題（null 代表全部）現在可以複習的到期卡數（兩個方向合計；
  /// 被「同一個字一天只練一個方向」擋住的不算）。
  int dueCountOf(String? topicId) => TwoWayQueue.dueCardIds(
        wordIds: _wordIdsOf(topicId),
        forward: _data.reviews,
        reverse: _data.reverseReviews,
        now: now,
      ).length;

  /// 指定主題（null 代表全部）剛答錯、還在等 10 分鐘的卡（卡片 id）。
  /// 複習頁在「沒有到期卡」時讓使用者選擇馬上繼續練。
  List<String> relearningCardIds({String? topicId}) =>
      TwoWayQueue.relearningCardIds(
        wordIds: _wordIdsOf(topicId),
        forward: _data.reviews,
        reverse: _data.reverseReviews,
        now: now,
      );

  int get newWordCount =>
      ReviewQueue.newIds(itemIds: _wordIds, states: _data.reviews).length;

  /// 這個字還沒評過（韓文→中文）。排程用：評過「不熟悉」的字就不再是新字，
  /// 會照排程重做，不會又被當成新單字排進來。
  bool isNewWord(String wordId) => !_data.reviews.containsKey(wordId);

  /// 這個字算「已學」：韓文→中文評過「普通」或「熟悉」（之後答錯也仍算）。
  /// 只評過「不熟悉」的字不算；每日新單字額度不看這個（仍是第一次評分就算）。
  bool isLearnedWord(String wordId) => _data.reviews[wordId]?.passed ?? false;

  /// 這張卡（[CardId]）這個方向還沒評過。
  bool isNewCard(String cardId) => CardId.isReverse(cardId)
      ? !_data.reverseReviews.containsKey(CardId.wordIdOf(cardId))
      : isNewWord(cardId);

  /// 已學的單字 id（見 [isLearnedWord]）。
  List<String> get learnedWordIds => _wordIds.where(isLearnedWord).toList();

  int get learnedWordCount => learnedWordIds.length;

  /// 答「不熟悉」累計 [hardWordLapses] 次以上的字（兩個方向合計）。
  bool isHardWord(String wordId) => lapsesOf(wordId) >= hardWordLapses;

  /// 某個字答「不熟悉」的累計次數，兩個方向合計
  /// （同一個方向 2 小時內重複答錯只算一次，見 [Srs.recentWindow]）。
  int lapsesOf(String wordId) =>
      (_data.reviews[wordId]?.lapses ?? 0) +
      (_data.reverseReviews[wordId]?.lapses ?? 0);

  /// 難記的字：依答錯次數由多到少，同次數照教材順序。
  List<String> get hardWordIds {
    final ids = _wordIds.where(isHardWord).toList();
    final order = <String, int>{
      for (var i = 0; i < ids.length; i++) ids[i]: i,
    };
    ids.sort((a, b) {
      final byLapses = lapsesOf(b).compareTo(lapsesOf(a));
      return byLapses != 0 ? byLapses : order[a]!.compareTo(order[b]!);
    });
    return ids;
  }

  /// 某主題已學（見 [isLearnedWord]）的單字數與總數。
  ({int learned, int total}) topicProgress(String topicId) {
    final ids = _wordIdsOf(topicId);
    final learned = ids.where(isLearnedWord).length;
    return (learned: learned, total: ids.length);
  }

  /// 已學過的文法點所包含的例句 id，混合測驗用。
  /// 「學過」包含：看過基礎文法課的文法卡，或看過單元裡引用這個文法點的說明卡。
  List<String> get learnedGrammarExampleIds {
    final learnedPoints = learnedGrammarPointIds;
    return <String>[
      for (final point in Catalog.grammarPoints)
        if (learnedPoints.contains(point.id))
          for (var i = 0; i < point.examples.length; i++) point.exampleId(i),
    ];
  }

  /// 已學過的文法點 id：看過基礎文法課的文法卡，或看過單元裡引用這個文法點的說明卡。
  Set<String> get learnedGrammarPointIds {
    final learned = _data.learnedItems;
    final fromLessons = <String>{
      for (final lesson in Lessons.all)
        for (final card in lesson.cards)
          if (learned.contains(card.id)) ...card.grammarPointIds,
    };
    return <String>{
      for (final point in Catalog.grammarPoints)
        if (learned.contains(point.cardId) || fromLessons.contains(point.id))
          point.id,
    };
  }

  /// 尚未到期的卡片中，最早的下次複習時間；沒有時為 null。
  DateTime? get nextDueAt => nextDueAtOf(null);

  /// 指定主題（null 代表全部）尚未到期的卡片中，最早的下次複習時間。
  /// 兩個方向都算；被「同一個字一天只練一個方向」擋住的卡算成明天 0 點。
  DateTime? nextDueAtOf(String? topicId) => TwoWayQueue.nextAvailableAt(
        wordIds: _wordIdsOf(topicId),
        forward: _data.reviews,
        reverse: _data.reverseReviews,
        now: now,
      );

  /// 評韓文→中文卡。
  void rateWord(String wordId, ReviewRating rating) =>
      rateCard(wordId, rating);

  /// 評一張卡（[CardId]：韓文→中文或中文→韓文）。
  void rateCard(String cardId, ReviewRating rating) {
    final current = now;
    final wordId = CardId.wordIdOf(cardId);
    final states =
        CardId.isReverse(cardId) ? _data.reverseReviews : _data.reviews;
    final previous = states[wordId];
    states[wordId] = Srs.review(
      previous: previous,
      itemId: wordId,
      rating: rating,
      now: current,
    );

    // 今天已經評過這張卡（例如答錯後重做）：不再多算一張。
    final countedToday =
        previous != null && isSameDay(previous.lastReviewedAt, current);

    // 同一天連續的複習合併成一筆紀錄。
    final last = _data.activity.isEmpty ? null : _data.activity.last;
    if (last != null && last.type == 'review' && isSameDay(last.at, current)) {
      _data.activity[_data.activity.length - 1] = ActivityEntry(
        type: 'review',
        label: last.label,
        at: current,
        count: countedToday ? last.count : last.count + 1,
      );
    } else if (!countedToday) {
      // 中間做過別的事（例如測驗）時，今天已經算過的這張不另開一筆。
      _data.activity.add(
        ActivityEntry(type: 'review', label: '單字複習', at: current),
      );
    }
    _commit();
  }

  // ---- 句子練習（看中文句，自己說出韓文句） ----

  /// 每天新加入的句子卡張數（第一次評分的那天算一張）。到期卡積壓時一起暫停。
  static const int newSentencesPerDay = 5;

  /// 每一輪最多出的到期句子卡張數。
  static const int dueSentencesPerRound = 20;

  /// 可以練的句子：已學過的文法點裡的例句（見 [learnedGrammarExampleIds]），
  /// 依教材順序。還沒學過的文法不會出，避免考沒教過的東西。
  ///
  /// 注意：句子卡的 id 是 `gram:<文法點>:<序號>`，複習紀錄以序號對應例句。
  /// 文法點的例句只能在尾端新增；在中間插入或刪除，舊紀錄會對到別的句子。
  List<String> get sentenceCardIds => learnedGrammarExampleIds;

  /// 今天第一次評分的句子卡張數。
  int get newSentencesLearnedToday {
    final today = now;
    return _data.sentenceReviews.values
        .where((r) =>
            r.firstReviewedAt != null && isSameDay(r.firstReviewedAt!, today))
        .length;
  }

  /// 今天的新句子額度還剩幾張（不管有沒有暫停）。
  int get newSentencesLeftToday {
    final left = newSentencesPerDay - newSentencesLearnedToday;
    return left < 0 ? 0 : left;
  }

  /// 現在一輪可以加入的新句子張數（額度用完或單字到期卡積壓時為 0）。
  int get newSentencesAvailable => newWordsPaused ? 0 : newSentencesLeftToday;

  /// 還沒練過的句子張數（已學文法範圍內）。
  int get unseenSentenceCount => ReviewQueue.newIds(
        itemIds: sentenceCardIds,
        states: _data.sentenceReviews,
      ).length;

  /// 現在到期的句子卡張數（只算已學文法範圍內的）。
  int get sentenceDueCount => ReviewQueue.dueIds(
        itemIds: sentenceCardIds,
        states: _data.sentenceReviews,
        now: now,
      ).length;

  /// 現在一輪實際能加入的新句子張數。
  int get newSentenceReadyCount {
    final unseen = unseenSentenceCount;
    final available = newSentencesAvailable;
    return unseen < available ? unseen : available;
  }

  /// 組一輪句子練習：到期卡（最早到期的先，最多 [dueSentencesPerRound] 張）
  /// → 今天還能加的新句子（[newSentencesAvailable]）。
  List<String> buildSentenceQueue() => ReviewQueue.build(
        itemIds: sentenceCardIds,
        states: _data.sentenceReviews,
        now: now,
        newLimit: newSentencesAvailable,
        dueLimit: dueSentencesPerRound,
      );

  /// 剛答錯、還在等 10 分鐘的句子卡（[Srs.relearnDelay]）。
  List<String> get relearningSentenceIds {
    final current = now;
    return sentenceCardIds.where((id) {
      final state = _data.sentenceReviews[id];
      return state != null &&
          state.repetitions == 0 &&
          state.lapses > 0 &&
          !state.isDue(current);
    }).toList();
  }

  /// 這張句子卡還沒評過。
  bool isNewSentence(String exampleId) =>
      !_data.sentenceReviews.containsKey(exampleId);

  /// 練過（評過普通或熟悉）的句子數。
  int get passedSentenceCount =>
      _data.sentenceReviews.values.where((r) => r.passed).length;

  /// 尚未到期的句子卡中，最早的下次複習時間；沒有時為 null。
  DateTime? get nextSentenceDueAt {
    final current = now;
    DateTime? best;
    for (final id in sentenceCardIds) {
      final state = _data.sentenceReviews[id];
      if (state == null || state.isDue(current)) {
        continue;
      }
      final at = state.availableAt;
      if (best == null || at.isBefore(best)) {
        best = at;
      }
    }
    return best;
  }

  /// 評一張句子卡（id 是文法例句 id）。用和單字卡相同的 [Srs] 規則排程。
  void rateSentence(String exampleId, ReviewRating rating) {
    final current = now;
    final previous = _data.sentenceReviews[exampleId];
    _data.sentenceReviews[exampleId] = Srs.review(
      previous: previous,
      itemId: exampleId,
      rating: rating,
      now: current,
    );
    final countedToday =
        previous != null && isSameDay(previous.lastReviewedAt, current);

    // 同一天連續的句子練習合併成一筆紀錄（和單字複習分開記）。
    final last = _data.activity.isEmpty ? null : _data.activity.last;
    if (last != null &&
        last.type == 'sentence_review' &&
        isSameDay(last.at, current)) {
      _data.activity[_data.activity.length - 1] = ActivityEntry(
        type: 'sentence_review',
        label: last.label,
        at: current,
        count: countedToday ? last.count : last.count + 1,
      );
    } else if (!countedToday) {
      _data.activity.add(
        ActivityEntry(type: 'sentence_review', label: '句子練習', at: current),
      );
    }
    _commit();
  }

  // ---- 句型替換練習（整組練完自評一次） ----

  /// 這組練習還沒學過的文法點（依 [PatternDrill.requiredPointIds] 的順序）。
  /// 空的代表已開放。
  /// 注意：不存在的文法點 id 會被略過（等於不擋）；靠 tool/validate_content.py
  /// 與 test/drill_test.dart 檢查 id 都存在。
  List<GrammarPoint> missingPointsOf(PatternDrill drill) {
    final learned = learnedGrammarPointIds;
    return <GrammarPoint>[
      for (final id in drill.requiredPointIds)
        if (!learned.contains(id))
          if (Catalog.grammarPointById(id) case final point?) point,
    ];
  }

  bool isDrillUnlocked(PatternDrill drill) => missingPointsOf(drill).isEmpty;

  /// 已開放的練習（依教材順序）。
  List<PatternDrill> get unlockedDrills =>
      Catalog.drills.where(isDrillUnlocked).toList();

  /// 這組練習還沒練過。
  bool isNewDrill(String drillId) => !_data.drillReviews.containsKey(drillId);

  /// 這組練習現在到期（練過、而且到了下次複習時間）。
  bool isDrillDue(String drillId) =>
      _data.drillReviews[drillId]?.isDue(now) ?? false;

  /// 這組練習下次可以複習的時間；沒練過時為 null。
  DateTime? drillAvailableAt(String drillId) =>
      _data.drillReviews[drillId]?.availableAt;

  /// 已開放、現在到期的練習數。
  int get dueDrillCount =>
      unlockedDrills.where((d) => isDrillDue(d.id)).length;

  /// 已開放、還沒練過的練習數。
  int get newDrillCount => unlockedDrills.where((d) => isNewDrill(d.id)).length;

  /// 練完一組後自評（用和單字卡相同的 [Srs] 規則排下次複習）。
  void rateDrill(String drillId, ReviewRating rating) {
    final current = now;
    final previous = _data.drillReviews[drillId];
    _data.drillReviews[drillId] = Srs.review(
      previous: previous,
      itemId: drillId,
      rating: rating,
      now: current,
    );
    final countedToday =
        previous != null && isSameDay(previous.lastReviewedAt, current);

    // 同一天連續的句型練習合併成一筆紀錄。
    final last = _data.activity.isEmpty ? null : _data.activity.last;
    if (last != null && last.type == 'drill' && isSameDay(last.at, current)) {
      _data.activity[_data.activity.length - 1] = ActivityEntry(
        type: 'drill',
        label: last.label,
        at: current,
        count: countedToday ? last.count : last.count + 1,
      );
    } else if (!countedToday) {
      _data.activity.add(
        ActivityEntry(type: 'drill', label: '句型替換練習', at: current),
      );
    }
    _commit();
  }

  // ---- 測驗 ----

  /// 記錄一題作答結果，回傳是否答對。
  bool recordAnswer(QuizQuestion question, int selected) {
    final correct = question.isCorrect(selected);
    _data.attempts.add(
      QuizAttempt(
        kind: question.kind,
        itemId: question.itemId,
        correct: correct,
        at: now,
      ),
    );
    _commit();
    return correct;
  }

  void finishQuiz(String title, int correct, int total) {
    _data.activity.add(
      ActivityEntry(type: 'quiz', label: '$title：$correct / $total', at: now),
    );
    _commit();
  }

  List<QuizSeed> get mistakeSeeds => ProgressStats.mistakeSeeds(_data.attempts);

  // ---- 統計（全部由實際紀錄計算） ----

  /// 已學習項目數：課程中看過的卡片 + 已學的單字（見 [isLearnedWord]；
  /// 只算韓文→中文，紀錄裡已不在教材中的字也照算，和原本一樣）。
  int get learnedCount =>
      _data.learnedItems.length +
      _data.reviews.values.where((r) => r.passed).length;

  double? get recentAccuracy => ProgressStats.recentAccuracy(_data.attempts);

  int get recentAttemptCount =>
      _data.attempts.length > 20 ? 20 : _data.attempts.length;

  List<WeakItem> get weakItems => ProgressStats.weakItems(_data.attempts);

  List<ActivityEntry> recentActivity({int limit = 5}) {
    final reversed = _data.activity.reversed.take(limit);
    return reversed.toList();
  }

  bool didToday(String activityType) {
    final today = now;
    return _data.activity
        .any((a) => a.type == activityType && isSameDay(a.at, today));
  }

  // ---- 內部 ----

  void _commit() {
    _data.trim();
    notifyListeners();
    _saveChain = _saveChain.then((_) => _repository.save(_data)).then((_) {
      if (_saveFailed) {
        _saveFailed = false;
        notifyListeners();
      }
    }).catchError((Object error) {
      debugPrint('儲存學習紀錄失敗：$error');
      if (!_saveFailed) {
        _saveFailed = true;
        notifyListeners();
      }
    });
  }
}
