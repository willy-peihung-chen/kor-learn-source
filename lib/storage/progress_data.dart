import 'dart:math' as math;

import '../data/quiz_types.dart';
import '../logic/srs.dart';
import '../util/time_codec.dart';
import 'word_id_migrations.dart';

/// 單題作答紀錄。錯題本與「錯誤較多的項目」都由這份紀錄推算。
class QuizAttempt {
  const QuizAttempt({
    required this.kind,
    required this.itemId,
    required this.correct,
    required this.at,
  });

  final QuizKind kind;
  final String itemId;
  final bool correct;
  final DateTime at;

  String get key => '${kind.name}|$itemId';

  /// 只換單字 id（見 WordIdMigrations）；id 沒變時回傳自己。
  QuizAttempt withItemId(String newItemId) => newItemId == itemId
      ? this
      : QuizAttempt(
          kind: kind,
          itemId: newItemId,
          correct: correct,
          at: at,
        );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'kind': kind.name,
        'itemId': itemId,
        'correct': correct,
        'at': encodeTime(at),
      };

  static QuizAttempt? fromJson(Map<String, dynamic> json) {
    try {
      final kind = QuizKind.values.asNameMap()[json['kind'] as String];
      if (kind == null) {
        return null;
      }
      return QuizAttempt(
        kind: kind,
        itemId: json['itemId'] as String,
        correct: json['correct'] as bool,
        at: decodeTime(json['at'] as String),
      );
    } catch (_) {
      return null;
    }
  }
}

/// 最近學習紀錄（首頁與進度頁顯示用）。
class ActivityEntry {
  const ActivityEntry({
    required this.type,
    required this.label,
    required this.at,
    this.count = 1,
  });

  /// lesson_completed、quiz、review。
  final String type;
  final String label;
  final DateTime at;

  /// 同一天連續的複習會合併成一筆，用 count 記錄張數。
  final int count;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'type': type,
        'label': label,
        'at': encodeTime(at),
        'count': count,
      };

  static ActivityEntry? fromJson(Map<String, dynamic> json) {
    try {
      return ActivityEntry(
        type: json['type'] as String,
        label: json['label'] as String,
        at: decodeTime(json['at'] as String),
        count: (json['count'] as num?)?.toInt() ?? 1,
      );
    } catch (_) {
      return null;
    }
  }
}

/// 使用者所有學習紀錄。只負責資料與 JSON，不含任何儲存媒介的細節。
class ProgressData {
  ProgressData({
    Set<String>? completedLessons,
    Set<String>? learnedItems,
    Map<String, ReviewState>? reviews,
    Map<String, ReviewState>? reverseReviews,
    Map<String, ReviewState>? sentenceReviews,
    Map<String, ReviewState>? drillReviews,
    List<QuizAttempt>? attempts,
    List<ActivityEntry>? activity,
    this.extraNewWordsDate,
    this.extraNewWords = 0,
    Map<String, dynamic>? unknownFields,
    this.loadedVersion = schemaVersion,
  })  : unknownFields = unknownFields ?? <String, dynamic>{},
        completedLessons = completedLessons ?? <String>{},
        learnedItems = learnedItems ?? <String>{},
        reviews = reviews ?? <String, ReviewState>{},
        reverseReviews = reverseReviews ?? <String, ReviewState>{},
        sentenceReviews = sentenceReviews ?? <String, ReviewState>{},
        drillReviews = drillReviews ?? <String, ReviewState>{},
        attempts = attempts ?? <QuizAttempt>[],
        activity = activity ?? <ActivityEntry>[];

  static const int schemaVersion = 1;
  static const int maxAttempts = 1000;
  static const int maxActivity = 50;

  final Set<String> completedLessons;
  final Set<String> learnedItems;
  /// 韓文→中文（原本的方向）的複習狀態，以單字 id 為鍵。
  final Map<String, ReviewState> reviews;

  /// 中文→韓文的複習狀態，以單字 id 為鍵（2026-11-26 新增；舊紀錄沒有這項，讀回來是空的）。
  final Map<String, ReviewState> reverseReviews;

  /// 句子練習（看中文句、說出韓文句）的複習狀態，以文法例句 id（`gram:<文法點>:<序號>`）為鍵
  /// （2026-12-05 新增；舊紀錄沒有這項，讀回來是空的）。
  final Map<String, ReviewState> sentenceReviews;

  /// 句型替換練習（整組自評一次）的複習狀態，以練習 id（`PatternDrill.id`）為鍵
  /// （2026-12-05 新增；舊紀錄沒有這項，讀回來是空的）。
  final Map<String, ReviewState> drillReviews;
  final List<QuizAttempt> attempts;
  final List<ActivityEntry> activity;

  /// 「今天再多學」加上的新字額度，只在 [extraNewWordsDate]（本機日期 yyyy-mm-dd）那天有效。
  String? extraNewWordsDate;
  int extraNewWords;

  /// 讀到、但這個版本不認得的頂層欄位（較新版本的 App 寫入的）。存檔時原樣寫回，
  /// 避免舊版 App（例如手機上快取住的舊網頁）把新版的資料刪掉。
  final Map<String, dynamic> unknownFields;

