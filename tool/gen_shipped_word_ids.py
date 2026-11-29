#!/usr/bin/env python3
"""更新 test/fixtures/shipped_word_ids.txt：已經上線過的單字 id 清單（只會增加，不會減少）。

用法（在專案根目錄）：
    python tool/gen_shipped_word_ids.py

為什麼要有這份清單：學習紀錄用單字 id（`word:韓文` 或 `word:韓文#sense`）記錄進度。
單字改了韓文寫法、被刪掉、或給現有單字加了 sense，舊 id 就不見了，使用者的進度會找不到字。
test/storage_test.dart 會檢查清單裡的每個 id 現在都還在單字庫，或已寫進
lib/storage/word_id_migrations.dart 的 renames。
每次新增單字後、部署前執行一次，把新的 id 記進去（清單只會增加）。
只用 Python 標準函式庫。
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import validate_content as v  # noqa: E402

PATH = os.path.join(v.ROOT, 'test', 'fixtures', 'shipped_word_ids.txt')


def main() -> int:
    current = {w.id for w in v.load_words()}
    old: set[str] = set()
    if os.path.exists(PATH):
        with open(PATH, encoding='utf-8') as f:
            old = {line.strip() for line in f if line.strip()}
    merged = sorted(old | current)
    os.makedirs(os.path.dirname(PATH), exist_ok=True)
    with open(PATH, 'w', encoding='utf-8', newline='\n') as f:
        f.write('\n'.join(merged) + '\n')
    print(f'已記錄 {len(merged)} 個單字 id（原本 {len(old)}，新增 {len(set(merged) - old)}）。')
    gone = sorted(old - current)
    if gone:
        print('注意：下面這些 id 以前上線過、現在單字庫裡沒有了；要確認 WordIdMigrations.renames 有對應：')
        for i in gone:
            print('  ', i)
    return 0


if __name__ == '__main__':
    sys.exit(main())
