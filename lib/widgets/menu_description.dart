import 'package:material_ui/material_ui.dart';

import '../theme/brand.dart';

/// A product's description: a sentence, or a dotted list when it is
/// "•"-separated (a package's dishes).
class MenuDescription extends StatelessWidget {
  const MenuDescription(this.text, {super.key, this.large = false});

  final String text;

  /// The bigger, darker size used in the sheet.
  final bool large;

  /// The items of a "•"-separated list, or null when [text] is one sentence.
  static List<String>? items(String text) {
    final parts = [
      for (final p in text.split('•'))
        if (p.trim().isNotEmpty) p.trim(),
    ];
    return parts.length > 1 ? parts : null;
  }

  @override
  Widget build(BuildContext context) {
    final style = large
        ? Brand.text(16, weight: 600, color: Brand.ink, height: 1.35)
        : Brand.text(14, weight: 500, color: Brand.slate, height: 1.3);
    final list = items(text);
    if (list == null) return Text(text, style: style);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final item in list)
          Padding(
            padding: EdgeInsets.only(bottom: large ? 8 : 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // A small dot, set on the first line's middle.
                Padding(
                  padding: EdgeInsets.only(
                    top: large ? 8 : 7,
                    right: large ? 12 : 8,
                  ),
                  child: Container(
                    width: large ? 6 : 5,
                    height: large ? 6 : 5,
                    decoration: const BoxDecoration(
                      color: Brand.bun,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Expanded(child: Text(item, style: style)),
              ],
            ),
          ),
      ],
    );
  }
}
