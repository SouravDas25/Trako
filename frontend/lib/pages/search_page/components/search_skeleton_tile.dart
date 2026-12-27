import 'package:flutter/material.dart';

/// Has the shape of a result, while the results are loading.
class SearchSkeletonTile extends StatelessWidget {
  const SearchSkeletonTile({super.key});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).dividerColor.withOpacity(0.1);
    Widget line({required double height, double? width, EdgeInsets? margin}) =>
        Container(
          height: height,
          width: width,
          margin: margin,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(4),
          ),
        );
    return Padding(
      padding: const EdgeInsets.all(12.0),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                line(
                  height: 14,
                  width: double.infinity,
                  margin: const EdgeInsets.only(right: 100),
                ),
                const SizedBox(height: 6),
                line(height: 11, width: 150),
              ],
            ),
          ),
          const SizedBox(width: 8),
          line(height: 14, width: 60),
        ],
      ),
    );
  }
}
