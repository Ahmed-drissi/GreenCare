/// Domain models mirroring the GreenCare class diagram
/// (Serre, Zone, Plante, Capteur, Actionneur, Alerte).
library;

enum GrowthStage {
  /// ENFANT: 16 h of LED light per day.
  seedling(16),

  /// ADULTE: 14 h of LED light per day.
  adult(14);

  const GrowthStage(this.photoperiodHours);
  final int photoperiodHours;
}

enum PlantSpecies { tomato, basil, lettuce, strawberry, pepper }

enum ActuatorType { pump, valve, led, roof, vents }

enum ActuatorStatus { active, inactive, fault }

/// Physical status LED on the greenhouse controller (US #7).
enum HardwareLed { green, orange, red }

enum MoistureBand { dry, optimal, saturated }

enum SoilStatus { dry, wet }

class Zone {
  const Zone({
    required this.id,
    required this.code,
    required this.species,
    required this.stage,
    required this.potCount,
    required this.soilMoisture,
    required this.lightHoursToday,
    SoilStatus? soilStatus,
    this.microclimate = const Microclimate(
      airTemperature: 24.0,
      airHumidity: 62.0,
      luminosityLux: 4500,
    ),
    this.temperatureHistory = const [],
  }) : soilStatus = soilStatus ?? (soilMoisture < 45 ? SoilStatus.dry : SoilStatus.wet);

  final String id;
  final String code;
  final PlantSpecies species;
  final GrowthStage stage;
  final int potCount;

  /// Internal fallback soil moisture; discrete sensor reports [soilStatus] (dry/wet).
  final double soilMoisture;
  final SoilStatus soilStatus;
  final double lightHoursToday;

  /// Zone-specific microclimate readings (temperature, air humidity, luminosity).
  final Microclimate microclimate;
  final List<double> temperatureHistory;

  bool get isDry => soilStatus == SoilStatus.dry;

  MoistureBand get band =>
      isDry ? MoistureBand.dry : MoistureBand.optimal;

  Zone copyWith({
    GrowthStage? stage,
    double? soilMoisture,
    SoilStatus? soilStatus,
    double? lightHoursToday,
    Microclimate? microclimate,
    List<double>? temperatureHistory,
  }) {
    final nextMoisture = soilMoisture ?? this.soilMoisture;
    final nextStatus = soilStatus ??
        (soilMoisture != null
            ? (soilMoisture < 45 ? SoilStatus.dry : SoilStatus.wet)
            : this.soilStatus);
    return Zone(
      id: id,
      code: code,
      species: species,
      stage: stage ?? this.stage,
      potCount: potCount,
      soilMoisture: nextMoisture,
      soilStatus: nextStatus,
      lightHoursToday: lightHoursToday ?? this.lightHoursToday,
      microclimate: microclimate ?? this.microclimate,
      temperatureHistory: temperatureHistory ?? this.temperatureHistory,
    );
  }
}

class Actuator {
  const Actuator({
    required this.type,
    required this.status,
    required this.isAuto,
  });

  final ActuatorType type;
  final ActuatorStatus status;
  final bool isAuto;

  bool get isOn => status == ActuatorStatus.active;

  Actuator copyWith({ActuatorStatus? status, bool? isAuto}) {
    return Actuator(
      type: type,
      status: status ?? this.status,
      isAuto: isAuto ?? this.isAuto,
    );
  }
}

class Microclimate {
  const Microclimate({
    required this.airTemperature,
    required this.airHumidity,
    required this.luminosityLux,
    this.lightStatus = 'Bright',
  });

  final double airTemperature;
  final double airHumidity;
  final double luminosityLux;
  final String lightStatus;
}

class SafetySensors {
  const SafetySensors({
    required this.isRaining,
    required this.coPpm,
    this.rainStatus = 'No Rain',
    this.gasStatus = 'Clean Air',
  });

  final bool isRaining;
  final int coPpm;
  final String rainStatus;
  final String gasStatus;

  bool get coDanger =>
      coPpm >= 50 || !gasStatus.toLowerCase().contains('clean');
}

