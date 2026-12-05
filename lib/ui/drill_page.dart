import 'package:flutter/material.dart';

import '../data/catalog.dart';
import '../data/content_models.dart';
import '../logic/srs.dart';
import '../state/app_state.dart';
import '../util/format.dart';
import 'app_scope.dart';
import 'speak_button.dart';
import 'theme.dart';
import 'widgets.dart';

/// 打開句型替換練習的列表。
void openDrills(BuildContext context) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const DrillListPage()),
  );
}

/// 句型替換練習列表：每組顯示句型與狀態；還沒學過需要的文法時不能點，並說明要先學什麼。
class DrillListPage extends StatelessWidget {
  const DrillListPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;

    return Scaffold(
      appBar: AppBar(title: const Text('句型替換練習')),
      body: SafeArea(
        child: PageBody(
          children: <Widget>[
            Text(
              '固定一個句型，每一步改一兩個地方（換詞、加時間、改否定或問句）。'
              '先看中文，自己出聲說出整句韓文，再看答案。',
              style: theme.textTheme.bodyMedium?.copyWith(color: muted, height: 1.5),
            ),
            const SizedBox(height: 16),
            for (final drill in Catalog.drills) ...<Widget>[
              _DrillTile(drill: drill, status: _statusOf(state, drill)),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
  }

  static String _statusOf(AppState state, PatternDrill drill) {
    final missing = state.missingPointsOf(drill);
    if (missing.isNotEmpty) {
      return '要先學：${missing.map((p) => p.title).join('、')}';
    }
    if (state.isNewDrill(drill.id)) {
      return '還沒練過';
    }
    if (state.isDrillDue(drill.id)) {
      return '到期，可以複習';
    }
    final at = state.drillAvailableAt(drill.id);
    if (at == null) {
      return '';
    }
    return at.hour == 0 && at.minute == 0
        ? '下次複習：${formatDate(at)} 起'
        : '下次複習：${formatDateTime(at)} 之後';
  }
}

class _DrillTile extends StatelessWidget {
  const _DrillTile({required this.drill, required this.status});

  final PatternDrill drill;
  final String status;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final unlocked = state.isDrillUnlocked(drill);
    return SectionCard(
      onTap: unlocked
          ? () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => DrillSessionPage(drill: drill),
                ),
              )
          : null,
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(drill.title, style: theme.textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(drill.frame, style: hangulStyle(18)),
                const SizedBox(height: 4),
                Text(
                  status,
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ],
            ),
          ),
          Icon(
            unlocked ? Icons.chevron_right : Icons.lock_outline,
            color: muted,
          ),
        ],
      ),
    );
  }
}

/// 一組句型替換練習：一步一步說，全部說完後整組自評一次。
class DrillSessionPage extends StatefulWidget {
  const DrillSessionPage({super.key, required this.drill});

  final PatternDrill drill;

  @override
  State<DrillSessionPage> createState() => _DrillSessionPageState();
}

class _DrillSessionPageState extends State<DrillSessionPage> {
  int _step = 0;
  bool _revealed = false;

  /// 這次打開頁面後評的結果；不為 null 代表已經評過。
  ReviewRating? _rated;