  /// 讀到的資料版本；比 [schemaVersion] 新時，存檔仍寫回較新的版本號。
  final int loadedVersion;

  /// 這個版本認得的頂層欄位。
  static const Set<String> knownFields = <String>{
    'version',
    'completedLessons',
    'learnedItems',
    'reviews',
    'reverseReviews',
    'sentenceReviews',
    'drillReviews',
    'attempts',
    'activity',
    'extraNewWordsDate',
    'extraNewWords',
  };

  /// 只保留最近的紀錄，避免資料無限成長。
  void trim() {
    if (attempts.length > maxAttempts) {
      attempts.removeRange(0, attempts.length - maxAttempts);
    }
    if (activity.length > maxActivity) {
      activity.removeRange(0, activity.length - maxActivity);
    }
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        ...unknownFields,
        'version': math.max(schemaVersion, loadedVersion),
        'completedLessons': completedLessons.toList()..sort(),
        'learnedItems': learnedItems.toList()..sort(),
        'reviews': reviews.values.map((r) => r.toJson()).toList(),
        if (reverseReviews.isNotEmpty)
          'reverseReviews':
              reverseReviews.values.map((r) => r.toJson()).toList(),
        if (sentenceReviews.isNotEmpty)
          'sentenceReviews':
              sentenceReviews.values.map((r) => r.toJson()).toList(),
        if (drillReviews.isNotEmpty)
          'drillReviews': drillReviews.values.map((r) => r.toJson()).toList(),
        'attempts': attempts.map((a) => a.toJson()).toList(),
        'activity': activity.map((a) => a.toJson()).toList(),
        if (extraNewWordsDate != null) ...<String, dynamic>{
          'extraNewWordsDate': extraNewWordsDate,
          'extraNewWords': extraNewWords,
        },
      };

  /// [wordIdRenames] 是單字 id 的「舊 → 新」對照（預設用 [WordIdMigrations.renames]），
  /// 讀進來時一併把紀錄裡的舊 id 換成新 id；沒有舊 id 時不會有任何變化。
  factory ProgressData.fromJson(
    Map<String, dynamic> json, {
    Map<String, String> wordIdRenames = WordIdMigrations.renames,
  }) {
    String renamed(String id) => wordIdRenames[id] ?? id;

    List<Map<String, dynamic>> maps(Object? raw) {
      if (raw is! List) {
        return <Map<String, dynamic>>[];
      }
      return raw.whereType<Map<String, dynamic>>().toList();
    }

    Set<String> strings(Object? raw) {
      if (raw is! List) {
        return <String>{};
      }
      return raw.whereType<String>().toSet();
    }

    Map<String, ReviewState> states(Object? raw) {
      final parsed = maps(raw)
          .map(ReviewState.fromJson)
          .whereType<ReviewState>()
          .toList();
      final result = <String, ReviewState>{
        for (final state in parsed)
          if (renamed(state.itemId) == state.itemId) state.itemId: state,
      };
      final directIds = result.keys.toSet();
      // 舊 id 的紀錄換成新 id。新舊 id 同時存在時保留原本就是新 id 的那筆：
      // 轉換只在讀檔時做，新 id 的紀錄一定是轉換之後才出現的（例如手機上快取的
      // 舊版網頁把舊 id 當成新字重新評了一次再寫回），有完整歷史的是新 id 那筆。
      for (final state in parsed) {
        final newId = renamed(state.itemId);
        if (newId != state.itemId && !directIds.contains(newId)) {
          result[newId] = state.withItemId(newId);
        }
      }
      return result;
    }

    return ProgressData(
      completedLessons: strings(json['completedLessons']),
      learnedItems: strings(json['learnedItems']),
      reviews: states(json['reviews']),
      reverseReviews: states(json['reverseReviews']),
      // 句子卡的 id 是文法例句 id，不受單字 id 改名影響（renamed 對它不會有變化）。
      sentenceReviews: states(json['sentenceReviews']),
      drillReviews: states(json['drillReviews']),
      attempts: maps(json['attempts'])
          .map(QuizAttempt.fromJson)
          .whereType<QuizAttempt>()
          .map((a) => a.withItemId(renamed(a.itemId)))
          .toList(),
      activity: maps(json['activity'])
          .map(ActivityEntry.fromJson)
          .whereType<ActivityEntry>()
          .toList(),
      extraNewWordsDate: json['extraNewWordsDate'] is String
          ? json['extraNewWordsDate'] as String
          : null,
      extraNewWords: json['extraNewWords'] is num
          ? math.max(0, (json['extraNewWords'] as num).toInt())
          : 0,
      unknownFields: <String, dynamic>{
        for (final entry in json.entries)
          if (!knownFields.contains(entry.key)) entry.key: entry.value,
      },
      loadedVersion: json['version'] is num
          ? math.max(schemaVersion, (json['version'] as num).toInt())
          : schemaVersion,
    );
  }
}
