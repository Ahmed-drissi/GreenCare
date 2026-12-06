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
import '../../dashboard/view_models/greenhouse_view_model.dart';

/// Manual irrigation ("Arroser maintenant" + safety auto-stop US #13/#14/#16)
/// and actuator mode/state controls (US #17/#18/#20/#21).
class ControlView extends StatefulWidget {
  const ControlView({super.key});

  @override
  State<ControlView> createState() => _ControlViewState();
}

class _ControlViewState extends State<ControlView> {
  String? _selectedZoneId;
  int _selectedSeconds = 30;
  static const _durationOptions = [15, 30, 45, 60, 90];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final vm = context.watch<GreenhouseViewModel>();
    final gh = vm.greenhouse;

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth > 760;
        return CustomScrollView(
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
                      LoadState.loading => const _ControlSkeleton(),
                      LoadState.error => ErrorState(
                          title: l10n.connectionError,
                          body: l10n.connectionErrorBody,
                          retryLabel: l10n.retry,
                          onRetry: () => vm.load(),
                        ),
                      LoadState.ready when gh != null => _buildReady(
                          context,
                          l10n,
                          vm,
                          gh,
                          wide,
                        ),
                      _ => const _ControlSkeleton(),
                    },
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildReady(
    BuildContext context,
    AppLocalizations l10n,
    GreenhouseViewModel vm,
    Greenhouse gh,
    bool wide,
  ) {
    final text = Theme.of(context).textTheme;
    final zoneId =
        _selectedZoneId != null && gh.zoneById(_selectedZoneId!) != null
            ? _selectedZoneId!
            : gh.zones.first.id;

    final wateringPanel = _WateringControlPanel(
      gh: gh,
      vm: vm,
      selectedZoneId: zoneId,
      selectedSeconds: _selectedSeconds,
      durationOptions: _durationOptions,
      onSelectZone: (id) => setState(() => _selectedZoneId = id),
      onSelectSeconds: (sec) => setState(() => _selectedSeconds = sec),
    );

    final actuatorsSection = _ActuatorsPanel(gh: gh, vm: vm);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.controlTitle, style: text.headlineMedium),
        const SizedBox(height: Gap.xs),
        Text(l10n.controlSubtitle, style: text.bodyMedium),
        const SizedBox(height: Gap.xl),
        if (wide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 5, child: wateringPanel),
              const SizedBox(width: Gap.xl),
              Expanded(flex: 6, child: actuatorsSection),
            ],
          )
        else ...[
          wateringPanel,
          const SizedBox(height: Gap.xl),
          actuatorsSection,
        ],
      ],
    );
  }
}

class _ControlSkeleton extends StatelessWidget {
  const _ControlSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Shimmer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SkeletonBox(width: 210, height: 28),
          SizedBox(height: Gap.sm),
          SkeletonBox(width: 280, height: 16),
          SizedBox(height: Gap.xl),
          SkeletonBox(height: 240, radius: Radii.xl),
          SizedBox(height: Gap.xl),
          SkeletonBox(height: 320, radius: Radii.xl),
        ],
      ),
    );
  }
}

class _WateringControlPanel extends StatelessWidget {
  const _WateringControlPanel({
    required this.gh,
    required this.vm,
    required this.selectedZoneId,
    required this.selectedSeconds,
    required this.durationOptions,
    required this.onSelectZone,
    required this.onSelectSeconds,
  });

  final Greenhouse gh;
  final GreenhouseViewModel vm;
  final String selectedZoneId;
  final int selectedSeconds;
  final List<int> durationOptions;
  final ValueChanged<String> onSelectZone;
  final ValueChanged<int> onSelectSeconds;

