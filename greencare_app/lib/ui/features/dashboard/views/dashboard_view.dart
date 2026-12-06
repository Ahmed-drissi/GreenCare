import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../domain/models/greenhouse.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../core/icons/phosphor_icons.dart';
import '../../../core/l10n_x.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/motion.dart';
import '../../../core/widgets/primitives.dart';
import '../../auth/view_models/session_view_model.dart';
import '../../settings/views/settings_sheet.dart';
import '../view_models/greenhouse_view_model.dart';

/// Home live telemetry Bento 2.0 cockpit (US #1-#4, #7, #15, #20-#21).
class DashboardView extends StatelessWidget {
  const DashboardView({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final vm = context.watch<GreenhouseViewModel>();
    final session = context.watch<SessionViewModel>();
    final userName = session.user?.firstName ?? 'Yasmine';
    final initials = session.user?.initials ?? 'YH';

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth > 760;
        return RefreshIndicator(
          onRefresh: () => vm.load(),
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1120),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        Gap.page,
                        Gap.lg,
                        Gap.page,
                        Gap.xxl,
                      ),
                      child: switch (vm.state) {
                        LoadState.loading => const _DashboardSkeleton(),
                        LoadState.error => ErrorState(
                            title: l10n.connectionError,
                            body: l10n.connectionErrorBody,
                            retryLabel: l10n.retry,
                            onRetry: () => vm.load(),
                          ),
                        LoadState.ready when vm.greenhouse != null =>
                          _DashboardContent(
                            gh: vm.greenhouse!,
                            vm: vm,
                            userName: userName,
                            initials: initials,
                            wide: wide,
                          ),
                        _ => const _DashboardSkeleton(),
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DashboardSkeleton extends StatelessWidget {
  const _DashboardSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Shimmer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(width: 140, height: 14),
                  SizedBox(height: Gap.sm),
                  SkeletonBox(width: 220, height: 28),
                ],
              ),
              Spacer(),
              SkeletonBox(width: 40, height: 40, radius: Radii.pill),
            ],
          ),
          SizedBox(height: Gap.lg),
          SkeletonBox(width: 220, height: 34, radius: Radii.pill),
          SizedBox(height: Gap.xl),
          SkeletonBox(height: 190, radius: Radii.xl),
          SizedBox(height: Gap.lg),
          SkeletonBox(height: 168, radius: Radii.xl),
          SizedBox(height: Gap.lg),
          Row(
            children: [
              Expanded(child: SkeletonBox(height: 120, radius: Radii.xl)),
              SizedBox(width: Gap.md),
              Expanded(child: SkeletonBox(height: 120, radius: Radii.xl)),
            ],
          ),
        ],
      ),
    );
  }
}

class _DashboardContent extends StatelessWidget {
  const _DashboardContent({
    required this.gh,
    required this.vm,
    required this.userName,
    required this.initials,
    required this.wide,
  });

  final Greenhouse gh;
  final GreenhouseViewModel vm;
  final String userName;
  final String initials;
  final bool wide;

  String _greeting(AppLocalizations l10n) {
    final hour = DateTime.now().hour;
    if (hour < 12) return l10n.greetingMorning;
    if (hour < 18) return l10n.greetingAfternoon;
    return l10n.greetingEvening;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final secondsAgo =
        DateTime.now().difference(gh.lastUpdate).inSeconds.clamp(0, 59);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Asymmetric editorial header + Dynamic Hardware Island
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_greeting(l10n)}, $userName',
                    style: text.bodyMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(gh.name, style: text.headlineMedium),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(
                        PhosphorIconsRegular.globe,
                        size: 13,
                        color: c.inkFaint,
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          '${gh.location}  ·  ${l10n.updatedAgo(secondsAgo)}',
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall!.copyWith(color: c.inkFaint),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: Gap.md),
            Pressable(
              onTap: () => showSettingsSheet(context),
              borderRadius: BorderRadius.circular(Radii.pill),
              semanticLabel: l10n.settingsOpen,
              child: Monogram(initials: initials, size: 42),
            ),
          ],
        ),
        const SizedBox(height: Gap.md),
        _HardwareStatusIsland(gh: gh),

        if (gh.safety.isRaining) ...[
          const SizedBox(height: Gap.lg),
          _RainIrrigationStrip(gh: gh),
        ],

        if (gh.watering != null) ...[
          const SizedBox(height: Gap.lg),
          _ActiveWateringStrip(gh: gh, vm: vm),
        ],

        const SizedBox(height: Gap.xl),

        if (wide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 7,
                child: Column(
                  children: [
                    _MicroclimatePanel(gh: gh, vm: vm),
                    const SizedBox(height: Gap.lg),
                    _GreenhouseBlueprintPanel(gh: gh, vm: vm),
                  ],
                ),
              ),
              const SizedBox(width: Gap.lg),
              Expanded(flex: 5, child: _TankAndSafetyColumn(gh: gh)),
            ],
          )
        else ...[
          _MicroclimatePanel(gh: gh, vm: vm),
          const SizedBox(height: Gap.lg),
          _GreenhouseBlueprintPanel(gh: gh, vm: vm),
          const SizedBox(height: Gap.lg),
          _TankAndSafetyColumn(gh: gh),
        ],

        const SizedBox(height: Gap.xxl),

        SectionLabel(
          l10n.zonesAndPots,
          trailing: StatusPill(
            label:
                '${gh.dryZonesCount} ${l10n.moistureDry} · ${gh.wetZonesCount} ${l10n.soilStatusLabel(SoilStatus.wet)}',
            tone: gh.dryZonesCount > 0 ? Tone.warning : Tone.accent,
            dense: true,
          ),
        ),
        const SizedBox(height: Gap.md),

        if (wide)
          _ZonesGrid(
            zones: gh.zones,
            watering: gh.watering,
            isRainIrrigationActive: gh.isRainIrrigationActive,
          )
        else
          _ZonesList(
            zones: gh.zones,
            watering: gh.watering,
            isRainIrrigationActive: gh.isRainIrrigationActive,
          ),
      ],
    );
  }
}

/// Hardware Dynamic Island combining 3-LED controller beacon + next AI cycle.
class _HardwareStatusIsland extends StatelessWidget {
  const _HardwareStatusIsland({required this.gh});

  final Greenhouse gh;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final isEn = Localizations.localeOf(context).languageCode == 'en';
    final ledTone = switch (gh.hardwareLed) {
      HardwareLed.green => Tone.accent,
      HardwareLed.orange => Tone.warning,
      HardwareLed.red => Tone.critical,
    };

