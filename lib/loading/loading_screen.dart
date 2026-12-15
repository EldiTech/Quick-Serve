import 'package:material_ui/material_ui.dart';

import '../theme/brand.dart';
import '../widgets/brand_progress_bar.dart';
import '../widgets/loading_label.dart';
import '../widgets/brush_backdrop.dart';
import '../widgets/plate_loader.dart';

/// Full-screen, on-brand loading state for use between screens: the "Q"
/// mark on a paper plate, twinkling sparkles, a progress bar and a
/// ticking label. Leave [progress] null when the wait has no known length.
class LoadingScreen extends StatelessWidget {
  const LoadingScreen({super.key, this.message = 'Loading', this.progress});

  final String message;

  /// 0..1, or null for an indeterminate bar.
  final double? progress;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Brand.paper,
      body: Stack(
        children: [
          const Positioned.fill(child: BrushBackdrop()),
          SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Semantics(
                      label: 'QuickServe',
                      image: true,
                      child: const PlateLoader(),
                    ),
                    const SizedBox(height: 32),
                    LoadingLabel(
                      text: message,
                      style: Brand.text(20, weight: 800, color: Brand.navy),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: 220,
                      child: BrandProgressBar(
                        value: progress,
                        height: 18,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
