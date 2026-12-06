enum AlertSeverity { critical, warning, info }

enum AlertKind { leak, tankLow, coSmoke, rain, heat, wateringDone, anomaly }

/// Alert raised by the greenhouse. Text is resolved in the UI layer from
/// [kind] and [params] (or [customTitle]/[customBody] for CV anomalies)
/// so it follows the active locale.
class GreenhouseAlert {
  const GreenhouseAlert({
    required this.id,
    required this.kind,
    required this.severity,
    required this.createdAt,
    this.params = const {},
    this.acknowledged = false,
    this.customTitle,
    this.customBody,
  });

  final String id;
  final AlertKind kind;
  final AlertSeverity severity;
  final DateTime createdAt;
  final Map<String, Object> params;
  final bool acknowledged;
  final String? customTitle;
  final String? customBody;

  GreenhouseAlert acknowledge() => GreenhouseAlert(
        id: id,
        kind: kind,
        severity: severity,
        createdAt: createdAt,
        params: params,
        acknowledged: true,
        customTitle: customTitle,
        customBody: customBody,
      );
}