    return Wrap(
      spacing: Gap.sm,
      runSpacing: Gap.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(Radii.pill),
            border: Border.all(color: c.hairline),
            boxShadow: [
              BoxShadow(
                color: c.shadow,
                blurRadius: 16,
                offset: const Offset(0, 6),
                spreadRadius: -10,
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 3-LED physical controller housing
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(
                  color: c.surfaceMuted,
                  borderRadius: BorderRadius.circular(Radii.pill),
                  border: Border.all(color: c.hairline),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _PhysicalLedDot(
                      color: c.accent,
                      active: gh.hardwareLed == HardwareLed.green,
                    ),
                    const SizedBox(width: 5),
                    _PhysicalLedDot(
                      color: c.warning,
                      active: gh.hardwareLed == HardwareLed.orange,
                    ),
                    const SizedBox(width: 5),
                    _PhysicalLedDot(
                      color: c.critical,
                      active: gh.hardwareLed == HardwareLed.red,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Gap.sm),
              Text(
                l10n.led(gh.hardwareLed),
                style: text.labelMedium!.copyWith(
                  color: ledTone.fg(c),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(Radii.pill),
            border: Border.all(color: c.hairline),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(PhosphorIconsRegular.clock, size: 14, color: c.inkMuted),
              const SizedBox(width: 6),
              Text(
                l10n.nextIrrigation,
                style: text.labelMedium,
              ),
              const SizedBox(width: 6),
              Text(
                l10n.nextIrrigationValue(gh.nextIrrigationMinutes),
                style: AppTheme.mono(
                  size: 12.5,
                  weight: FontWeight.w700,
                  color: c.accent,
                ),
              ),
            ],
          ),
        ),
        Pressable(
          key: const Key('simulate_events_button'),
          onTap: () => _showEventSimulatorSheet(context),
          borderRadius: BorderRadius.circular(Radii.pill),
          semanticLabel: isEn ? 'Simulate events' : 'Simuler des événements',
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: c.accentSoft,
              borderRadius: BorderRadius.circular(Radii.pill),
              border: Border.all(color: c.accent.withValues(alpha: 0.35)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  PhosphorIconsRegular.sparkle,
                  size: 14,
                  color: c.accent,
                ),
                const SizedBox(width: 6),
                Text(
                  isEn ? 'Test events' : 'Tester / Simuler',
                  style: text.labelMedium!.copyWith(
                    color: c.accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _PhysicalLedDot extends StatelessWidget {
  const _PhysicalLedDot({required this.color, required this.active});

  final Color color;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      width: 9,
      height: 9,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: active ? color : c.inkFaint.withValues(alpha: 0.25),
        boxShadow: [
          if (active)
            BoxShadow(
              color: color.withValues(alpha: 0.55),
              blurRadius: 6,
              spreadRadius: 1,
            ),
        ],
      ),
    );
  }
}

class _ActiveWateringStrip extends StatelessWidget {
  const _ActiveWateringStrip({required this.gh, required this.vm});
  final Greenhouse gh;
  final GreenhouseViewModel vm;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final isEn = Localizations.localeOf(context).languageCode == 'en';
    final session = gh.watering!;
    final zone = gh.zoneById(session.zoneId);
    final target = zone != null
        ? '${l10n.zoneLabel(zone.code)} · ${l10n.zoneSpecies(zone)}'
        : gh.name;
    final tone = session.isEmergency ? Tone.critical : Tone.water;

    final titleLabel = session.isEmergency
        ? '${l10n.emergencyTitle} · $target'
        : (session.isAuto
            ? '${isEn ? 'AI Auto-Watering' : 'Auto-arrosage IA'} · $target'
            : '${l10n.wateringActive} · $target');

    return Panel(
      padding: const EdgeInsets.all(Gap.md),
      color: tone.bg(c),
      borderColor: tone.fg(c).withValues(alpha: 0.35),
      borderRadius: Radii.lg,
      child: Row(
        children: [
          Icon(PhosphorIconsFill.drop, color: tone.fg(c), size: 20),
          const SizedBox(width: Gap.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: Gap.xs + 2,
                  runSpacing: Gap.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (session.isAuto && !session.isEmergency)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: c.accent,
                          borderRadius: BorderRadius.circular(Radii.pill),
                        ),
                        child: Text(
                          'AUTO IA',
                          style: AppTheme.mono(
                            size: 9.5,
                            weight: FontWeight.w700,
                            color: c.onAccent,
                          ),
                        ),
                      ),
                    Text(
                      titleLabel,
                      style: text.titleSmall!.copyWith(color: tone.fg(c)),
                    ),
                  ],
                ),
                if (session.isAuto && zone != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    isEn
                        ? 'Dry soil detected (${l10n.soilStatusLabel(zone.soilStatus)})'
                        : 'Sol sec détecté (${l10n.soilStatusLabel(zone.soilStatus)})',
                    style: text.bodySmall!.copyWith(
                      color: tone.fg(c).withValues(alpha: 0.85),
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                Meter(value: session.progress, color: tone.fg(c), height: 5),
              ],
            ),
          ),
          const SizedBox(width: Gap.md),
          Text(
            l10n.secondsShort(session.remainingSeconds),
            style: AppTheme.mono(
              size: 15,
              weight: FontWeight.w700,
              color: tone.fg(c),
            ),
          ),
          const SizedBox(width: Gap.sm),
          Pressable(
            onTap: vm.stopWatering,
            borderRadius: BorderRadius.circular(Radii.pill),
            semanticLabel: l10n.stopWatering,
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: c.surface,
                shape: BoxShape.circle,
                border: Border.all(color: c.hairline),
              ),
              child: Icon(
                PhosphorIconsFill.stop,
                color: tone.fg(c),
                size: 16,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Live banner shown during rain: indicates whether the roof stays open to
/// hydrate thirsty plants (< 45%) up to 64% or has sealed automatically.
class _RainIrrigationStrip extends StatelessWidget {
  const _RainIrrigationStrip({required this.gh});
  final Greenhouse gh;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final isEn = Localizations.localeOf(context).languageCode == 'en';
    final roofOpen = gh.actuators[ActuatorType.roof]?.isOn == true;
    final openForPlants = gh.isRainIrrigationActive;
    final needy = gh.zones.where((z) => z.isDry).toList();

    final tone = openForPlants ? Tone.water : Tone.accent;
    final fg = tone.fg(c);
    final needyNames = needy.map((z) => l10n.zoneLabel(z.code)).join(', ');

    final badgeText = openForPlants
        ? (isEn ? 'RAIN · ROOF OPEN' : 'PLUIE · TOIT OUVERT')
        : (roofOpen
            ? (isEn ? 'RAIN · MANUAL OPEN' : 'PLUIE · MANUEL OUVERT')
            : (isEn ? 'WET · ROOF CLOSED' : 'HUMIDE · TOIT FERMÉ'));

    final headline = openForPlants
        ? (isEn
            ? 'Rain detected · Opening roof for ${needyNames.isEmpty ? "dry zones" : needyNames}'
            : 'Pluie détectée · Toit ouvert pour ${needyNames.isEmpty ? "zones sèches" : needyNames}')
        : (isEn
            ? 'All plants wet · Roof closed automatically'
            : 'Sol humide partout · Toit refermé automatiquement');

    return Panel(
      padding: const EdgeInsets.all(Gap.md),
      color: tone.bg(c),
      borderColor: fg.withValues(alpha: 0.35),
      borderRadius: Radii.lg,
      child: Row(
        children: [
          Icon(
            openForPlants
                ? PhosphorIconsFill.cloudRain
                : PhosphorIconsFill.checkCircle,
            color: fg,
            size: 20,
          ),
          const SizedBox(width: Gap.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: Gap.xs + 2,
                  runSpacing: Gap.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: fg,
                        borderRadius: BorderRadius.circular(Radii.pill),
                      ),
                      child: Text(
                        badgeText,
                        style: AppTheme.mono(
                          size: 9.5,
                          weight: FontWeight.w700,
                          color: c.surface,
                        ),
                      ),
                    ),
                    Text(
                      headline,
                      style: text.titleSmall!.copyWith(color: fg),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  openForPlants
                      ? (isEn
                          ? 'Harvesting natural rain until soil becomes Wet.'
                          : 'Arrosage naturel jusqu\'à ce que le sol devienne humide.')
                      : (isEn
                          ? 'Roof automatically sealed against heavy rain.'
                          : 'Le toit s\'est refermé automatiquement pour protéger les cultures.'),
                  style: text.bodySmall!.copyWith(
                    color: fg.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MicroclimatePanel extends StatelessWidget {
  const _MicroclimatePanel({required this.gh, required this.vm});
  final Greenhouse gh;
  final GreenhouseViewModel vm;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final selectedZone = vm.selectedMicroclimateZone;
    final m = gh.microclimateForZone(selectedZone?.id);
    final history = gh.temperatureHistoryForZone(selectedZone?.id);
    final lightLower = m.lightStatus.toLowerCase();
    final lightRatio = lightLower.contains('bright')
        ? 0.92
        : (lightLower.contains('dim') ? 0.48 : 0.16);

    return StaggeredReveal(
      index: 0,
      child: Panel(
        padding: const EdgeInsets.all(Gap.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionLabel(
              l10n.microclimate,
              trailing: StatusPill(
                label: selectedZone != null
                    ? '${l10n.zoneLabel(selectedZone.code)} · ${l10n.trend24h}'
                    : l10n.trend24h,
                tone: Tone.accent,
                dense: true,
              ),
            ),
            if (gh.zones.isNotEmpty) ...[
              const SizedBox(height: Gap.md),
              Wrap(
                spacing: Gap.xs + 2,
                runSpacing: Gap.xs + 2,
                children: [
                  for (final z in gh.zones)
                    TactileChoicePill(
                      key: Key('microclimate_zone_${z.id}'),
                      selected: z.id == selectedZone?.id,
                      onTap: () => vm.selectMicroclimateZone(z.id),
                      label: '${l10n.zoneLabel(z.code)} · ${l10n.zoneSpecies(z)}',
                    ),
                ],
              ),
            ],
            const SizedBox(height: Gap.lg),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${m.airTemperature.toStringAsFixed(1)}°C',
                      style: AppTheme.mono(
                        size: 38,
                        weight: FontWeight.w600,
                        color: c.ink,
                        height: 1.0,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(l10n.airTemperature, style: text.bodySmall),
                  ],
                ),
                const SizedBox(width: Gap.lg),
                Expanded(
                  child: Sparkline(
                    values: history,
                    color: c.accent,
                    height: 60,
                    unit: '°C',
                  ),
                ),
              ],
            ),
            const SizedBox(height: Gap.xl),
            const Divider(),
            const SizedBox(height: Gap.lg),
            Row(
              children: [
                Expanded(
                  child: _GaugeMetricTile(
                    gaugeValue: (m.airHumidity / 100).clamp(0.0, 1.0),
                    gaugeColor: c.water,
                    readout: '${m.airHumidity.round()}%',
                    label: l10n.airHumidity,
                    icon: PhosphorIconsRegular.dropHalf,
                  ),
                ),
                Container(width: 1, height: 64, color: c.hairline),
                const SizedBox(width: Gap.md),
                Expanded(
                  child: _GaugeMetricTile(
                    gaugeValue: lightRatio,
                    gaugeColor: lightLower.contains('bright')
                        ? c.warning
                        : c.inkMuted,
                    readout: m.lightStatus,
                    label: l10n.luminosity,
                    icon: PhosphorIconsRegular.sun,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _GaugeMetricTile extends StatelessWidget {
  const _GaugeMetricTile({
    required this.gaugeValue,
    required this.gaugeColor,
    required this.readout,
    required this.label,
    required this.icon,
  });

  final double gaugeValue;
  final Color gaugeColor;
  final String readout;
  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return Row(
      children: [
        RadialGauge(
          value: gaugeValue,
          color: gaugeColor,
          size: 56,
          strokeWidth: 5.5,
          child: Text(
            readout,
            style: AppTheme.mono(
              size: 12.5,
              weight: FontWeight.w700,
              color: c.ink,
            ),
          ),
        ),
        const SizedBox(width: Gap.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 15, color: gaugeColor),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: text.bodySmall!.copyWith(
                  color: c.inkMuted,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _GreenhouseBlueprintPanel extends StatefulWidget {
  const _GreenhouseBlueprintPanel({required this.gh, required this.vm});

  final Greenhouse gh;
  final GreenhouseViewModel vm;

  @override
  State<_GreenhouseBlueprintPanel> createState() =>
      _GreenhouseBlueprintPanelState();
}

class _GreenhouseBlueprintPanelState extends State<_GreenhouseBlueprintPanel>
    with SingleTickerProviderStateMixin {
  String? _selectedZoneId;
  late final AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final isEn = Localizations.localeOf(context).languageCode == 'en';
    final gh = widget.gh;
    final vm = widget.vm;

    final roofOpen = gh.actuators[ActuatorType.roof]?.isOn == true;
    final ventsOn = gh.actuators[ActuatorType.vents]?.isOn == true;
    final ledOn = gh.actuators[ActuatorType.led]?.isOn == true;
    final pumpOn = gh.watering != null;

    final selectedIndex = _selectedZoneId != null
        ? gh.zones
            .indexWhere((z) => z.id == _selectedZoneId)
            .clamp(0, gh.zones.length - 1)
        : 0;
    final selectedZone = gh.zones[selectedIndex];

    Color bandColor(MoistureBand b) => switch (b) {
          MoistureBand.dry => c.warning,
          MoistureBand.optimal => c.water,
          MoistureBand.saturated => c.water,
        };
    final selectedColor = bandColor(selectedZone.band);
    final zoneSeries = selectedZone.temperatureHistory.isNotEmpty
        ? selectedZone.temperatureHistory
        : gh.temperatureHistory;

    return StaggeredReveal(
      index: 1,
      child: Panel(
        padding: const EdgeInsets.all(Gap.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionLabel(
              'DIGITAL TWIN · ${gh.zones.length} ZONES',
              trailing: StatusPill(
                label: gh.isRainIrrigationActive
                    ? (isEn ? 'RAIN · ROOF OPEN' : 'PLUIE · TOIT OUVERT')
                    : (gh.safety.isRaining && !roofOpen
                        ? (isEn ? 'RAIN · ROOF CLOSED' : 'PLUIE · TOIT FERMÉ')
                        : (pumpOn
                            ? (isEn ? 'IRRIGATING' : 'IRRIGATION')
                            : (isEn ? 'LIVE SYNC' : 'SYNCHRO LIVE'))),
                tone: gh.isRainIrrigationActive || pumpOn
                    ? Tone.water
                    : (gh.safety.isRaining && !roofOpen
                        ? Tone.neutral
                        : Tone.accent),
                dense: true,
              ),
            ),
            const SizedBox(height: Gap.sm),
            Wrap(
              spacing: Gap.xs + 2,
              runSpacing: Gap.xs + 2,
              children: [
                _DigitalTwinActuatorChip(
                  icon: PhosphorIconsRegular.lightbulb,
                  label: 'LED',
                  active: ledOn,
                  activeColor: c.accent,
                  onTap: () => vm.setActuatorOn(ActuatorType.led, !ledOn),
                ),
                _DigitalTwinActuatorChip(
                  icon: PhosphorIconsRegular.house,
                  label: isEn ? 'Roof' : 'Toit',
                  active: roofOpen,
                  activeColor: c.accent,
                  onTap: () => vm.setActuatorOn(ActuatorType.roof, !roofOpen),
                ),
                _DigitalTwinActuatorChip(
                  icon: PhosphorIconsRegular.wind,
                  label: isEn ? 'Vents' : 'Aération',
                  active: ventsOn,
                  activeColor: c.water,
                  onTap: () => vm.setActuatorOn(ActuatorType.vents, !ventsOn),
                ),
                _DigitalTwinActuatorChip(
                  icon: pumpOn
                      ? PhosphorIconsFill.drop
                      : PhosphorIconsRegular.drop,
                  label: isEn ? 'Pump' : 'Pompe',
                  active: pumpOn,
                  activeColor: c.water,
                  onTap: () {
                    if (pumpOn) {
                      vm.stopWatering();
                    } else {
                      final ok = vm.startWatering(selectedZone.id, 30);
                      if (!ok && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(l10n.wateringBlockedTank)),
                        );
                      }
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: Gap.md),

            // Architectural schematic + interactive plot beds
            Container(
              height: 216,
              decoration: BoxDecoration(
                color: c.canvas,
                borderRadius: BorderRadius.circular(Radii.lg),
                border: Border.all(color: c.hairline),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(Radii.lg),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: AnimatedBuilder(
                        animation: _pulseController,
                        builder: (context, _) => CustomPaint(
                          painter: _BlueprintPainter(
                            colors: c,
                            roofOpen: roofOpen,
                            ventsOn: ventsOn,
                            ledOn: ledOn,
                            pumpOn: pumpOn,
                            isRaining: gh.safety.isRaining,
                            zones: gh.zones,
                            selectedIndex: selectedIndex,
                            wateringZoneId: gh.watering?.zoneId,
                            phase: _pulseController.value,
                          ),
                        ),
                      ),
                    ),
                    // Interactive plant bed overlays anchored to soil tray
                    Positioned(
                      left: 14,
                      right: 14,
                      bottom: 10,
                      height: 68,
                      child: Builder(
                        builder: (context) {
                          final bedGap = gh.zones.length > 4 ? 5.0 : 8.0;
                          return Row(
                            children: [
                              for (var i = 0; i < gh.zones.length; i++) ...[
                                if (i > 0) SizedBox(width: bedGap),
                                Expanded(
                                  child: _BlueprintBedTile(
                                    zone: gh.zones[i],
                                    selected: gh.zones[i].id == selectedZone.id,
                                    color: bandColor(gh.zones[i].band),
                                    isWatering:
                                        gh.watering?.zoneId == gh.zones[i].id ||
                                            gh.watering?.zoneId == 'all',
                                    onTap: () => setState(
                                      () => _selectedZoneId = gh.zones[i].id,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: Gap.lg),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${l10n.zoneLabel(selectedZone.code)} · ${l10n.zoneSpecies(selectedZone)}',
                        style: text.titleSmall,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${l10n.stage(selectedZone.stage)} · ${l10n.lightToday(selectedZone.lightHoursToday.toStringAsFixed(1), selectedZone.targetPhotoperiodHours)}',
                        style: text.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: Gap.sm),
                Pressable(
                  onTap: () => _showZoneDetailSheet(context, selectedZone.id),
                  borderRadius: BorderRadius.circular(Radii.pill),
                  semanticLabel: isEn ? 'Zone details' : 'Détails zone',
                  child: Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: c.surfaceMuted,
                      borderRadius: BorderRadius.circular(Radii.pill),
                      border: Border.all(color: c.hairline),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          PhosphorIconsRegular.slidersHorizontal,
                          size: 14,
                          color: c.ink,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          isEn ? 'Details' : 'Détails',
                          style: text.labelMedium!.copyWith(color: c.ink),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          PhosphorIconsRegular.caretRight,
                          size: 13,
                          color: c.accent,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: Gap.md),
            _DigitalTwinZoneChart(
              values: zoneSeries,
              color: selectedColor,
              zoneCode: selectedZone.code,
              isEn: isEn,
            ),
          ],
        ),
      ),
    );
  }
}

class _DigitalTwinActuatorChip extends StatelessWidget {
  const _DigitalTwinActuatorChip({
    required this.icon,
    required this.label,
    required this.active,
    required this.activeColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final Color activeColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Pressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Radii.pill),
      semanticLabel: label,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: active ? activeColor.withValues(alpha: 0.14) : c.surfaceMuted,
          borderRadius: BorderRadius.circular(Radii.pill),
          border: Border.all(
            color: active ? activeColor.withValues(alpha: 0.45) : c.hairline,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: active ? activeColor : c.inkMuted),
            const SizedBox(width: 5),
            Text(
              label,
              style: Theme.of(context).textTheme.labelMedium!.copyWith(
                    fontSize: 11.5,
                    color: active ? c.ink : c.inkMuted,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  ),
            ),
            const SizedBox(width: 5),
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active ? activeColor : c.inkFaint.withValues(alpha: 0.35),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Interactive Digital Twin 24h soil-moisture graph with optimal band (35–75%),
/// hover/drag scrub crosshair, and crisp axis ticks.
class _DigitalTwinZoneChart extends StatefulWidget {
  const _DigitalTwinZoneChart({
    required this.values,
    required this.color,
    required this.zoneCode,
    required this.isEn,
  });

  final List<double> values;
  final Color color;
  final String zoneCode;
  final bool isEn;

  @override
  State<_DigitalTwinZoneChart> createState() => _DigitalTwinZoneChartState();
}

class _DigitalTwinZoneChartState extends State<_DigitalTwinZoneChart> {
  final ValueNotifier<int?> _hoverIndex = ValueNotifier<int?>(null);

  @override
  void dispose() {
    _hoverIndex.dispose();
    super.dispose();
  }

  void _updateHover(Offset pos, double width) {
    if (widget.values.length < 2 || width <= 0) return;
    final ratio = (pos.dx / width).clamp(0.0, 1.0);
    final idx = (ratio * (widget.values.length - 1)).round();
    _hoverIndex.value = idx.clamp(0, widget.values.length - 1);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.fromLTRB(Gap.md, Gap.md, Gap.md, Gap.sm),
      decoration: BoxDecoration(
        color: c.surfaceMuted.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(Radii.lg),
        border: Border.all(color: c.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.isEn
                      ? '24h Temperature · Zone ${widget.zoneCode}'
                      : 'Température 24 h · Zone ${widget.zoneCode}',
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium!.copyWith(
                        color: c.ink,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
              const SizedBox(width: Gap.sm),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: c.accentSoft,
                  borderRadius: BorderRadius.circular(Radii.pill),
                ),
                child: Text(
                  widget.isEn ? 'Optimal 18–28°C' : 'Cible 18–28 °C',
                  style: AppTheme.mono(
                    size: 10.5,
                    weight: FontWeight.w600,
                    color: c.accent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Gap.sm),
          LayoutBuilder(
            builder: (context, box) {
              final w = box.maxWidth;
              return MouseRegion(
                cursor: SystemMouseCursors.precise,
                onHover: (e) => _updateHover(e.localPosition, w),
                onExit: (_) => _hoverIndex.value = null,
                child: GestureDetector(
                  onTapDown: (d) => _updateHover(d.localPosition, w),
                  onHorizontalDragUpdate: (d) =>
                      _updateHover(d.localPosition, w),
                  onHorizontalDragEnd: (_) => _hoverIndex.value = null,
                  child: SizedBox(
                    height: 92,
                    width: double.infinity,
                    child: ValueListenableBuilder<int?>(
                      valueListenable: _hoverIndex,
                      builder: (context, idx, _) {
                        final activeIdx =
                            idx ?? (widget.values.length - 1).clamp(0, 999);
                        final val = widget.values.isEmpty
                            ? 0.0
                            : widget.values[activeIdx];
                        final hoursAgo = widget.values.length - 1 - activeIdx;
                        final timeLabel = hoursAgo == 0
                            ? (widget.isEn ? 'Now' : 'Maint.')
                            : '-${hoursAgo}h';
                        return Stack(
                          children: [
                            Positioned.fill(
                              child: RepaintBoundary(
                                child: CustomPaint(
                                  painter: _ZoneChartPainter(
                                    values: widget.values,
                                    color: widget.color,
                                    colors: c,
                                    hoverIndex: idx,
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              top: 4,
                              right: 6,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: c.ink,
                                  borderRadius:
                                      BorderRadius.circular(Radii.pill),
                                ),
                                child: Text(
                                  '$timeLabel · ${val.toStringAsFixed(1)}°C',
                                  style: AppTheme.mono(
                                    size: 10.5,
                                    weight: FontWeight.w600,
                                    color: c.canvas,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('-24 h', style: AppTheme.mono(size: 10, color: c.inkFaint)),
              Text('-12 h', style: AppTheme.mono(size: 10, color: c.inkFaint)),
              Text(
                widget.isEn ? 'Now' : 'Maint.',
                style: AppTheme.mono(
                  size: 10,
                  weight: FontWeight.w600,
                  color: widget.color,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ZoneChartPainter extends CustomPainter {
  const _ZoneChartPainter({
    required this.values,
    required this.color,
    required this.colors,
    required this.hoverIndex,
  });

  final List<double> values;
  final Color color;
  final AppColors colors;
  final int? hoverIndex;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    double yForTemp(double tempC) =>
        size.height - 6 - (((tempC.clamp(10.0, 40.0) - 10.0) / 30.0) * (size.height - 12));

    // Optimal target temperature band (18°C .. 28°C)
    final top75 = yForTemp(28);
    final bot35 = yForTemp(18);
    canvas.drawRect(
      Rect.fromLTRB(0, top75, size.width, bot35),
      Paint()..color = colors.accent.withValues(alpha: 0.08),
    );

    final guidePaint = Paint()
      ..color = colors.inkFaint.withValues(alpha: 0.35)
      ..strokeWidth = 1;
    for (final y in [top75, bot35]) {
      for (double x = 0; x < size.width; x += 7) {
        canvas.drawLine(
          Offset(x, y),
          Offset(math.min(x + 3.5, size.width), y),
          guidePaint,
        );
      }
    }

    Offset pt(int i) => Offset(
          i / (values.length - 1) * size.width,
          yForTemp(values[i]),
        );

    final path = Path()..moveTo(pt(0).dx, pt(0).dy);
    for (var i = 1; i < values.length; i++) {
      final p0 = pt(i - 1);
      final p1 = pt(i);
      final mid = Offset((p0.dx + p1.dx) / 2, (p0.dy + p1.dy) / 2);
      path.quadraticBezierTo(p0.dx, p0.dy, mid.dx, mid.dy);
    }
    path.lineTo(pt(values.length - 1).dx, pt(values.length - 1).dy);

    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.28), color.withValues(alpha: 0.0)],
        ).createShader(Offset.zero & size),
    );

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round,
    );

    final focusIdx = hoverIndex ?? (values.length - 1);
    final focusPt = pt(focusIdx);
    if (hoverIndex != null) {
      canvas.drawLine(
        Offset(focusPt.dx, 0),
        Offset(focusPt.dx, size.height),
        Paint()
          ..color = color.withValues(alpha: 0.45)
          ..strokeWidth = 1.2,
      );
    }
    canvas.drawCircle(
      focusPt,
      6.5,
      Paint()..color = color.withValues(alpha: 0.22),
    );
    canvas.drawCircle(focusPt, 3.4, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_ZoneChartPainter old) =>
      old.values != values ||
      old.color != color ||
      old.colors != colors ||
      old.hoverIndex != hoverIndex;
}

class _BlueprintBedTile extends StatelessWidget {
  const _BlueprintBedTile({
    required this.zone,
    required this.selected,
    required this.color,
    required this.isWatering,
    required this.onTap,
  });

  final Zone zone;
  final bool selected;
  final Color color;
  final bool isWatering;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final soilLabel =
        AppLocalizations.of(context).soilStatusLabel(zone.soilStatus);
    return Pressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Radii.md),
      semanticLabel: zone.code,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? color.withValues(alpha: 0.16)
              : c.surface.withValues(alpha: 0.88),
          borderRadius: BorderRadius.circular(Radii.md),
          border: Border.all(
            color: selected ? color : c.hairline,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 58;
            final badge = isWatering
                ? Icon(
                    PhosphorIconsFill.drop,
                    size: compact ? 12 : 13,
                    color: c.water,
                  )
                : _PlantBotanicalBadge(
                    species: zone.species,
                    color: color,
                    size: compact ? 13 : 16,
                  );
            final statusText = Text(
              soilLabel,
              maxLines: 1,
              softWrap: false,
              style: AppTheme.mono(
                size: compact ? 10 : 11,
                weight: FontWeight.w700,
                color: color,
              ),
            );

            return Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: color,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        zone.code,
                        maxLines: 1,
                        softWrap: false,
                        style: AppTheme.mono(
                          size: compact ? 10.5 : 11,
                          weight: FontWeight.w700,
                          color: c.ink,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: compact
                          ? Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                badge,
                                const SizedBox(height: 1),
                                statusText,
                              ],
                            )
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                badge,
                                const SizedBox(width: 4),
                                statusText,
                              ],
                            ),
                    ),
                  ),
                ),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: zone.isDry ? 0.25 : 1.0,
                    minHeight: 3,
                    backgroundColor: c.surfaceMuted,
                    valueColor: AlwaysStoppedAnimation<Color>(color),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _BlueprintPainter extends CustomPainter {
  const _BlueprintPainter({
    required this.colors,
    required this.roofOpen,
    required this.ventsOn,
    required this.ledOn,
    required this.pumpOn,
    required this.isRaining,
    required this.zones,
    required this.selectedIndex,
    required this.wateringZoneId,
    required this.phase,
  });

  final AppColors colors;
  final bool roofOpen;
  final bool ventsOn;
  final bool ledOn;
  final bool pumpOn;
  final bool isRaining;
  final List<Zone> zones;
  final int selectedIndex;
  final String? wateringZoneId;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    // Blueprint reference grid inside chamber
    final gridPaint = Paint()
      ..color = colors.hairline.withValues(alpha: 0.55)
      ..strokeWidth = 0.8;
    for (double x = 18; x < size.width; x += 18) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 18; y < size.height; y += 18) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // Exterior rain streaks above roof when rain is detected
    if (isRaining) {
      final skyRain = Paint()
        ..color = colors.water.withValues(alpha: 0.55)
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round;
      for (var r = 0; r < 14; r++) {
        final rx = 20.0 + (r / 13) * (size.width - 40);
        final ry = ((phase * 36 + r * 7) % 28);
        canvas.drawLine(Offset(rx, ry), Offset(rx - 3, ry + 8), skyRain);
      }
    }

    // Greenhouse ridge roof + side walls
    final ridgePaint = Paint()
      ..color = colors.inkFaint.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeJoin = StrokeJoin.round;

    const leftEave = Offset(16, 54);
    final apex = Offset(size.width * 0.5, 14);
    final rightEave = Offset(size.width - 16, 54);
    final floorY = size.height - 6;

    canvas.drawLine(leftEave, Offset(16, floorY), ridgePaint);
    canvas.drawLine(rightEave, Offset(size.width - 16, floorY), ridgePaint);
    canvas.drawLine(leftEave, apex, ridgePaint);

    if (roofOpen) {
      final hingedEnd = Offset(size.width * 0.69, 20);
      canvas.drawLine(
        apex,
        hingedEnd,
        Paint()
          ..color = isRaining ? colors.water : colors.accent
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawLine(Offset(size.width * 0.72, 34), rightEave, ridgePaint);

      // Rain droplets falling inside through open roof vent to water beds
      if (isRaining) {
        final inRain = Paint()
          ..color = colors.water.withValues(alpha: 0.85)
          ..strokeWidth = 1.8
          ..strokeCap = StrokeCap.round;
        for (var k = 0; k < 6; k++) {
          final x = size.width * (0.36 + k * 0.08);
          final y = 30.0 + ((phase + k * 0.17) % 1.0) * (size.height - 110);
          canvas.drawLine(Offset(x, y), Offset(x, y + 7), inRain);
        }
      }
    } else {
      canvas.drawLine(apex, rightEave, ridgePaint);
    }

    // Overhead LED grow-light bar aligned over the zone beds
    const lightBarY = 58.0;
    const hMargin = 14.0;
    final bedCount = zones.isEmpty ? 4 : zones.length;
    final gap = bedCount > 4 ? 5.0 : 8.0;
    final bedWidth =
        (size.width - hMargin * 2 - gap * (bedCount - 1)) / bedCount;
    double bedCenterX(int i) => hMargin + bedWidth * (i + 0.5) + gap * i;

    final barStart = bedCenterX(0) - bedWidth * 0.35;
    final barEnd = bedCenterX(bedCount - 1) + bedWidth * 0.35;

    if (ledOn) {
      final pulse = 0.12 + 0.04 * math.sin(phase * math.pi * 2);
      for (var i = 0; i < bedCount; i++) {
        final cx = bedCenterX(i);
        final cone = Path()
          ..moveTo(cx - 14, lightBarY)
          ..lineTo(cx + 14, lightBarY)
          ..lineTo(cx + bedWidth * 0.44, size.height - 80)
          ..lineTo(cx - bedWidth * 0.44, size.height - 80)
          ..close();
        canvas.drawPath(
          cone,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                colors.accent.withValues(alpha: pulse + 0.05),
                colors.accent.withValues(alpha: 0.0),
              ],
            ).createShader(
              Rect.fromLTWH(cx - bedWidth * 0.5, lightBarY, bedWidth, 80),
            ),
        );
      }
    }

    canvas.drawLine(
      Offset(barStart, lightBarY),
      Offset(barEnd, lightBarY),
      Paint()
        ..color = ledOn ? colors.accent : colors.hairline
        ..strokeWidth = ledOn ? 3.2 : 2.0
        ..strokeCap = StrokeCap.round,
    );

    // Side ventilation louvers + animated airflow streamlines
    final louverPaint = Paint()
      ..color = ventsOn ? colors.water : colors.inkFaint.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;

    for (var i = 0; i < 2; i++) {
      final lx = 24.0 + i * 9;
      canvas.drawLine(Offset(lx, 64), Offset(lx + 5, 69), louverPaint);
      canvas.drawLine(Offset(lx + 5, 69), Offset(lx, 74), louverPaint);
    }

    if (ventsOn) {
      for (var track = 0; track < 2; track++) {
        final y = 66.0 + track * 10;
        final driftX =
            38 + ((phase + track * 0.45) % 1.0) * (size.width - 96);
        canvas.drawLine(
          Offset(driftX, y),
          Offset(driftX + 26, y),
          Paint()
            ..color = colors.water.withValues(alpha: 0.55)
            ..strokeWidth = 1.8
            ..strokeCap = StrokeCap.round,
        );
      }
    }

    // Overhead irrigation manifold + vertical drop tubes down to beds
    const pipeY = 88.0;
    final pipeEnd = bedCenterX(bedCount - 1);
    final pipeBasePaint = Paint()
      ..color = pumpOn
          ? colors.water.withValues(alpha: 0.85)
          : colors.inkFaint.withValues(alpha: 0.35)
      ..strokeWidth = pumpOn ? 2.4 : 1.6
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(const Offset(16, pipeY), Offset(pipeEnd, pipeY), pipeBasePaint);

    // Pump manifold node on left wall
    canvas.drawCircle(
      const Offset(16, pipeY),
      4.5,
      Paint()..color = pumpOn ? colors.water : colors.inkFaint,
    );

    for (var i = 0; i < bedCount; i++) {
      final cx = bedCenterX(i);
      final zId = i < zones.length ? zones[i].id : '';
      final isWateringBed =
          pumpOn && (wateringZoneId == 'all' || wateringZoneId == zId);
      final isTargeted = i == selectedIndex || isWateringBed;

      canvas.drawLine(
        Offset(cx, pipeY),
        Offset(cx, size.height - 82),
        Paint()
          ..color = isWateringBed
              ? colors.water
              : (isTargeted
                  ? colors.accent.withValues(alpha: 0.7)
                  : colors.inkFaint.withValues(alpha: 0.3))
          ..strokeWidth = isWateringBed ? 2.4 : 1.4,
      );

      // Emitter nozzle dot just above the bed tile
      canvas.drawCircle(
        Offset(cx, size.height - 82),
        isWateringBed ? 3.2 : 2.2,
        Paint()
          ..color = isWateringBed
              ? colors.water
              : (isTargeted ? colors.accent : colors.inkFaint),
      );

      // Animated water droplet fall when watering
      if (isWateringBed) {
        final dropY =
            pipeY + ((phase + i * 0.2) % 1.0) * (size.height - 82 - pipeY);
        canvas.drawCircle(
          Offset(cx, dropY),
          3.0,
          Paint()..color = colors.water,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_BlueprintPainter old) =>
      old.roofOpen != roofOpen ||
      old.ventsOn != ventsOn ||
      old.ledOn != ledOn ||
      old.pumpOn != pumpOn ||
      old.isRaining != isRaining ||
      old.zones.length != zones.length ||
      old.selectedIndex != selectedIndex ||
      old.wateringZoneId != wateringZoneId ||
      old.phase != phase ||
      old.colors != colors;
}

class _TankAndSafetyColumn extends StatelessWidget {
  const _TankAndSafetyColumn({required this.gh});
  final Greenhouse gh;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final safety = gh.safety;
    final isEn = Localizations.localeOf(context).languageCode == 'en';
    final dryCount = gh.dryZonesCount;
    final wetCount = gh.wetZonesCount;

    return StaggeredReveal(
      index: 2,
      child: Column(
        children: [
          Panel(
            padding: const EdgeInsets.all(Gap.xl),
            color: c.surfaceMuted,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionLabel(
                  isEn ? 'SOIL STATUS OVERVIEW' : 'ÉTAT DES SOLS',
                  trailing: StatusPill(
                    label: dryCount > 0
                        ? '$dryCount ${l10n.moistureDry}'
                        : (isEn ? 'All Wet' : 'Tous humides'),
                    tone: dryCount > 0 ? Tone.warning : Tone.water,
                    dense: true,
                  ),
                ),
                const SizedBox(height: Gap.md),
                Row(
                  children: [
                    Text(
                      '$dryCount',
                      style: AppTheme.mono(
                        size: 30,
                        weight: FontWeight.w700,
                        color: dryCount > 0 ? c.warning : c.ink,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      l10n.moistureDry,
                      style: text.titleSmall!.copyWith(color: c.inkMuted),
                    ),
                    const SizedBox(width: Gap.xl),
                    Text(
                      '$wetCount',
                      style: AppTheme.mono(
                        size: 30,
                        weight: FontWeight.w700,
                        color: c.water,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      l10n.soilStatusLabel(SoilStatus.wet),
                      style: text.titleSmall!.copyWith(color: c.inkMuted),
                    ),
                  ],
                ),
                const SizedBox(height: Gap.md),
                Wrap(
                  spacing: Gap.xs + 2,
                  runSpacing: Gap.xs + 2,
                  children: [
                    for (final z in gh.zones)
                      StatusPill(
                        label:
                            '${l10n.zoneLabel(z.code)} · ${l10n.soilStatusLabel(z.soilStatus)}',
                        tone: z.isDry ? Tone.warning : Tone.water,
                        dense: true,
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: Gap.md),
          Row(
            children: [
              Expanded(
                child: Panel(
                  padding: const EdgeInsets.all(Gap.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: safety.isRaining
                                  ? c.water.withValues(alpha: 0.14)
                                  : c.surfaceMuted,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              safety.isRaining
                                  ? PhosphorIconsFill.cloudRain
                                  : PhosphorIconsRegular.sunHorizon,
                              size: 16,
                              color: safety.isRaining ? c.water : c.inkMuted,
                            ),
                          ),
                          const Spacer(),
                          LiveDot(
                            color: safety.isRaining ? c.water : c.accent,
                            size: 6,
                          ),
                        ],
                      ),
                      const SizedBox(height: Gap.md),
                      Text(
                        safety.rainStatus,
                        style: text.titleSmall,
                      ),
                      const SizedBox(height: 2),
                      Text(l10n.rainSensor, style: text.bodySmall),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: Gap.md),
              Expanded(
                child: Panel(
                  padding: const EdgeInsets.all(Gap.lg),
                  color: safety.coDanger ? c.criticalSoft : c.surface,
                  borderColor: safety.coDanger
                      ? c.critical.withValues(alpha: 0.4)
                      : c.hairline,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: safety.coDanger
                                  ? c.critical.withValues(alpha: 0.16)
                                  : c.accentSoft,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              safety.coDanger
                                  ? PhosphorIconsFill.fire
                                  : PhosphorIconsRegular.shieldCheck,
                              size: 16,
                              color: safety.coDanger ? c.critical : c.accent,
                            ),
                          ),
                          const Spacer(),
                          LiveDot(
                            color: safety.coDanger ? c.critical : c.accent,
                            size: 6,
                          ),
                        ],
                      ),
                      const SizedBox(height: Gap.md),
                      Text(
                        safety.gasStatus,
                        style: AppTheme.mono(
                          size: 13.5,
                          weight: FontWeight.w700,
                          color: safety.coDanger ? c.critical : c.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${l10n.coSensor} · ${safety.coDanger ? l10n.coDanger : l10n.coNormal}',
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ZonesList extends StatelessWidget {
  const _ZonesList({
    required this.zones,
    required this.watering,
    this.isRainIrrigationActive = false,
  });
  final List<Zone> zones;
  final WateringSession? watering;
  final bool isRainIrrigationActive;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < zones.length; i++) ...[
          if (i > 0) const SizedBox(height: Gap.md),
          StaggeredReveal(
            index: i + 3,
            child: _ZoneBentoTile(
              zone: zones[i],
              watering: watering,
              isRainIrrigationActive: isRainIrrigationActive,
            ),
          ),
        ],
      ],
    );
  }
}

class _ZonesGrid extends StatelessWidget {
  const _ZonesGrid({
    required this.zones,
    required this.watering,
    this.isRainIrrigationActive = false,
  });
  final List<Zone> zones;
  final WateringSession? watering;
  final bool isRainIrrigationActive;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final itemWidth = (constraints.maxWidth - Gap.md) / 2;
        return Wrap(
          spacing: Gap.md,
          runSpacing: Gap.md,
          children: [
            for (var i = 0; i < zones.length; i++)
              SizedBox(
                width: itemWidth,
                child: StaggeredReveal(
                  index: i + 3,
                  child: _ZoneBentoTile(
                    zone: zones[i],
                    watering: watering,
                    isRainIrrigationActive: isRainIrrigationActive,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ZoneBentoTile extends StatelessWidget {
  const _ZoneBentoTile({
    required this.zone,
    this.watering,
    this.isRainIrrigationActive = false,
  });
  final Zone zone;
  final WateringSession? watering;
  final bool isRainIrrigationActive;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final isEn = Localizations.localeOf(context).languageCode == 'en';
    final bandTone = switch (zone.band) {
      MoistureBand.dry => Tone.warning,
      MoistureBand.optimal => Tone.accent,
      MoistureBand.saturated => Tone.water,
    };
    final targetHours = zone.targetPhotoperiodHours;
    final lightRatio = (zone.lightHoursToday / targetHours).clamp(0.0, 1.0);
    final advice = _computeWaterAdvice(zone);
    final activeSession = watering;
    final wateringThisZone = activeSession != null &&
        (activeSession.zoneId == zone.id || activeSession.zoneId == 'all');
    final rainWateringThisZone =
        isRainIrrigationActive && zone.soilMoisture < Greenhouse.rainTargetMoisture;

    return Pressable(
      onTap: () => _showZoneDetailSheet(context, zone.id),
      borderRadius: BorderRadius.circular(Radii.xl),
      semanticLabel: '${l10n.zoneLabel(zone.code)} ${l10n.zoneSpecies(zone)}',
      child: Panel(
        padding: const EdgeInsets.all(Gap.lg),
        borderColor: wateringThisZone || rainWateringThisZone
            ? c.water.withValues(alpha: 0.45)
            : (zone.band == MoistureBand.dry
                ? c.warning.withValues(alpha: 0.4)
                : null),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: bandTone.bg(c),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: bandTone.fg(c).withValues(alpha: 0.25),
                        ),
                      ),
                      child: _PlantBotanicalBadge(
                        species: zone.species,
                        color: bandTone.fg(c),
                        size: 24,
                      ),
                    ),
                    Positioned(
                      right: -4,
                      bottom: -4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: c.ink,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          zone.code,
                          style: AppTheme.mono(
                            size: 9.5,
                            weight: FontWeight.w700,
                            color: c.canvas,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: Gap.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${l10n.zoneSpecies(zone)} · ${l10n.potsCount(zone.potCount)}',
                        style: text.titleSmall,
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: Gap.xs,
                        runSpacing: Gap.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '${l10n.stage(zone.stage)} (${l10n.photoperiod(targetHours)})',
                            style: text.bodySmall,
                          ),
                          StatusPill(
                            label: l10n.moisture(zone.band),
                            tone: bandTone,
                            dense: true,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: Gap.sm),
                StatusPill(
                  label: l10n.soilStatusLabel(zone.soilStatus),
                  tone: bandTone,
                ),
              ],
            ),
            const SizedBox(height: Gap.md),
            Row(
              children: [
                Icon(PhosphorIconsRegular.sunDim, size: 14, color: c.inkFaint),
                const SizedBox(width: 5),
                Text(
                  l10n.lightToday(
                    zone.lightHoursToday.toStringAsFixed(1),
                    targetHours,
                  ),
                  style: AppTheme.mono(size: 11.5, color: c.inkMuted),
                ),
                const SizedBox(width: Gap.md),
                Expanded(
                  child: Meter(
                    value: lightRatio,
                    color: c.accent.withValues(alpha: 0.7),
                    height: 4,
                  ),
                ),
              ],
            ),
            if (wateringThisZone) ...[
              const SizedBox(height: Gap.sm + 2),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: Tone.water.bg(c),
                  borderRadius: BorderRadius.circular(Radii.md),
                  border: Border.all(color: c.water.withValues(alpha: 0.3)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          PhosphorIconsFill.drop,
                          size: 13,
                          color: c.water,
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            activeSession.isAuto
                                ? (isEn
                                    ? 'AI Auto-Watering active'
                                    : 'Auto-arrosage IA actif')
                                : l10n.wateringActive,
                            overflow: TextOverflow.ellipsis,
                            style: text.labelMedium!.copyWith(
                              color: c.water,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          l10n.secondsShort(activeSession.remainingSeconds),
                          style: AppTheme.mono(
                            size: 11.5,
                            weight: FontWeight.w700,
                            color: c.water,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Meter(
                      value: activeSession.progress,
                      color: c.water,
                      height: 4,
                    ),
                  ],
                ),
              ),
            ] else if (rainWateringThisZone) ...[
              const SizedBox(height: Gap.sm + 2),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: Tone.water.bg(c),
                  borderRadius: BorderRadius.circular(Radii.md),
                  border: Border.all(color: c.water.withValues(alpha: 0.3)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          PhosphorIconsFill.cloudRain,
                          size: 13,
                          color: c.water,
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            isEn
                                ? 'Rain watering (Roof open)'
                                : 'Arrosage pluie (Toit ouvert)',
                            overflow: TextOverflow.ellipsis,
                            style: text.labelMedium!.copyWith(
                              color: c.water,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          isEn ? 'Dry -> Wet' : 'Sec -> Humide',
                          style: AppTheme.mono(
                            size: 11.5,
                            weight: FontWeight.w700,
                            color: c.water,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Meter(
                      value: zone.isDry ? 0.4 : 1.0,
                      color: c.water,
                      height: 4,
                    ),
                  ],
                ),
              ),
            ] else if (advice.needsWater) ...[
              const SizedBox(height: Gap.sm + 2),
              Row(
                children: [
                  Icon(
                    PhosphorIconsRegular.dropHalf,
                    size: 13,
                    color: zone.band == MoistureBand.dry ? c.warning : c.water,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      zone.band == MoistureBand.dry
                          ? (isEn
                              ? 'Needs water · ${advice.mlPerPot} ml/pot (${advice.totalLiters.toStringAsFixed(1)} L)'
                              : 'Besoin d\'eau · ${advice.mlPerPot} ml/pot (${advice.totalLiters.toStringAsFixed(1)} L)')
                          : (isEn
                              ? 'Top-up suggested · ${advice.mlPerPot} ml/pot'
                              : 'Appoint conseillé · ${advice.mlPerPot} ml/pot'),
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall!.copyWith(
                        color: zone.band == MoistureBand.dry
                            ? c.warning
                            : c.inkMuted,
                        fontWeight: zone.band == MoistureBand.dry
                            ? FontWeight.w600
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Custom botanical vector silhouette tailored to each [PlantSpecies].
class _PlantBotanicalBadge extends StatelessWidget {
  const _PlantBotanicalBadge({
    required this.species,
    required this.color,
    this.size = 24,
  });

  final PlantSpecies species;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _SpeciesPainter(species: species, color: color),
        ),
      ),
    );
  }
}

class _SpeciesPainter extends CustomPainter {
  const _SpeciesPainter({required this.species, required this.color});

  final PlantSpecies species;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = color.withValues(alpha: 0.25);

    switch (species) {
      case PlantSpecies.tomato:
        // Vine stem + rounded fruit silhouette
        canvas.drawLine(Offset(w * 0.5, h * 0.16), Offset(w * 0.5, h * 0.36), stroke);
        final rect = Rect.fromCircle(
          center: Offset(w * 0.5, h * 0.60),
          radius: w * 0.28,
        );
        canvas.drawOval(rect, fill);
        canvas.drawOval(rect, stroke);
      case PlantSpecies.basil:
      case PlantSpecies.lettuce:
      case PlantSpecies.other:
        // Twin symmetrical botanical leaves
        final left = Path()
          ..moveTo(w * 0.5, h * 0.80)
          ..quadraticBezierTo(w * 0.14, h * 0.58, w * 0.26, h * 0.26)
          ..quadraticBezierTo(w * 0.48, h * 0.34, w * 0.5, h * 0.80);
        final right = Path()
          ..moveTo(w * 0.5, h * 0.80)
          ..quadraticBezierTo(w * 0.86, h * 0.58, w * 0.74, h * 0.26)
          ..quadraticBezierTo(w * 0.52, h * 0.34, w * 0.5, h * 0.80);
        canvas.drawPath(left, fill);
        canvas.drawPath(right, fill);
        canvas.drawPath(left, stroke);
        canvas.drawPath(right, stroke);
      case PlantSpecies.strawberry:
        // Heart-cone berry + calyx crown
        final berry = Path()
          ..moveTo(w * 0.5, h * 0.84)
          ..quadraticBezierTo(w * 0.18, h * 0.56, w * 0.28, h * 0.34)
          ..lineTo(w * 0.72, h * 0.34)
          ..quadraticBezierTo(w * 0.82, h * 0.56, w * 0.5, h * 0.84)
          ..close();
        canvas.drawPath(berry, fill);
        canvas.drawPath(berry, stroke);
        canvas.drawLine(Offset(w * 0.36, h * 0.24), Offset(w * 0.5, h * 0.34), stroke);
        canvas.drawLine(Offset(w * 0.64, h * 0.24), Offset(w * 0.5, h * 0.34), stroke);
      case PlantSpecies.pepper:
        final pod = Path()
          ..moveTo(w * 0.36, h * 0.30)
          ..quadraticBezierTo(w * 0.76, h * 0.32, w * 0.68, h * 0.72)
          ..quadraticBezierTo(w * 0.50, h * 0.90, w * 0.34, h * 0.72)
          ..close();
        canvas.drawPath(pod, fill);
        canvas.drawPath(pod, stroke);
        canvas.drawLine(Offset(w * 0.50, h * 0.16), Offset(w * 0.50, h * 0.30), stroke);
    }
  }

  @override
  bool shouldRepaint(_SpeciesPainter old) =>
      old.species != species || old.color != color;
}

class _ZoneWaterAdvice {
  const _ZoneWaterAdvice({
    required this.mlPerPot,
    required this.totalLiters,
    required this.recommendedSeconds,
    required this.minOptimalPct,
    required this.maxOptimalPct,
    required this.idealPct,
  });

  final int mlPerPot;
  final double totalLiters;
  final int recommendedSeconds;
  final int minOptimalPct;
  final int maxOptimalPct;
  final int idealPct;

  bool get needsWater => mlPerPot > 0;
}

_ZoneWaterAdvice _computeWaterAdvice(Zone zone) {
  final dbStage = zone.activeStageProfile;
  final (int minOpt, int maxOpt, int ideal, double stageWaterMl) = dbStage != null
      ? (
          dbStage.optimalMoistureMin.round(),
          dbStage.optimalMoistureMax.round(),
          dbStage.targetMoisturePct.round(),
          dbStage.waterMlPerPlant,
        )
      : switch (zone.species) {
          PlantSpecies.tomato => (
              55,
              72,
              64,
              zone.stage == GrowthStage.seedling ? 294.0 : 420.0,
            ),
          PlantSpecies.basil => (
              45,
              65,
              56,
              zone.stage == GrowthStage.seedling ? 154.0 : 220.0,
            ),
          PlantSpecies.lettuce => (
              55,
              75,
              65,
              zone.stage == GrowthStage.seedling ? 182.0 : 260.0,
            ),
          PlantSpecies.strawberry => (
              50,
              70,
              60,
              zone.stage == GrowthStage.seedling ? 210.0 : 300.0,
            ),
          PlantSpecies.pepper => (
              50,
              70,
              62,
              zone.stage == GrowthStage.seedling ? 252.0 : 360.0,
            ),
          PlantSpecies.other => (
              50,
              70,
              60,
              zone.stage == GrowthStage.seedling ? 220.0 : 340.0,
            ),
        };

  final deficit = (ideal - zone.soilMoisture).clamp(0.0, 55.0);

  if (zone.soilMoisture > maxOpt + 5 || deficit <= 3.5) {
    return _ZoneWaterAdvice(
      mlPerPot: 0,
      totalLiters: 0,
      recommendedSeconds: 15,
      minOptimalPct: minOpt,
      maxOptimalPct: maxOpt,
      idealPct: ideal,
    );
  }

  final mlPerPot =
      ((deficit / 30.0) * stageWaterMl).clamp(45.0, 650.0).round();
  final totalLiters = (mlPerPot * zone.potCount) / 1000.0;
  final recSeconds = deficit > 18 ? 45 : (deficit > 9 ? 30 : 20);

  return _ZoneWaterAdvice(
    mlPerPot: mlPerPot,
    totalLiters: totalLiters,
    recommendedSeconds: recSeconds,
    minOptimalPct: minOpt,
    maxOptimalPct: maxOpt,
    idealPct: ideal,
  );
}

Future<void> _showZoneDetailSheet(BuildContext context, String zoneId) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => _ZoneDetailSheet(zoneId: zoneId),
  );
}

class _ZoneDetailSheet extends StatelessWidget {
  const _ZoneDetailSheet({required this.zoneId});

  final String zoneId;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final isEn = Localizations.localeOf(context).languageCode == 'en';
    final vm = context.watch<GreenhouseViewModel>();
    final gh = vm.greenhouse;
    if (gh == null) return const SizedBox.shrink();

    final zone = gh.zoneById(zoneId) ?? gh.zones.first;
    final advice = _computeWaterAdvice(zone);
    final bandTone = switch (zone.band) {
      MoistureBand.dry => Tone.warning,
      MoistureBand.optimal => Tone.accent,
      MoistureBand.saturated => Tone.water,
    };
    final bandColor = bandTone.fg(c);
    final targetHours = zone.targetPhotoperiodHours;
    final lightRatio = (zone.lightHoursToday / targetHours).clamp(0.0, 1.0);
    final activeWatering = gh.watering;
    final wateringThisZone = activeWatering != null &&
        (activeWatering.zoneId == zone.id || activeWatering.zoneId == 'all');
    final series = zone.temperatureHistory.isNotEmpty
        ? zone.temperatureHistory
        : gh.temperatureHistory;

    final statusSummary = !zone.isDry
        ? (isEn
            ? 'Soil is Wet · No immediate watering needed'
            : 'Sol humide · Aucun arrosage immédiat requis')
        : (isEn
            ? 'Soil is Dry · Irrigation recommended'
            : 'Sol sec · Arrosage conseillé');

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.84,
      minChildSize: 0.55,
      maxChildSize: 0.95,
      builder: (context, scrollController) => ListView(
        controller: scrollController,
        padding: const EdgeInsets.fromLTRB(Gap.page, 0, Gap.page, Gap.xxl),
        children: [
          // Header: plant badge, species, zone code, pots count, close button
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: bandTone.bg(c),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: bandColor.withValues(alpha: 0.3)),
                ),
                child: _PlantBotanicalBadge(
                  species: zone.species,
                  color: bandColor,
                  size: 28,
                ),
              ),
              const SizedBox(width: Gap.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: c.ink,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            l10n.zoneLabel(zone.code),
                            style: AppTheme.mono(
                              size: 11,
                              weight: FontWeight.w700,
                              color: c.canvas,
                            ),
                          ),
                        ),
                        const SizedBox(width: Gap.xs + 2),
                        StatusPill(
                          label: l10n.moisture(zone.band),
                          tone: bandTone,
                          dense: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${l10n.zoneSpecies(zone)} · ${l10n.potsCount(zone.potCount)}',
                      style: text.titleLarge,
                    ),
                  ],
                ),
              ),
              Pressable(
                onTap: () => Navigator.of(context).pop(),
                borderRadius: BorderRadius.circular(Radii.pill),
                semanticLabel: l10n.cancel,
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: c.surfaceMuted,
                    shape: BoxShape.circle,
                    border: Border.all(color: c.hairline),
                  ),
                  child: Icon(PhosphorIconsRegular.x, size: 16, color: c.ink),
                ),
              ),
            ],
          ),

          const SizedBox(height: Gap.xl),

          // Water Requirements & Irrigation Calculator Card
          SectionLabel(isEn ? 'WATER NEEDS & HYDRATION' : 'BESOINS EN EAU'),
          const SizedBox(height: Gap.sm),
          Panel(
            padding: const EdgeInsets.all(Gap.lg),
            color: c.canvas,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 68,
                      height: 68,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: bandTone.bg(c),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: bandColor.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            l10n.soilStatusLabel(zone.soilStatus),
                            style: AppTheme.mono(
                              size: 14,
                              weight: FontWeight.w700,
                              color: bandColor,
                            ),
                          ),
                          Text(
                            isEn ? 'SOIL' : 'SOL',
                            style: AppTheme.mono(size: 8.5, color: c.inkFaint),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: Gap.lg),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            advice.needsWater
                                ? '${advice.mlPerPot} ml / pot'
                                : (isEn ? '0 ml needed' : '0 ml requis'),
                            style: AppTheme.mono(
                              size: 22,
                              weight: FontWeight.w700,
                              color: advice.needsWater ? c.water : c.accent,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            advice.needsWater
                                ? (isEn
                                    ? 'Total ${advice.totalLiters.toStringAsFixed(1)} L for ${zone.potCount} pots · Recommended ${advice.recommendedSeconds}s'
                                    : 'Total ${advice.totalLiters.toStringAsFixed(1)} L pour ${zone.potCount} pots · Durée conseillée ${advice.recommendedSeconds} s')
                                : statusSummary,
                            style: text.bodySmall!.copyWith(color: c.inkMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Gap.md),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Gap.md,
                    vertical: Gap.sm + 2,
                  ),
                  decoration: BoxDecoration(
                    color: c.surfaceMuted,
                    borderRadius: BorderRadius.circular(Radii.md),
                    border: Border.all(color: c.hairline),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _ZoneSpecMetric(
                          label: isEn ? 'Air Temp' : 'Temp. Air',
                          value:
                              '${zone.microclimate.airTemperature.toStringAsFixed(1)}°C',
                        ),
                      ),
                      Container(width: 1, height: 28, color: c.hairline),
                      const SizedBox(width: Gap.md),
                      Expanded(
                        child: _ZoneSpecMetric(
                          label: isEn ? 'Light' : 'Lumière',
                          value: zone.microclimate.lightStatus,
                        ),
                      ),
                      Container(width: 1, height: 28, color: c.hairline),
                      const SizedBox(width: Gap.md),
                      Expanded(
                        child: _ZoneSpecMetric(
                          label: isEn ? 'Soil Status' : 'État du sol',
                          value: l10n.soilStatusLabel(zone.soilStatus),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: Gap.md),
                if (wateringThisZone) ...[
                  Container(
                    padding: const EdgeInsets.all(Gap.md),
                    decoration: BoxDecoration(
                      color: Tone.water.bg(c),
                      borderRadius: BorderRadius.circular(Radii.md),
                      border: Border.all(color: c.water.withValues(alpha: 0.35)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              PhosphorIconsFill.drop,
                              size: 16,
                              color: c.water,
                            ),
                            const SizedBox(width: Gap.xs),
                            Expanded(
                              child: Row(
                                children: [
                                  if (activeWatering.isAuto &&
                                      !activeWatering.isEmergency) ...[
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: c.accent,
                                        borderRadius:
                                            BorderRadius.circular(Radii.pill),
                                      ),
                                      child: Text(
                                        'AUTO IA',
                                        style: AppTheme.mono(
                                          size: 9.5,
                                          weight: FontWeight.w700,
                                          color: c.onAccent,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: Gap.xs),
                                  ],
                                  Flexible(
                                    child: Text(
                                      activeWatering.isAuto
                                          ? '${isEn ? 'AI Auto-Watering' : 'Auto-arrosage IA'} · ${l10n.secondsShort(activeWatering.remainingSeconds)}'
                                          : '${l10n.wateringActive} · ${l10n.secondsShort(activeWatering.remainingSeconds)}',
                                      overflow: TextOverflow.ellipsis,
                                      style: text.titleSmall!
                                          .copyWith(color: c.water),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Pressable(
                              onTap: vm.stopWatering,
                              borderRadius: BorderRadius.circular(Radii.pill),
                              semanticLabel: l10n.stopWatering,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: c.surface,
                                  borderRadius:
                                      BorderRadius.circular(Radii.pill),
                                  border: Border.all(color: c.hairline),
                                ),
                                child: Text(
                                  l10n.stopWatering,
                                  style: text.labelMedium!
                                      .copyWith(color: c.water),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: Gap.sm),
                        Meter(
                          value: activeWatering.progress,
                          color: c.water,
                          height: 5,
                        ),
                      ],
                    ),
                  ),
                ] else
                  PrimaryButton(
                    label: advice.needsWater
                        ? '${l10n.waterNow} (${advice.recommendedSeconds} s)'
                        : l10n.waterNow,
                    icon: PhosphorIconsFill.drop,
                    tone: Tone.water,
                    onPressed: gh.tank.isLow
                        ? null
                        : () {
                            final ok = vm.startWatering(
                              zone.id,
                              advice.recommendedSeconds,
                            );
                            if (!ok && context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(l10n.wateringBlockedTank),
                                ),
                              );
                            }
                          },
                  ),
                if (gh.tank.isLow) ...[
                  const SizedBox(height: Gap.xs),
                  Text(
                    l10n.wateringBlockedTank,
                    style: text.bodySmall!.copyWith(color: c.warning),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: Gap.xl),

          // Growth Stage Section (moved from Control page)
          SectionLabel(
            l10n.growthStage,
            trailing: StatusPill(
              label: l10n.photoperiod(targetHours),
              tone: Tone.accent,
              dense: true,
            ),
          ),
          const SizedBox(height: Gap.xs),
          Text(l10n.growthStageBody, style: text.bodySmall),
          const SizedBox(height: Gap.sm),
          Panel(
            padding: const EdgeInsets.all(Gap.lg),
            color: c.canvas,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SlidingSegmentedControl<GrowthStage>(
                  expand: true,
                  dense: true,
                  value: zone.stage,
                  onChanged: (stage) => vm.setZoneStage(zone.id, stage),
                  options: [
                    SegmentOption(
                      value: GrowthStage.seedling,
                      label:
                          '${l10n.stageChild} · ${zone.plantProfile?.child.photoperiodHours ?? GrowthStage.seedling.photoperiodHours}h',
                      icon: PhosphorIconsRegular.plant,
                    ),
                    SegmentOption(
                      value: GrowthStage.adult,
                      label:
                          '${l10n.stageAdult} · ${zone.plantProfile?.adult.photoperiodHours ?? GrowthStage.adult.photoperiodHours}h',
                      icon: PhosphorIconsRegular.leaf,
                    ),
                  ],
                ),
                const SizedBox(height: Gap.md),
                Row(
                  children: [
                    Icon(PhosphorIconsRegular.sunDim, size: 15, color: c.accent),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        l10n.lightToday(
                          zone.lightHoursToday.toStringAsFixed(1),
                          targetHours,
                        ),
                        style: AppTheme.mono(size: 12, color: c.ink),
                      ),
                    ),
                    Text(
                      '${(lightRatio * 100).round()}%',
                      style: AppTheme.mono(
                        size: 12,
                        weight: FontWeight.w700,
                        color: c.accent,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Gap.xs + 2),
                Meter(value: lightRatio, color: c.accent, height: 6),
                const SizedBox(height: Gap.sm),
                Text(
                  zone.activeStageProfile != null
                      ? (isEn
                          ? '${l10n.zoneSpecies(zone)} (${zone.stage == GrowthStage.seedling ? "Child" : "Adult"}): ${zone.activeStageProfile!.waterMlPerPlant.round()} mL/plant · Optimal ${zone.activeStageProfile!.optimalMoistureMin.round()}–${zone.activeStageProfile!.optimalMoistureMax.round()}% moisture · ${zone.activeStageProfile!.optimalTempMinC.round()}–${zone.activeStageProfile!.optimalTempMaxC.round()}°C · ${targetHours}h LED.'
                          : '${l10n.zoneSpecies(zone)} (${zone.stage == GrowthStage.seedling ? "Enfant" : "Adulte"}) : ${zone.activeStageProfile!.waterMlPerPlant.round()} mL/plante · Humidité opt. ${zone.activeStageProfile!.optimalMoistureMin.round()}–${zone.activeStageProfile!.optimalMoistureMax.round()}% · ${zone.activeStageProfile!.optimalTempMinC.round()}–${zone.activeStageProfile!.optimalTempMaxC.round()}°C · LED ${targetHours}h.')
                      : (zone.stage == GrowthStage.seedling
                          ? (isEn
                              ? 'Seedling profile: gentler irrigation (-30% volume) & extended 16h LED photoperiod.'
                              : 'Profil Enfant : arrosage modéré (-30 % de volume) et photopériode LED prolongée à 16 h.')
                          : (isEn
                              ? 'Adult profile: full canopy water allowance & balanced 14h LED photoperiod.'
                              : 'Profil Adulte : apport complet pour le feuillage mature et photopériode LED de 14 h.')),
                  style: text.bodySmall,
                ),
              ],
            ),
          ),

          const SizedBox(height: Gap.xl),

          // Live 24h Moisture Profile inside Detail Sheet
          _DigitalTwinZoneChart(
            values: series,
            color: bandColor,
            zoneCode: zone.code,
            isEn: isEn,
          ),
        ],
      ),
    );
  }
}

class _ZoneSpecMetric extends StatelessWidget {
  const _ZoneSpecMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context)
              .textTheme
              .bodySmall!
              .copyWith(fontSize: 11, color: c.inkFaint),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTheme.mono(
            size: 13,
            weight: FontWeight.w700,
            color: c.ink,
          ),
        ),
      ],
    );
  }
}

/// Interactive event simulator bottom sheet triggered directly from the Home bar
/// so automated plant reactions (auto-watering, auto-ventilation, alerts) can
/// be tested and demonstrated live.
Future<void> _showEventSimulatorSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => const _EventSimulatorSheet(),
  );
}

class _EventSimulatorSheet extends StatelessWidget {
  const _EventSimulatorSheet();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final isEn = Localizations.localeOf(context).languageCode == 'en';
    final vm = context.watch<GreenhouseViewModel>();
    final gh = vm.greenhouse;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      minChildSize: 0.5,
      maxChildSize: 0.94,
      builder: (context, scrollController) => ListView(
        controller: scrollController,
        padding: const EdgeInsets.fromLTRB(Gap.page, 0, Gap.page, Gap.xxl),
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: c.accentSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  PhosphorIconsRegular.sparkle,
                  size: 19,
                  color: c.accent,
                ),
              ),
              const SizedBox(width: Gap.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isEn ? 'Event Simulator' : 'Simulateur d\'événements',
                      style: text.titleLarge,
                    ),
                    Text(
                      isEn
                          ? 'Trigger live sensor & AI automation tests'
                          : 'Testez les réactions automatiques et les capteurs en direct',
                      style: text.bodySmall,
                    ),
                  ],
                ),
              ),
              Pressable(
                onTap: () => Navigator.of(context).pop(),
                borderRadius: BorderRadius.circular(Radii.pill),
                semanticLabel: l10n.cancel,
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: c.surfaceMuted,
                    shape: BoxShape.circle,
                    border: Border.all(color: c.hairline),
                  ),
                  child: Icon(PhosphorIconsRegular.x, size: 16, color: c.ink),
                ),
              ),
            ],
          ),
          const SizedBox(height: Gap.lg),
          _SimEventCard(
            icon: PhosphorIconsFill.drop,
            title: isEn
                ? 'Dry Plant -> AI Auto-Watering'
                : 'Plante sèche -> Auto-arrosage IA',
            subtitle: isEn
                ? 'Drops driest zone to 24% soil moisture and triggers automatic 35s irrigation.'
                : 'Passe la zone la plus sèche à 24 % et lance immédiatement un auto-arrosage de 35 s.',
            tone: Tone.water,
            activeBadge: gh?.watering?.isAuto == true
                ? (isEn ? 'ACTIVE' : 'EN COURS')
                : null,
            onTap: () {
              vm.simulateAutoWatering();
              Navigator.of(context).pop();
            },
          ),
          const SizedBox(height: Gap.sm),
          _SimEventCard(
            icon: PhosphorIconsRegular.thermometerSimple,
            title: isEn
                ? 'Heatwave (33.8°C) -> Auto Vents'
                : 'Canicule (33,8 °C) -> Aération auto',
            subtitle: isEn
                ? 'Raises temperature above 30°C threshold, opening greenhouse vents and firing heat alert.'
                : 'Monte la température à 33,8 °C, ouvre l\'aération automatiquement et crée une alerte.',
            tone: Tone.warning,
            onTap: () {
              vm.simulateHeatWave();
              Navigator.of(context).pop();
            },
          ),
          const SizedBox(height: Gap.sm),
          _SimEventCard(
            icon: PhosphorIconsRegular.cloudRain,
            title: l10n.simulateRain,
            subtitle: isEn
                ? 'Detects rain: opens roof if a plant is thirsty (< 45%) until all reach 64%, then auto-closes.'
                : 'Détecte la pluie : ouvre le toit si une plante a soif (< 45 %) jusqu\'à 64 %, puis le referme.',
            tone: Tone.water,
            activeBadge: gh?.isRainIrrigationActive == true
                ? (isEn ? 'ROOF OPEN' : 'TOIT OUVERT')
                : (gh?.safety.isRaining == true
                    ? (isEn ? 'ROOF CLOSED' : 'TOIT FERMÉ')
                    : null),
            onTap: () {
              vm.simulateRain();
              Navigator.of(context).pop();
            },
          ),
          const SizedBox(height: Gap.sm),
          _SimEventCard(
            icon: PhosphorIconsRegular.dropHalf,
            title: l10n.simulateTankLow,
            subtitle: isEn
                ? 'Drops main reservoir to 22 L (< 20%) and engages dry-run pump safety lock.'
                : 'Descend le réservoir à 22 L (< 20 %) et verrouille la pompe par sécurité.',
            tone: Tone.warning,
            onTap: () {
              vm.simulateTankLow();
              Navigator.of(context).pop();
            },
          ),
          const SizedBox(height: Gap.sm),
          _SimEventCard(
            icon: PhosphorIconsRegular.waves,
            title: l10n.simulateLeak,
            subtitle: isEn
                ? 'Simulates unexpected manifold flow in Zone B and logs a critical leak alert.'
                : 'Simule un débit anormal en Zone B et déclenche une alerte critique de fuite.',
            tone: Tone.critical,
            onTap: () {
              vm.simulateLeak();
              Navigator.of(context).pop();
            },
          ),
          const SizedBox(height: Gap.sm),
          _SimEventCard(
            icon: PhosphorIconsRegular.fire,
            title: l10n.simulateCo,
            subtitle: isEn
                ? 'Triggers 182 ppm CO/smoke danger LED, emergency banner, and forced sprinkling.'
                : 'Déclenche 182 ppm CO, la LED rouge, la bannière d\'urgence et l\'aspersion forcée.',
            tone: Tone.critical,
            onTap: () {
              vm.simulateCo();
              Navigator.of(context).pop();
            },
          ),
          const SizedBox(height: Gap.lg),
          GhostButton(
            label: l10n.resetDemo,
            icon: PhosphorIconsRegular.clockCounterClockwise,
            onPressed: () {
              vm.resetDemo();
              Navigator.of(context).pop();
            },
          ),
        ],
      ),
    );
  }
}

class _SimEventCard extends StatelessWidget {
  const _SimEventCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.tone,
    required this.onTap,
    this.activeBadge,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Tone tone;
  final VoidCallback onTap;
  final String? activeBadge;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final fg = tone.fg(c);
    final bg = tone.bg(c);

    return Pressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Radii.lg),
      semanticLabel: title,
      child: Container(
        padding: const EdgeInsets.all(Gap.md),
        decoration: BoxDecoration(
          color: c.canvas,
          borderRadius: BorderRadius.circular(Radii.lg),
          border: Border.all(
            color: activeBadge != null ? fg.withValues(alpha: 0.45) : c.hairline,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: fg.withValues(alpha: 0.25)),
              ),
              child: Icon(icon, size: 18, color: fg),
            ),
            const SizedBox(width: Gap.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          style: text.titleSmall,
                        ),
                      ),
                      if (activeBadge != null) ...[
                        const SizedBox(width: Gap.xs),
                        StatusPill(label: activeBadge!, tone: tone, dense: true),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: text.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: Gap.sm),
            Icon(
              PhosphorIconsRegular.caretRight,
              size: 16,
              color: c.inkFaint,
            ),
          ],
        ),
      ),
    );
  }
}
