import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/brand.dart';

/// The page numbers to show beside the current one: the first, the last and
/// the neighbours of [page]. A null stands for a gap ("…").
List<int?> pageWindow(int page, int pages) {
  final wanted = {
    1,
    pages,
    page - 1,
    page,
    page + 1,
  }.where((n) => n >= 1 && n <= pages).toList()..sort();
  final out = <int?>[];
  for (final n in wanted) {
    if (out.isNotEmpty && n - out.last! > 1) out.add(null);
    out.add(n);
  }
  return out;
}

/// How many pages [total] items fill at [pageSize] a page (at least one).
int pageCount(int total, int pageSize) =>
    math.max(1, (total / pageSize).ceil());

/// The items on [page] (counted from 1; clamped to the pages there are).
List<T> pageOf<T>(List<T> items, int page, int pageSize) {
  final p = page.clamp(1, pageCount(items.length, pageSize));
  return items.skip((p - 1) * pageSize).take(pageSize).toList();
}

/// Page controls. Wide: `‹ 1 … 4 5 ›` with "Page 2 of 5 · Showing 11–20 of 42"
/// under it. On a phone the numbered row changes length from page to page and
/// wraps, so the buttons would jump under the thumb; there it is a fixed
/// stepper instead: `‹  Page 2 of 5  ›`, the arrows never move.
class PageControls extends StatelessWidget {
  const PageControls({
    super.key,
    required this.page,
    required this.pages,
    required this.total,
    required this.pageSize,
    required this.onGo,
    this.label = 'Menu pages',
    this.top = false,
  });

  final int page;
  final int pages;
  final int total;
  final int pageSize;
  final ValueChanged<int> onGo;

  /// What a screen reader calls the controls ("Menu pages").
  final String label;

  /// The copy above the list: its rule goes underneath instead of above.
  final bool top;

  @override
  Widget build(BuildContext context) {
    final first = (page - 1) * pageSize + 1;
    final last = math.min(total, page * pageSize);
    final previous = _RoundButton(
      tooltip: 'Previous page',
      onTap: page > 1 ? () => onGo(page - 1) : null,
      child: const Icon(Icons.chevron_left_rounded, size: 24),
    );
    final next = _RoundButton(
      tooltip: 'Next page',
      onTap: page < pages ? () => onGo(page + 1) : null,
      child: const Icon(Icons.chevron_right_rounded, size: 24),
    );
    final heading = Brand.text(14, weight: 800, color: Brand.navy);
    final detail = Brand.text(14, weight: 600, color: Brand.slate);
    final narrow = MediaQuery.sizeOf(context).width < 520;

    return Semantics(
      container: true,
      label: top ? '$label, top' : label,
      child: Column(
        children: [
          if (!top) const Divider(height: 28),
          if (narrow)
            Row(
              children: [
                previous,
                Expanded(
                  child: Semantics(
                    button: true,
                    label: 'Page $page of $pages. Choose a page',
                    excludeSemantics: true,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () async {
                        final picked = await _choosePage(
                          context,
                          page: page,
                          pages: pages,
                        );
                        if (picked != null && picked != page) onGo(picked);
                      },
                      child: SizedBox(
                        height: 48,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Page $page of $pages',
                                  style: Brand.text(
                                    17,
                                    weight: 800,
                                    color: Brand.navy,
                                  ),
                                ),
                                const SizedBox(width: 2),
                                const Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 22,
                                  color: Brand.navy,
                                ),
                              ],
                            ),
                            Text(
                              'Showing $first–$last of $total',
                              style: detail.copyWith(fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                next,
              ],
            )
          else ...[
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                previous,
                for (final n in pageWindow(page, pages))
                  if (n == null)
                    SizedBox(
                      width: 18,
                      child: Center(
                        child: Text(
                          '…',
                          style: Brand.text(
                            18,
                            weight: 800,
                            color: Brand.slate,
                          ),
                        ),
                      ),
                    )
                  else
                    _RoundButton(
                      tooltip: 'Page $n',
                      current: n == page,
                      onTap: n == page ? null : () => onGo(n),
                      child: Text('$n'),
                    ),
                next,
              ],
            ),
            const SizedBox(height: 12),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: 'Page $page of $pages', style: heading),
                  TextSpan(
                    text: ' · Showing $first–$last of $total',
                    style: detail,
                  ),
                ],
              ),
            ),
          ],
          if (top) const Divider(height: 28),
        ],
      ),
    );
  }
}

/// "Go to page": every page number in a sheet, the current one filled.
/// Completes with the page chosen, or null if dismissed.
Future<int?> _choosePage(
  BuildContext context, {
  required int page,
  required int pages,
}) {
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheet) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Go to page',
            style: Brand.text(22, weight: 800, color: Brand.navy),
          ),
          const SizedBox(height: 4),
          Text(
            'You are on page $page of $pages.',
            style: Brand.text(15, weight: 600, color: Brand.slate),
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (var n = 1; n <= pages; n++)
                _RoundButton(
                  tooltip: 'Go to page $n',
                  current: n == page,
                  onTap: () => Navigator.of(sheet).pop(n),
                  child: Text('$n'),
                ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// A round 44-point button: an arrow, or a page number (filled when it is
/// the current page).
class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.tooltip,
    required this.child,
    required this.onTap,
    this.current = false,
  });

  final String tooltip;
  final Widget child;
  final VoidCallback? onTap;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final ink = current
        ? Brand.paperLight
        : (enabled ? Brand.navy : Brand.mist);
    return Semantics(
      button: true,
      enabled: enabled || current,
      selected: current,
      label: tooltip,
      excludeSemantics: true,
      child: Tooltip(
        message: tooltip,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Material(
            color: current ? Brand.navy : Brand.paperLight,
            shape: CircleBorder(
              side: BorderSide(
                color: current
                    ? Brand.navy
                    : (enabled ? Brand.mist : Brand.paperDeep),
                width: 1.5,
              ),
            ),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: Center(
                child: DefaultTextStyle(
                  style: Brand.text(16, weight: 800, color: ink),
                  child: IconTheme(
                    data: IconThemeData(color: ink),
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
