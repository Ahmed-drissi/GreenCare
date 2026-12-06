import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../domain/models/alert.dart';
import '../../domain/models/greenhouse.dart';
import '../services/backend_api_client.dart';

class GreenhouseUnavailableException implements Exception {
  const GreenhouseUnavailableException();
}

/// Greenhouse data gateway (telemetry, actuators and alerts).
/// Connects to the FastAPI backend when [apiClient] is authenticated, or falls
/// back to the simulated ESP32 gateway for isolated tests / offline previews.
class GreenhouseRepository extends ChangeNotifier {
  GreenhouseRepository({
    this.tick = const Duration(seconds: 3),
    this.connectDelay = const Duration(milliseconds: 1100),
    Random? random,
    BackendApiClient? apiClient,
  })  : _random = random ?? Random(7),
        _api = apiClient;

  final Duration tick;
  final Duration connectDelay;
  final Random _random;
  final BackendApiClient? _api;

  static const int maxSafeWateringSeconds = 90;

  Greenhouse? _greenhouse;
  Greenhouse? get greenhouse => _greenhouse;

  final List<GreenhouseAlert> _alerts = [];
  List<GreenhouseAlert> get alerts => List.unmodifiable(_alerts);

  bool _emergencyBannerVisible = false;
  bool get emergencyBannerVisible => _emergencyBannerVisible;

  Timer? _ticker;
  Timer? _wateringTimer;
  Timer? _rainTimer;
  int _alertSeq = 0;
  bool _disposed = false;
  bool _syncInFlight = false;
  bool _coBannerDismissed = false;
  final Map<String, List<double>> _zoneTempHistories = {};
  List<double> _sharedMoistureHistory = const [];
  final Map<String, PlantProfile> _plantProfiles = {};

  Map<String, PlantProfile> get plantProfiles => Map.unmodifiable(_plantProfiles);

  bool get isUsingBackend => _api != null && _api.hasToken;

  Future<Greenhouse> connect({bool simulateFailure = false}) async {
    _stopTicker();
    if (simulateFailure) {
      await Future<void>.delayed(connectDelay);
      if (_disposed) throw const GreenhouseUnavailableException();
      throw const GreenhouseUnavailableException();
    }

    if (isUsingBackend) {
      try {
        await _syncFromBackend(includeHistory: true);
        if (_disposed) throw const GreenhouseUnavailableException();
        _startTicker();
        _notify();
        return _greenhouse!;
      } catch (_) {
        if (_disposed) throw const GreenhouseUnavailableException();
        throw const GreenhouseUnavailableException();
      }
    }

    await Future<void>.delayed(connectDelay);
    if (_disposed) throw const GreenhouseUnavailableException();
    if (_greenhouse == null) {
      _greenhouse = _seed();
      _seedAlerts();
    }
    _startTicker();
    _notify();
    return _greenhouse!;
  }

  // ---------------------------------------------------------------- watering

  /// Starts manual irrigation (US #13/#14). Returns false when the reservoir
  /// is too low to water safely (US #23).
  bool startWatering(String zoneId, int seconds) {
    final gh = _greenhouse;
    if (gh == null || gh.tank.isLow) return false;
    final safeSeconds = seconds.clamp(5, maxSafeWateringSeconds);
    _setWatering(
      WateringSession(
        zoneId: zoneId,
        totalSeconds: safeSeconds,
        remainingSeconds: safeSeconds,
      ),
    );
    if (isUsingBackend) {
      unawaited(
        _api!
            .updateActuator(
              zoneId,
              'pump',
              state: true,
              autoCutoffSec: safeSeconds,
              isAuto: false,
            )
            .catchError((_) => <String, dynamic>{}),
      );
    }
    return true;
  }

  void stopWatering({bool completed = false}) {
    final gh = _greenhouse;
    final session = gh?.watering;
    _wateringTimer?.cancel();
    _wateringTimer = null;
    if (gh == null || session == null) return;
    if (isUsingBackend && !completed && session.zoneId != 'all') {
      unawaited(
        _api!
            .updateActuator(session.zoneId, 'pump', state: false)
            .catchError((_) => <String, dynamic>{}),
      );
    }
    if (completed && !session.isEmergency) {
      final zone = gh.zoneById(session.zoneId);
      _pushAlert(
        AlertKind.wateringDone,
        AlertSeverity.info,
        params: {
          'zone': zone?.code ?? session.zoneId,
          'seconds': session.totalSeconds,
        },
      );
    }
    _greenhouse = _copy(
      gh,
      clearWatering: true,
      actuators: _withActuators(gh.actuators, {
        ActuatorType.pump: ActuatorStatus.inactive,
        ActuatorType.valve: ActuatorStatus.inactive,
      }),
    );
    _notify();
  }

