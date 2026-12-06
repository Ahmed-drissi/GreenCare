import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../../../data/repositories/diagnostic_repository.dart';
import '../../../../domain/models/diagnostic.dart';
import '../../../../domain/models/greenhouse.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../core/icons/phosphor_icons.dart';
import '../../../core/l10n_x.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/buttons.dart';
import '../../../core/widgets/markdown_text.dart';
import '../../../core/widgets/motion.dart';
import '../../../core/widgets/primitives.dart';
import '../../dashboard/view_models/greenhouse_view_model.dart';
import '../../settings/view_models/settings_view_model.dart';
import '../view_models/diagnostic_view_model.dart';
import '../widgets/web_camera_capture.dart';

/// Leaf disease visual diagnostic (US #33) powered directly in the frontend by
/// `plant_detector_int8.tflite` using photo upload or single camera snapshot.
class DiagnosticView extends StatefulWidget {
  const DiagnosticView({super.key});

  @override
  State<DiagnosticView> createState() => _DiagnosticViewState();
}

class _DiagnosticViewState extends State<DiagnosticView> {
  final ImagePicker _picker = ImagePicker();
  String? _selectedZoneId;
  bool _isPickingPhoto = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<DiagnosticViewModel>().ensureWarmedUp();
      }
    });
  }

  Future<void> _pickPhoto(bool fromCamera, Zone zone) async {
    final vm = context.read<DiagnosticViewModel>();
    if (vm.isAnalysing || _isPickingPhoto) return;
    setState(() => _isPickingPhoto = true);
    try {
      Uint8List? bytes;
      if (fromCamera && kIsWeb) {
        bytes = await captureStillPhotoFromWebCamera(context);
      } else {
        final picked = await _picker.pickImage(
          source: fromCamera ? ImageSource.camera : ImageSource.gallery,
          maxWidth: 1600,
          maxHeight: 1600,
        );
        bytes = await picked?.readAsBytes();
      }

      if (bytes != null && bytes.isNotEmpty && mounted) {
        final lang = context.read<SettingsViewModel>().locale.languageCode;
        await vm.analyseImage(bytes, zone: zone, lang: lang);
      }
    } finally {
      if (mounted) setState(() => _isPickingPhoto = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final vm = context.watch<DiagnosticViewModel>();
    final greenhouse = context.watch<GreenhouseViewModel>().greenhouse;
    final zones = greenhouse?.zones ?? const <Zone>[];
    final selectedZone = zones.isEmpty
        ? null
        : greenhouse?.zoneById(_selectedZoneId ?? '') ?? zones.first;
    final busy = _isPickingPhoto || vm.isAnalysing;
    final capturePanel = _CaptureAndStatusPanel(
      vm: vm,
      zones: zones,
      selectedZoneId: selectedZone?.id,
      onSelectZone: busy ? null : (id) => setState(() => _selectedZoneId = id),
      onPickPhoto: busy || selectedZone == null
          ? null
          : (fromCamera) => _pickPhoto(fromCamera, selectedZone),
    );
    final results = _ResultOrHistoryColumn(
      vm: vm,
      c: c,
      zoneLabels: {for (final zone in zones) zone.id: l10n.zoneLabel(zone.code)},
    );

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
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l10n.diagnoseTitle, style: text.headlineMedium),
                        const SizedBox(height: Gap.xs),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 620),
                          child: Text(
                            l10n.diagnoseSubtitle,
                            style: text.bodyMedium,
                          ),
                        ),
                        const SizedBox(height: Gap.xl),
                        if (wide)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(flex: 5, child: capturePanel),
                              const SizedBox(width: Gap.xl),
                              Expanded(flex: 6, child: results),
                            ],
                          )
                        else ...[
                          capturePanel,
                          const SizedBox(height: Gap.xl),
                          results,
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _CaptureAndStatusPanel extends StatelessWidget {
  const _CaptureAndStatusPanel({
    required this.vm,
    required this.zones,
    required this.selectedZoneId,
    required this.onSelectZone,
    required this.onPickPhoto,
  });

  final DiagnosticViewModel vm;
  final List<Zone> zones;
  final String? selectedZoneId;
  final ValueChanged<String>? onSelectZone;
  final Future<void> Function(bool fromCamera)? onPickPhoto;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final isEn = Localizations.localeOf(context).languageCode == 'en';

    return StaggeredReveal(
      index: 0,
      child: Panel(
        padding: const EdgeInsets.all(Gap.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: c.canvas,
                borderRadius: BorderRadius.circular(Radii.md),
                border: Border.all(color: c.hairline),
              ),
              child: Row(
                children: [
                  Icon(PhosphorIconsFill.leaf, size: 18, color: c.accent),
                  const SizedBox(width: Gap.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'plant_detector_int8.tflite',
                          style: AppTheme.mono(
                            size: 12.5,
                            weight: FontWeight.w700,
                            color: c.ink,
                          ),
                        ),
                        Text(
                          isEn
                              ? 'On-device YOLO26n · 29 PlantDoc classes (320×320)'
                              : 'Modèle embarqué YOLO26n · 29 classes PlantDoc (320×320)',
                          style: text.bodySmall!.copyWith(color: c.inkMuted),
                        ),
                      ],
                    ),
                  ),
                  StatusPill(
                    label: vm.modelReady
                        ? (isEn ? 'Ready' : 'Prêt')
                        : (isEn ? 'On-device' : 'Local'),
                    tone: Tone.accent,
                    dense: true,
                  ),
                ],
              ),
            ),
            const SizedBox(height: Gap.lg),
            SectionLabel(l10n.selectZone),
            const SizedBox(height: Gap.sm),
            Wrap(
              spacing: Gap.sm,
              runSpacing: Gap.sm,
              children: [
                for (final zone in zones)
                  Semantics(
                    selected: zone.id == selectedZoneId,
                    child: TactileChoicePill(
                      key: ValueKey('diagnose_zone_${zone.id}'),
                      label:
                          '${l10n.zoneLabel(zone.code)} · ${l10n.species(zone.species)}',
                      selected: zone.id == selectedZoneId,
                      onTap: onSelectZone == null
                          ? null
                          : () => onSelectZone!(zone.id),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: Gap.lg),
            _OpticalViewfinder(
              scanning: vm.isAnalysing,
              imageBytes: vm.previewBytes,
              result: vm.currentResult,
            ),
            const SizedBox(height: Gap.lg),
            if (vm.errorMessage != null) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(Gap.md),
                margin: const EdgeInsets.only(bottom: Gap.md),
                decoration: BoxDecoration(
                  color: c.criticalSoft,
                  borderRadius: BorderRadius.circular(Radii.md),
                  border: Border.all(color: c.critical.withValues(alpha: 0.35)),
                ),
                child: Text(
                  vm.errorMessage!,
                  style: text.bodySmall!.copyWith(color: c.critical),
                ),
              ),
            ],
            if (vm.isAnalysing)
              _AnalysisProgress(step: vm.currentStep ?? AnalysisStep.upload)
            else ...[
              Row(
                children: [
                  Expanded(
                    child: PrimaryButton(
                      key: const Key('diagnose_camera_button'),
                      label: l10n.takePhoto,
                      icon: PhosphorIconsRegular.camera,
                      onPressed: onPickPhoto == null
                          ? null
                          : () => onPickPhoto!(true),
                    ),
                  ),
                  const SizedBox(width: Gap.sm),
                  GhostButton(
                    key: const Key('diagnose_gallery_button'),
                    label: l10n.fromGallery,
                    icon: PhosphorIconsRegular.image,
                    onPressed: onPickPhoto == null
                        ? null
                        : () => onPickPhoto!(false),
                  ),
                ],
              ),
              const SizedBox(height: Gap.md),
              Text(
                isEn
                    ? 'Capture a single still photo or upload a leaf image to run plant_detector_int8.tflite directly in your browser/device.'
                    : 'Prenez une photo ou importez une image de feuille pour exécuter plant_detector_int8.tflite directement sur votre appareil.',
                style: text.bodySmall!.copyWith(color: c.inkFaint),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Photo preview HUD with reticle corners & optional bounding-box overlay.
class _OpticalViewfinder extends StatelessWidget {
  const _OpticalViewfinder({
    required this.scanning,
    this.imageBytes,
    this.result,
  });

  final bool scanning;
  final Uint8List? imageBytes;
  final LeafDiagnostic? result;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final isEn = Localizations.localeOf(context).languageCode == 'en';
    final hasImage = imageBytes != null && imageBytes!.isNotEmpty;
    final detections = result?.detections ?? const <DetectionBox>[];
    final top = detections.isNotEmpty ? detections.first : null;
    final healthy = result != null && result!.disease == LeafDisease.healthy;

    return Container(
      height: 240,
      width: double.infinity,
      decoration: BoxDecoration(
        color: c.canvas,
        borderRadius: BorderRadius.circular(Radii.lg),
        border: Border.all(
          color: scanning ? c.accent : c.hairline,
          width: scanning ? 1.4 : 1.0,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Radii.lg),
        child: Stack(
          children: [
            if (hasImage)
              Positioned.fill(
                child: Center(
                  child: AspectRatio(
                    aspectRatio: (result?.imageWidth != null &&
                            result?.imageHeight != null &&
                            result!.imageHeight! > 0)
                        ? result!.imageWidth! / result!.imageHeight!
                        : 1.0,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.memory(imageBytes!, fit: BoxFit.fill),
                        if (detections.isNotEmpty)
                          CustomPaint(
                            painter: _DetectionOverlayPainter(
                              detections: detections,
                              healthyColor: c.accent,
                              anomalyColor: c.warning,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              )
            else ...[
              Positioned.fill(
                child: CustomPaint(
                  painter: _ReticlePainter(
                    color: scanning ? c.accent : c.inkFaint,
                  ),
                ),
              ),
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      PhosphorIconsRegular.camera,
                      size: 38,
                      color: c.inkFaint,
                    ),
                    const SizedBox(height: Gap.sm),
                    Text(
                      isEn
                          ? 'Select a photo or take a snapshot'
                          : 'Importez ou prenez une photo',
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall!
                          .copyWith(color: c.inkMuted),
                    ),
                  ],
                ),
              ),
            ],
            // Top optical metadata HUD
            Positioned(
              left: 12,
              right: 12,
              top: 12,
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: c.surface.withValues(alpha: 0.92),
                      borderRadius: BorderRadius.circular(Radii.pill),
                      border: Border.all(color: c.hairline),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        LiveDot(
                          color: scanning ? c.accent : c.inkMuted,
                          size: 5,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'TFLITE INT8 · 320×320',
                          style: AppTheme.mono(
                            size: 10.5,
                            weight: FontWeight.w600,
                            color: c.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  if (result != null)
                    StatusPill(
                      label: top != null
                          ? '${(top.confidence * 100).round()}% · ${top.label}'
                          : l10n.disease(result!.disease),
                      tone: healthy ? Tone.accent : Tone.warning,
                      dense: true,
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

class _DetectionOverlayPainter extends CustomPainter {
  const _DetectionOverlayPainter({
    required this.detections,
    required this.healthyColor,
    required this.anomalyColor,
  });

  final List<DetectionBox> detections;
  final Color healthyColor;
  final Color anomalyColor;

  @override
  void paint(Canvas canvas, Size size) {
    for (final box in detections) {
      final color = box.isHealthy ? healthyColor : anomalyColor;
      final rect = Rect.fromLTRB(
        box.x1 * size.width,
        box.y1 * size.height,
        box.x2 * size.width,
        box.y2 * size.height,
      );
      canvas.drawRect(
        rect,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2,
      );

      final labelText = '${box.label} ${(box.confidence * 100).round()}%';
      final tp = TextPainter(
        text: TextSpan(
          text: labelText,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: size.width);

      final bgTop = (rect.top - tp.height - 6).clamp(0.0, size.height - tp.height - 6);
      final bgLeft = rect.left.clamp(0.0, (size.width - tp.width - 8).clamp(0.0, size.width));
      final bgRect = Rect.fromLTWH(bgLeft, bgTop, tp.width + 8, tp.height + 4);
      canvas.drawRRect(
        RRect.fromRectAndRadius(bgRect, const Radius.circular(4)),
        Paint()..color = color,
      );
      tp.paint(canvas, Offset(bgLeft + 4, bgTop + 2));
    }
  }

  @override
  bool shouldRepaint(_DetectionOverlayPainter old) =>
      old.detections != detections;
}

class _ReticlePainter extends CustomPainter {
  const _ReticlePainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;

    const m = 12.0;
    const arm = 16.0;

    canvas.drawLine(const Offset(m, m + arm), const Offset(m, m), p);
    canvas.drawLine(const Offset(m, m), const Offset(m + arm, m), p);
    canvas.drawLine(
      Offset(size.width - m - arm, m),
      Offset(size.width - m, m),
      p,
    );
    canvas.drawLine(
      Offset(size.width - m, m),
      Offset(size.width - m, m + arm),
      p,
    );
    canvas.drawLine(
      Offset(m, size.height - m - arm),
      Offset(m, size.height - m),
      p,
    );
    canvas.drawLine(
      Offset(m, size.height - m),
      Offset(m + arm, size.height - m),
      p,
    );
    canvas.drawLine(
      Offset(size.width - m - arm, size.height - m),
      Offset(size.width - m, size.height - m),
      p,
    );
    canvas.drawLine(
      Offset(size.width - m, size.height - m - arm),
      Offset(size.width - m, size.height - m),
      p,
    );
  }

  @override
  bool shouldRepaint(_ReticlePainter old) => old.color != color;
}

class _AnalysisProgress extends StatelessWidget {
  const _AnalysisProgress({required this.step});
  final AnalysisStep step;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final steps = [
      (AnalysisStep.upload, l10n.analyzeStep1),
      (AnalysisStep.detect, l10n.analyzeStep2),
      (AnalysisStep.plan, l10n.analyzeStep3),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            LiveDot(color: c.accent),
            const SizedBox(width: Gap.sm),
            Text(l10n.analyzing, style: text.titleSmall),
          ],
        ),
        const SizedBox(height: Gap.md),
        const Shimmer(child: SkeletonBox(height: 16, radius: Radii.pill)),
        const SizedBox(height: Gap.md),
        for (final (s, label) in steps)
          Padding(
            padding: const EdgeInsets.only(bottom: Gap.xs),
            child: Row(
              children: [
                Icon(
                  s.index < step.index
                      ? PhosphorIconsFill.checkCircle
                      : s.index == step.index
                          ? PhosphorIconsRegular.scan
                          : PhosphorIconsRegular.clock,
                  size: 16,
                  color: s.index <= step.index ? c.accent : c.inkFaint,
                ),
                const SizedBox(width: Gap.sm),
                Text(
                  label,
                  style: text.bodySmall!.copyWith(
                    color: s.index <= step.index ? c.ink : c.inkFaint,
                    fontWeight: s.index == step.index
                        ? FontWeight.w600
                        : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _ResultOrHistoryColumn extends StatelessWidget {
  const _ResultOrHistoryColumn({
    required this.vm,
    required this.c,
    required this.zoneLabels,
  });

  final DiagnosticViewModel vm;
  final AppColors c;
  final Map<String, String> zoneLabels;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final result = vm.currentResult;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (result != null) ...[
          _DiagnosisResultCard(
            result: result,
            vm: vm,
            zoneLabel: zoneLabels[result.zoneId],
          ),
          const SizedBox(height: Gap.xl),
        ],
        SectionLabel(l10n.diagnosticHistory),
        const SizedBox(height: Gap.sm),
        if (vm.history.isEmpty)
          EmptyState(
            icon: PhosphorIconsRegular.leaf,
            title: l10n.noDiagnosticsTitle,
            body: l10n.noDiagnosticsBody,
          )
        else
          Panel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < vm.history.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  Builder(
                    builder: (context) {
                      final item = vm.history[i];
                      final tone = item.disease == LeafDisease.healthy
                          ? Tone.accent
                          : Tone.warning;
                      final title = item.rawLabel.isNotEmpty
                          ? item.rawLabel
                          : l10n.disease(item.disease);
                      return Pressable(
                        onTap: () => vm.selectHistoryItem(item),
                        borderRadius: BorderRadius.circular(Radii.md),
                        semanticLabel: title,
                        child: Padding(
                          padding: const EdgeInsets.all(Gap.md),
                          child: Row(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: c.surfaceMuted,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: c.hairline),
                                  ),
                                  child: item.imageBytes != null
                                      ? Image.memory(
                                          item.imageBytes!,
                                          fit: BoxFit.cover,
                                        )
                                      : Icon(
                                          PhosphorIconsRegular.leaf,
                                          size: 20,
                                          color: c.accent,
                                        ),
                                ),
                              ),
                              const SizedBox(width: Gap.md),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(title, style: text.titleSmall),
                                    Text(
                                      [
                                        if (zoneLabels[item.zoneId]
                                            case final String zoneLabel)
                                          zoneLabel,
                                        '${item.detections.length} det.',
                                        l10n.relative(item.analysedAt),
                                      ].join(' · '),
                                      style: text.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              StatusPill(
                                label: '${(item.confidence * 100).round()}%',
                                tone: tone,
                                dense: true,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _DiagnosisResultCard extends StatelessWidget {
  const _DiagnosisResultCard({
    required this.result,
    required this.vm,
    required this.zoneLabel,
  });

  final LeafDiagnostic result;
  final DiagnosticViewModel vm;
  final String? zoneLabel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final isEn = Localizations.localeOf(context).languageCode == 'en';
    final healthy = result.disease == LeafDisease.healthy;
    final tone = healthy ? Tone.accent : Tone.warning;
    final confPct = (result.confidence * 100).round();
    final headline = result.rawLabel.isNotEmpty
        ? result.rawLabel
        : l10n.disease(result.disease);

    return StaggeredReveal(
      index: 0,
      child: Panel(
        padding: const EdgeInsets.all(Gap.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(Radii.md),
                  child: Container(
                    width: 88,
                    height: 88,
                    decoration: BoxDecoration(
                      color: c.surfaceMuted,
                      borderRadius: BorderRadius.circular(Radii.md),
                      border: Border.all(color: c.hairline),
                    ),
                    child: result.imageBytes != null
                        ? Image.memory(result.imageBytes!, fit: BoxFit.cover)
                        : Icon(
                            PhosphorIconsFill.leaf,
                            size: 32,
                            color: c.accent,
                          ),
                  ),
                ),
                const SizedBox(width: Gap.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: Gap.sm,
                        runSpacing: Gap.xs,
                        children: [
                          StatusPill(
                            label: l10n.resultDetected,
                            tone: tone,
                            dense: true,
                          ),
                          StatusPill(
                            label: l10n.confidence(confPct),
                            tone: Tone.neutral,
                            dense: true,
                          ),
                          if (zoneLabel != null)
                            StatusPill(
                              label: zoneLabel!,
                              tone: Tone.neutral,
                              dense: true,
                            ),
                        ],
                      ),
                      const SizedBox(height: Gap.sm),
                      Text(headline, style: text.titleLarge),
                      Text(
                        result.modelName,
                        style: AppTheme.mono(
                          size: 11.5,
                          color: c.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (result.detections.isEmpty) ...[
              const SizedBox(height: Gap.md),
              Text(
                isEn
                    ? 'No disease bounding boxes detected above 25% confidence on this leaf photo.'
                    : 'Aucune lésion détectée au-dessus du seuil de confiance de 25 % sur cette photo.',
                style: text.bodyMedium,
              ),
            ] else ...[
              const SizedBox(height: Gap.md),
              if (result.llmSummary != null && result.llmSummary!.isNotEmpty)
                MarkdownText(
                  data: result.llmSummary!,
                  style: text.bodyMedium!.copyWith(color: c.ink),
                )
              else
                Text(
                  l10n.diseaseDescription(result.disease),
                  style: text.bodyMedium,
                ),
            ],
            if (result.detections.length > 1) ...[
              const SizedBox(height: Gap.md),
              Wrap(
                spacing: Gap.xs + 2,
                runSpacing: Gap.xs + 2,
                children: [
                  for (final det in result.detections)
                    StatusPill(
                      label: '${det.label} · ${(det.confidence * 100).round()}%',
                      tone: det.isHealthy ? Tone.accent : Tone.warning,
                      dense: true,
                    ),
                ],
              ),
            ],
            const SizedBox(height: Gap.lg),
            const Divider(),
            const SizedBox(height: Gap.md),
            Row(
              children: [
                Expanded(child: SectionLabel(l10n.treatmentPlan)),
                if (result.llmSteps.isNotEmpty)
                  const StatusPill(
                    label: 'AI',
                    tone: Tone.accent,
                    icon: PhosphorIconsRegular.sparkle,
                    dense: true,
                  ),
              ],
            ),
            const SizedBox(height: Gap.sm),
            if (result.llmSteps.isNotEmpty)
              for (var i = 0; i < result.llmSteps.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: Gap.sm),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${i + 1}.',
                        style: AppTheme.mono(
                          size: 13,
                          weight: FontWeight.w600,
                          color: c.accent,
                        ),
                      ),
                      const SizedBox(width: Gap.sm),
                      Expanded(
                        child: MarkdownText(
                          data: result.llmSteps[i],
                          style: text.bodyMedium!.copyWith(color: c.ink),
                        ),
                      ),
                    ],
                  ),
                )
            else
              for (var i = 0; i < result.steps.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: Gap.sm),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${i + 1}.',
                        style: AppTheme.mono(
                          size: 13,
                          weight: FontWeight.w600,
                          color: c.accent,
                        ),
                      ),
                      const SizedBox(width: Gap.sm),
                      Expanded(
                        child: Text(
                          l10n.treatment(result.steps[i]),
                          style: text.bodyMedium!.copyWith(color: c.ink),
                        ),
                      ),
                    ],
                  ),
                ),
            const SizedBox(height: Gap.md),
            Wrap(
              spacing: Gap.sm,
              runSpacing: Gap.sm,
              children: [
                if (!healthy)
                  PrimaryButton(
                    label: vm.adjustmentsApplied
                        ? l10n.adjustmentsApplied
                        : l10n.applyAdjustments,
                    icon: vm.adjustmentsApplied
                        ? PhosphorIconsRegular.checkCircle
                        : PhosphorIconsRegular.wind,
                    expand: false,
                    onPressed: vm.adjustmentsApplied
                        ? null
                        : vm.applyClimateAdjustments,
                  ),
                GhostButton(
                  label: l10n.newScan,
                  icon: PhosphorIconsRegular.arrowsClockwise,
                  onPressed: vm.clearCurrentResult,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
