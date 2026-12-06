import '../../domain/models/alert.dart';
import '../../domain/models/diagnostic.dart';
import '../../domain/models/greenhouse.dart';
import '../../l10n/app_localizations.dart';

/// Maps domain enums to localized copy so models stay locale-agnostic.
extension DomainL10n on AppLocalizations {
  String species(PlantSpecies s) => switch (s) {
        PlantSpecies.tomato => speciesTomato,
        PlantSpecies.basil => speciesBasil,
        PlantSpecies.lettuce => speciesLettuce,
        PlantSpecies.strawberry => speciesStrawberry,
        PlantSpecies.pepper => speciesPepper,
        PlantSpecies.other => localeName == 'fr' ? 'Culture' : 'Crop',
      };

  String zoneSpecies(Zone z) {
    final custom = (z.plantProfile?.name ?? z.speciesName ?? '').trim();
    if (z.species != PlantSpecies.other) {
      return species(z.species);
    }
    return custom.isNotEmpty ? custom : species(z.species);
  }

  String stage(GrowthStage s) => switch (s) {
        GrowthStage.seedling => stageChild,
        GrowthStage.adult => stageAdult,
      };

  String moisture(MoistureBand b) => switch (b) {
        MoistureBand.dry => moistureDry,
        MoistureBand.optimal => localeName == 'fr' ? 'Humide' : 'Wet',
        MoistureBand.saturated => localeName == 'fr' ? 'Humide' : 'Wet',
      };

  String soilStatusLabel(SoilStatus s) => switch (s) {
        SoilStatus.dry => moistureDry,
        SoilStatus.wet => localeName == 'fr' ? 'Humide' : 'Wet',
      };

  String actuator(ActuatorType t) => switch (t) {
        ActuatorType.pump => actuatorPump,
        ActuatorType.valve => actuatorValve,
        ActuatorType.led => actuatorLed,
        ActuatorType.roof => actuatorRoof,
        ActuatorType.vents => actuatorVents,
      };

  String actuatorRule(ActuatorType t) => switch (t) {
        ActuatorType.pump => autoRulePump,
        ActuatorType.valve => autoRuleValve,
        ActuatorType.led => autoRuleLed,
        ActuatorType.roof => autoRuleRoof,
        ActuatorType.vents => autoRuleVents,
      };

  String actuatorState(Actuator a) {
    if (a.status == ActuatorStatus.fault) return stateError;
    final openable =
        a.type == ActuatorType.roof || a.type == ActuatorType.vents;
    if (openable) return a.isOn ? stateOpen : stateClosed;
    return a.isOn ? stateOn : stateOff;
  }

  String led(HardwareLed l) => switch (l) {
        HardwareLed.green => ledGreen,
        HardwareLed.orange => ledOrange,
        HardwareLed.red => ledRed,
      };

  String severity(AlertSeverity s) => switch (s) {
        AlertSeverity.critical => severityCritical,
        AlertSeverity.warning => severityWarning,
        AlertSeverity.info => severityInfo,
      };

  String alertTitle(GreenhouseAlert a) => switch (a.kind) {
        AlertKind.leak => alertLeakTitle,
        AlertKind.tankLow => alertTankLowTitle,
        AlertKind.coSmoke => alertCoTitle,
        AlertKind.rain => alertRainTitle,
        AlertKind.heat => alertHeatTitle,
        AlertKind.wateringDone => alertWateringDoneTitle,
        AlertKind.anomaly => a.customTitle ?? diseaseMildew,
      };

  String alertBody(GreenhouseAlert a) {
    String zone() => zoneLabel('${a.params['zone'] ?? '-'}');
    int n(String k) => (a.params[k] as int?) ?? 0;
    return switch (a.kind) {
      AlertKind.leak => alertLeakBody(zone()),
      AlertKind.tankLow => alertTankLowBody(n('percent')),
      AlertKind.coSmoke => alertCoBody(n('ppm')),
      AlertKind.rain => alertRainBody,
      AlertKind.heat => alertHeatBody('${a.params['temp'] ?? '-'}'),
      AlertKind.wateringDone => alertWateringDoneBody(zone(), n('seconds')),
      AlertKind.anomaly => a.customBody ?? '',
    };
  }

  String relative(DateTime t, {DateTime? now}) {
    final d = (now ?? DateTime.now()).difference(t);
    if (d.inMinutes < 1) return justNow;
    if (d.inHours < 1) return minutesAgo(d.inMinutes);
    return hoursAgo(d.inHours);
  }

  String disease(LeafDisease d) => switch (d) {
        LeafDisease.mildew => diseaseMildew,
        LeafDisease.earlyBlight => diseaseBlight,
        LeafDisease.healthy => diseaseHealthy,
      };

  String diseaseDescription(LeafDisease d) => switch (d) {
        LeafDisease.mildew => diseaseMildewBody,
        LeafDisease.earlyBlight => diseaseBlightBody,
        LeafDisease.healthy => diseaseHealthyBody,
      };

  String treatment(TreatmentStep s) => switch (s) {
        TreatmentStep.isolate => treatIsolate,
        TreatmentStep.humidity => treatHumidity,
        TreatmentStep.foliar => treatFoliar,
        TreatmentStep.remove => treatRemove,
        TreatmentStep.copper => treatCopper,
        TreatmentStep.monitor => treatMonitor,
        TreatmentStep.keep => treatKeep,
      };
}
