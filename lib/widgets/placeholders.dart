import 'package:material_ui/material_ui.dart';

import 'page_parts.dart';
import 'skeleton.dart';
import 'store_card.dart';

/// A [StoreCard] while the stores load: the same card and padding, with a
/// block for the logo, then the name and the category.
class StoreCardSkeleton extends StatelessWidget {
  const StoreCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) => const Shimmer(
    child: Card(
      child: Padding(
        padding: EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Bone(height: double.infinity, radius: 16)),
            SizedBox(height: 10),
            Bone(width: 104, height: 16),
            SizedBox(height: 8),
            Bone(width: 72, height: 12),
          ],
        ),
      ),
    ),
  );
}

/// Home's "Popular stores" row while the stores load: placeholder cards as
/// wide, as far apart and exactly as tall as the real row.
class StoreRowSkeleton extends StatelessWidget {
  const StoreRowSkeleton({super.key});

  @override
  Widget build(BuildContext context) => SizedBox(
    height: StoreCard.rowHeight(context),
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 20),
      itemCount: 3,
      separatorBuilder: (_, _) => const SizedBox(width: 12),
      itemBuilder: (_, _) =>
          const SizedBox(width: 164, child: StoreCardSkeleton()),
    ),
  );
}

/// The Stores tab while the stores load: its header, with a placeholder
/// where the count goes, over a grid of placeholder cards.
class StoresPageSkeleton extends StatelessWidget {
  const StoresPageSkeleton({super.key});

  @override
  Widget build(BuildContext context) => PageFrame(
    child: CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: PageHeader(
            title: 'Stores',
            subtitle: '',
            // As tall as the line it stands for, so nothing moves when the
            // count arrives.
            subtitleChild: SizedBox(
              height: MediaQuery.textScalerOf(context).scale(19 * 1.3),
              child: const Align(
                alignment: Alignment.centerLeft,
                child: Shimmer(child: Bone(width: 150, height: 14)),
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
          sliver: SliverGrid.builder(
            gridDelegate: storeGridDelegate(context),
            itemCount: 6,
            itemBuilder: (_, _) => const StoreCardSkeleton(),
          ),
        ),
      ],
    ),
  );
}

/// A store's menu while it loads: rows shaped like its products, a picture
/// block, then the name, a line of description and the price.
class MenuSkeleton extends StatelessWidget {
  const MenuSkeleton({super.key, this.rows = 4});

  final int rows;

  @override
  Widget build(BuildContext context) => Shimmer(
    child: Column(
      children: [for (var i = 0; i < rows; i++) const _ProductRowBones()],
    ),
  );
}

class _ProductRowBones extends StatelessWidget {
  const _ProductRowBones();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.only(bottom: 12),
    child: Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Bone(width: 78, height: 78, radius: 18),
            SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(height: 2),
                  Bone(width: 150, height: 17),
                  SizedBox(height: 10),
                  Bone(height: 12),
                  SizedBox(height: 6),
                  Bone(width: 110, height: 12),
                  SizedBox(height: 12),
                  Bone(width: 60, height: 16),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
