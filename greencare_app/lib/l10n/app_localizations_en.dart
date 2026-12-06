// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appName => 'GreenCare';

  @override
  String get tagline => 'Your greenhouse, watched over day and night.';

  @override
  String get loginTitle => 'Sign in to your greenhouse';

  @override
  String get loginSubtitle =>
      'Monitor sensors, irrigate and talk to the agronomist from anywhere.';

  @override
  String get emailLabel => 'Email';

  @override
  String get emailHint => 'name@farm.tn';

  @override
  String get emailHelper => 'The address registered by your administrator.';

  @override
  String get passwordLabel => 'Password';

  @override
  String get passwordHint => 'At least 6 characters';

  @override
  String get showPassword => 'Show password';

  @override
  String get hidePassword => 'Hide password';

  @override
  String get signIn => 'Sign in';

  @override
  String get signingIn => 'Signing in';

  @override
  String get errorEmailRequired => 'Enter your email address.';

  @override
  String get errorEmailInvalid => 'This email address doesn\'t look valid.';

  @override
  String get errorPasswordRequired => 'Enter your password.';

  @override
  String get errorPasswordShort => 'Password must have at least 6 characters.';

  @override
  String get errorInvalidCredentials =>
      'Incorrect email or password. Try again.';

  @override
  String get demoCredentialsHint =>
      'Demo mode: any valid email and a 6+ character password.';

  @override
  String get forgotPassword => 'Forgot password?';

  @override
  String get navHome => 'Home';

  @override
  String get navControl => 'Control';

  @override
  String get navAssistant => 'Assistant';

  @override
  String get navDiagnose => 'Diagnose';

  @override
  String get navAlerts => 'Alerts';

  @override
  String get greetingMorning => 'Good morning';

  @override
  String get greetingAfternoon => 'Good afternoon';

  @override
  String get greetingEvening => 'Good evening';

  @override
  String get ledGreen => 'All systems nominal';

  @override
  String get ledOrange => 'Attention required';

  @override
  String get ledRed => 'Critical, act now';

  @override
  String get microclimate => 'Microclimate';

  @override
  String get airTemperature => 'Air temp.';

  @override
  String get airHumidity => 'Air humidity';

  @override
  String get luminosity => 'Light';

  @override
  String get soilMoisture => 'Soil moisture';

  @override
  String get averageSoilMoisture => 'Average soil moisture';

  @override
  String get waterTank => 'Water reservoir';

  @override
  String tankLiters(int liters, int capacity) {
    return '$liters L of $capacity L';
  }

  @override
  String get tankLowHint => 'Refill below 20% to keep irrigation running.';

  @override
  String get safetySensors => 'Safety';

  @override
  String get rainSensor => 'Rain';

  @override
  String get rainDry => 'Dry';

  @override
  String get rainDetected => 'Raining';

  @override
  String get coSensor => 'CO / smoke';

  @override
  String get coNormal => 'Normal';

  @override
  String get coDanger => 'Danger';

  @override
  String get zonesAndPots => 'Zones & pots';

  @override
  String get stageChild => 'Seedling';

  @override
  String get stageAdult => 'Adult';

  @override
  String lightToday(String done, int target) {
    return '$done h of $target h light';
  }

  @override
  String updatedAgo(int seconds) {
    return 'Live, updated ${seconds}s ago';
  }

  @override
  String get retry => 'Retry';

  @override
  String get connectionError => 'Can\'t reach the greenhouse';

  @override
  String get connectionErrorBody =>
      'The ESP32 gateway didn\'t answer. Check the Wi-Fi bridge, then retry.';

  @override
  String get trend24h => 'Last 24 h';

  @override
  String get nextIrrigation => 'Next AI irrigation';

  @override
  String nextIrrigationValue(int minutes) {
    return 'in $minutes min';
  }

  @override
  String get speciesTomato => 'Tomatoes';

  @override
  String get speciesBasil => 'Basil';

  @override
  String get speciesLettuce => 'Lettuce';

  @override
  String get speciesStrawberry => 'Strawberries';

  @override
  String get speciesPepper => 'Peppers';

  @override
  String get moistureDry => 'Dry';

  @override
  String get moistureOk => 'Optimal';

  @override
  String get moistureWet => 'Saturated';

  @override
  String zoneLabel(String code) {
    return 'Zone $code';
  }

  @override
  String potsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pots',
      one: '1 pot',
    );
    return '$_temp0';
  }

  @override
  String get controlTitle => 'Greenhouse control';

  @override
  String get controlSubtitle =>
      'Manual overrides run on top of the AI autopilot.';

  @override
  String get waterNow => 'Water now';

  @override
  String get stopWatering => 'Stop';

  @override
  String get wateringActive => 'Watering';

  @override
  String get safetyAutoStop => 'Safety auto-stop';

  @override
  String safetyAutoStopBody(int seconds) {
    return 'The pump stops by itself after ${seconds}s so roots never flood.';
  }

  @override
  String get selectZone => 'Target zone';

  @override
  String get wateringDuration => 'Duration';

  @override
  String secondsShort(int seconds) {
    return '${seconds}s';
  }

  @override
  String get actuators => 'Actuators';

  @override
  String get actuatorPump => 'Pump';

  @override
  String get actuatorValve => 'Solenoid valve';

  @override
  String get actuatorLed => 'Grow lights';

  @override
  String get actuatorRoof => 'Sliding roof';

  @override
  String get actuatorVents => 'Ventilation';

  @override
  String get modeAuto => 'Auto';

  @override
  String get modeManual => 'Manual';

  @override
  String get stateOn => 'On';

  @override
  String get stateOff => 'Off';

  @override
  String get stateOpen => 'Open';

  @override
  String get stateClosed => 'Closed';

  @override
  String get stateError => 'Fault';

  @override
  String get autoRuleLed => 'Follows the photoperiod of each growth stage';

  @override
  String get autoRuleRoof => 'Closes automatically when rain is detected';

  @override
  String get autoRuleVents => 'Opens above 30 °C or 80% humidity';

  @override
  String get autoRulePump => 'Driven by soil moisture and the irrigation model';

  @override
  String get autoRuleValve => 'Opens per zone during irrigation';

  @override
  String get growthStage => 'Growth stage';

  @override
  String get growthStageBody =>
      'Sets the daily LED photoperiod: seedlings 16 h, adults 14 h.';

  @override
  String photoperiod(int hours) {
    return '$hours h / day';
  }

  @override
  String get wateringBlockedTank => 'Reservoir too low to water safely.';

  @override
  String get wateringStarted => 'Watering started';

  @override
  String get wateringStopped => 'Watering stopped';

  @override
  String get manualOverrideNotice =>
      'Manual mode pauses the AI for this actuator.';

  @override
  String get alertsTitle => 'Alerts';

  @override
  String alertsSubtitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count active alerts',
      one: '1 active alert',
      zero: 'Nothing needs your attention',
    );
    return '$_temp0';
  }

  @override
  String get filterAll => 'All';

  @override
  String get severityCritical => 'Critical';

  @override
  String get severityWarning => 'Warning';

  @override
  String get severityInfo => 'Info';

  @override
  String get acknowledge => 'Acknowledge';

  @override
  String get resolved => 'Resolved';

  @override
  String get noAlertsTitle => 'All clear';

  @override
  String get noAlertsBody =>
      'No active alerts. GreenCare keeps watching every sensor and notifies you the moment something drifts.';

  @override
  String get alertLeakTitle => 'Water leak detected';

  @override
  String alertLeakBody(String zone) {
    return 'Flow continues while valves are closed in $zone. Main valve shut automatically.';
  }

  @override
  String get alertTankLowTitle => 'Reservoir almost empty';

  @override
  String alertTankLowBody(int percent) {
    return 'Only $percent% left. Refill before the next irrigation cycle.';
  }

  @override
  String get alertCoTitle => 'CO / smoke detected';

  @override
  String alertCoBody(int ppm) {
    return '$ppm ppm measured. Emergency sprinklers activated automatically.';
  }

  @override
  String get alertRainTitle => 'Rain detected, roof closed';

  @override
  String get alertRainBody => 'The sliding roof closed to protect the crops.';

  @override
  String get alertHeatTitle => 'High temperature';

  @override
  String alertHeatBody(String temp) {
    return '$temp °C inside. Ventilation opened automatically.';
  }

  @override
  String get alertWateringDoneTitle => 'Irrigation complete';

  @override
  String alertWateringDoneBody(String zone, int seconds) {
    return '$zone received ${seconds}s of watering.';
  }

  @override
  String get justNow => 'Just now';

  @override
  String minutesAgo(int minutes) {
    return '$minutes min ago';
  }

  @override
  String hoursAgo(int hours) {
    return '$hours h ago';
  }

  @override
  String get emergencyTitle => 'Fire / CO emergency';

  @override
  String get emergencyBody =>
      'Forced sprinkling is active. Keep clear of the greenhouse and check on site.';

  @override
  String get emergencyDismiss => 'I\'m handling it';

  @override
  String get assistantTitle => 'Agronomist';

  @override
  String get assistantSubtitle => 'AI assistant reading your live sensors';

  @override
  String get askHint => 'Ask about watering, climate, diseases';

  @override
  String get send => 'Send';

  @override
  String get listening => 'Listening';

  @override
  String get voiceInput => 'Voice input';

  @override
  String get stopListening => 'Stop listening';

  @override
  String get playAnswer => 'Read aloud';

  @override
  String get stopPlayback => 'Stop reading';

  @override
  String get suggestion1 => 'Should I water today?';

  @override
  String get suggestion2 => 'Why is zone B drying out?';

  @override
  String get suggestion3 => 'Is it too hot for tomatoes?';

  @override
  String get proposedAction => 'Proposed action';

  @override
  String actionWaterZone(String zone, int seconds) {
    return 'Water $zone for ${seconds}s';
  }

  @override
  String get confirmExecute => 'Confirm & run';

  @override
  String get cancel => 'Cancel';

  @override
  String get actionExecuted => 'Executed';

  @override
  String get actionCancelled => 'Cancelled';

  @override
  String get history => 'History';

  @override
  String get newConversation => 'New conversation';

  @override
  String get deleteConversation => 'Delete conversation';

  @override
  String get deleteConversationConfirmTitle => 'Delete this conversation?';

  @override
  String get deleteConversationConfirmBody =>
      'It will be permanently removed from your saved history.';

  @override
  String get deleteAction => 'Delete';

  @override
  String get deleteConversationError =>
      'Couldn\'t delete conversation. Please try again.';

  @override
  String get activeConversationBadge => 'Active';

  @override
  String get noHistoryTitle => 'No past conversations';

  @override
  String get noHistoryBody =>
      'Conversations with the agronomist are saved here so you can pick them up later.';

  @override
  String get thinking => 'Reading sensor data';

  @override
  String assistantWelcome(String name, String greenhouse) {
    return 'Hello $name. I\'m watching $greenhouse in real time. Ask me anything about your crops.';
  }

  @override
  String messagesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count messages',
      one: '1 message',
    );
    return '$_temp0';
  }

  @override
  String get diagnoseTitle => 'Leaf diagnostic';

  @override
  String get diagnoseSubtitle =>
      'Photograph a suspicious leaf. Vision AI identifies the disease, the agronomist writes the treatment.';

  @override
  String get takePhoto => 'Take photo';

  @override
  String get fromGallery => 'Gallery';

  @override
  String get linkedPlant => 'Linked plant';

  @override
  String get analyzing => 'Analysing leaf';

  @override
  String get analyzeStep1 => 'Uploading image';

  @override
  String get analyzeStep2 => 'Detecting symptoms';

  @override
  String get analyzeStep3 => 'Writing treatment plan';

  @override
  String get resultDetected => 'Detected';

  @override
  String confidence(int percent) {
    return '$percent% confidence';
  }

  @override
  String get treatmentPlan => 'Treatment plan';

  @override
  String get diseaseMildew => 'Downy mildew';

  @override
  String get diseaseMildewBody =>
      'Fungal-like infection favoured by humid nights. Yellow patches on top, grey down underneath.';

  @override
  String get diseaseBlight => 'Early blight';

  @override
  String get diseaseBlightBody =>
      'Concentric brown rings on older leaves, spreading upward in warm, wet conditions.';

  @override
  String get diseaseHealthy => 'Healthy leaf';

  @override
  String get diseaseHealthyBody =>
      'No disease pattern found. Colour and texture are within normal range.';

  @override
  String get treatIsolate =>
      'Isolate the affected pot from neighbouring plants.';

  @override
  String get treatHumidity =>
      'Lower air humidity under 70%: ventilation switched to auto.';

  @override
  String get treatFoliar => 'Stop foliar watering; irrigate at the root only.';

  @override
  String get treatRemove =>
      'Remove infected leaves and dispose of them, do not compost.';

  @override
  String get treatCopper => 'Apply a copper-based treatment in the evening.';

  @override
  String get treatMonitor => 'Re-scan in 72 h to track progress.';

  @override
  String get treatKeep => 'Keep the current irrigation and light schedule.';

  @override
  String get applyAdjustments => 'Apply climate adjustments';

  @override
  String get adjustmentsApplied => 'Climate adjustments applied';

  @override
  String get newScan => 'New scan';

  @override
  String get diagnosticHistory => 'Previous scans';

  @override
  String get noDiagnosticsTitle => 'No scans yet';

  @override
  String get noDiagnosticsBody =>
      'Your leaf analyses will appear here together with their treatment plans.';

  @override
  String get mockImageNotice =>
      'Demo image, camera integration comes with the backend phase.';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get language => 'Language';

  @override
  String get languageFr => 'Français';

  @override
  String get languageEn => 'English';

  @override
  String get theme => 'Appearance';

  @override
  String get themeLight => 'Light';

  @override
  String get themeDark => 'Dark';

  @override
  String get themeSystem => 'System';

  @override
  String get account => 'Account';

  @override
  String get greenhouseLabel => 'Greenhouse';

  @override
  String get signOut => 'Sign out';

  @override
  String get demoSimulator => 'Demo simulator';

  @override
  String get demoSimulatorBody => 'Preview edge states during design review.';

  @override
  String get simulateLoading => 'Reload (skeleton state)';

  @override
  String get simulateError => 'Connection error';

  @override
  String get simulateCo => 'CO / fire emergency';

  @override
  String get simulateLeak => 'Water leak';

  @override
  String get simulateTankLow => 'Low reservoir';

  @override
  String get simulateRain => 'Rain shower';

  @override
  String get resetDemo => 'Reset demo data';

  @override
  String get mockDataNotice =>
      'Synthetic demo data, not connected to a real greenhouse.';

  @override
  String get settingsOpen => 'Open settings';

  @override
  String get openAlerts => 'Open alerts';
}
