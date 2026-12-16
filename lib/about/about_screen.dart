import 'package:material_ui/material_ui.dart';

import '../theme/brand.dart';
import '../widgets/page_parts.dart';

/// What QuickServe is, and the app version, on the About QuickServe page.
/// Same look as Home: the logo, a big heading with spark ticks, a faint
/// chef's hat, a fading rule and soft cards, on the paper background.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  /// Keep in step with `version` in pubspec.yaml.
  static const version = '1.0.0';

  @override
  Widget build(BuildContext context) {
    return PageFrame(
      watermark: true,
      child: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              const PageHeader(
                title: 'About us',
                subtitle: 'One system. Multiple stores.\nFaster service.',
              ),
              const SectionHeading('Why QuickServe'),
              const _InfoCard(
                icon: Icons.storefront_rounded,
                title: 'Many stores, one app',
                subtitle: 'Browse every store and order from one place.',
              ),
              const _InfoCard(
                icon: Icons.bolt_rounded,
                title: 'Faster service',
                subtitle: 'Order ahead and spend less time waiting.',
              ),
              const _InfoCard(
                icon: Icons.info_rounded,
                title: 'Version',
                trailing: _VersionPill(version),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
      child: SoftCard(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            IconDisc(icon, size: 52),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Brand.text(17, weight: 900, color: Brand.navy),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: Brand.text(
                        15,
                        weight: 500,
                        color: Brand.slate,
                        height: 1.3,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

/// The version number in a small outlined pill, like the Guest pill on Home.
class _VersionPill extends StatelessWidget {
  const _VersionPill(this.version);

  final String version;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: ShapeDecoration(
        shape: const StadiumBorder(
          side: BorderSide(color: Brand.navy, width: 2),
        ),
        color: Brand.paperLight.withValues(alpha: 0.6),
      ),
      child: Text(
        version,
        style: Brand.text(16, weight: 900, color: Brand.navy),
      ),
    );
  }
}
