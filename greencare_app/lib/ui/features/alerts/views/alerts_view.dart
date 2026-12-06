import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../domain/models/alert.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../core/icons/phosphor_icons.dart';
import '../../../core/l10n_x.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/motion.dart';
import '../../../core/widgets/primitives.dart';
import '../../dashboard/view_models/greenhouse_view_model.dart';

/// Alerts center (US #19, #22, #23) with severity filtering & acknowledgement.
class AlertsView extends StatefulWidget {
  const AlertsView({super.key});

  @override
  State<AlertsView> createState() => _AlertsViewState();
}

class _AlertsViewState extends State<AlertsView> {
  AlertSeverity? _filter;

  Tone _tone(AlertSeverity s) => switch (s) {
        AlertSeverity.critical => Tone.critical,
        AlertSeverity.warning => Tone.warning,
        AlertSeverity.info => Tone.water,
      };

  IconData _icon(AlertKind kind) => switch (kind) {
        AlertKind.coSmoke => PhosphorIconsFill.fire,
        AlertKind.leak => PhosphorIconsFill.waves,
        AlertKind.tankLow => PhosphorIconsFill.dropHalf,
        AlertKind.rain => PhosphorIconsRegular.cloudRain,
        AlertKind.heat => PhosphorIconsRegular.thermometerSimple,
        AlertKind.wateringDone => PhosphorIconsRegular.checkCircle,
        AlertKind.anomaly => PhosphorIconsRegular.leaf,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final vm = context.watch<GreenhouseViewModel>();
    final all = vm.alerts;
    final filtered = _filter == null
        ? all
        : all.where((a) => a.severity == _filter).toList();
    final activeCount = vm.activeAlerts.length;

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 920),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  Gap.page,
                  Gap.lg,
                  Gap.page,
                  Gap.xxl,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l10n.alertsTitle, style: text.headlineMedium),
                    const SizedBox(height: Gap.xs),
                    Text(
                      l10n.alertsSubtitle(activeCount),
                      style: text.bodyMedium,
                    ),
                    const SizedBox(height: Gap.lg),
                    SlidingSegmentedControl<AlertSeverity?>(
                      value: _filter,
                      onChanged: (sev) => setState(() => _filter = sev),
                      options: [
                        SegmentOption<AlertSeverity?>(
                          value: null,
                          label: l10n.filterAll,
                        ),
                        for (final sev in AlertSeverity.values)
                          SegmentOption<AlertSeverity?>(
                            value: sev,
                            label: l10n.severity(sev),
                          ),
                      ],
                    ),
                    const SizedBox(height: Gap.xl),
                    if (filtered.isEmpty)
                      EmptyState(
                        icon: PhosphorIconsRegular.shieldCheck,
                        title: l10n.noAlertsTitle,
                        body: l10n.noAlertsBody,
                      )
                    else
                      Panel(
                        padding: EdgeInsets.zero,
                        child: Column(
                          children: [
                            for (var i = 0; i < filtered.length; i++) ...[
                              if (i > 0) const Divider(height: 1),
                              _AlertRow(
                                index: i,
                                alert: filtered[i],
                                tone: _tone(filtered[i].severity),
                                icon: _icon(filtered[i].kind),
                                onAcknowledge: () =>
                                    vm.acknowledge(filtered[i].id),
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AlertRow extends StatelessWidget {
  const _AlertRow({
    required this.index,
    required this.alert,
    required this.tone,
    required this.icon,
    required this.onAcknowledge,
  });

  final int index;
  final GreenhouseAlert alert;
  final Tone tone;
  final IconData icon;
  final VoidCallback onAcknowledge;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final barColor = alert.acknowledged ? c.hairline : tone.fg(c);

    return StaggeredReveal(
      index: index,
      child: Opacity(
        opacity: alert.acknowledged ? 0.65 : 1,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Left severity bar + timeline node
              Padding(
                padding: const EdgeInsets.only(left: Gap.md, top: Gap.lg, bottom: Gap.lg),
                child: Container(
                  width: 4,
                  decoration: BoxDecoration(
                    color: barColor,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Gap.md,
                    Gap.lg,
                    Gap.lg,
                    Gap.lg,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: tone.bg(c),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: tone.fg(c).withValues(alpha: 0.25),
                          ),
                        ),
                        child: Icon(icon, size: 19, color: tone.fg(c)),
                      ),
                      const SizedBox(width: Gap.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: Gap.sm,
                              runSpacing: Gap.xs,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(l10n.alertTitle(alert), style: text.titleSmall),
                                StatusPill(
                                  label: l10n.severity(alert.severity),
                                  tone: tone,
                                  dense: true,
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(l10n.alertBody(alert), style: text.bodyMedium),
                            const SizedBox(height: Gap.sm + 2),
                            Row(
                              children: [
                                Text(
                                  l10n.relative(alert.createdAt),
                                  style: AppTheme.mono(
                                    size: 11.5,
                                    color: c.inkFaint,
                                  ),
                                ),
                                const Spacer(),
                                if (alert.acknowledged)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: c.accentSoft,
                                      borderRadius: BorderRadius.circular(Radii.pill),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          PhosphorIconsRegular.checkCircle,
                                          size: 14,
                                          color: c.accent,
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          l10n.resolved,
                                          style: text.labelMedium!.copyWith(
                                            color: c.accent,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                else
                                  GhostButton(
                                    label: l10n.acknowledge,
                                    icon: PhosphorIconsRegular.check,
                                    onPressed: onAcknowledge,
                                  ),
                              ],
                            ),
                          ],
                        ),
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
