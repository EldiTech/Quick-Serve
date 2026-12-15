import 'package:material_ui/material_ui.dart';

import '../theme/brand.dart';

/// A section's heading on the store's screen ("New", "Coffee", "GCash"):
/// smaller than the customer pages' headings, for lists the owner scans.
class SideHeading extends StatelessWidget {
  const SideHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 22, 20, 10),
    child: Semantics(
      header: true,
      child: Text(text, style: Brand.text(20, weight: 900, color: Brand.navy)),
    ),
  );
}

/// One line of still text, such as while something loads.
class SideNote extends StatelessWidget {
  const SideNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: Brand.text(16, weight: 700, color: Brand.slate),
    ),
  );
}

/// Something didn't load: [message], and Try again.
class SideProblem extends StatelessWidget {
  const SideProblem({super.key, required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            message,
            textAlign: TextAlign.center,
            style: Brand.text(16, weight: 700, color: Brand.slate),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    ),
  );
}

/// A list's wait: today's [text], then [placeholder] shaped like the list.
class SideLoading extends StatelessWidget {
  const SideLoading({super.key, required this.text, required this.placeholder});

  final String text;
  final Widget placeholder;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.only(bottom: 32),
    children: [SideNote(text), const SizedBox(height: 12), placeholder],
  );
}
