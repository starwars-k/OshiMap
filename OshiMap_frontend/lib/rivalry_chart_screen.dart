// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';

class RivalryChartItem extends StatelessWidget {
  final Map<String, dynamic> item;
  final bool isOwnOshi;
  final Widget child;
  final VoidCallback? onOpenOwnOshipedia;

  const RivalryChartItem({
    super.key,
    required this.item,
    required this.isOwnOshi,
    required this.child,
    this.onOpenOwnOshipedia,
  });

  @override
  Widget build(BuildContext context) {
    if (!isOwnOshi) {
      return IgnorePointer(child: child);
    }
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onOpenOwnOshipedia,
      child: child,
    );
  }
}
