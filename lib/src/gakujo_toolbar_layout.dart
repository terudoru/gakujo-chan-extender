part of 'gakujo_web_app.dart';

class GakujoToolbarLayout {
  GakujoToolbarLayout({
    required Iterable<String> toolbar,
    required Iterable<String> menu,
    required Map<String, GakujoToolbarLink> links,
  }) : links = Map.unmodifiable(links) {
    final known = {...labels.keys, ...links.keys};
    List<String> clean(Iterable<String> input, bool bar) {
      final seen = <String>{};
      return List.unmodifiable(
        input.where(
          (id) =>
              (known.contains(id) || id == (bar ? 'spacer' : 'divider')) &&
              (bar || id != 'menu') &&
              (id == 'divider' || id == 'spacer' || seen.add(id)),
        ),
      );
    }

    this.toolbar = clean(toolbar, true);
    this.menu = clean(menu, false);
  }
  final Map<String, GakujoToolbarLink> links;
  late final List<String> toolbar;
  late final List<String> menu;
  static const labels = <String, String>{
    'gpa': 'GPA',
    'navigation': '前後のページ',
    'reload': '再読み込み',
    'home': '学情のHOMEへ',
    'zoom': '表示倍率',
    'messageStars': 'スター付き連絡通知',
    'akiko': 'AKIKO（空き講義室検索・CIRCLE 運営の外部サービス）',
    'settings': '設定',
    'menu': 'メニュー',
    'notificationHistory': '通知履歴',
    'addFavorite': 'お気に入りに追加',
    'copyUrl': 'URLをコピー',
    'openExternal': '外部ブラウザで開く',
    'hidePersonalInfo': '個人情報を隠す',
    'discussions': 'Discussions',
  };
  String label(String id, {bool phone = false}) {
    if (phone && id == 'akiko') return 'AKIKO（空き講義室検索）';
    return links[id]?.label ??
        labels[id] ??
        (id == 'spacer' ? '伸縮スペース' : '区切り線');
  }
  String? get validationError =>
      toolbar.contains('settings') ||
          (toolbar.contains('menu') && menu.contains('settings'))
      ? null
      : '「設定」をツールバーに置くか、︙とメニュー内の「設定」を残してください';
  factory GakujoToolbarLayout.defaults([List<GakujoToolbarLink>? savedLinks]) {
    final links = <String, GakujoToolbarLink>{};
    for (final (i, link)
        in (savedLinks ?? GakujoToolbarLink.defaults).indexed) {
      var id = 'link:${link.destination?.name ?? i.toString()}';
      while (links.containsKey(id)) {
        id += '_';
      }
      links[id] = link;
    }
    return GakujoToolbarLayout(
      toolbar: const [
        'gpa',
        'spacer',
        'navigation',
        'reload',
        'home',
        'zoom',
        'messageStars',
        'akiko',
        'notificationHistory',
        'settings',
        'menu',
      ],
      menu: [
        ...links.keys,
        if (links.isNotEmpty) 'divider',
        'addFavorite',
        'messageStars',
        'copyUrl',
        'openExternal',
        'hidePersonalInfo',
        'divider',
        'reload',
        'discussions',
      ],
      links: links,
    );
  }
  // Older clients add unknown defaults when importing a synced layout.
  // Preserve these IDs as known, but never offer them as actions.
  static const _retired = {
    'hostedPlanner', 'coursePlanner', 'copyCoursePlanner', 'registrationAssist',
  };

  Map<String, Object> toJson() => {
    'version': 2,
    'known': [...labels.keys, ..._retired, ...links.keys],
    'toolbar': toolbar,
    'menu': menu,
    'links': {
      for (final entry in links.entries) entry.key: entry.value.toJson(),
    },
  };
  factory GakujoToolbarLayout.fromJson(Object? data) {
    if (data is List) {
      return GakujoToolbarLayout.defaults(
        data.map(GakujoToolbarLink._fromJson).nonNulls.toList(),
      );
    }
    if (data is! Map || (data['version'] != 1 && data['version'] != 2)) {
      return GakujoToolbarLayout.defaults();
    }
    final links = <String, GakujoToolbarLink>{};
    if (data['links'] case final Map values) {
      for (final entry in values.entries) {
        final link = GakujoToolbarLink._fromJson(entry.value);
        if (entry.key is String &&
            (entry.key as String).startsWith('link:') &&
            link != null) {
          links[entry.key as String] = link;
        }
      }
    }
    final defaults = GakujoToolbarLayout.defaults();
    final toolbar = data['toolbar'] is List
        ? (data['toolbar'] as List).whereType<String>().toList()
        : defaults.toolbar.toList();
    final menu = data['menu'] is List
        ? (data['menu'] as List).whereType<String>().toList()
        : defaults.menu.toList();
    final known = switch (data['known']) {
      final List ids when data['version'] == 2 =>
        ids.whereType<String>().toSet(),
      _ => {...labels.keys}
        ..removeAll(const {
          'notificationHistory',
          'discussions',
          'hidePersonalInfo',
        }),
    };
    toolbar.removeWhere(_retired.contains);
    // Only tidy dividers that would be stranded by the removed actions.
    for (var i = menu.length - 1; i >= 0; i--) {
      if (!_retired.contains(menu[i])) continue;
      menu.removeAt(i);
      final before = i > 0 && menu[i - 1] == 'divider';
      final after = i < menu.length && menu[i] == 'divider';
      if (after && (before || i == 0)) {
        menu.removeAt(i);
      } else if (before && i == menu.length) {
        menu.removeAt(i - 1);
        i--;
      }
    }
    final placed = {...toolbar, ...menu};
    void insertNewDefaults(List<String> items, List<String> defaultItems) {
      for (final (index, id) in defaultItems.indexed) {
        if (!labels.containsKey(id) ||
            known.contains(id) ||
            placed.contains(id)) {
          continue;
        }
        final next = defaultItems
            .skip(index + 1)
            .firstWhere(items.contains, orElse: () => '');
        final previous = defaultItems
            .take(index)
            .toList()
            .reversed
            .firstWhere(items.contains, orElse: () => '');
        items.insert(
          next.isNotEmpty
              ? items.indexOf(next)
              : previous.isNotEmpty
              ? items.lastIndexOf(previous) + 1
              : items.length,
          id,
        );
      }
    }

    insertNewDefaults(toolbar, defaults.toolbar);
    insertNewDefaults(menu, defaults.menu);
    return GakujoToolbarLayout(toolbar: toolbar, menu: menu, links: links);
  }
}
