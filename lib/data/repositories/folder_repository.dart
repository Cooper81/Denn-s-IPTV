import 'dart:convert';

import '../database/app_database.dart';
import 'settings_repository.dart';

/// Eigener Ordner mit Favoriten, zum Beispiel „Sport“ oder „Kinder“.
class FavoriteFolder {
  const FavoriteFolder({
    required this.id,
    required this.name,
    required this.kind,
    this.entries = const {},
    this.custom = false,
  });

  /// Die Bereiche, für die es Ordner gibt.
  static const kinds = [MediaKind.live, MediaKind.movie, MediaKind.series];

  final String id;
  final String name;

  /// Ein Ordner gehört zu Live-TV, zu den Filmen oder zu den Serien und
  /// erscheint nur dort.
  final MediaKind kind;

  /// Einträge als "live:12", "movie:5" oder "series:7", in der Reihenfolge, in
  /// der sie angelegt oder angeordnet wurden.
  final Set<String> entries;

  /// Ob die Reihenfolge von Hand angeordnet wurde. Nur dann gilt sie in der
  /// Anzeige, sonst bleibt es bei der gewählten Sortierung.
  final bool custom;

  static String key(MediaKind kind, int itemId) => '${kind.name}:$itemId';

  bool contains(MediaKind kind, int itemId) =>
      entries.contains(key(kind, itemId));

  /// Kennungen aller Einträge eines Bereichs.
  List<int> idsOf(MediaKind kind) => [
    for (final entry in entries)
      if (entry.startsWith('${kind.name}:'))
        ?int.tryParse(entry.substring(kind.name.length + 1)),
  ];

  /// Bringt [items] in die angeordnete Reihenfolge. Ohne eigene Anordnung
  /// bleibt die Liste, wie sie ist. Unbekannte Einträge kommen ans Ende.
  List<T> arranged<T>(Iterable<T> items, MediaKind kind, int Function(T) idOf) {
    if (!custom) return items.toList();
    final position = {for (final (index, id) in idsOf(kind).indexed) id: index};
    return items.toList()..sort(
      (a, b) => (position[idOf(a)] ?? position.length).compareTo(
        position[idOf(b)] ?? position.length,
      ),
    );
  }

  FavoriteFolder copyWith({String? name, Set<String>? entries, bool? custom}) =>
      FavoriteFolder(
        id: id,
        name: name ?? this.name,
        kind: kind,
        entries: entries ?? this.entries,
        custom: custom ?? this.custom,
      );

  Map<String, Object> toJson() => {
    'id': id,
    'name': name,
    'kind': kind.name,
    'entries': entries.toList(),
    if (custom) 'custom': true,
  };

  /// Liest einen gespeicherten Ordner. Ordner aus früheren Versionen hatten
  /// keinen Bereich und konnten alles enthalten: Sie werden je Bereich
  /// aufgeteilt, ein leerer gehört zu Live-TV.
  static List<FavoriteFolder> listFromJson(Object? json) {
    if (json is! Map) return const [];
    final id = json['id'];
    final name = json['name'];
    if (id is! String || name is! String || name.trim().isEmpty) {
      return const [];
    }
    final entries = <String>[
      if (json['entries'] case final List list)
        for (final entry in list)
          if (entry is String) entry,
    ];
    FavoriteFolder folder(String id, MediaKind kind, Iterable<String> items) =>
        FavoriteFolder(
          id: id,
          name: name,
          kind: kind,
          entries: {...items},
          custom: json['custom'] == true,
        );
    final stored = kinds.asNameMap()[json['kind']];
    if (stored != null) return [folder(id, stored, entries)];
    final parts = [
      for (final kind in kinds)
        (kind, entries.where((e) => e.startsWith('${kind.name}:')).toList()),
    ].where((part) => part.$2.isNotEmpty).toList();
    if (parts.isEmpty) return [folder(id, MediaKind.live, const [])];
    // Die Kennungen bleiben bei jedem Lesen gleich.
    return [
      for (final (index, (kind, items)) in parts.indexed)
        folder(index == 0 ? id : '$id-${kind.name}', kind, items),
    ];
  }
}

/// Ordner eines Profils. Sie liegen als Text in den Einstellungen, eine eigene
/// Tabelle brauchen so wenige Einträge nicht.
class FolderRepository {
  FolderRepository(this._settings, this.profileId);

  final SettingsRepository _settings;
  final int profileId;

  String get _key => 'folders.$profileId';