  /// 只練習、不評分：評過之後「從頭再練一次」，或打開時這組還沒到期
  /// （還沒到期就重評會把間隔拉得太長）。
  bool _extra = false;

  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      final state = AppScope.of(context);
      final id = widget.drill.id;
      _extra = !state.isNewDrill(id) && !state.isDrillDue(id);
      _initialized = true;
    }
  }

  /// 額外練習已經練完。
  bool get _extraDone => _extra && _allStepsDone;

  List<DrillStep> get _steps => widget.drill.steps;

  bool get _allStepsDone => _step >= _steps.length;

  void _next() {
    setState(() {
      _step++;
      _revealed = false;
    });
  }

  void _rate(ReviewRating rating) {
    if (_rated != null || !_allStepsDone) {
      return;
    }
    AppScope.of(context).rateDrill(widget.drill.id, rating);
    setState(() => _rated = rating);
  }

  void _again() {
    setState(() {
      _step = 0;
      _revealed = false;
      _extra = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (_extraDone || (_rated != null && !_extra)) {
      body = _finished(context);
    } else if (_allStepsDone) {
      body = _rating(context);
    } else {
      body = _stepView(context);
    }
    return Scaffold(
      appBar: AppBar(title: Text('句型練習・${widget.drill.title}')),
      body: SafeArea(child: body),
    );
  }

  Widget _stepView(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final step = _steps[_step];
    final previous = _step == 0 ? null : _steps[_step - 1];
    final isLast = _step == _steps.length - 1;

    return PageBody(
      children: <Widget>[
        Text(
          '第 ${_step + 1} / ${_steps.length} 步・${step.change}',
          style: theme.textTheme.bodyMedium?.copyWith(color: muted),
        ),
        if (_extra && _rated == null) ...<Widget>[
          const SizedBox(height: 4),
          Text(
            '這組還沒到期：這次只練習，不評分，下次複習時間不變。',
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ],
        const SizedBox(height: 4),
        Text('句型：${widget.drill.frame}', style: hangulStyle(16, color: muted)),
        const SizedBox(height: 12),
        if (previous != null) ...<Widget>[
          Text(
            '上一句（在這句上改）',
            style: theme.textTheme.labelMedium?.copyWith(color: muted),
          ),
          const SizedBox(height: 2),
          Text(previous.ko, style: hangulStyle(18, color: muted)),
          const SizedBox(height: 12),
        ],
        SectionCard(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
          child: Column(
            children: <Widget>[
              Text(
                '用韓文說出這句話（出聲說完整句）',
                style: theme.textTheme.labelMedium?.copyWith(color: muted),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                step.zh,
                style: theme.textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              if (_revealed) ...<Widget>[
                const SizedBox(height: 24),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        step.ko,
                        style: hangulStyle(26),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(width: 4),
                    SpeakButton(text: step.ko, tooltip: '朗讀句子'),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '對照看看哪裡不一樣，再大聲念一遍正確的句子。',
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  textAlign: TextAlign.center,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (_revealed)
          FilledButton(
            onPressed: _next,
            child: Text(isLast ? (_extra ? '說完了' : '說完了，評這一組') : '下一步'),
          )
        else
          FilledButton(
            onPressed: () => setState(() => _revealed = true),
            child: const Text('顯示韓文'),
          ),
      ],
    );
  }

  Widget _rating(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return PageBody(
      children: <Widget>[
        Text('這一組說得怎麼樣？', style: theme.textTheme.titleMedium),
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            for (final rating in ReviewRating.values) ...<Widget>[
              Expanded(
                child: FilledButton.tonal(
                  onPressed: () => _rate(rating),
                  child: Text(rating.label),
                ),
              ),
              if (rating != ReviewRating.values.last) const SizedBox(width: 8),
            ],
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '不熟悉：有兩步以上說不出來或說錯（10 分鐘後可以再練）\n'
          '普通：大致說得出來，有一兩個地方要想或說錯\n'
          '熟悉：每一步都很快說出完整、正確的句子',
          style: theme.textTheme.bodySmall?.copyWith(color: muted, height: 1.5),
        ),
      ],
    );
  }

  Widget _finished(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final at = state.drillAvailableAt(widget.drill.id);
    return PageBody(
      children: <Widget>[
        SectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                !_extraDone
                    ? '這一組練完了（評為「${_rated!.label}」）。'
                    : _rated != null
                        ? '額外練習完成（不重新評分，排程沿用剛才的「${_rated!.label}」）。'
                        : '額外練習完成（還沒到期，不評分，下次複習時間不變）。',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(
                at == null
                    ? '沒有排定的下次複習。'
                    : at.hour == 0 && at.minute == 0
                        ? '下次 ${formatDate(at)} 起可以複習。'
                        : '下次預計在 ${formatDateTime(at)} 之後可以複習。',
                style: theme.textTheme.bodyMedium?.copyWith(color: muted),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  FilledButton.tonal(
                    onPressed: _again,
                    child: const Text('從頭再練一次'),
                  ),
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('回到列表'),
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