  void _setWatering(WateringSession session) {
    final gh = _greenhouse!;
    _wateringTimer?.cancel();
    _greenhouse = _copy(
      gh,
      watering: session,
      actuators: _withActuators(gh.actuators, {
        ActuatorType.pump: ActuatorStatus.active,
        ActuatorType.valve: ActuatorStatus.active,
      }),
    );
    _wateringTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _onWateringSecond();
    });
    _notify();
  }

  void _onWateringSecond() {
    final gh = _greenhouse;
    final session = gh?.watering;
    if (gh == null || session == null) return;
    final remaining = session.remainingSeconds - 1;
    final zones = gh.zones.map((z) {
      final targeted = session.zoneId == 'all' || z.id == session.zoneId;
      if (!targeted) return z;
      return z.copyWith(soilMoisture: min(88, z.soilMoisture + 0.85));
    }).toList();
    final tank = WaterTank(
      liters: max(0, gh.tank.liters - 0.6),
      capacityLiters: gh.tank.capacityLiters,
    );
    _greenhouse = _copy(
      gh,
      zones: zones,
      tank: tank,
      watering: WateringSession(
        zoneId: session.zoneId,
        totalSeconds: session.totalSeconds,
        remainingSeconds: max(0, remaining),
        isEmergency: session.isEmergency,
        isAuto: session.isAuto,
      ),
    );
    if (remaining <= 0) {
      stopWatering(completed: true);
    } else {
      _notify();
    }
  }

  // --------------------------------------------------------------- actuators

  void setActuatorOn(ActuatorType type, bool on) {
    final gh = _greenhouse;
    if (gh == null) return;
    if (type == ActuatorType.pump || type == ActuatorType.valve) {
      if (!on) stopWatering();
      return;
    }
    final current = gh.actuators[type]!;
    final next = Map<ActuatorType, Actuator>.of(gh.actuators)
      ..[type] = current.copyWith(
        status: on ? ActuatorStatus.active : ActuatorStatus.inactive,
        isAuto: false,
      );
    _greenhouse = _copy(gh, actuators: next);
    _notify();

    if (isUsingBackend) {
      final backendName = switch (type) {
        ActuatorType.led => 'led_lights',
        ActuatorType.roof => 'roof_hatch',
        ActuatorType.vents => 'ventilation',
        _ => null,
      };
      if (backendName != null) {
        for (final z in gh.zones) {
          unawaited(
            _api!
                .updateActuator(
                  z.id,
                  backendName,
                  state: on,
                  isAuto: false,
                  mode: type == ActuatorType.led ? 'MANUAL' : null,
                )
                .catchError((_) => <String, dynamic>{}),
          );
        }
      }
    }
  }

  void setActuatorAuto(ActuatorType type, bool auto) {
    final gh = _greenhouse;
    if (gh == null) return;
    final next = Map<ActuatorType, Actuator>.of(gh.actuators)
      ..[type] = gh.actuators[type]!.copyWith(isAuto: auto);
    _greenhouse = _applyAutoRules(_copy(gh, actuators: next));
    _notify();

    if (isUsingBackend) {
      final backendName = switch (type) {
        ActuatorType.pump || ActuatorType.valve => 'pump',
        ActuatorType.led => 'led_lights',
        ActuatorType.roof => 'roof_hatch',
        ActuatorType.vents => 'ventilation',
      };
      final currentState = gh.actuators[type]?.isOn ?? false;
      final futures = <Future<Map<String, dynamic>>>[];
      for (final z in gh.zones) {
        final mode = type == ActuatorType.led
            ? (auto
                ? (z.stage == GrowthStage.seedling ? 'AUTO_16H' : 'AUTO_14H')
                : 'MANUAL')
            : null;
        futures.add(
          _api!
              .updateActuator(
                z.id,
                backendName,
                state: currentState,
                isAuto: auto,
                mode: mode,
              )
              .catchError((_) => <String, dynamic>{}),
        );
      }
      if (auto) {
        unawaited(
          Future.wait(futures).then((_) => _syncFromBackend(includeHistory: false)).then((_) => _notify()).catchError((_) {}),
        );
      }
    }
  }

  void setZoneStage(String zoneId, GrowthStage stage) {
    final gh = _greenhouse;
    if (gh == null) return;
    _greenhouse = _copy(
      gh,
      zones: [
        for (final z in gh.zones) z.id == zoneId ? z.copyWith(stage: stage) : z,
      ],
    );
    _notify();
    if (isUsingBackend) {
      final apiStage = stage == GrowthStage.seedling ? 'CHILD' : 'ADULT';
      unawaited(
        _api!
            .updateZoneStage(zoneId, apiStage)
            .catchError((_) => <String, dynamic>{}),
      );
    }
  }

  // ------------------------------------------------------------------ alerts

  void acknowledgeAlert(String id) {
    final i = _alerts.indexWhere((a) => a.id == id);
    if (i == -1) return;
    _alerts[i] = _alerts[i].acknowledge();
    _notify();
    if (isUsingBackend && !id.startsWith('alert-')) {
      unawaited(
        _api!.acknowledgeAnomaly(id).catchError((_) => <String, dynamic>{}),
      );
    }
  }

  void dismissEmergencyBanner() {
    _coBannerDismissed = true;
    _emergencyBannerVisible = false;
    _notify();
  }

  // ------------------------------------------------------- demo simulations

  void _triggerBackendSimulation(String event, {String? zoneId}) {
    if (event == 'co_emergency') {
      _coBannerDismissed = false;
      _emergencyBannerVisible = true;
    } else if (event == 'reset') {
      _coBannerDismissed = false;
      _emergencyBannerVisible = false;
    }
    unawaited(
      _api!.simulateEvent(event, zoneId: zoneId).then((resp) {
        if (_disposed) return;
        _applyBackendSnapshot(resp);
        _notify();
      }).catchError((_) {}),
    );
  }

  /// Sequence diagram 1: CO detected -> forced sprinkling + red LED + push.
  void simulateCoEmergency() {
    final gh = _greenhouse;
    if (gh == null) return;
    if (isUsingBackend) {
      _triggerBackendSimulation('co_emergency');
      return;
    }
    _greenhouse = _copy(
      gh,
      safety: SafetySensors(isRaining: gh.safety.isRaining, coPpm: 182),
    );
    _pushAlert(AlertKind.coSmoke, AlertSeverity.critical,
        params: {'ppm': 182});
    _emergencyBannerVisible = true;
    _setWatering(
      const WateringSession(
        zoneId: 'all',
        totalSeconds: 60,
        remainingSeconds: 60,
        isEmergency: true,
      ),
    );
  }

  void simulateLeak() {
    final gh = _greenhouse;
    if (gh == null) return;
    if (isUsingBackend) {
      final targetId = gh.zones.length > 1 ? gh.zones[1].id : gh.zones.first.id;
      _triggerBackendSimulation('leak', zoneId: targetId);
      return;
    }
    _pushAlert(AlertKind.leak, AlertSeverity.critical,
        params: {'zone': gh.zones[1].code});
    _notify();
  }

  void simulateTankLow() {
    final gh = _greenhouse;
    if (gh == null) return;
    if (isUsingBackend) {
      _triggerBackendSimulation('tank_low');
      return;
    }
    _greenhouse = _copy(
      gh,
      tank: WaterTank(liters: 22, capacityLiters: gh.tank.capacityLiters),
    );
    _pushAlert(AlertKind.tankLow, AlertSeverity.warning,
        params: {'percent': _greenhouse!.tank.percent});
    _notify();
  }

  void simulateRain() {
    final gh = _greenhouse;
    if (gh == null) return;
    if (isUsingBackend) {
      _triggerBackendSimulation('rain');
      return;
    }
    final roofAuto = Map<ActuatorType, Actuator>.of(gh.actuators)
      ..[ActuatorType.roof] = gh.actuators[ActuatorType.roof]!.copyWith(
        isAuto: true,
      );
    final updated = _applyAutoRules(
      _copy(
        gh,
        safety: SafetySensors(isRaining: true, coPpm: gh.safety.coPpm),
        actuators: roofAuto,
        lastUpdate: DateTime.now(),
      ),
    );
    _greenhouse = updated;
    if (updated.isRainIrrigationActive) {
      _startRainTimer();
    } else {
      _rainTimer?.cancel();
      _rainTimer = null;
      _pushAlert(AlertKind.rain, AlertSeverity.info);
    }
    _notify();
  }

  void _startRainTimer() {
    _rainTimer?.cancel();
    _rainTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _onRainSecond();
    });
  }

  void _onRainSecond() {
    final gh = _greenhouse;
    if (gh == null || !gh.safety.isRaining) {
      _rainTimer?.cancel();
      _rainTimer = null;
      return;
    }
    if (!gh.isRainIrrigationActive) {
      _rainTimer?.cancel();
      _rainTimer = null;
      return;
    }

    final zones = gh.zones.map((z) {
      if (z.soilMoisture < Greenhouse.rainTargetMoisture) {
        return z.copyWith(
          soilMoisture: min(85.0, z.soilMoisture + 1.2),
        );
      }
      return z.copyWith(
        soilMoisture: min(85.0, z.soilMoisture + 0.2),
      );
    }).toList();

    final tank = WaterTank(
      liters: min(gh.tank.capacityLiters.toDouble(), gh.tank.liters + 1.0),
      capacityLiters: gh.tank.capacityLiters,
    );

    final next = _applyAutoRules(
      _copy(
        gh,
        zones: zones,
        tank: tank,
        lastUpdate: DateTime.now(),
      ),
    );
    _greenhouse = next;

    // Once latched rain-watering finishes (>= 64%), _applyAutoRules seals the roof.
    if (!next.isRainWatering) {
      _rainTimer?.cancel();
      _rainTimer = null;
      if (next.actuators[ActuatorType.roof]?.isOn == false) {
        _pushAlert(AlertKind.rain, AlertSeverity.info);
      }
    }
    _notify();
  }

  /// Drops target zone soil moisture to 24% and immediately starts automatic
  /// AI irrigation so the live auto-arrosage flow can be inspected anywhere.
  void simulateAutoWatering({String? zoneId}) {
    final gh = _greenhouse;
    if (gh == null) return;
    if (isUsingBackend) {
      _triggerBackendSimulation('auto_watering', zoneId: zoneId);
      return;
    }
    final target = (zoneId != null ? gh.zoneById(zoneId) : null) ??
        gh.zones.reduce((a, b) => a.soilMoisture <= b.soilMoisture ? a : b);
    final updatedZones = [
      for (final z in gh.zones)
        z.id == target.id ? z.copyWith(soilMoisture: 24) : z,
    ];
    final nextActuators = Map<ActuatorType, Actuator>.of(gh.actuators)
      ..[ActuatorType.pump] = gh.actuators[ActuatorType.pump]!.copyWith(
        isAuto: true,
      );
    _greenhouse = _applyAutoRules(
      _copy(
        gh,
        zones: updatedZones,
        tank: WaterTank(
          liters: max(gh.tank.liters, 260),
          capacityLiters: gh.tank.capacityLiters,
        ),
        actuators: nextActuators,
        lastUpdate: DateTime.now(),
      ),
    );
    if (_greenhouse!.isRainIrrigationActive &&
        (_rainTimer == null || !_rainTimer!.isActive)) {
      _startRainTimer();
    }
    _setWatering(
      WateringSession(
        zoneId: target.id,
        totalSeconds: 35,
        remainingSeconds: 35,
        isAuto: true,
      ),
    );
  }

  /// Spikes greenhouse temperature so the auto-ventilation rule triggers.
  void simulateHeatWave() {
    final gh = _greenhouse;
    if (gh == null) return;
    if (isUsingBackend) {
      _triggerBackendSimulation('heat_wave');
      return;
    }
    final micro = Microclimate(
      airTemperature: 33.8,
      airHumidity: gh.microclimate.airHumidity,
      luminosityLux: gh.microclimate.luminosityLux,
    );
    _greenhouse = _applyAutoRules(
      _copy(
        gh,
        microclimate: micro,
        temperatureHistory: [...gh.temperatureHistory.skip(1), 33.8],
        lastUpdate: DateTime.now(),
      ),
    );
    _pushAlert(
      AlertKind.heat,
      AlertSeverity.warning,
      params: {'temp': '33.8'},
    );
    _notify();
  }

  void resetDemo() {
    if (isUsingBackend) {
      _triggerBackendSimulation('reset');
      return;
    }
    _wateringTimer?.cancel();
    _wateringTimer = null;
    _rainTimer?.cancel();
    _rainTimer = null;
    _greenhouse = _seed();
    _alerts.clear();
    _seedAlerts();
    _emergencyBannerVisible = false;
    _notify();
  }

  // ---------------------------------------------------------------- internal

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(tick, (_) => _onTick());
  }

  void _stopTicker() {
    _ticker?.cancel();
    _ticker = null;
  }

  void _onTick() {
    if (isUsingBackend) {
      if (_syncInFlight) return;
      _syncInFlight = true;
      unawaited(
        _syncFromBackend(includeHistory: false)
            .then((_) => _notify())
            .catchError((_) {})
            .whenComplete(() => _syncInFlight = false),
      );
      return;
    }

    final gh = _greenhouse;
    if (gh == null) return;
    double jitter(double v, double amp, double lo, double hi) =>
        (v + (_random.nextDouble() * 2 - 1) * amp).clamp(lo, hi).toDouble();

    final micro = Microclimate(
      airTemperature: jitter(gh.microclimate.airTemperature, 0.25, 14, 38),
      airHumidity: jitter(gh.microclimate.airHumidity, 0.8, 30, 95),
      luminosityLux: jitter(gh.microclimate.luminosityLux, 380, 800, 42000),
    );
    final watering = gh.watering;
    final zones = gh.zones.map((z) {
      final beingWatered = (watering != null &&
              (watering.zoneId == 'all' || watering.zoneId == z.id)) ||
          (gh.isRainIrrigationActive &&
              z.soilMoisture < Greenhouse.rainTargetMoisture);
      final ledOn = gh.actuators[ActuatorType.led]!.isOn;
      final zoneMicro = Microclimate(
        airTemperature: jitter(z.microclimate.airTemperature, 0.25, 14, 38),
        airHumidity: jitter(z.microclimate.airHumidity, 0.8, 30, 95),
        luminosityLux: jitter(z.microclimate.luminosityLux, 380, 800, 42000),
      );
      final nextZoneHist = z.temperatureHistory.isNotEmpty
          ? [...z.temperatureHistory.skip(1), zoneMicro.airTemperature]
          : <double>[zoneMicro.airTemperature];
      return z.copyWith(
        soilMoisture: beingWatered
            ? z.soilMoisture
            : max(12, z.soilMoisture - _random.nextDouble() * 0.18),
        lightHoursToday: min(
          z.stage.photoperiodHours.toDouble(),
          z.lightHoursToday + (ledOn ? 0.004 : 0.001),
        ),
        microclimate: zoneMicro,
        temperatureHistory: nextZoneHist,
      );
    }).toList();

    final updatedGh = _applyAutoRules(
      _copy(
        gh,
        microclimate: micro,
        zones: zones,
        temperatureHistory: [
          ...gh.temperatureHistory.skip(1),
          micro.airTemperature,
        ],
        moistureHistory: [
          ...gh.moistureHistory.skip(1),
          zones.map((z) => z.soilMoisture).reduce((a, b) => a + b) /
              zones.length,
        ],
        lastUpdate: DateTime.now(),
      ),
    );

    if (updatedGh.isRainIrrigationActive &&
        (_rainTimer == null || !_rainTimer!.isActive)) {
      _startRainTimer();
    }

    if (updatedGh.watering == null &&
        !updatedGh.tank.isLow &&
        updatedGh.actuators[ActuatorType.pump]?.isAuto == true) {
      final driest = updatedGh.zones.reduce(
        (a, b) => a.soilMoisture <= b.soilMoisture ? a : b,
      );
      if (driest.soilMoisture < 28) {
        _greenhouse = updatedGh;
        _setWatering(
          WateringSession(
            zoneId: driest.id,
            totalSeconds: 30,
            remainingSeconds: 30,
            isAuto: true,
          ),
        );
        return;
      }
    }

    _greenhouse = updatedGh;
    _notify();
  }

  Greenhouse _applyAutoRules(Greenhouse gh) {
    final bool nextRainWatering;
    if (!gh.safety.isRaining) {
      nextRainWatering = false;
    } else if (gh.isRainWatering) {
      // Hysteresis latch: keep watering until every zone reaches 64%.
      nextRainWatering =
          gh.zones.any((z) => z.soilMoisture < Greenhouse.rainTargetMoisture);
    } else {
      // Only open for rain when a zone is genuinely thirsty (< 45%).
      nextRainWatering =
          gh.zones.any((z) => z.soilMoisture < Greenhouse.rainStartMoisture);
    }

    final changes = <ActuatorType, ActuatorStatus>{};
    final roof = gh.actuators[ActuatorType.roof]!;
    if (roof.isAuto) {
      if (gh.safety.isRaining) {
        changes[ActuatorType.roof] =
            nextRainWatering ? ActuatorStatus.active : ActuatorStatus.inactive;
      } else {
        changes[ActuatorType.roof] = ActuatorStatus.active;
      }
    }
    final vents = gh.actuators[ActuatorType.vents]!;
    if (vents.isAuto) {
      final hot = gh.microclimate.airTemperature > 30 ||
          gh.microclimate.airHumidity > 80;
      changes[ActuatorType.vents] =
          hot ? ActuatorStatus.active : ActuatorStatus.inactive;
    }
    if (changes.isEmpty && nextRainWatering == gh.isRainWatering) return gh;
    return _copy(
      gh,
      actuators: changes.isEmpty ? null : _withActuators(gh.actuators, changes),
      isRainWatering: nextRainWatering,
    );
  }

  Map<ActuatorType, Actuator> _withActuators(
    Map<ActuatorType, Actuator> source,
    Map<ActuatorType, ActuatorStatus> changes,
  ) {
    final next = Map<ActuatorType, Actuator>.of(source);
    changes.forEach((type, status) {
      next[type] = next[type]!.copyWith(status: status);
    });
    return next;
  }

  void _pushAlert(
    AlertKind kind,
    AlertSeverity severity, {
    Map<String, Object> params = const {},
    DateTime? at,
  }) {
    _alerts.insert(
      0,
      GreenhouseAlert(
        id: 'alert-${_alertSeq++}',
        kind: kind,
        severity: severity,
        createdAt: at ?? DateTime.now(),
        params: params,
      ),
    );
  }

  void _seedAlerts() {
    final now = DateTime.now();
    _pushAlert(
      AlertKind.wateringDone,
      AlertSeverity.info,
      params: {'zone': 'A', 'seconds': 45},
      at: now.subtract(const Duration(hours: 3)),
    );
    _pushAlert(
      AlertKind.heat,
      AlertSeverity.warning,
      params: {'temp': '31.4'},
      at: now.subtract(const Duration(minutes: 42)),
    );
  }

  Greenhouse _seed() {
    final rnd = Random(3);
    List<double> wave(double base, double amp, double noise) => List.generate(
          24,
          (i) =>
              base +
              sin(i / 24 * 2 * pi - pi / 2) * amp +
              (rnd.nextDouble() * 2 - 1) * noise,
        );
    return Greenhouse(
      id: 'serre-sousse-01',
      name: 'Serre Chott Mariem',
      location: 'Sousse, Sahel, Tunisie',
      microclimate: const Microclimate(
        airTemperature: 24.6,
        airHumidity: 63,
        luminosityLux: 18400,
      ),
      safety: const SafetySensors(isRaining: false, coPpm: 4),
      tank: const WaterTank(liters: 312, capacityLiters: 500),
      zones: [
        Zone(
          id: 'z-a',
          code: 'A',
          species: PlantSpecies.tomato,
          stage: GrowthStage.adult,
          potCount: 12,
          soilMoisture: 58,
          lightHoursToday: 9.4,
          microclimate: const Microclimate(
            airTemperature: 24.6,
            airHumidity: 63,
            luminosityLux: 18400,
          ),
          temperatureHistory: wave(24.2, 3.8, 0.5),
        ),
        Zone(
          id: 'z-b',
          code: 'B',
          species: PlantSpecies.basil,
          stage: GrowthStage.seedling,
          potCount: 18,
          soilMoisture: 31,
          lightHoursToday: 11.2,
          microclimate: const Microclimate(
            airTemperature: 25.4,
            airHumidity: 59,
            luminosityLux: 19600,
          ),
          temperatureHistory: wave(25.0, 4.1, 0.5),
        ),
        Zone(
          id: 'z-c',
          code: 'C',
          species: PlantSpecies.lettuce,
          stage: GrowthStage.seedling,
          potCount: 24,
          soilMoisture: 66,
          lightHoursToday: 10.7,
          microclimate: const Microclimate(
            airTemperature: 22.8,
            airHumidity: 68,
            luminosityLux: 15200,
          ),
          temperatureHistory: wave(22.4, 3.4, 0.5),
        ),
        Zone(
          id: 'z-d',
          code: 'D',
          species: PlantSpecies.strawberry,
          stage: GrowthStage.adult,
          potCount: 9,
          soilMoisture: 49,
          lightHoursToday: 8.9,
          microclimate: const Microclimate(
            airTemperature: 23.9,
            airHumidity: 64,
            luminosityLux: 17100,
          ),
          temperatureHistory: wave(23.5, 3.6, 0.5),
        ),
      ],
      actuators: const {
        ActuatorType.pump: Actuator(
            type: ActuatorType.pump,
            status: ActuatorStatus.inactive,
            isAuto: true),
        ActuatorType.valve: Actuator(
            type: ActuatorType.valve,
            status: ActuatorStatus.inactive,
            isAuto: true),
        ActuatorType.led: Actuator(
            type: ActuatorType.led,
            status: ActuatorStatus.active,
            isAuto: true),
        ActuatorType.roof: Actuator(
            type: ActuatorType.roof,
            status: ActuatorStatus.active,
            isAuto: true),
        ActuatorType.vents: Actuator(
            type: ActuatorType.vents,
            status: ActuatorStatus.inactive,
            isAuto: true),
      },
      temperatureHistory: wave(23, 4.2, 0.6),
      moistureHistory: wave(54, 6, 1.4),
      lastUpdate: DateTime.now(),
      nextIrrigationMinutes: 38,
    );
  }

  Greenhouse _copy(
    Greenhouse gh, {
    Microclimate? microclimate,
    SafetySensors? safety,
    WaterTank? tank,
    List<Zone>? zones,
    Map<ActuatorType, Actuator>? actuators,
    List<double>? temperatureHistory,
    List<double>? moistureHistory,
    DateTime? lastUpdate,
    WateringSession? watering,
    bool clearWatering = false,
    bool? isRainWatering,
  }) {
    return Greenhouse(
      id: gh.id,
      name: gh.name,
      location: gh.location,
      microclimate: microclimate ?? gh.microclimate,
      safety: safety ?? gh.safety,
      tank: tank ?? gh.tank,
      zones: zones ?? gh.zones,
      actuators: actuators ?? gh.actuators,
      temperatureHistory: temperatureHistory ?? gh.temperatureHistory,
      moistureHistory: moistureHistory ?? gh.moistureHistory,
      lastUpdate: lastUpdate ?? gh.lastUpdate,
      nextIrrigationMinutes: gh.nextIrrigationMinutes,
      watering: clearWatering ? null : (watering ?? gh.watering),
      isRainWatering: isRainWatering ?? gh.isRainWatering,
    );
  }

  Future<void> _syncFromBackend({required bool includeHistory}) async {
    final api = _api!;
    final liveResp = await api.getLiveTelemetry();
    if (_disposed) return;

    if (includeHistory || _zoneTempHistories.isEmpty) {
      try {
        final histResp = await api.getTelemetryHistory(limit: 200);
        final items =
            (histResp['items'] as List<dynamic>?)?.cast<Map<String, dynamic>>() ??
                const [];
        final byZoneTemp = <String, List<double>>{};
        final moistures = <double>[];
        for (final row in items) {
          final zid = row['zone_id']?.toString() ?? '';
          final t = (row['temperature'] as num?)?.toDouble();
          final m = (row['soil_moisture'] as num?)?.toDouble();
          if (zid.isNotEmpty && t != null) {
            byZoneTemp.putIfAbsent(zid, () => <double>[]).add(t);
          }
          if (m != null) moistures.add(m);
        }
        _zoneTempHistories
          ..clear()
          ..addAll({
            for (final e in byZoneTemp.entries)
              e.key: e.value.length > 24
                  ? e.value.sublist(e.value.length - 24)
                  : e.value,
          });
        if (moistures.isNotEmpty) {
          _sharedMoistureHistory = moistures.length > 24
              ? moistures.sublist(moistures.length - 24)
              : moistures;
        }
      } catch (_) {
        // Keep current cached history if history fetch fails transiently.
      }
    }

    List<Map<String, dynamic>>? fetchedAnoms;
    try {
      final anomResp = await api.getAnomalies();
      fetchedAnoms = (anomResp['active_anomalies'] as List<dynamic>?)
          ?.cast<Map<String, dynamic>>();
    } catch (_) {
      // Non-fatal if anomalies endpoint fails transiently.
    }

    _applyBackendSnapshot(liveResp, activeAnomaliesList: fetchedAnoms);
  }

  void _applyBackendSnapshot(
    Map<String, dynamic> liveResp, {
    List<Map<String, dynamic>>? activeAnomaliesList,
  }) {
    final rawProfiles = liveResp['plant_profiles'];
    if (rawProfiles is List) {
      for (final item in rawProfiles) {
        if (item is Map<String, dynamic>) {
          final prof = PlantProfile.fromJson(item);
          if (prof.id.isNotEmpty) {
            _plantProfiles[prof.id] = prof;
          }
          if (prof.name.isNotEmpty) {
            _plantProfiles[prof.name.toLowerCase()] = prof;
          }
        }
      }
    }

    final zonesRaw =
        (liveResp['zones'] as List<dynamic>?)?.cast<Map<String, dynamic>>() ??
            const [];
    final liveMap =
        (liveResp['live_telemetry'] as Map<String, dynamic>?) ?? const {};
    final actsMap =
        (liveResp['actuators'] as Map<String, dynamic>?) ?? const {};

    final zones = <Zone>[];
    for (var i = 0; i < zonesRaw.length; i++) {
      final zMeta = zonesRaw[i];
      final zid = zMeta['id'].toString();
      final rawReading =
          (liveMap[zid] as Map<String, dynamic>?) ?? const <String, dynamic>{};
      final nestedLive = rawReading['live'] is Map<String, dynamic>
          ? rawReading['live'] as Map<String, dynamic>
          : rawReading;
      final sensors = nestedLive['sensors'] is Map<String, dynamic>
          ? nestedLive['sensors'] as Map<String, dynamic>
          : null;

      final temp = (sensors?['temperature_c'] as num?)?.toDouble() ??
          (nestedLive['temperature'] as num?)?.toDouble() ??
          24.0;
      final hum = (sensors?['humidity_percent'] as num?)?.toDouble() ??
          (nestedLive['air_humidity'] as num?)?.toDouble() ??
          62.0;
      final lightStatus = (sensors?['light_status'] ??
              nestedLive['light_status'] ??
              'Bright')
          .toString();
      final lux = (nestedLive['luminosity'] as num?)?.toDouble() ??
          (lightStatus.toLowerCase().contains('bright')
              ? 6500.0
              : lightStatus.toLowerCase().contains('dim')
                  ? 2200.0
                  : 300.0);

      final rawSoil =
          (sensors?['soil_moisture_raw'] ?? nestedLive['soil_moisture_raw'])
              as num?;
      final soilStatusRaw =
          (sensors?['soil_status'] ?? nestedLive['soil_status'] ?? '')
              .toString()
              .trim();
      final SoilStatus soilStatus;
      final double moisture;
      if (rawSoil != null) {
        final clamped = rawSoil.toDouble().clamp(0.0, 4095.0);
        moisture =
            (nestedLive['soil_moisture'] as num?)?.toDouble() ??
            ((1.0 - (clamped / 4095.0)) * 100.0);
        soilStatus = soilStatusRaw.isNotEmpty
            ? (soilStatusRaw.toLowerCase().contains('dry')
                  ? SoilStatus.dry
                  : SoilStatus.wet)
            : (clamped > 2800.0 ? SoilStatus.dry : SoilStatus.wet);
      } else if (soilStatusRaw.isNotEmpty) {
        final isDry = soilStatusRaw.toLowerCase().contains('dry');
        soilStatus = isDry ? SoilStatus.dry : SoilStatus.wet;
        moisture =
            (nestedLive['soil_moisture'] as num?)?.toDouble() ??
            (isDry ? 20.0 : 75.0);
      } else {
        moisture = (nestedLive['soil_moisture'] as num?)?.toDouble() ?? 50.0;
        soilStatus = moisture < 45 ? SoilStatus.dry : SoilStatus.wet;
      }

      final hist = List<double>.of(_zoneTempHistories[zid] ?? const []);
      if (hist.isEmpty) {
        hist.addAll(List<double>.filled(12, temp));
      } else if ((hist.last - temp).abs() > 0.01) {
        hist.add(temp);
        if (hist.length > 24) hist.removeAt(0);
      }
      _zoneTempHistories[zid] = hist;

      final stage = zMeta['growth_stage']?.toString().toUpperCase() == 'CHILD'
          ? GrowthStage.seedling
          : GrowthStage.adult;
      final rawSpecies = zMeta['species']?.toString() ?? '';
      final rawSpeciesName =
          (zMeta['species_name']?.toString() ?? rawSpecies).trim();
      final rawZoneProf = zMeta['plant_profile'];
      final PlantProfile? zoneProfile;
      if (rawZoneProf is Map<String, dynamic>) {
        zoneProfile = PlantProfile.fromJson(rawZoneProf);
        if (zoneProfile.id.isNotEmpty) {
          _plantProfiles[zoneProfile.id] = zoneProfile;
        }
      } else {
        zoneProfile = _plantProfiles[rawSpeciesName.toLowerCase()] ??
            _plantProfiles[
                rawSpeciesName.toLowerCase().replaceAll(RegExp(r'\s+'), '_')];
      }

      zones.add(
        Zone(
          id: zid,
          code: _zoneCodeFrom(zMeta, i),
          species: _speciesFrom(rawSpeciesName.isNotEmpty ? rawSpeciesName : rawSpecies),
          speciesName: zoneProfile?.name ?? (rawSpeciesName.isNotEmpty ? rawSpeciesName : null),
          plantProfile: zoneProfile,
          stage: stage,
          potCount: (zMeta['plant_count'] as num?)?.toInt() ?? 12,
          soilMoisture: moisture,
          soilStatus: soilStatus,
          lightHoursToday: stage == GrowthStage.seedling ? 11.2 : 9.4,
          microclimate: Microclimate(
            airTemperature: temp,
            airHumidity: hum,
            luminosityLux: lux,
            lightStatus: lightStatus,
          ),
          temperatureHistory: hist,
        ),
      );
    }

    // Parse active anomalies either from explicit list or RTDB map in snapshot
    final rawAnoms = activeAnomaliesList ??
        (() {
          final map = liveResp['active_anomalies'];
          if (map is Map<String, dynamic>) {
            return map.entries
                .where((e) => e.value is Map<String, dynamic>)
                .map((e) => {'id': e.key, ...(e.value as Map<String, dynamic>)})
                .toList();
          }
          return null;
        })();

    if (rawAnoms != null) {
      final zoneCodeMap = {for (final z in zones) z.id: z.code};
      _alerts
        ..clear()
        ..addAll(rawAnoms.map((a) {
          final id = (a['id'] ?? '').toString();
          final type = (a['anomaly_type'] ?? 'Leaf Anomaly').toString();
          final zId = (a['zone_id'] ?? '').toString();
          final zCode = zoneCodeMap[zId] ?? zId;
          final conf = ((a['confidence'] as num?)?.toDouble() ?? 0.0) * 100;
          final ts = (a['timestamp'] as num?)?.toInt() ??
              (DateTime.now().millisecondsSinceEpoch ~/ 1000);
          final ack = a['acknowledged'] == true;
          final createdAt = DateTime.fromMillisecondsSinceEpoch(ts * 1000);

          if (type.startsWith('CO_EMERGENCY:')) {
            final ppm = int.tryParse(type.split(':').last) ?? 180;
            return GreenhouseAlert(
              id: id,
              kind: AlertKind.coSmoke,
              severity: AlertSeverity.critical,
              createdAt: createdAt,
              params: {'ppm': ppm},
              acknowledged: ack,
            );
          }
          if (type.startsWith('WATER_LEAK:')) {
            return GreenhouseAlert(
              id: id,
              kind: AlertKind.leak,
              severity: AlertSeverity.critical,
              createdAt: createdAt,
              params: {'zone': zCode},
              acknowledged: ack,
            );
          }
          if (type.startsWith('TANK_LOW:')) {
            final pct = int.tryParse(type.split(':').last) ?? 10;
            return GreenhouseAlert(
              id: id,
              kind: AlertKind.tankLow,
              severity: AlertSeverity.warning,
              createdAt: createdAt,
              params: {'percent': pct},
              acknowledged: ack,
            );
          }
          if (type.startsWith('HEAT_WAVE:')) {
            final tempVal = type.split(':').last;
            return GreenhouseAlert(
              id: id,
              kind: AlertKind.heat,
              severity: AlertSeverity.warning,
              createdAt: createdAt,
              params: {'temp': tempVal},
              acknowledged: ack,
            );
          }

          return GreenhouseAlert(
            id: id.isEmpty ? 'anom-$ts' : id,
            kind: AlertKind.anomaly,
            severity: conf >= 90 ? AlertSeverity.critical : AlertSeverity.warning,
            createdAt: createdAt,
            acknowledged: ack,
            customTitle: type,
            customBody: '$zId · ${a['plant_id'] ?? ''} (${conf.round()}%)',
          );
        }));
      _alerts.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }

    final primaryZid = zones.isNotEmpty ? zones.first.id : 'zone_1';
    final primaryRaw =
        (liveMap[primaryZid] as Map<String, dynamic>?) ?? const {};
    final primaryReading = primaryRaw['live'] is Map<String, dynamic>
        ? primaryRaw['live'] as Map<String, dynamic>
        : primaryRaw;
    final primarySensors = primaryReading['sensors'] is Map<String, dynamic>
        ? primaryReading['sensors'] as Map<String, dynamic>
        : null;
    final primaryActs =
        (actsMap[primaryZid] as Map<String, dynamic>?) ?? const {};

    // Check if any zone currently has an active pump in RTDB.
    WateringSession? activeWatering;
    bool anyPumpActive = false;
    bool pumpAuto = true;
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    for (final entry in actsMap.entries) {
      final zoneActs = entry.value as Map<String, dynamic>?;
      final pump = zoneActs?['pump'] as Map<String, dynamic>?;
      if (pump != null && pump['is_auto'] == false) {
        pumpAuto = false;
      }
      if (pump != null && pump['state'] == true) {
        anyPumpActive = true;
        final isEmerg = pump['is_emergency'] == true;
        final isAuto = pump['is_auto'] == true;
        final total = (pump['auto_cutoff_sec'] as num?)?.toInt() ?? 30;
        final startedAt = (pump['started_at'] as num?)?.toInt() ?? nowSec;
        final remaining = (total - (nowSec - startedAt)).clamp(1, total);
        activeWatering ??= WateringSession(
          zoneId: isEmerg ? 'all' : entry.key,
          totalSeconds: total,
          remainingSeconds: remaining,
          isEmergency: isEmerg,
          isAuto: isAuto,
        );
      }
    }

    final tankPct =
        ((primaryReading['water_tank_level'] as num?)?.toDouble() ?? 80.0)
            .clamp(0.0, 100.0);
    final gasStatus = (primarySensors?['gas_status'] ??
            primaryReading['gas_status'] ??
            'Clean Air')
        .toString();
    final coLevel = (primaryReading['co_level'] as num?)?.round() ??
        (gasStatus.toLowerCase().contains('clean') ? 16 : 180);
    final rainStatus = (primarySensors?['rain_status'] ??
            primaryReading['rain_status'] ??
            (primaryReading['rain'] == true ? 'Rain' : 'No Rain'))
        .toString();
    final isRaining = primaryReading['rain'] == true ||
        (!rainStatus.toLowerCase().contains('no') &&
            rainStatus.toLowerCase().contains('rain'));
    final lastTsRaw = (primaryReading['last_updated'] as num?)?.toInt();
    final lastTsMs = lastTsRaw != null
        ? (lastTsRaw > 1000000000000 ? lastTsRaw : lastTsRaw * 1000)
        : null;

    if (coLevel >= 50 || !gasStatus.toLowerCase().contains('clean')) {
      if (!_coBannerDismissed) _emergencyBannerVisible = true;
    } else {
      _coBannerDismissed = false;
      _emergencyBannerVisible = false;
    }

    final ledCfg = primaryActs['led_lights'] as Map<String, dynamic>?;
    final roofCfg = primaryActs['roof_hatch'] as Map<String, dynamic>?;
    final ventCfg = primaryActs['ventilation'] as Map<String, dynamic>?;
    final ledMode = ledCfg?['mode']?.toString() ?? 'AUTO_16H';
    final isRainWatering = roofCfg?['rain_watering'] == true;

    final actuators = <ActuatorType, Actuator>{
      ActuatorType.pump: Actuator(
        type: ActuatorType.pump,
        status: anyPumpActive ? ActuatorStatus.active : ActuatorStatus.inactive,
        isAuto: pumpAuto,
      ),
      ActuatorType.valve: Actuator(
        type: ActuatorType.valve,
        status: anyPumpActive ? ActuatorStatus.active : ActuatorStatus.inactive,
        isAuto: pumpAuto,
      ),
      ActuatorType.led: Actuator(
        type: ActuatorType.led,
        status: ledCfg?['state'] == true
            ? ActuatorStatus.active
            : ActuatorStatus.inactive,
        isAuto: ledCfg?['is_auto'] != false && ledMode.startsWith('AUTO'),
      ),
      ActuatorType.roof: Actuator(
        type: ActuatorType.roof,
        status: roofCfg?['state'] == true
            ? ActuatorStatus.active
            : ActuatorStatus.inactive,
        isAuto: roofCfg?['is_auto'] != false,
      ),
      ActuatorType.vents: Actuator(
        type: ActuatorType.vents,
        status: ventCfg?['state'] == true
            ? ActuatorStatus.active
            : ActuatorStatus.inactive,
        isAuto: ventCfg?['is_auto'] != false,
      ),
    };

    final primaryMicro = zones.isNotEmpty
        ? zones.first.microclimate
        : const Microclimate(
            airTemperature: 24.0,
            airHumidity: 62.0,
            luminosityLux: 4500.0,
          );
    final avgMoisture = zones.isEmpty
        ? 50.0
        : zones.map((z) => z.soilMoisture).reduce((a, b) => a + b) /
            zones.length;

    _greenhouse = Greenhouse(
      id: 'serre-sousse-01',
      name: 'Serre Chott Mariem',
      location: zonesRaw.isNotEmpty
          ? (zonesRaw.first['location']?.toString() ?? 'Sousse, Sahel, Tunisie')
          : 'Sousse, Sahel, Tunisie',
      microclimate: primaryMicro,
      safety: SafetySensors(
        isRaining: isRaining,
        coPpm: coLevel,
        rainStatus: rainStatus,
        gasStatus: gasStatus,
      ),
      tank: WaterTank(liters: (tankPct / 100.0) * 500.0, capacityLiters: 500),
      zones: zones,
      actuators: actuators,
      temperatureHistory: zones.isNotEmpty
          ? zones.first.temperatureHistory
          : List<double>.filled(12, primaryMicro.airTemperature),
      moistureHistory: _sharedMoistureHistory.isNotEmpty
          ? _sharedMoistureHistory
          : List<double>.filled(12, avgMoisture),
      lastUpdate: lastTsMs != null
          ? DateTime.fromMillisecondsSinceEpoch(lastTsMs)
          : DateTime.now(),
      nextIrrigationMinutes: 38,
      watering: activeWatering,
      isRainWatering: isRainWatering,
    );
  }

  static String _zoneCodeFrom(Map<String, dynamic> meta, int index) {
    final name = meta['name']?.toString() ?? '';
    final match = RegExp(r'Zone\s+([A-Z])').firstMatch(name);
    if (match != null) return match.group(1)!;
    return String.fromCharCode('A'.codeUnitAt(0) + index);
  }

  static PlantSpecies _speciesFrom(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('tomat')) return PlantSpecies.tomato;
    if (lower.contains('basil')) return PlantSpecies.basil;
    if (lower.contains('lait') || lower.contains('lettuc')) {
      return PlantSpecies.lettuce;
    }
    if (lower.contains('fraise') || lower.contains('strawb')) {
      return PlantSpecies.strawberry;
    }
    if (lower.contains('poivron') || lower.contains('pepper')) {
      return PlantSpecies.pepper;
    }
    if (lower.trim().isEmpty || lower.contains('mixed')) {
      return PlantSpecies.tomato;
    }
    return PlantSpecies.other;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stopTicker();
    _wateringTimer?.cancel();
    _rainTimer?.cancel();
    super.dispose();
  }
}
