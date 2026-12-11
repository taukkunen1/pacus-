import 'package:flutter/material.dart';

const pacusThemeModes = [
  ThemeMode.light, ThemeMode.dark, ThemeMode.system,
];

String pacusThemeLabel(ThemeMode mode) => switch (mode) {
  ThemeMode.light => 'Modo diurno',
  ThemeMode.dark => 'Modo noturno',
  ThemeMode.system => 'Seguir dispositivo',
};

IconData pacusThemeIcon(ThemeMode mode) => switch (mode) {
  ThemeMode.light => Icons.light_mode_outlined,
  ThemeMode.dark => Icons.dark_mode_outlined,
  ThemeMode.system => Icons.brightness_auto_outlined,
};

class PacusThemeMenu extends StatelessWidget {
  const PacusThemeMenu({super.key, required this.themeMode,
    required this.onChanged, this.compact = false});
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: compact ? scheme.surfaceContainerLow : Colors.transparent,
      borderRadius: BorderRadius.circular(24),
      child: PopupMenuButton<ThemeMode>(
        tooltip: 'Aparência',
        initialValue: themeMode,
        onSelected: onChanged,
        icon: Icon(pacusThemeIcon(themeMode)),
        itemBuilder: (_) => [
          for (final mode in pacusThemeModes)
            PopupMenuItem(
              value: mode,
              child: Row(children: [
                Icon(pacusThemeIcon(mode)),
                const SizedBox(width: 12),
                Expanded(child: Text(pacusThemeLabel(mode))),
                if (themeMode == mode) Icon(Icons.check_rounded, color: scheme.primary),
              ]),
            ),
        ],
      ),
    );
  }
}
