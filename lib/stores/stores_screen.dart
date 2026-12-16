import 'package:material_ui/material_ui.dart';

import '../widgets/page_parts.dart';
import '../widgets/placeholders.dart';
import '../widgets/store_card.dart';
import 'store_repository.dart';

/// Stores tab: every available store in a grid.
class StoresScreen extends StatelessWidget {
  const StoresScreen({super.key});

  @override
  Widget build(BuildContext context) {
    // The empty state paints edge to edge (under the status bar), so the safe
    // area is applied only around the list itself.
    return StoresBuilder(
      fullScreen: true,
      placeholder: const StoresPageSkeleton(),
      builder: (context, stores) {
        final count = stores.length;
        return PageFrame(
          watermark: true,
          child: Stack(
            children: [
              CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: PageHeader(
                      title: 'Stores',
                      subtitle:
                          '$count ${count == 1 ? 'store' : 'stores'} available',
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
                    sliver: SliverGrid.builder(
                      gridDelegate: storeGridDelegate(context),
                      itemCount: count,
                      itemBuilder: (_, i) => StoreCard(store: stores[i]),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
