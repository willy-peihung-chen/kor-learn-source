import 'package:flutter/material.dart';

import '../data/catalog.dart';
import '../data/content_models.dart';
import 'theme.dart';

/// 「同形字（寫法一樣、意思不同）：另有 분「位（敬稱）」」一行，提醒同一個寫法還有別的意思；
/// 沒有同形字時不顯示任何東西。
class HomographLine extends StatelessWidget {
  const HomographLine({super.key, required this.word, this.center = false});

  final WordItem word;

  /// 複習卡置中顯示；單字列表、辭典靠左。
  final bool center;

  @override
  Widget build(BuildContext context) {
    final others = Catalog.homographsOf(word);
    if (others.isEmpty) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text.rich(
        TextSpan(
          style: style,
          children: <InlineSpan>[
            const TextSpan(text: '同形字（寫法一樣、意思不同）：另有 '),
            for (var i = 0; i < others.length; i++) ...<InlineSpan>[
              if (i > 0) const TextSpan(text: '、'),
              TextSpan(text: others[i].hangul, style: hangulStyle(14)),
              TextSpan(text: '「${others[i].meaning}」'),
            ],
          ],
        ),
        textAlign: center ? TextAlign.center : TextAlign.start,
      ),
    );
  }
}
