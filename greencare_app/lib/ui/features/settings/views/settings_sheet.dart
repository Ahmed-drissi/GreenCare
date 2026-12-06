import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/app_localizations.dart';
import '../../../core/icons/phosphor_icons.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/primitives.dart';
import '../../auth/view_models/session_view_model.dart';
import '../../dashboard/view_models/greenhouse_view_model.dart';
import '../view_models/settings_view_model.dart';

/// Opens the settings, language/theme controls, and frontend demo simulator.
Future<void> showSettingsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => const SettingsSheet(),
  );
}

class SettingsSheet extends StatelessWidget {
  const SettingsSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final settings = context.watch<SettingsViewModel>();
    final session = context.watch<SessionViewModel>();
    final ghVm = context.watch<GreenhouseViewModel>();
    final user = session.user;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      minChildSize: 0.5,
      maxChildSize: 0.94,
      builder: (context, scrollController) => ListView(
        controller: scrollController,
        padding: const EdgeInsets.fromLTRB(Gap.page, 0, Gap.page, Gap.xl),
        children: [
          Text(l10n.settingsTitle, style: text.headlineSmall),
          const SizedBox(height: Gap.lg),
          if (user != null) ...[
            SectionLabel(l10n.account),
            const SizedBox(height: Gap.sm),
            Container(
              padding: const EdgeInsets.all(Gap.md),
              decoration: BoxDecoration(
                color: c.canvas,
                borderRadius: BorderRadius.circular(Radii.lg),
                border: Border.all(color: c.hairline),
              ),
              child: Row(
                children: [
                  Monogram(initials: user.initials, size: 42),
                  const SizedBox(width: Gap.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(user.fullName, style: text.titleSmall),
                        const SizedBox(height: 2),
                        Text(user.email, style: text.bodySmall),
                        if (ghVm.greenhouse != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            '${l10n.greenhouseLabel}: ${ghVm.greenhouse!.name}',
                            style: text.bodySmall!.copyWith(color: c.accent),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: Gap.xl),
          ],
          SectionLabel(l10n.language),
          const SizedBox(height: Gap.sm),
          SlidingSegmentedControl<String>(
            expand: true,
            value: settings.locale.languageCode,
            onChanged: (code) => settings.setLocale(Locale(code)),
            options: [
              SegmentOption(
                value: 'fr',
                label: l10n.languageFr,
                icon: PhosphorIconsRegular.translate,
              ),
              SegmentOption(
                value: 'en',
                label: l10n.languageEn,
                icon: PhosphorIconsRegular.globe,
              ),
            ],
          ),
          const SizedBox(height: Gap.xl),
          SectionLabel(l10n.theme),
          const SizedBox(height: Gap.sm),
          SlidingSegmentedControl<ThemeMode>(
            expand: true,
            value: settings.themeMode,
            onChanged: settings.setThemeMode,
            options: [
              SegmentOption(
                value: ThemeMode.light,
                label: l10n.themeLight,
                icon: PhosphorIconsRegular.sun,
              ),
              SegmentOption(
                value: ThemeMode.dark,
                label: l10n.themeDark,
                icon: PhosphorIconsRegular.moon,
              ),
              SegmentOption(
                value: ThemeMode.system,
                label: l10n.themeSystem,
                icon: PhosphorIconsRegular.deviceMobile,
              ),
            ],
          ),
          const SizedBox(height: Gap.xl),
          SectionLabel(l10n.demoSimulator),
          const SizedBox(height: Gap.xs),
          Text(l10n.demoSimulatorBody, style: text.bodySmall),
          const SizedBox(height: Gap.md),
          Wrap(
            spacing: Gap.sm,
            runSpacing: Gap.sm,
            children: [
              _SimChip(
                icon: PhosphorIconsRegular.arrowsClockwise,
                label: l10n.simulateLoading,
                onTap: () {
                  Navigator.of(context).pop();
                  ghVm.load();
                },
              ),
              _SimChip(
                icon: PhosphorIconsRegular.wifiHigh,
                label: l10n.simulateError,
                onTap: () {
                  Navigator.of(context).pop();
                  ghVm.load(simulateFailure: true);
                },
              ),
              _SimChip(
                icon: PhosphorIconsRegular.fire,
                label: l10n.simulateCo,
                tone: Tone.critical,
                onTap: () {
                  Navigator.of(context).pop();
                  ghVm.simulateCo();
                },
              ),
              _SimChip(
                icon: PhosphorIconsRegular.waves,
                label: l10n.simulateLeak,
                tone: Tone.critical,
                onTap: () {
                  Navigator.of(context).pop();
                  ghVm.simulateLeak();
                },
              ),
              _SimChip(
                icon: PhosphorIconsRegular.dropHalf,
                label: l10n.simulateTankLow,
                tone: Tone.warning,
                onTap: () {
                  Navigator.of(context).pop();
                  ghVm.simulateTankLow();
                },
              ),
              _SimChip(
                icon: PhosphorIconsFill.drop,
                label: Localizations.localeOf(context).languageCode == 'en'
                    ? 'Dry plant -> Auto water'
                    : 'Plante sèche -> Auto-arrosage',
                tone: Tone.water,
                onTap: () {
                  Navigator.of(context).pop();
                  ghVm.simulateAutoWatering();
                },
              ),
              _SimChip(
                icon: PhosphorIconsRegular.thermometerSimple,
                label: Localizations.localeOf(context).languageCode == 'en'
                    ? 'Heatwave -> Auto vents'
                    : 'Canicule -> Aération auto',
                tone: Tone.warning,
                onTap: () {
                  Navigator.of(context).pop();
                  ghVm.simulateHeatWave();
                },
              ),
              _SimChip(
                icon: PhosphorIconsRegular.cloudRain,
                label: l10n.simulateRain,
                tone: Tone.water,
                onTap: () {
                  Navigator.of(context).pop();
                  ghVm.simulateRain();
                },
              ),
              _SimChip(
                icon: PhosphorIconsRegular.clockCounterClockwise,
                label: l10n.resetDemo,
                onTap: () {
                  Navigator.of(context).pop();
                  ghVm.resetDemo();
                },
              ),
            ],
          ),
          const SizedBox(height: Gap.xl),
          const Divider(),
          const SizedBox(height: Gap.lg),
          GhostButton(
            label: l10n.signOut,
            icon: PhosphorIconsRegular.signOut,
            onPressed: () {
              Navigator.of(context).pop();
              session.signOut();
            },
          ),
        ],
      ),
    );
  }
}

class _SimChip extends StatelessWidget {
  const _SimChip({
    required this.icon,
    required this.label,
    required this.onTap,
    this.tone = Tone.neutral,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Tone tone;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final fg = tone == Tone.neutral ? c.ink : tone.fg(c);
    final bg = tone == Tone.neutral ? c.canvas : tone.bg(c);
    return Pressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Radii.pill),
      semanticLabel: label,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(Radii.pill),
          border: Border.all(
            color: tone == Tone.neutral ? c.hairline : fg.withValues(alpha: 0.25),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: fg),
            const SizedBox(width: 6),
            Text(
              label,
              style: Theme.of(context)
                  .textTheme
                  .labelMedium!
                  .copyWith(color: fg),
            ),
          ],
        ),
      ),
    );
  }
}
