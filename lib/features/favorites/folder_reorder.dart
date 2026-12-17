import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/platform/device.dart';
import '../../core/theme/app_theme.dart';
import '../../data/database/app_database.dart';
import '../catalog/catalog_providers.dart';

/// Der Ordner, dessen Einträge sich gerade per Ziehen anordnen lassen. `null`
/// außerhalb eines Ordners und am Fernseher, wo es keine Maus oder Touch gibt.
final reorderFolderProvider = Provider.family<String?, MediaKind>((ref, kind) {
  if (ref.watch(isTvProvider)) return null;
  final filter = ref.watch(catalogFilterProvider(kind)).value;
  return filter is FolderItems ? filter.folderId : null;
});

/// Setzt [itemId] im Ordner an die Stelle [index]. [shown] sind die Kennungen
/// in der Reihenfolge, wie der Ordner sie gerade zeigt.
extension PlaceInFolder on WidgetRef {
  Future<void> placeInFolder(
    String folderId,
    MediaKind kind,
    int itemId,
    int index,
    List<int> shown,
  ) =>
      read(foldersProvider.notifier)
          .mutate((r) => r.place(folderId, kind, itemId, index, shown: shown));
}

/// Die drei kleinen Streifen am Ende eines Eintrags, an denen man zieht.
class DragHandleIcon extends StatelessWidget {
  const DragHandleIcon({super.key});

  @override
  Widget build(BuildContext context) => const MouseRegion(
    cursor: SystemMouseCursors.grab,
    child: Padding(
      padding: EdgeInsets.all(8),
      child: Icon(Icons.menu_rounded, size: 22, color: AppColors.textMuted),
    ),
  );
}