  Color _bandColor(MoistureBand b, AppColors c) => switch (b) {
        MoistureBand.dry => c.warning,
        MoistureBand.optimal => c.accent,
        MoistureBand.saturated => c.water,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final isEn = Localizations.localeOf(context).languageCode == 'en';
    final session = gh.watering;
    final isWatering = session != null;
    final activeZone = session != null ? gh.zoneById(session.zoneId) : null;

    return StaggeredReveal(
      index: 0,
      child: Panel(
        padding: const EdgeInsets.all(Gap.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: SectionLabel(l10n.selectZone)),
                StatusPill(
                  label:
                      '${gh.dryZonesCount} ${l10n.moistureDry} · ${gh.wetZonesCount} ${l10n.soilStatusLabel(SoilStatus.wet)}',
                  tone: gh.dryZonesCount > 0 ? Tone.warning : Tone.water,
                  icon: PhosphorIconsRegular.dropHalf,
                  dense: true,
                ),
              ],
            ),
            const SizedBox(height: Gap.md),
            Wrap(
              spacing: Gap.sm,
              runSpacing: Gap.sm,
              children: [
                for (final z in gh.zones)
                  TactileChoicePill(
                    selected: selectedZoneId == z.id,
                    dotColor: _bandColor(z.band, c),
                    onTap: isWatering ? null : () => onSelectZone(z.id),
                    label:
                        '${l10n.zoneLabel(z.code)} · ${l10n.species(z.species)} (${l10n.soilStatusLabel(z.soilStatus)})',
                  ),
              ],
            ),
            const SizedBox(height: Gap.lg),
            SectionLabel(
              l10n.wateringDuration,
              trailing: Text(
                l10n.secondsShort(selectedSeconds),
                style: AppTheme.mono(
                  size: 13.5,
                  weight: FontWeight.w700,
                  color: c.accent,
                ),
              ),
            ),
            const SizedBox(height: Gap.sm),
            Wrap(
              spacing: Gap.sm,
              runSpacing: Gap.sm,
              children: [
                for (final sec in durationOptions)
                  TactileChoicePill(
                    selected: selectedSeconds == sec,
                    mono: true,
                    dense: true,
                    onTap: isWatering ? null : () => onSelectSeconds(sec),
                    label: l10n.secondsShort(sec),
                  ),
              ],
            ),
            const SizedBox(height: Gap.xl),
            if (isWatering) ...[
              Container(
                padding: const EdgeInsets.all(Gap.md),
                decoration: BoxDecoration(
                  color: session.isEmergency ? c.criticalSoft : c.accentSoft,
                  borderRadius: BorderRadius.circular(Radii.lg),
                  border: Border.all(
                    color: (session.isEmergency ? c.critical : c.accent)
                        .withValues(alpha: 0.35),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        LiveDot(
                          color: session.isEmergency ? c.critical : c.accent,
                        ),
                        const SizedBox(width: Gap.sm),
                        Expanded(
                          child: Row(
                            children: [
                              if (session.isAuto && !session.isEmergency) ...[
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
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
                                  session.isAuto
                                      ? '${isEn ? 'AI Auto-Watering' : 'Auto-arrosage IA'}${activeZone != null ? ' · ${l10n.zoneLabel(activeZone.code)}' : ''}'
                                      : l10n.wateringActive,
                                  overflow: TextOverflow.ellipsis,
                                  style: text.titleSmall,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          l10n.secondsShort(session.remainingSeconds),
                          style: AppTheme.mono(
                            size: 22,
                            weight: FontWeight.w700,
                            color: session.isEmergency ? c.critical : c.accent,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: Gap.sm),
                    Meter(
                      value: session.progress,
                      color: session.isEmergency ? c.critical : c.accent,
                      height: 8,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Gap.md),
              PrimaryButton(
                key: const Key('stop_watering_button'),
                label: l10n.stopWatering,
                icon: PhosphorIconsFill.stop,
                tone: Tone.critical,
                onPressed: () {
                  vm.stopWatering();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(l10n.wateringStopped)),
                  );
                },
              ),
            ] else ...[
              PrimaryButton(
                key: const Key('water_now_button'),
                label: l10n.waterNow,
                icon: PhosphorIconsFill.drop,
                onPressed: () {
                  final ok = vm.startWatering(selectedZoneId, selectedSeconds);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        ok ? l10n.wateringStarted : l10n.wateringBlockedTank,
                      ),
                    ),
                  );
                },
              ),
            ],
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
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    PhosphorIconsRegular.shieldCheck,
                    size: 16,
                    color: c.accent,
                  ),
                  const SizedBox(width: Gap.sm),
                  Expanded(
                    child: Text(
                      '${l10n.safetyAutoStop}: ${l10n.safetyAutoStopBody(vm.maxSafeWateringSeconds)}',
                      style: text.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActuatorsPanel extends StatelessWidget {
  const _ActuatorsPanel({required this.gh, required this.vm});
  final Greenhouse gh;
  final GreenhouseViewModel vm;

  IconData _icon(ActuatorType type) => switch (type) {
        ActuatorType.pump => PhosphorIconsRegular.waves,
        ActuatorType.valve => PhosphorIconsRegular.drop,
        ActuatorType.led => PhosphorIconsRegular.lightbulb,
        ActuatorType.roof => PhosphorIconsRegular.house,
        ActuatorType.vents => PhosphorIconsRegular.wind,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final ordered = [
      ActuatorType.led,
      ActuatorType.roof,
      ActuatorType.vents,
      ActuatorType.pump,
      ActuatorType.valve,
    ];

    return StaggeredReveal(
      index: 1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionLabel(l10n.actuators),
          const SizedBox(height: Gap.sm),
          Panel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < ordered.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  Builder(
                    builder: (context) {
                      final type = ordered[i];
                      final actuator = gh.actuators[type]!;
                      final isIrrigation = type == ActuatorType.pump ||
                          type == ActuatorType.valve;
                      final tone = actuator.status == ActuatorStatus.fault
                          ? Tone.critical
                          : actuator.isOn
                              ? Tone.accent
                              : Tone.neutral;

                      return Padding(
                        padding: const EdgeInsets.all(Gap.lg),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: tone.bg(c),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: tone
                                          .fg(c)
                                          .withValues(alpha: 0.25),
                                    ),
                                  ),
                                  child: Icon(
                                    _icon(type),
                                    size: 19,
                                    color: tone.fg(c),
                                  ),
                                ),
                                const SizedBox(width: Gap.md),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        l10n.actuator(type),
                                        style: text.titleSmall,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        l10n.actuatorRule(type),
                                        style: text.bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: Gap.sm),
                                StatusPill(
                                  label: l10n.actuatorState(actuator),
                                  tone: tone,
                                  dense: true,
                                ),
                              ],
                            ),
                            if (!isIrrigation) ...[
                              const SizedBox(height: Gap.md),
                              Row(
                                children: [
                                  SlidingSegmentedControl<bool>(
                                    dense: true,
                                    value: actuator.isAuto,
                                    onChanged: (auto) =>
                                        vm.setActuatorAuto(type, auto),
                                    options: [
                                      SegmentOption(
                                        value: true,
                                        label: l10n.modeAuto,
                                      ),
                                      SegmentOption(
                                        value: false,
                                        label: l10n.modeManual,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(width: Gap.sm),
                                  if (!actuator.isAuto)
                                    Expanded(
                                      child: Text(
                                        l10n.manualOverrideNotice,
                                        overflow: TextOverflow.ellipsis,
                                        style: text.bodySmall!.copyWith(
                                          color: c.inkFaint,
                                        ),
                                      ),
                                    )
                                  else
                                    const Spacer(),
                                  HardwareToggleSwitch(
                                    value: actuator.isOn,
                                    semanticLabel: l10n.actuator(type),
                                    onChanged: (on) =>
                                        vm.setActuatorOn(type, on),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