  Future<List<FavoriteFolder>> read() async {
    final text = (await _settings.readAll())[_key];
    if (text == null) return const [];
    try {
      final json = jsonDecode(text);
      return [
        if (json is List)
          for (final item in json) ...FavoriteFolder.listFromJson(item),
      ];
    } on FormatException {
      return const [];
    }
  }

  Future<void> _write(List<FavoriteFolder> folders) => _settings.write(
    _key,
    folders.isEmpty
        ? null
        : jsonEncode([for (final folder in folders) folder.toJson()]),
  );

  Future<FavoriteFolder> create(String name, MediaKind kind) async {
    final folders = await read();
    final trimmed = name.trim();
    final existing = folders
        .where((f) => f.name == trimmed && f.kind == kind)
        .firstOrNull;
    if (existing != null) return existing;
    // Die Uhr ist nicht überall fein genug, die Kennung muss aber einmalig sein.
    var stamp = DateTime.now().microsecondsSinceEpoch;
    String idOf(int value) => value.toRadixString(36);
    while (folders.any((f) => f.id == idOf(stamp))) {
      stamp++;
    }
    final folder = FavoriteFolder(id: idOf(stamp), name: trimmed, kind: kind);
    await _write([...folders, folder]);
    return folder;
  }

  Future<void> rename(String id, String name) async => _write([
    for (final folder in await read())
      folder.id == id ? folder.copyWith(name: name.trim()) : folder,
  ]);

  Future<void> delete(String id) async => _write([
    for (final folder in await read())
      if (folder.id != id) folder,
  ]);

  /// Legt den Eintrag in den Ordner oder nimmt ihn heraus.
  Future<void> toggle(String id, MediaKind kind, int itemId) async {
    final key = FavoriteFolder.key(kind, itemId);
    await _write([
      for (final folder in await read())
        if (folder.id != id)
          folder
        else
          folder.copyWith(
            entries: folder.entries.contains(key)
                ? ({...folder.entries}..remove(key))
                : {...folder.entries, key},
          ),
    ]);
  }

  /// Nimmt den Eintrag aus [fromId] heraus und legt ihn in [toId].
  Future<void> move(
    String fromId,
    String toId,
    MediaKind kind,
    int itemId,
  ) async {
    if (fromId == toId) return;
    final key = FavoriteFolder.key(kind, itemId);
    await _write([
      for (final folder in await read())
        if (folder.id == fromId)
          folder.copyWith(entries: {...folder.entries}..remove(key))
        else if (folder.id == toId)
          folder.copyWith(entries: {...folder.entries, key})
        else
          folder,
    ]);
  }

  /// Setzt den Eintrag an die Stelle [index] der angezeigten Reihenfolge
  /// [shown] (Kennungen des Bereichs, so wie der Ordner sie gerade zeigt).
  /// Ab dann gilt die Anordnung des Ordners.
  Future<void> place(
    String id,
    MediaKind kind,
    int itemId,
    int index, {
    required List<int> shown,
  }) async {
    final folders = await read();
    final folder = folders.where((f) => f.id == id).firstOrNull;
    if (folder == null || !folder.contains(kind, itemId)) return;
    final order = [
      for (final shownId in shown)
        if (folder.contains(kind, shownId)) shownId,
      for (final other in folder.idsOf(kind))
        if (!shown.contains(other)) other,
    ]..remove(itemId);
    order.insert(index.clamp(0, order.length), itemId);
    final prefix = '${kind.name}:';
    await _write([
      for (final f in folders)
        if (f.id != id)
          f
        else
          f.copyWith(
            custom: true,
            entries: {
              for (final entry in f.entries)
                if (!entry.startsWith(prefix)) entry,
              for (final orderedId in order)
                FavoriteFolder.key(kind, orderedId),
            },
          ),
    ]);
  }

  /// Die Favoriten lassen sich wie ein Ordner anordnen. Unter dieser Kennung
  /// sprechen Liste und Dialog sie an.
  static const favorites = '*favoriten';

  String _orderKey(MediaKind kind) => 'favorder.$profileId.${kind.name}';

  /// Die selbst gewählte Reihenfolge der Favoriten, leer, wenn keine.
  Future<List<int>> favoriteOrder(MediaKind kind) async => [
    for (final text
        in ((await _settings.readAll())[_orderKey(kind)] ?? '').split(','))
      ?int.tryParse(text),
  ];

  Future<void> setFavoriteOrder(MediaKind kind, List<int> order) =>
      _settings.write(_orderKey(kind), order.isEmpty ? null : order.join(','));

