import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_fr.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('fr'),
  ];

  /// No description provided for @appName.
  ///
  /// In en, this message translates to:
  /// **'GreenCare'**
  String get appName;

  /// No description provided for @tagline.
  ///
  /// In en, this message translates to:
  /// **'Your greenhouse, watched over day and night.'**
  String get tagline;

  /// No description provided for @loginTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in to your greenhouse'**
  String get loginTitle;

  /// No description provided for @loginSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Monitor sensors, irrigate and talk to the agronomist from anywhere.'**
  String get loginSubtitle;

  /// No description provided for @emailLabel.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get emailLabel;

  /// No description provided for @emailHint.
  ///
  /// In en, this message translates to:
  /// **'name@farm.tn'**
  String get emailHint;

  /// No description provided for @emailHelper.
  ///
  /// In en, this message translates to:
  /// **'The address registered by your administrator.'**
  String get emailHelper;

  /// No description provided for @passwordLabel.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get passwordLabel;

  /// No description provided for @passwordHint.
  ///
  /// In en, this message translates to:
  /// **'At least 6 characters'**
  String get passwordHint;

  /// No description provided for @showPassword.
  ///
  /// In en, this message translates to:
  /// **'Show password'**
  String get showPassword;

  /// No description provided for @hidePassword.
  ///
  /// In en, this message translates to:
  /// **'Hide password'**
  String get hidePassword;

  /// No description provided for @signIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get signIn;

  /// No description provided for @signingIn.
  ///
  /// In en, this message translates to:
  /// **'Signing in'**
  String get signingIn;

  /// No description provided for @errorEmailRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter your email address.'**
  String get errorEmailRequired;

  /// No description provided for @errorEmailInvalid.
  ///
  /// In en, this message translates to:
  /// **'This email address doesn\'t look valid.'**
  String get errorEmailInvalid;

  /// No description provided for @errorPasswordRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter your password.'**
  String get errorPasswordRequired;

  /// No description provided for @errorPasswordShort.
  ///
  /// In en, this message translates to:
  /// **'Password must have at least 6 characters.'**
  String get errorPasswordShort;

  /// No description provided for @errorInvalidCredentials.
  ///
  /// In en, this message translates to:
  /// **'Incorrect email or password. Try again.'**
  String get errorInvalidCredentials;

  /// No description provided for @demoCredentialsHint.
  ///
  /// In en, this message translates to:
  /// **'Demo mode: any valid email and a 6+ character password.'**
  String get demoCredentialsHint;

  /// No description provided for @forgotPassword.
  ///
  /// In en, this message translates to:
  /// **'Forgot password?'**
  String get forgotPassword;

  /// No description provided for @navHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get navHome;

  /// No description provided for @navControl.
  ///
  /// In en, this message translates to:
  /// **'Control'**
  String get navControl;

  /// No description provided for @navAssistant.
  ///
  /// In en, this message translates to:
  /// **'Assistant'**
  String get navAssistant;

  /// No description provided for @navDiagnose.
  ///
  /// In en, this message translates to:
  /// **'Diagnose'**
  String get navDiagnose;

  /// No description provided for @navAlerts.
  ///
  /// In en, this message translates to:
  /// **'Alerts'**
  String get navAlerts;

  /// No description provided for @greetingMorning.
  ///
  /// In en, this message translates to:
  /// **'Good morning'**
  String get greetingMorning;

  /// No description provided for @greetingAfternoon.
  ///
  /// In en, this message translates to:
  /// **'Good afternoon'**
  String get greetingAfternoon;

  /// No description provided for @greetingEvening.
  ///
  /// In en, this message translates to:
  /// **'Good evening'**
  String get greetingEvening;

  /// No description provided for @ledGreen.
  ///
  /// In en, this message translates to:
  /// **'All systems nominal'**
  String get ledGreen;

  /// No description provided for @ledOrange.
  ///
  /// In en, this message translates to:
  /// **'Attention required'**
  String get ledOrange;

  /// No description provided for @ledRed.
  ///
  /// In en, this message translates to:
  /// **'Critical, act now'**
  String get ledRed;

  /// No description provided for @microclimate.
  ///
  /// In en, this message translates to:
  /// **'Microclimate'**
  String get microclimate;

  /// No description provided for @airTemperature.
  ///
  /// In en, this message translates to:
  /// **'Air temp.'**
  String get airTemperature;

  /// No description provided for @airHumidity.
  ///
  /// In en, this message translates to:
  /// **'Air humidity'**
  String get airHumidity;

  /// No description provided for @luminosity.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get luminosity;

  /// No description provided for @soilMoisture.
  ///
  /// In en, this message translates to:
  /// **'Soil moisture'**
  String get soilMoisture;

  /// No description provided for @averageSoilMoisture.
  ///
  /// In en, this message translates to:
  /// **'Average soil moisture'**
  String get averageSoilMoisture;

  /// No description provided for @waterTank.
  ///
  /// In en, this message translates to:
  /// **'Water reservoir'**
  String get waterTank;

  /// No description provided for @tankLiters.
  ///
  /// In en, this message translates to:
  /// **'{liters} L of {capacity} L'**
  String tankLiters(int liters, int capacity);

  /// No description provided for @tankLowHint.
  ///
  /// In en, this message translates to:
  /// **'Refill below 20% to keep irrigation running.'**
  String get tankLowHint;

  /// No description provided for @safetySensors.
  ///
  /// In en, this message translates to:
  /// **'Safety'**
  String get safetySensors;

  /// No description provided for @rainSensor.
  ///
  /// In en, this message translates to:
  /// **'Rain'**
  String get rainSensor;

  /// No description provided for @rainDry.
  ///
  /// In en, this message translates to:
  /// **'Dry'**
  String get rainDry;

  /// No description provided for @rainDetected.
  ///
  /// In en, this message translates to:
  /// **'Raining'**
  String get rainDetected;

  /// No description provided for @coSensor.
  ///
  /// In en, this message translates to:
  /// **'CO / smoke'**
  String get coSensor;

  /// No description provided for @coNormal.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get coNormal;

  /// No description provided for @coDanger.
  ///
  /// In en, this message translates to:
  /// **'Danger'**
  String get coDanger;

  /// No description provided for @zonesAndPots.
  ///
  /// In en, this message translates to:
  /// **'Zones & pots'**
  String get zonesAndPots;

  /// No description provided for @stageChild.
  ///
  /// In en, this message translates to:
  /// **'Seedling'**
  String get stageChild;

  /// No description provided for @stageAdult.
  ///
  /// In en, this message translates to:
  /// **'Adult'**
  String get stageAdult;

  /// No description provided for @lightToday.
  ///
  /// In en, this message translates to:
  /// **'{done} h of {target} h light'**
  String lightToday(String done, int target);

  /// No description provided for @updatedAgo.
  ///
  /// In en, this message translates to:
  /// **'Live, updated {seconds}s ago'**
  String updatedAgo(int seconds);

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// No description provided for @connectionError.
  ///
  /// In en, this message translates to:
  /// **'Can\'t reach the greenhouse'**
  String get connectionError;

  /// No description provided for @connectionErrorBody.
  ///
  /// In en, this message translates to:
  /// **'The ESP32 gateway didn\'t answer. Check the Wi-Fi bridge, then retry.'**
  String get connectionErrorBody;

  /// No description provided for @trend24h.
  ///
  /// In en, this message translates to:
  /// **'Last 24 h'**
  String get trend24h;

  /// No description provided for @nextIrrigation.
  ///
  /// In en, this message translates to:
  /// **'Next AI irrigation'**
  String get nextIrrigation;

  /// No description provided for @nextIrrigationValue.
  ///
  /// In en, this message translates to:
  /// **'in {minutes} min'**
  String nextIrrigationValue(int minutes);

  /// No description provided for @speciesTomato.
  ///
  /// In en, this message translates to:
  /// **'Tomatoes'**
  String get speciesTomato;

  /// No description provided for @speciesBasil.
  ///
  /// In en, this message translates to:
  /// **'Basil'**
  String get speciesBasil;

  /// No description provided for @speciesLettuce.
  ///
  /// In en, this message translates to:
  /// **'Lettuce'**
  String get speciesLettuce;

  /// No description provided for @speciesStrawberry.
  ///
  /// In en, this message translates to:
  /// **'Strawberries'**
  String get speciesStrawberry;

  /// No description provided for @speciesPepper.
  ///
  /// In en, this message translates to:
  /// **'Peppers'**
  String get speciesPepper;

  /// No description provided for @moistureDry.
  ///
  /// In en, this message translates to:
  /// **'Dry'**
  String get moistureDry;

  /// No description provided for @moistureOk.
  ///
  /// In en, this message translates to:
  /// **'Optimal'**
  String get moistureOk;

  /// No description provided for @moistureWet.
  ///
  /// In en, this message translates to:
  /// **'Saturated'**
  String get moistureWet;

  /// No description provided for @zoneLabel.
  ///
  /// In en, this message translates to:
  /// **'Zone {code}'**
  String zoneLabel(String code);

  /// No description provided for @potsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 pot} other{{count} pots}}'**
  String potsCount(int count);

  /// No description provided for @controlTitle.
  ///
  /// In en, this message translates to:
  /// **'Greenhouse control'**
  String get controlTitle;

  /// No description provided for @controlSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Manual overrides run on top of the AI autopilot.'**
  String get controlSubtitle;

  /// No description provided for @waterNow.
  ///
  /// In en, this message translates to:
  /// **'Water now'**
  String get waterNow;

  /// No description provided for @stopWatering.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get stopWatering;

  /// No description provided for @wateringActive.
  ///
  /// In en, this message translates to:
  /// **'Watering'**
  String get wateringActive;

  /// No description provided for @safetyAutoStop.
  ///
  /// In en, this message translates to:
  /// **'Safety auto-stop'**
  String get safetyAutoStop;

  /// No description provided for @safetyAutoStopBody.
  ///
  /// In en, this message translates to:
  /// **'The pump stops by itself after {seconds}s so roots never flood.'**
  String safetyAutoStopBody(int seconds);

  /// No description provided for @selectZone.
  ///
  /// In en, this message translates to:
  /// **'Target zone'**
  String get selectZone;

  /// No description provided for @wateringDuration.
  ///
  /// In en, this message translates to:
  /// **'Duration'**
  String get wateringDuration;

  /// No description provided for @secondsShort.
  ///
  /// In en, this message translates to:
  /// **'{seconds}s'**
  String secondsShort(int seconds);

  /// No description provided for @actuators.
  ///
  /// In en, this message translates to:
  /// **'Actuators'**
  String get actuators;

  /// No description provided for @actuatorPump.
  ///
  /// In en, this message translates to:
  /// **'Pump'**
  String get actuatorPump;

  /// No description provided for @actuatorValve.
  ///
  /// In en, this message translates to:
  /// **'Solenoid valve'**
  String get actuatorValve;

  /// No description provided for @actuatorLed.
  ///
  /// In en, this message translates to:
  /// **'Grow lights'**
  String get actuatorLed;

  /// No description provided for @actuatorRoof.
  ///
  /// In en, this message translates to:
  /// **'Sliding roof'**
  String get actuatorRoof;

  /// No description provided for @actuatorVents.
  ///
  /// In en, this message translates to:
  /// **'Ventilation'**
  String get actuatorVents;

  /// No description provided for @modeAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get modeAuto;

  /// No description provided for @modeManual.
  ///
  /// In en, this message translates to:
  /// **'Manual'**
  String get modeManual;

  /// No description provided for @stateOn.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get stateOn;

  /// No description provided for @stateOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get stateOff;

  /// No description provided for @stateOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get stateOpen;

  /// No description provided for @stateClosed.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get stateClosed;

  /// No description provided for @stateError.
  ///
  /// In en, this message translates to:
  /// **'Fault'**
  String get stateError;

  /// No description provided for @autoRuleLed.
  ///
  /// In en, this message translates to:
  /// **'Follows the photoperiod of each growth stage'**
  String get autoRuleLed;

  /// No description provided for @autoRuleRoof.
  ///
  /// In en, this message translates to:
  /// **'Closes automatically when rain is detected'**
  String get autoRuleRoof;

  /// No description provided for @autoRuleVents.
  ///
  /// In en, this message translates to:
  /// **'Opens above 30 °C or 80% humidity'**
  String get autoRuleVents;

  /// No description provided for @autoRulePump.
  ///
  /// In en, this message translates to:
  /// **'Driven by soil moisture and the irrigation model'**
  String get autoRulePump;

  /// No description provided for @autoRuleValve.
  ///
  /// In en, this message translates to:
  /// **'Opens per zone during irrigation'**
  String get autoRuleValve;

  /// No description provided for @growthStage.
  ///
  /// In en, this message translates to:
  /// **'Growth stage'**
  String get growthStage;

  /// No description provided for @growthStageBody.
  ///
  /// In en, this message translates to:
  /// **'Sets the daily LED photoperiod: seedlings 16 h, adults 14 h.'**
  String get growthStageBody;

  /// No description provided for @photoperiod.
  ///
  /// In en, this message translates to:
  /// **'{hours} h / day'**
  String photoperiod(int hours);

  /// No description provided for @wateringBlockedTank.
  ///
  /// In en, this message translates to:
  /// **'Reservoir too low to water safely.'**
  String get wateringBlockedTank;

  /// No description provided for @wateringStarted.
  ///
  /// In en, this message translates to:
  /// **'Watering started'**
  String get wateringStarted;

  /// No description provided for @wateringStopped.
  ///
  /// In en, this message translates to:
  /// **'Watering stopped'**
  String get wateringStopped;

  /// No description provided for @manualOverrideNotice.
  ///
  /// In en, this message translates to:
  /// **'Manual mode pauses the AI for this actuator.'**
  String get manualOverrideNotice;

  /// No description provided for @alertsTitle.
  ///
  /// In en, this message translates to:
  /// **'Alerts'**
  String get alertsTitle;

  /// No description provided for @alertsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Nothing needs your attention} =1{1 active alert} other{{count} active alerts}}'**
  String alertsSubtitle(int count);

  /// No description provided for @filterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get filterAll;

  /// No description provided for @severityCritical.
  ///
  /// In en, this message translates to:
  /// **'Critical'**
  String get severityCritical;

  /// No description provided for @severityWarning.
  ///
  /// In en, this message translates to:
  /// **'Warning'**
  String get severityWarning;

  /// No description provided for @severityInfo.
  ///
  /// In en, this message translates to:
  /// **'Info'**
  String get severityInfo;

  /// No description provided for @acknowledge.
  ///
  /// In en, this message translates to:
  /// **'Acknowledge'**
  String get acknowledge;

  /// No description provided for @resolved.
  ///
  /// In en, this message translates to:
  /// **'Resolved'**
  String get resolved;

  /// No description provided for @noAlertsTitle.
  ///
  /// In en, this message translates to:
  /// **'All clear'**
  String get noAlertsTitle;

  /// No description provided for @noAlertsBody.
  ///
  /// In en, this message translates to:
  /// **'No active alerts. GreenCare keeps watching every sensor and notifies you the moment something drifts.'**
  String get noAlertsBody;

  /// No description provided for @alertLeakTitle.
  ///
  /// In en, this message translates to:
  /// **'Water leak detected'**
  String get alertLeakTitle;

  /// No description provided for @alertLeakBody.
  ///
  /// In en, this message translates to:
  /// **'Flow continues while valves are closed in {zone}. Main valve shut automatically.'**
  String alertLeakBody(String zone);

  /// No description provided for @alertTankLowTitle.
  ///
  /// In en, this message translates to:
  /// **'Reservoir almost empty'**
  String get alertTankLowTitle;

  /// No description provided for @alertTankLowBody.
  ///
  /// In en, this message translates to:
  /// **'Only {percent}% left. Refill before the next irrigation cycle.'**
  String alertTankLowBody(int percent);

  /// No description provided for @alertCoTitle.
  ///
  /// In en, this message translates to:
  /// **'CO / smoke detected'**
  String get alertCoTitle;

  /// No description provided for @alertCoBody.
  ///
  /// In en, this message translates to:
  /// **'{ppm} ppm measured. Emergency sprinklers activated automatically.'**
  String alertCoBody(int ppm);

  /// No description provided for @alertRainTitle.
  ///
  /// In en, this message translates to:
  /// **'Rain detected, roof closed'**
  String get alertRainTitle;

  /// No description provided for @alertRainBody.
  ///
  /// In en, this message translates to:
  /// **'The sliding roof closed to protect the crops.'**
  String get alertRainBody;

  /// No description provided for @alertHeatTitle.
  ///
  /// In en, this message translates to:
  /// **'High temperature'**
  String get alertHeatTitle;

  /// No description provided for @alertHeatBody.
  ///
  /// In en, this message translates to:
  /// **'{temp} °C inside. Ventilation opened automatically.'**
  String alertHeatBody(String temp);

  /// No description provided for @alertWateringDoneTitle.
  ///
  /// In en, this message translates to:
  /// **'Irrigation complete'**
  String get alertWateringDoneTitle;

  /// No description provided for @alertWateringDoneBody.
  ///
  /// In en, this message translates to:
  /// **'{zone} received {seconds}s of watering.'**
  String alertWateringDoneBody(String zone, int seconds);

  /// No description provided for @justNow.
  ///
  /// In en, this message translates to:
  /// **'Just now'**
  String get justNow;

  /// No description provided for @minutesAgo.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min ago'**
  String minutesAgo(int minutes);

  /// No description provided for @hoursAgo.
  ///
  /// In en, this message translates to:
  /// **'{hours} h ago'**
  String hoursAgo(int hours);

  /// No description provided for @emergencyTitle.
  ///
  /// In en, this message translates to:
  /// **'Fire / CO emergency'**
  String get emergencyTitle;

  /// No description provided for @emergencyBody.
  ///
  /// In en, this message translates to:
  /// **'Forced sprinkling is active. Keep clear of the greenhouse and check on site.'**
  String get emergencyBody;

  /// No description provided for @emergencyDismiss.
  ///
  /// In en, this message translates to:
  /// **'I\'m handling it'**
  String get emergencyDismiss;

  /// No description provided for @assistantTitle.
  ///
  /// In en, this message translates to:
  /// **'Agronomist'**
  String get assistantTitle;

  /// No description provided for @assistantSubtitle.
  ///
  /// In en, this message translates to:
  /// **'AI assistant reading your live sensors'**
  String get assistantSubtitle;

  /// No description provided for @askHint.
  ///
  /// In en, this message translates to:
  /// **'Ask about watering, climate, diseases'**
  String get askHint;

  /// No description provided for @send.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get send;

  /// No description provided for @listening.
  ///
  /// In en, this message translates to:
  /// **'Listening'**
  String get listening;

  /// No description provided for @voiceInput.
  ///
  /// In en, this message translates to:
  /// **'Voice input'**
  String get voiceInput;

  /// No description provided for @stopListening.
  ///
  /// In en, this message translates to:
  /// **'Stop listening'**
  String get stopListening;

  /// No description provided for @playAnswer.
  ///
  /// In en, this message translates to:
  /// **'Read aloud'**
  String get playAnswer;

  /// No description provided for @stopPlayback.
  ///
  /// In en, this message translates to:
  /// **'Stop reading'**
  String get stopPlayback;

  /// No description provided for @suggestion1.
  ///
  /// In en, this message translates to:
  /// **'Should I water today?'**
  String get suggestion1;

  /// No description provided for @suggestion2.
  ///
  /// In en, this message translates to:
  /// **'Why is zone B drying out?'**
  String get suggestion2;

  /// No description provided for @suggestion3.
  ///
  /// In en, this message translates to:
  /// **'Is it too hot for tomatoes?'**
  String get suggestion3;

  /// No description provided for @proposedAction.
  ///
  /// In en, this message translates to:
  /// **'Proposed action'**
  String get proposedAction;

  /// No description provided for @actionWaterZone.
  ///
  /// In en, this message translates to:
  /// **'Water {zone} for {seconds}s'**
  String actionWaterZone(String zone, int seconds);

  /// No description provided for @confirmExecute.
  ///
  /// In en, this message translates to:
  /// **'Confirm & run'**
  String get confirmExecute;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @actionExecuted.
  ///
  /// In en, this message translates to:
  /// **'Executed'**
  String get actionExecuted;

  /// No description provided for @actionCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get actionCancelled;

  /// No description provided for @history.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get history;

  /// No description provided for @newConversation.
  ///
  /// In en, this message translates to:
  /// **'New conversation'**
  String get newConversation;

  /// No description provided for @deleteConversation.
  ///
  /// In en, this message translates to:
  /// **'Delete conversation'**
  String get deleteConversation;

  /// No description provided for @deleteConversationConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this conversation?'**
  String get deleteConversationConfirmTitle;

  /// No description provided for @deleteConversationConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'It will be permanently removed from your saved history.'**
  String get deleteConversationConfirmBody;

  /// No description provided for @deleteAction.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get deleteAction;

  /// No description provided for @deleteConversationError.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t delete conversation. Please try again.'**
  String get deleteConversationError;

  /// No description provided for @activeConversationBadge.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get activeConversationBadge;

  /// No description provided for @noHistoryTitle.
  ///
  /// In en, this message translates to:
  /// **'No past conversations'**
  String get noHistoryTitle;

  /// No description provided for @noHistoryBody.
  ///
  /// In en, this message translates to:
  /// **'Conversations with the agronomist are saved here so you can pick them up later.'**
  String get noHistoryBody;

  /// No description provided for @thinking.
  ///
  /// In en, this message translates to:
  /// **'Reading sensor data'**
  String get thinking;

  /// No description provided for @assistantWelcome.
  ///
  /// In en, this message translates to:
  /// **'Hello {name}. I\'m watching {greenhouse} in real time. Ask me anything about your crops.'**
  String assistantWelcome(String name, String greenhouse);

  /// No description provided for @messagesCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 message} other{{count} messages}}'**
  String messagesCount(int count);

  /// No description provided for @diagnoseTitle.
  ///
  /// In en, this message translates to:
  /// **'Leaf diagnostic'**
  String get diagnoseTitle;

  /// No description provided for @diagnoseSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Photograph a suspicious leaf. Vision AI identifies the disease, the agronomist writes the treatment.'**
  String get diagnoseSubtitle;

  /// No description provided for @takePhoto.
  ///
  /// In en, this message translates to:
  /// **'Take photo'**
  String get takePhoto;

  /// No description provided for @fromGallery.
  ///
  /// In en, this message translates to:
  /// **'Gallery'**
  String get fromGallery;

  /// No description provided for @linkedPlant.
  ///
  /// In en, this message translates to:
  /// **'Linked plant'**
  String get linkedPlant;

  /// No description provided for @analyzing.
  ///
  /// In en, this message translates to:
  /// **'Analysing leaf'**
  String get analyzing;

  /// No description provided for @analyzeStep1.
  ///
  /// In en, this message translates to:
  /// **'Uploading image'**
  String get analyzeStep1;

  /// No description provided for @analyzeStep2.
  ///
  /// In en, this message translates to:
  /// **'Detecting symptoms'**
  String get analyzeStep2;

  /// No description provided for @analyzeStep3.
  ///
  /// In en, this message translates to:
  /// **'Writing treatment plan'**
  String get analyzeStep3;

  /// No description provided for @resultDetected.
  ///
  /// In en, this message translates to:
  /// **'Detected'**
  String get resultDetected;

  /// No description provided for @confidence.
  ///
  /// In en, this message translates to:
  /// **'{percent}% confidence'**
  String confidence(int percent);

  /// No description provided for @treatmentPlan.
  ///
  /// In en, this message translates to:
  /// **'Treatment plan'**
  String get treatmentPlan;

  /// No description provided for @diseaseMildew.
  ///
  /// In en, this message translates to:
  /// **'Downy mildew'**
  String get diseaseMildew;

  /// No description provided for @diseaseMildewBody.
  ///
  /// In en, this message translates to:
  /// **'Fungal-like infection favoured by humid nights. Yellow patches on top, grey down underneath.'**
  String get diseaseMildewBody;

  /// No description provided for @diseaseBlight.
  ///
  /// In en, this message translates to:
  /// **'Early blight'**
  String get diseaseBlight;

  /// No description provided for @diseaseBlightBody.
  ///
  /// In en, this message translates to:
  /// **'Concentric brown rings on older leaves, spreading upward in warm, wet conditions.'**
  String get diseaseBlightBody;

  /// No description provided for @diseaseHealthy.
  ///
  /// In en, this message translates to:
  /// **'Healthy leaf'**
  String get diseaseHealthy;

  /// No description provided for @diseaseHealthyBody.
  ///
  /// In en, this message translates to:
  /// **'No disease pattern found. Colour and texture are within normal range.'**
  String get diseaseHealthyBody;

  /// No description provided for @treatIsolate.
  ///
  /// In en, this message translates to:
  /// **'Isolate the affected pot from neighbouring plants.'**
  String get treatIsolate;

  /// No description provided for @treatHumidity.
  ///
  /// In en, this message translates to:
  /// **'Lower air humidity under 70%: ventilation switched to auto.'**
  String get treatHumidity;

  /// No description provided for @treatFoliar.
  ///
  /// In en, this message translates to:
  /// **'Stop foliar watering; irrigate at the root only.'**
  String get treatFoliar;

  /// No description provided for @treatRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove infected leaves and dispose of them, do not compost.'**
  String get treatRemove;

  /// No description provided for @treatCopper.
  ///
  /// In en, this message translates to:
  /// **'Apply a copper-based treatment in the evening.'**
  String get treatCopper;

  /// No description provided for @treatMonitor.
  ///
  /// In en, this message translates to:
  /// **'Re-scan in 72 h to track progress.'**
  String get treatMonitor;

  /// No description provided for @treatKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep the current irrigation and light schedule.'**
  String get treatKeep;

  /// No description provided for @applyAdjustments.
  ///
  /// In en, this message translates to:
  /// **'Apply climate adjustments'**
  String get applyAdjustments;

  /// No description provided for @adjustmentsApplied.
  ///
  /// In en, this message translates to:
  /// **'Climate adjustments applied'**
  String get adjustmentsApplied;

  /// No description provided for @newScan.
  ///
  /// In en, this message translates to:
  /// **'New scan'**
  String get newScan;

  /// No description provided for @diagnosticHistory.
  ///
  /// In en, this message translates to:
  /// **'Previous scans'**
  String get diagnosticHistory;

  /// No description provided for @noDiagnosticsTitle.
  ///
  /// In en, this message translates to:
  /// **'No scans yet'**
  String get noDiagnosticsTitle;

  /// No description provided for @noDiagnosticsBody.
  ///
  /// In en, this message translates to:
  /// **'Your leaf analyses will appear here together with their treatment plans.'**
  String get noDiagnosticsBody;

  /// No description provided for @mockImageNotice.
  ///
  /// In en, this message translates to:
  /// **'Demo image, camera integration comes with the backend phase.'**
  String get mockImageNotice;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @languageFr.
  ///
  /// In en, this message translates to:
  /// **'Français'**
  String get languageFr;

  /// No description provided for @languageEn.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageEn;

  /// No description provided for @theme.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get theme;

  /// No description provided for @themeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get themeLight;

  /// No description provided for @themeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get themeDark;

  /// No description provided for @themeSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get themeSystem;

  /// No description provided for @account.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get account;

  /// No description provided for @greenhouseLabel.
  ///
  /// In en, this message translates to:
  /// **'Greenhouse'**
  String get greenhouseLabel;

  /// No description provided for @signOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get signOut;

  /// No description provided for @demoSimulator.
  ///
  /// In en, this message translates to:
  /// **'Demo simulator'**
  String get demoSimulator;

  /// No description provided for @demoSimulatorBody.
  ///
  /// In en, this message translates to:
  /// **'Preview edge states during design review.'**
  String get demoSimulatorBody;

  /// No description provided for @simulateLoading.
  ///
  /// In en, this message translates to:
  /// **'Reload (skeleton state)'**
  String get simulateLoading;

  /// No description provided for @simulateError.
  ///
  /// In en, this message translates to:
  /// **'Connection error'**
  String get simulateError;

  /// No description provided for @simulateCo.
  ///
  /// In en, this message translates to:
  /// **'CO / fire emergency'**
  String get simulateCo;

  /// No description provided for @simulateLeak.
  ///
  /// In en, this message translates to:
  /// **'Water leak'**
  String get simulateLeak;

  /// No description provided for @simulateTankLow.
  ///
  /// In en, this message translates to:
  /// **'Low reservoir'**
  String get simulateTankLow;

  /// No description provided for @simulateRain.
  ///
  /// In en, this message translates to:
  /// **'Rain shower'**
  String get simulateRain;

  /// No description provided for @resetDemo.
  ///
  /// In en, this message translates to:
  /// **'Reset demo data'**
  String get resetDemo;

  /// No description provided for @mockDataNotice.
  ///
  /// In en, this message translates to:
  /// **'Synthetic demo data, not connected to a real greenhouse.'**
  String get mockDataNotice;

  /// No description provided for @settingsOpen.
  ///
  /// In en, this message translates to:
  /// **'Open settings'**
  String get settingsOpen;

  /// No description provided for @openAlerts.
  ///
  /// In en, this message translates to:
  /// **'Open alerts'**
  String get openAlerts;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'fr'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'fr':
      return AppLocalizationsFr();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
