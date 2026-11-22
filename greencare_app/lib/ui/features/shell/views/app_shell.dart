import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/app_localizations.dart';
import '../../../core/icons/phosphor_icons.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/motion.dart';
import '../../../core/widgets/primitives.dart';
import '../../auth/view_models/session_view_model.dart';
import '../../dashboard/view_models/greenhouse_view_model.dart';
import '../../settings/view_models/settings_view_model.dart';
import '../../settings/views/settings_sheet.dart';

/// Adaptive non-Material shell: Floating Bento Command Sidebar on wide
/// viewports (> 760px) and Floating Liquid Glass Bottom Dock on mobile.
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<GreenhouseViewModel>().ensureLoaded();
    });
  }

  void _onSelect(int index) {
    widget.navigationShell.goBranch(
      index,
      initialLocation: index == widget.navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final ghVm = context.watch<GreenhouseViewModel>();
    final settings = context.watch<SettingsViewModel>();
    final session = context.watch<SessionViewModel>();
    final activeAlertCount = ghVm.activeAlerts.length;
    final coDanger = ghVm.greenhouse?.safety.coDanger == true;
    final currentIndex = widget.navigationShell.currentIndex;

    final navItems = [
      _NavEntry(
        label: l10n.navHome,
        icon: PhosphorIconsRegular.house,
        activeIcon: PhosphorIconsFill.house,
      ),
      _NavEntry(
        label: l10n.navControl,
        icon: PhosphorIconsRegular.slidersHorizontal,
        activeIcon: PhosphorIconsFill.slidersHorizontal,
      ),
      _NavEntry(
        label: l10n.navAssistant,
        icon: PhosphorIconsRegular.chatCircleDots,
        activeIcon: PhosphorIconsFill.chatCircleDots,
      ),
      _NavEntry(
        label: l10n.navDiagnose,
        icon: PhosphorIconsRegular.leaf,
        activeIcon: PhosphorIconsFill.leaf,
      ),
      _NavEntry(
        label: l10n.navAlerts,
        icon: PhosphorIconsRegular.bell,
        activeIcon: PhosphorIconsFill.bell,
        badgeCount: activeAlertCount,
        badgeCritical: coDanger,
      ),
    ];

    return Scaffold(
      backgroundColor: c.canvas,
      body: AmbientCanvas(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth > 760;
            final mainBody = Column(
              children: [
                if (ghVm.emergencyBannerVisible) _EmergencyCoBanner(vm: ghVm),
                Expanded(child: widget.navigationShell),
              ],
            );

            if (wide) {
              return SafeArea(
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        Gap.md,
                        Gap.md,
                        0,
                        Gap.md,
                      ),
                      child: _FloatingBentoSidebar(
                        items: navItems,
                        selectedIndex: currentIndex,
                        onSelect: _onSelect,
                        localeCode: settings.locale.languageCode,
                        isDark: Theme.of(context).brightness == Brightness.dark,
                        userName: session.user?.fullName ?? 'Yasmine Hadj',
                        initials: session.user?.initials ?? 'YH',
                        onToggleLocale: settings.toggleLocale,
                        onToggleTheme: () => settings.setThemeMode(
                          Theme.of(context).brightness == Brightness.dark
                              ? ThemeMode.light
                              : ThemeMode.dark,
                        ),
                        onOpenSettings: () => showSettingsSheet(context),
                      ),
                    ),
                    Expanded(child: mainBody),
                  ],
                ),
              );
            }

            return SafeArea(
              bottom: true,
              child: Column(
                children: [
                  Expanded(child: mainBody),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Gap.md,
                      Gap.xs,
                      Gap.md,
                      Gap.sm,
                    ),
                    child: _FloatingGlassDock(
                      items: navItems,
                      selectedIndex: currentIndex,
                      onSelect: _onSelect,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _NavEntry {
  const _NavEntry({
    required this.label,
    required this.icon,
    required this.activeIcon,
    this.badgeCount = 0,
    this.badgeCritical = false,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
  final int badgeCount;
  final bool badgeCritical;
}

class _FloatingBentoSidebar extends StatelessWidget {
  const _FloatingBentoSidebar({
    required this.items,
    required this.selectedIndex,
    required this.onSelect,
    required this.localeCode,
    required this.isDark,
    required this.userName,
    required this.initials,
    required this.onToggleLocale,
    required this.onToggleTheme,
    required this.onOpenSettings,
  });

  final List<_NavEntry> items;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final String localeCode;
  final bool isDark;
  final String userName;
  final String initials;
  final VoidCallback onToggleLocale;
  final VoidCallback onToggleTheme;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return Container(
      width: 236,
      decoration: BoxDecoration(
        color: c.surface.withValues(alpha: isDark ? 0.90 : 0.94),
        borderRadius: BorderRadius.circular(Radii.xl),
        border: Border.all(color: c.hairline),
        boxShadow: [
          BoxShadow(
            color: c.shadow,
            blurRadius: 32,
            offset: const Offset(0, 14),
            spreadRadius: -16,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Radii.xl),
        child: Padding(
          padding: const EdgeInsets.all(Gap.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Brand header
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: c.accentSoft,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: c.accent.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Icon(
                      PhosphorIconsRegular.plant,
                      size: 20,
                      color: c.accent,
                    ),
                  ),
                  const SizedBox(width: Gap.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l10n.appName, style: text.titleMedium),
                        Text(
                          'OS 2.4 · MQTT',
                          style: AppTheme.mono(
                            size: 10.5,
                            weight: FontWeight.w500,
                            color: c.inkFaint,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Gap.md),

              // Live ESP32 telemetry status chip
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: Gap.sm + 2,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: c.surfaceMuted,
                  borderRadius: BorderRadius.circular(Radii.md),
                  border: Border.all(color: c.hairline),
                ),
                child: Row(
                  children: [
                    LiveDot(color: c.accent, size: 6),
                    const SizedBox(width: Gap.sm),
                    Expanded(
                      child: Text(
                        'ESP32-S3 · LIVE',
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.mono(
                          size: 11,
                          weight: FontWeight.w600,
                          color: c.ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Gap.md),

              // Navigation items (scrollable guard for shorter heights like 600px)
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      for (var i = 0; i < items.length; i++) ...[
                        if (i > 0) const SizedBox(height: 4),
                        _CustomNavItem(
                          entry: items[i],
                          selected: selectedIndex == i,
                          onTap: () => onSelect(i),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              const SizedBox(height: Gap.sm),
              const Divider(height: 1),
              const SizedBox(height: Gap.sm),

              // Quick utility bar + Operator profile pill
              Row(
                children: [
                  Expanded(
                    child: Pressable(
                      onTap: onToggleLocale,
                      borderRadius: BorderRadius.circular(Radii.md),
                      semanticLabel: l10n.language,
                      child: Container(
                        height: 36,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: c.surfaceMuted,
                          borderRadius: BorderRadius.circular(Radii.md),
                          border: Border.all(color: c.hairline),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              PhosphorIconsRegular.translate,
                              size: 15,
                              color: c.inkMuted,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              localeCode.toUpperCase(),
                              style: AppTheme.mono(
                                size: 11.5,
                                weight: FontWeight.w600,
                                color: c.ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: Gap.sm),
                  Pressable(
                    onTap: onToggleTheme,
                    borderRadius: BorderRadius.circular(Radii.md),
                    semanticLabel: l10n.theme,
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: c.surfaceMuted,
                        borderRadius: BorderRadius.circular(Radii.md),
                        border: Border.all(color: c.hairline),
                      ),
                      child: Icon(
                        isDark
                            ? PhosphorIconsRegular.sun
                            : PhosphorIconsRegular.moon,
                        size: 16,
                        color: c.ink,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Gap.sm),
              Pressable(
                onTap: onOpenSettings,
                borderRadius: BorderRadius.circular(Radii.md),
                semanticLabel: l10n.settingsOpen,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: c.canvas,
                    borderRadius: BorderRadius.circular(Radii.md),
                    border: Border.all(color: c.hairline),
                  ),
                  child: Row(
                    children: [
                      Monogram(initials: initials, size: 30),
                      const SizedBox(width: Gap.sm),
                      Expanded(
                        child: Text(
                          userName,
                          overflow: TextOverflow.ellipsis,
                          style: text.labelMedium!.copyWith(
                            color: c.ink,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Icon(
                        PhosphorIconsRegular.slidersHorizontal,
                        size: 15,
                        color: c.inkFaint,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CustomNavItem extends StatelessWidget {
  const _CustomNavItem({
    required this.entry,
    required this.selected,
    required this.onTap,
  });

  final _NavEntry entry;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return Pressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Radii.md),
      semanticLabel: entry.label,
      pressedScale: 0.98,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? c.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(Radii.md),
          border: Border.all(
            color: selected
                ? c.accent.withValues(alpha: 0.25)
                : Colors.transparent,
          ),
        ),
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: 3,
              height: selected ? 16 : 0,
              margin: const EdgeInsets.only(right: 8),
              decoration: BoxDecoration(
                color: c.accent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Icon(
              selected ? entry.activeIcon : entry.icon,
              size: 19,
              color: selected ? c.accent : c.inkMuted,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                entry.label,
                overflow: TextOverflow.ellipsis,
                style: text.labelMedium!.copyWith(
                  fontSize: 13.5,
                  color: selected ? c.ink : c.inkMuted,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
            if (entry.badgeCount > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: entry.badgeCritical ? c.critical : c.warning,
                  borderRadius: BorderRadius.circular(Radii.pill),
                ),
                child: Text(
                  entry.badgeCount > 9 ? '9+' : '${entry.badgeCount}',
                  style: AppTheme.mono(
                    size: 10,
                    weight: FontWeight.w700,
                    color: c.surface,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FloatingGlassDock extends StatelessWidget {
  const _FloatingGlassDock({
    required this.items,
    required this.selectedIndex,
    required this.onSelect,
  });

  final List<_NavEntry> items;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Radii.pill),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            decoration: BoxDecoration(
              color: c.surface.withValues(alpha: isDark ? 0.84 : 0.88),
              borderRadius: BorderRadius.circular(Radii.pill),
              border: Border.all(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.12)
                    : c.hairline,
              ),
              boxShadow: [
                BoxShadow(
                  color: c.shadow,
                  blurRadius: 28,
                  offset: const Offset(0, 12),
                  spreadRadius: -10,
                ),
              ],
            ),
            child: Row(
              children: [
                for (var i = 0; i < items.length; i++)
                  Expanded(
                    child: _DockItem(
                      entry: items[i],
                      selected: selectedIndex == i,
                      onTap: () => onSelect(i),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DockItem extends StatelessWidget {
  const _DockItem({
    required this.entry,
    required this.selected,
    required this.onTap,
  });

  final _NavEntry entry;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return Pressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Radii.pill),
      semanticLabel: entry.label,
      pressedScale: 0.94,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
        decoration: BoxDecoration(
          color: selected ? c.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(Radii.pill),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                AnimatedScale(
                  scale: selected ? 1.08 : 1.0,
                  duration: const Duration(milliseconds: 200),
                  child: Icon(
                    selected ? entry.activeIcon : entry.icon,
                    size: 20,
                    color: selected ? c.accent : c.inkMuted,
                  ),
                ),
                if (entry.badgeCount > 0)
                  Positioned(
                    right: -8,
                    top: -4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: entry.badgeCritical ? c.critical : c.warning,
                        borderRadius: BorderRadius.circular(Radii.pill),
                      ),
                      child: Text(
                        entry.badgeCount > 9 ? '9+' : '${entry.badgeCount}',
                        style: AppTheme.mono(
                          size: 9,
                          weight: FontWeight.w700,
                          color: c.surface,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              entry.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.labelMedium!.copyWith(
                fontSize: 10.5,
                color: selected ? c.ink : c.inkFaint,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmergencyCoBanner extends StatelessWidget {
  const _EmergencyCoBanner({required this.vm});
  final GreenhouseViewModel vm;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final watering = vm.greenhouse?.watering;

    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(Gap.md, Gap.sm, Gap.md, 0),
        padding: const EdgeInsets.symmetric(
          horizontal: Gap.lg,
          vertical: Gap.md,
        ),
        decoration: BoxDecoration(
          color: c.critical,
          borderRadius: BorderRadius.circular(Radii.lg),
          boxShadow: [
            BoxShadow(
              color: c.critical.withValues(alpha: 0.25),
              blurRadius: 18,
              offset: const Offset(0, 6),
              spreadRadius: -4,
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(PhosphorIconsFill.fire, color: c.surface, size: 22),
            const SizedBox(width: Gap.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          l10n.emergencyTitle,
                          style: text.titleSmall!.copyWith(color: c.surface),
                        ),
                      ),
                      if (watering != null && watering.isEmergency)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: c.surface.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(Radii.pill),
                          ),
                          child: Text(
                            l10n.secondsShort(watering.remainingSeconds),
                            style: AppTheme.mono(
                              size: 11.5,
                              weight: FontWeight.w600,
                              color: c.surface,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    l10n.emergencyBody,
                    style: text.bodySmall!.copyWith(
                      color: c.surface.withValues(alpha: 0.92),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: Gap.sm),
            Pressable(
              onTap: vm.dismissEmergency,
              borderRadius: BorderRadius.circular(Radii.pill),
              semanticLabel: l10n.emergencyDismiss,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: BorderRadius.circular(Radii.pill),
                ),
                child: Text(
                  l10n.emergencyDismiss,
                  style: text.labelMedium!.copyWith(
                    color: c.critical,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
