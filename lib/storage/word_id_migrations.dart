/// 單字 id 改名時，把已存的學習紀錄轉成新的 id。
///
/// 什麼時候需要：單字 id 是 `word:韓文` 或 `word:韓文#sense`（見 WordItem.id）。
/// 假設現有 `word:X` 沒有 sense，要再加一個同形的字（韓文一樣、意思不同），
/// 兩個字都必須帶 sense（慣例是單一漢字，例如 `word:배#梨`），現有那個字的 id 就會從
/// `word:X` 變成 `word:X#漢字`。使用者已經存下的複習紀錄、中文→韓文紀錄、
/// 測驗紀錄還是舊 id，不轉換的話會變成「找不到這個字」，原本的學習進度也會不見。
/// 改韓文寫法也一樣。
///
/// 做法：
/// 1. 給現有的字加上 sense，並在 [renames] 補一筆「舊 id → 新 id」。
///    新 id 必須對到「現有那個意思」，不能對到新加的字。
/// 2. 同形的新字可以和上一步放在同一版，也可以之後再加；
///    真正不能做的是「改了 sense 卻沒補 [renames]」，和「沒給現有字加 sense 就加同形字」。
/// 3. 用單字 id 當鍵的教材要一起改，否則會出錯或默默失效：
///    `lib/data/lessons.dart` 的 `_readingWordIds`、`lib/data/unit_lessons.dart` 的
///    `_wordSeeds(...)` 清單、`lib/data/haeyo_forms.dart`（自動產生，重跑
///    `tool/gen_haeyo_forms.py`）、測試裡寫死的 id；新增單字後也要重跑
///    `tool/gen_word_levels.py`、`tool/make_audio.py`。
/// 4. 轉換只在讀檔時做，存檔後舊 id 就消失；重複載入沒有影響。上線後要把手機上的
///    主畫面 App 從多工畫面滑掉再開；若還有快取的舊版網頁寫回舊 id，兩個 id 同時存在時
///    會保留新 id 那筆（見 ProgressData.fromJson）。
/// 5. 部署前執行 `python tool/gen_shipped_word_ids.py`，把新單字記進
///    `test/fixtures/shipped_word_ids.txt`（只會增加；多記一個還沒上線的 id，
///    頂多讓檢查變嚴格）。
///
/// 防呆：`test/storage_test.dart` 會檢查「以前上線過的單字 id」現在都還在單字庫、
/// 或已寫進 [renames]（忘了補對照表時 test 會失敗），也會檢查舊 id 已不在單字庫、
/// 新 id 在單字庫、沒有串接，也沒有兩個舊 id 合併成同一個新 id。
///
/// 限制與補充：
/// - 只支援一步到位的改名。A→B 上線後又要 B→C 時，要把 A→B 改成 A→C，再加 B→C。
/// - 真的要刪字時沒有「新 id」可以對：要嘛對到取代它的字，要嘛手動從
///   `test/fixtures/shipped_word_ids.txt` 刪掉那一行，接受那個字的學習進度不保留。
/// - 範圍是複習紀錄、中文→韓文紀錄、測驗紀錄。`learnedItems` 存的是課程卡片 id，
///   不是單字 id，所以不轉換。
class WordIdMigrations {
  WordIdMigrations._();

  /// 舊 id → 新 id（已上線過、後來加了 sense 的字）。
  static const Map<String, String> renames = <String, String>{
    // 2026-11-29 第 10 批：新增同形異義字，現有卡加上 sense。
    'word:고르다': 'word:고르다#選',
    'word:고장': 'word:고장#故',
    'word:그럼': 'word:그럼#那',
    'word:끼다': 'word:끼다#戴',
    'word:네': 'word:네#是',
    'word:높이': 'word:높이#度',
    'word:대': 'word:대#臺',
    'word:등': 'word:등#背',
    'word:만': 'word:만#萬',
    'word:맞다': 'word:맞다#對',
    'word:못하다': 'word:못하다#能',
    'word:묻다': 'word:묻다#問',
    'word:바르다': 'word:바르다#塗',
    'word:별': 'word:별#星',
    'word:부르다': 'word:부르다#叫',
    'word:살': 'word:살#歲',
    'word:술': 'word:술#酒',
    'word:쉬다': 'word:쉬다#休',
    'word:시': 'word:시#時',
    'word:싸다': 'word:싸다#廉',
    'word:씨': 'word:씨#氏',
    'word:약': 'word:약#藥',
    'word:어리다': 'word:어리다#幼',
    'word:유학': 'word:유학#留',
    'word:인사': 'word:인사#事',
    'word:장': 'word:장#張',
    'word:적다': 'word:적다#少',
    'word:크다': 'word:크다#大',
    'word:팬': 'word:팬#迷',
    'word:해': 'word:해#日',
    // 2026-11-30 第 12 批：補低頻同形意思（感嘆詞、副詞），現有卡加上 sense。
    'word:도로': 'word:도로#路',
    'word:뭐': 'word:뭐#什',
    'word:보다': 'word:보다#看',
    'word:아이': 'word:아이#童',
    'word:어디': 'word:어디#哪',
  };
}
