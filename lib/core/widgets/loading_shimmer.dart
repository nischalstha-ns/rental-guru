import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';

/// A reusable shimmer placeholder for loading lists/cards.
///
/// Accessibility: the animated blocks are decorative, so they are excluded
/// from semantics and replaced by one polite "Loading…" live region.
/// When the user has animations disabled (system setting), plain static
/// blocks are shown instead of the moving shimmer.
class LoadingShimmer extends StatelessWidget {
  final int itemCount;
  final double height;
  final bool fullWidth;

  const LoadingShimmer({
    super.key,
    this.itemCount = 5,
    this.height = 80,
    this.fullWidth = false,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      liveRegion: true,
      label: 'Loading…',
      child: ExcludeSemantics(
        child: ListView.separated(
          physics: const NeverScrollableScrollPhysics(),
          itemCount: itemCount,
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (_, index) {
            final block = Container(
              height: height,
              width: double.infinity,
              decoration: BoxDecoration(
                color: cs.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(12),
              ),
            );
            if (reduceMotion) return block;
            return Shimmer.fromColors(
              baseColor: cs.surfaceContainerHigh,
              highlightColor: cs.surfaceContainerHighest,
              child: block,
            );
          },
        ),
      ),
    );
  }
}
