import 'package:flutter/widgets.dart';

/// Moves focus to the first visible D-pad stop under [region]: the leftmost one
/// in the top row. Returns false when the region holds nothing focusable, so the
/// caller can keep focus somewhere sensible instead of losing it.
///
/// Spatial traversal cannot do this job when focus has to jump past other
/// controls (typed search to its results) or across sibling scopes.
bool focusFirstInRegion(FocusNode region) {
  // The region itself may be gone, e.g. a list replaced by an empty state.
  if (region.parent == null || !(region.context?.mounted ?? false)) {
    return false;
  }
  final regionRect = region.rect;
  FocusNode? first;
  for (final node in region.traversalDescendants) {
    if (node is FocusScopeNode || !(node.context?.mounted ?? false)) {
      continue;
    }
    final rect = node.rect;
    if (rect.isEmpty || !rect.isFinite) continue;
    // Lazy lists keep rows built above their viewport; skip those.
    if (rect.center.dy < regionRect.top) continue;
    if (first == null || _isBefore(rect, first.rect)) first = node;
  }
  if (first == null) return false;
  first.requestFocus();
  return true;
}

bool _isBefore(Rect a, Rect b) {
  // Controls of different heights still share a row when one's middle falls
  // within the other.
  final sameRow =
      (a.center.dy > b.top && a.center.dy < b.bottom) ||
      (b.center.dy > a.top && b.center.dy < a.bottom);
  return sameRow ? a.left < b.left : a.top < b.top;
}
