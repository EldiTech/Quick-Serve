import 'package:material_ui/material_ui.dart';

import '../widgets/page_parts.dart';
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
      builder: (context, stores) {
        final count = stores.length;
        return PageFrame(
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
                      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 220,
                        mainAxisSpacing: 14,
                        crossAxisSpacing: 14,
                        // The logo's room plus four lines of text (name,
                        // category, Open/Closed, hours), which grow with
                        // the phone's text size.
                        mainAxisExtent:
                            118 + MediaQuery.textScalerOf(context).scale(92),
                      ),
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