class WaterTank {
  const WaterTank({required this.liters, required this.capacityLiters});

  final double liters;
  final int capacityLiters;

  double get ratio => (liters / capacityLiters).clamp(0, 1).toDouble();
  int get percent => (ratio * 100).round();
  bool get isLow => percent < 20;
}

/// Ongoing irrigation session with its safety auto-stop (US #16).
class WateringSession {
  const WateringSession({
    required this.zoneId,
    required this.totalSeconds,
    required this.remainingSeconds,
    this.isEmergency = false,
    this.isAuto = false,
  });

  final String zoneId;
  final int totalSeconds;
  final int remainingSeconds;
  final bool isEmergency;
  final bool isAuto;

  double get progress =>
      totalSeconds == 0 ? 0 : 1 - remainingSeconds / totalSeconds;
}

class Greenhouse {
  const Greenhouse({
    required this.id,
    required this.name,
    required this.location,
    required this.microclimate,
    required this.safety,
    required this.tank,
    required this.zones,
    required this.actuators,
    required this.temperatureHistory,
    required this.moistureHistory,
    required this.lastUpdate,
    required this.nextIrrigationMinutes,
    this.watering,
    this.isRainWatering = false,
  });

  final String id;
  final String name;
  final String location;
  final Microclimate microclimate;
  final SafetySensors safety;
  final WaterTank tank;
  final List<Zone> zones;
  final Map<ActuatorType, Actuator> actuators;
  final List<double> temperatureHistory;
  final List<double> moistureHistory;
  final DateTime lastUpdate;
  final int nextIrrigationMinutes;
  final WateringSession? watering;

  /// Latched true when rain begins hydrating a thirsty zone (< 45%) and stays
  /// true until all zones reach [rainTargetMoisture] (64%), preventing flapping.
  final bool isRainWatering;

  /// Soil moisture below which rain opens the roof automatically.
  static const double rainStartMoisture = 45.0;

  /// Target soil moisture all zones must reach before closing the roof again.
  static const double rainTargetMoisture = 64.0;

  double get averageMoisture => zones.isEmpty
      ? 0
      : zones.map((z) => z.soilMoisture).reduce((a, b) => a + b) /
          zones.length;

  int get dryZonesCount => zones.where((z) => z.isDry).length;
  int get wetZonesCount => zones.where((z) => !z.isDry).length;

  /// Zones needing rain hydration under hysteresis ([rainTargetMoisture] while
  /// actively rain-watering, otherwise [rainStartMoisture]).
  List<Zone> get zonesNeedingWater {
    final threshold = isRainWatering ? rainTargetMoisture : rainStartMoisture;
    return zones.where((z) => z.soilMoisture < threshold).toList();
  }

  /// True when at least one zone satisfies the hysteresis rain-watering check.
  bool get anyPlantNeedsWater => zonesNeedingWater.isNotEmpty;

  /// True when rain is detected and the latched cycle holds the roof open.
  bool get isRainIrrigationActive =>
      safety.isRaining &&
      isRainWatering &&
      actuators[ActuatorType.roof]?.isOn == true;

  HardwareLed get hardwareLed {
    if (safety.coDanger) return HardwareLed.red;
    if (tank.isLow ||
        zones.any((z) => z.band == MoistureBand.dry) ||
        actuators.values.any((a) => a.status == ActuatorStatus.fault)) {
      return HardwareLed.orange;
    }
    return HardwareLed.green;
  }

  Zone? zoneById(String id) {
    for (final z in zones) {
      if (z.id == id) return z;
    }
    return null;
  }

  Microclimate microclimateForZone(String? zoneId) {
    if (zoneId != null) {
      final z = zoneById(zoneId);
      if (z != null) return z.microclimate;
    }
    return zones.isNotEmpty ? zones.first.microclimate : microclimate;
  }

  List<double> temperatureHistoryForZone(String? zoneId) {
    if (zoneId != null) {
      final z = zoneById(zoneId);
      if (z != null && z.temperatureHistory.isNotEmpty) {
        return z.temperatureHistory;
      }
    }
    return temperatureHistory;
  }
}
