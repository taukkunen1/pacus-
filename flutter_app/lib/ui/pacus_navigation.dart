import 'package:flutter/material.dart';

import '../brand.dart';
import 'pacus_theme_menu.dart';

class PacusNavItem {
  const PacusNavItem(this.label, this.icon, {this.badge = 0});
  final String label;
  final IconData icon;
  final int badge;

  Widget buildIcon() => badge <= 0 ? Icon(icon) : Badge(
    label: Text(badge > 99 ? '99+' : badge.toString()),
    child: Icon(icon),
  );
}

/// The same destinations and theme menu are used on every authenticated screen.
/// Keep small screens at four destinations, with a scrollable secondary menu.
class PacusNavigation extends StatelessWidget {
  const PacusNavigation({super.key, required this.items, required this.index,
    required this.onSelected, required this.themeMode, required this.onThemeChanged,
    required this.body});
  final List<PacusNavItem> items;
  final int index;
  final ValueChanged<int> onSelected;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;
  final Widget body;

  Future<void> _showMore(BuildContext context, List<int> rest) async {
    final selected = await showModalBottomSheet<int>(
      context: context, showDragHandle: true, isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .68),
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              Padding(padding: const EdgeInsets.all(12),
                child: Text('Mais opções', style: Theme.of(context).textTheme.titleLarge)),
              for (final i in rest)
                ListTile(
                  key: ValueKey('nav-more-${items[i].label}'),
                  leading: items[i].buildIcon(), title: Text(items[i].label),
                  selected: i == index, selectedTileColor: Theme.of(context).colorScheme.primaryContainer,
                  minTileHeight: 56,
                  trailing: i == index ? const Icon(Icons.check_rounded) : null,
                  onTap: () => Navigator.pop(context, i),
                ),
            ]),
        ),
      ),
    );
    if (selected != null && context.mounted) onSelected(selected);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
    final wide = constraints.maxWidth >= 900 && constraints.maxHeight >= 680 &&
        MediaQuery.textScalerOf(context).scale(1) <= 1.3;
    if (wide) {
      return Scaffold(body: Row(children: [
        NavigationRail(
          leading: Padding(padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const PacusBrand(showName: false),
              const SizedBox(height: 10),
              PacusThemeMenu(themeMode: themeMode, onChanged: onThemeChanged),
            ])),
          selectedIndex: index, onDestinationSelected: onSelected,
          labelType: NavigationRailLabelType.all, minWidth: 108,
          destinations: [for (final item in items) NavigationRailDestination(
            icon: item.buildIcon(), label: Text(item.label),
          )],
        ),
        const VerticalDivider(width: 1),
        Expanded(child: body),
      ]));
    }
    final primary = <int>[
      for (var i = 0; i < items.length; i++)
        if (const {'Hoje','Chat','Pontos e Loja'}.contains(items[i].label)) i,
    ];
    final rest = [for (var i = 0; i < items.length; i++) if (!primary.contains(i)) i];
    final selected = primary.indexOf(index);
    return Scaffold(
      body: Column(children: [
        SafeArea(bottom: false, child: Row(mainAxisAlignment: MainAxisAlignment.end,
          children: [PacusThemeMenu(themeMode: themeMode, onChanged: onThemeChanged, compact: true)])),
        Expanded(child: body),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selected >= 0 ? selected : primary.length,
        labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
        onDestinationSelected: (i) {
          if (i == primary.length) {
            _showMore(context, rest);
          } else {
            onSelected(primary[i]);
          }
        },
        destinations: [
          for (final i in primary) NavigationDestination(
            key: ValueKey('nav-${items[i].label}'),
            icon: items[i].buildIcon(),
            label: items[i].label == 'Pontos e Loja' ? 'Loja' : items[i].label,
            tooltip: items[i].label,
          ),
          const NavigationDestination(key: ValueKey('nav-more'), icon: Icon(Icons.more_horiz), label: 'Mais'),
        ],
      ),
    );
  });
}
