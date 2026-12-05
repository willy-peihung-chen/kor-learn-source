import 'package:flutter/material.dart';

import '../data/catalog.dart';
import '../logic/srs.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import 'app_scope.dart';
import 'speak_button.dart';
import 'theme.dart';
import 'widgets.dart';

/// 開始句子練習。
void openSentenceReview(BuildContext context) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const SentenceReviewPage()),
  );
}

/// 句子練習：先看中文句，自己出聲說出整句韓文，再翻開核對、大聲念一遍正確的句子，
/// 最後自評熟悉程度。句子來自已學過的文法點例句，排程規則和單字卡相同。
class SentenceReviewPage extends StatefulWidget {
  const SentenceReviewPage({super.key});

  @override
  State<SentenceReviewPage> createState() => _SentenceReviewPageState();
}

class _SentenceReviewPageState extends State<SentenceReviewPage> {
  ReviewRound _round = ReviewRound(const <String>[]);
  bool _initialized = false;
  bool _revealed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _round = ReviewRound(AppScope.of(context).buildSentenceQueue());
      _initialized = true;
    }
  }

  void _rate(int position, ReviewRating rating) {
    // 連按時只算第一下（避免評到還沒看過的下一張）。
    if (_round.isFinished || position != _round.position || !_revealed) {
      return;
    }
    AppScope.of(context).rateSentence(_round.idAt(_round.position), rating);
    setState(() {
      _round.rate(rating);
      _revealed = false;
    });
  }

  void _restart() {
    final state = AppScope.of(context);
    setState(() {
      _round = ReviewRound(state.buildSentenceQueue());
      _revealed = false;
    });
  }

  void _practiceWaiting() {
    final ids = AppScope.of(context).relearningSentenceIds;
    if (ids.isEmpty) {
      _restart();
      return;
    }
    setState(() {
      _round = ReviewRound(ids);
      _revealed = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('句子練習')),
      body: SafeArea(child: _body(context)),
    );
  }

  Widget _body(BuildContext context) {
    if (_round.isFinished) {
      return _finished(context);
    }
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;

    final index = _round.position;
    final id = _round.idAt(index);
    // 佇列裡的 id 都來自 AppState.sentenceCardIds（由 Catalog 的文法例句產生），一定找得到。
    final ref = Catalog.grammarExample(id)!;
    final example = ref.example;
    final isNew = state.isNewSentence(id);
    final isRetry = _round.isRetry(index);
    final shownPosition = _round.position;

    return PageBody(
      children: <Widget>[
        Text(
          '第 ${index + 1} / ${_round.length} 句・'
          '${isRetry ? '再練一次' : (isNew ? '新句子' : '複習')}',
          style: theme.textTheme.bodyMedium?.copyWith(color: muted),
        ),
        const SizedBox(height: 12),
        SectionCard(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Text(
                '用韓文說出這句話（出聲說完整句）',
                style: theme.textTheme.labelMedium?.copyWith(color: muted),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                example.zh,
                style: theme.textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Text(
                '提示：${ref.point.title}',
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
                textAlign: TextAlign.center,
              ),
              if (_revealed) ...<Widget>[
                const SizedBox(height: 24),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        example.plain,
                        style: hangulStyle(26),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(width: 4),
                    SpeakButton(text: example.plain, tooltip: '朗讀句子'),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '對照看看哪裡不一樣，再大聲念一遍正確的句子。\n'
                  '只是省略主詞、或用 저／나 等不同說法，意思和文法點都對就算說對。',
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  textAlign: TextAlign.center,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (_revealed) ...<Widget>[
          Row(
            children: <Widget>[
              for (final rating in ReviewRating.values) ...<Widget>[
                Expanded(
                  child: FilledButton.tonal(
                    onPressed: () => _rate(shownPosition, rating),
                    child: Text(rating.label),
                  ),
                ),
                if (rating != ReviewRating.values.last) const SizedBox(width: 8),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '不熟悉：說不出來，或助詞、語尾說錯（這一輪稍後再出現）\n'
            '普通：想了一下才說完整，或有小地方不確定\n'
            '熟悉：馬上說得出完整、正確的句子',
            style: theme.textTheme.bodySmall?.copyWith(color: muted, height: 1.5),
          ),
        ] else
          FilledButton(
            onPressed: () => setState(() => _revealed = true),
            child: const Text('顯示韓文'),
          ),
      ],
    );
  }

  Widget _finished(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;

    final hasMore = state.buildSentenceQueue().isNotEmpty;
    final waitingLeft = state.relearningSentenceIds.length;
    final nextDue = state.nextSentenceDueAt;
    final noSentences = state.sentenceCardIds.isEmpty;

    final String headline;
    if (noSentences) {
      headline = '還沒有可以練的句子。';
    } else if (_round.ratedCount > 0) {
      headline = '本輪完成，共練了 ${_round.wordCount} 句'
          '${_round.ratedCount > _round.wordCount ? '（答錯的重做過，共評 ${_round.ratedCount} 次）' : ''}。';
    } else if (waitingLeft > 0) {
      headline = '目前沒有到期的句子，但還有剛答錯的句子沒練完。';
    } else {
      headline = '目前沒有需要練的句子。';
    }

    final notes = <String>[
      if (noSentences)
        '句子來自已經學過的文法點。先到「課程」學一課文法（例如「基本句型：是、有與現在式」），'
            '學過的文法例句就會出現在這裡。',
      if (waitingLeft > 0)
        '還有 $waitingLeft 句剛答錯的在等 ${Srs.relearnDelay.inMinutes} 分鐘，'
            '不想等可以按「現在繼續練」。',
      if (!noSentences &&
          state.unseenSentenceCount > 0 &&
          state.newWordsPaused)
        '到期的單字卡太多，新句子先暫停；複習做完一些再練新句子。'
      else if (!noSentences &&
          state.unseenSentenceCount > 0 &&
          state.newSentencesLeftToday == 0)
        '今天的 ${AppState.newSentencesPerDay} 句新句子已經練完，'
            '還有 ${state.unseenSentenceCount} 句明天之後再開始。',
      if (!noSentences && state.unseenSentenceCount == 0 && !hasMore)
        '已學文法裡的句子都練過了；學新的文法課後會有新句子。',
    ];

    return PageBody(
      children: <Widget>[
        SectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(headline, style: theme.textTheme.titleMedium),
              for (final note in notes) ...<Widget>[
                const SizedBox(height: 8),
                Text(note, style: theme.textTheme.bodyMedium),
              ],
              if (!noSentences) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  nextDue == null
                      ? '沒有排定的下次練習。'
                      : nextDue.hour == 0 && nextDue.minute == 0
                          ? '下一句 ${formatDate(nextDue)} 起可以練。'
                          : '下一句預計在 ${formatDateTime(nextDue)} 之後到期。',
                  style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                ),
              ],
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  if (hasMore)
                    FilledButton(
                      onPressed: _restart,
                      child: const Text('再來一輪'),
                    ),
                  if (waitingLeft > 0)
                    FilledButton.tonal(
                      onPressed: _practiceWaiting,
                      child: const Text('現在繼續練'),
                    ),
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('返回'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