  /// Setzt einen Favoriten an die Stelle [index] der angezeigten Reihenfolge.
  Future<void> placeFavorite(
    MediaKind kind,
    int itemId,
    int index, {
    required List<int> shown,
  }) async {
    final order = [
      ...shown,
      // Gerade nicht sichtbare behalten ihren Platz dahinter.
      for (final other in await favoriteOrder(kind))
        if (!shown.contains(other)) other,
    ]..remove(itemId);
    order.insert(index.clamp(0, order.length), itemId);
    await setFavoriteOrder(kind, order);
  }

  /// Fügt Ordner aus einer Sicherung hinzu. Gleichnamige werden zusammengelegt.
  Future<void> merge(List<FavoriteFolder> imported) async {
    // Kopie: Ohne gespeicherte Ordner ist die gelesene Liste unveränderlich.
    final folders = [...await read()];
    for (final item in imported) {
      final index = folders.indexWhere(
        (f) => f.name == item.name && f.kind == item.kind,
      );
      if (index < 0) {
        folders.add(
          FavoriteFolder(
            id: '${item.id}${folders.length}',
            name: item.name,
            kind: item.kind,
            entries: item.entries,
            custom: item.custom,
          ),
        );
      } else {
        folders[index] = folders[index].copyWith(
          entries: {...folders[index].entries, ...item.entries},
        );
      }
    }
    await _write(folders);
  }

  /// Ersetzt alle Ordner durch [imported].
  Future<void> replaceAll(List<FavoriteFolder> imported) => _write([
    for (final (index, item) in imported.indexed)
      FavoriteFolder(
        id: '${item.id}-$index',
        name: item.name,
        kind: item.kind,
        entries: item.entries,
        custom: item.custom,
      ),
  ]);
}

/// Bringt [items] in die Reihenfolge [order]. Ohne sie bleibt die Liste, wie
/// sie ist, Unbekannte kommen ans Ende.
List<T> inOrder<T>(Iterable<T> items, List<int> order, int Function(T) idOf) {
  if (order.isEmpty) return items.toList();
  final position = {for (final (index, id) in order.indexed) id: index};
  return items.toList()..sort(
    (a, b) => (position[idOf(a)] ?? order.length).compareTo(
      position[idOf(b)] ?? order.length,
    ),
  );
}

/// Sicherung aller Favoriten und Ordner eines Profils als Text.
class FavoritesBackup {
  const FavoritesBackup({
    this.favorites = const {},
    this.folders = const [],
    this.names = const {},
    this.ordered = const {},
  });

  /// Bereiche, deren Favoriten selbst angeordnet sind: Ihre Liste in
  /// [favorites] steht in dieser Reihenfolge.
  final Set<MediaKind> ordered;

  final Map<MediaKind, List<int>> favorites;
  final List<FavoriteFolder> folders;

  /// Name je Eintrag, Schlüssel wie in [FavoriteFolder.entries]. Damit lässt
  /// sich beim Einspielen über den Namen zuordnen.
  final Map<String, String> names;

  static const _kinds = [MediaKind.live, MediaKind.movie, MediaKind.series];

  /// Weder Favoriten noch Ordner.
  bool get isEmpty =>
      folders.isEmpty && favorites.values.every((ids) => ids.isEmpty);

  String toText() => const JsonEncoder.withIndent('  ').convert({
    'app': 'denns-iptv',
    'version': 1,
    'favorites': {
      for (final kind in _kinds) kind.name: favorites[kind] ?? const <int>[],
    },
    'folders': [for (final folder in folders) folder.toJson()],
    'names': names,
    'ordered': [for (final kind in ordered) kind.name],
  });

  /// `null`, wenn der Text keine Sicherung ist.
  static FavoritesBackup? parse(String text) {
    try {
      final json = jsonDecode(text);
      if (json is! Map || json['app'] != 'denns-iptv') return null;
      final favorites = <MediaKind, List<int>>{};
      if (json['favorites'] case final Map map) {
        for (final kind in _kinds) {
          if (map[kind.name] case final List list) {
            favorites[kind] = [
              for (final id in list)
                if (id is int) id,
            ];
          }
        }
      }
      return FavoritesBackup(
        favorites: favorites,
        ordered: {
          if (json['ordered'] case final List list)
            for (final kind in _kinds)
              if (list.contains(kind.name)) kind,
        },
        names: {
          if (json['names'] case final Map map)
            for (final MapEntry(:key, :value) in map.entries)
              if (key is String && value is String) key: value,
        },
        folders: [
          if (json['folders'] case final List list)
            for (final item in list) ...FavoriteFolder.listFromJson(item),
        ],
      );
    } on FormatException {
      return null;
    }
  }
}
