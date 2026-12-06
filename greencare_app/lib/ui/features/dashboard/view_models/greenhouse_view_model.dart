import 'package:flutter/foundation.dart';

import '../../../../data/repositories/greenhouse_repository.dart';
import '../../../../domain/models/alert.dart';
import '../../../../domain/models/greenhouse.dart';

enum LoadState { loading, ready, error }

/// Shared view model for Home, Control and Alerts. Mirrors the repository
/// (single source of truth) and exposes commands.
class GreenhouseViewModel extends ChangeNotifier {
  GreenhouseViewModel({required GreenhouseRepository repository})
      : _repo = repository {
    _repo.addListener(_onRepo);
  }

  final GreenhouseRepository _repo;

  LoadState _state = LoadState.loading;
  LoadState get state => _state;

  Greenhouse? get greenhouse => _repo.greenhouse;

  String? _selectedMicroclimateZoneId;
  String? get selectedMicroclimateZoneId => _selectedMicroclimateZoneId;

  Zone? get selectedMicroclimateZone {
    final gh = _repo.greenhouse;
    if (gh == null || gh.zones.isEmpty) return null;
    if (_selectedMicroclimateZoneId != null) {
      final found = gh.zoneById(_selectedMicroclimateZoneId!);
      if (found != null) return found;
    }
    return gh.zones.first;
  }

  void selectMicroclimateZone(String zoneId) {
    if (_selectedMicroclimateZoneId == zoneId) return;
    _selectedMicroclimateZoneId = zoneId;
    notifyListeners();
  }

  List<GreenhouseAlert> get alerts => _repo.alerts;
  List<GreenhouseAlert> get activeAlerts =>
      _repo.alerts.where((a) => !a.acknowledged).toList();
  bool get emergencyBannerVisible => _repo.emergencyBannerVisible;
  int get maxSafeWateringSeconds => GreenhouseRepository.maxSafeWateringSeconds;

  bool _loadStarted = false;

  /// Idempotent first load, called by screens on mount.
  void ensureLoaded() {
    if (_loadStarted) return;
    _loadStarted = true;
    load();
  }

  Future<void> load({bool simulateFailure = false}) async {
    _loadStarted = true;
    _state = LoadState.loading;
    notifyListeners();
    try {
      await _repo.connect(simulateFailure: simulateFailure);
      _state = LoadState.ready;
    } on GreenhouseUnavailableException {
      _state = LoadState.error;
    }
    notifyListeners();
  }

  bool startWatering(String zoneId, int seconds) =>
      _repo.startWatering(zoneId, seconds);
  void stopWatering() => _repo.stopWatering();
  void setActuatorOn(ActuatorType t, bool on) => _repo.setActuatorOn(t, on);
  void setActuatorAuto(ActuatorType t, bool auto) =>
      _repo.setActuatorAuto(t, auto);
  void setZoneStage(String zoneId, GrowthStage s) =>
      _repo.setZoneStage(zoneId, s);
  void acknowledge(String alertId) => _repo.acknowledgeAlert(alertId);
  void dismissEmergency() => _repo.dismissEmergencyBanner();

  void simulateCo() => _repo.simulateCoEmergency();
  void simulateLeak() => _repo.simulateLeak();
  void simulateTankLow() => _repo.simulateTankLow();
  void simulateRain() => _repo.simulateRain();
  void simulateAutoWatering({String? zoneId}) =>
      _repo.simulateAutoWatering(zoneId: zoneId);
  void simulateHeatWave() => _repo.simulateHeatWave();
  void resetDemo() => _repo.resetDemo();

  void _onRepo() => notifyListeners();

  @override
  void dispose() {
    _repo.removeListener(_onRepo);
    super.dispose();
  }
}
