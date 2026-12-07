// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for French (`fr`).
class AppLocalizationsFr extends AppLocalizations {
  AppLocalizationsFr([String locale = 'fr']) : super(locale);

  @override
  String get appName => 'GreenCare';

  @override
  String get tagline => 'Votre serre, surveillée jour et nuit.';

  @override
  String get loginTitle => 'Connexion à votre serre';

  @override
  String get loginSubtitle =>
      'Suivez vos capteurs, arrosez et échangez avec l\'agronome où que vous soyez.';

  @override
  String get emailLabel => 'Adresse e-mail';

  @override
  String get emailHint => 'nom@ferme.tn';

  @override
  String get emailHelper => 'L\'adresse enregistrée par votre administrateur.';

  @override
  String get passwordLabel => 'Mot de passe';

  @override
  String get passwordHint => '6 caractères minimum';

  @override
  String get showPassword => 'Afficher le mot de passe';

  @override
  String get hidePassword => 'Masquer le mot de passe';

  @override
  String get signIn => 'Se connecter';

  @override
  String get signingIn => 'Connexion';

  @override
  String get errorEmailRequired => 'Saisissez votre adresse e-mail.';

  @override
  String get errorEmailInvalid => 'Cette adresse e-mail semble invalide.';

  @override
  String get errorPasswordRequired => 'Saisissez votre mot de passe.';

  @override
  String get errorPasswordShort =>
      'Le mot de passe doit contenir au moins 6 caractères.';

  @override
  String get errorInvalidCredentials =>
      'E-mail ou mot de passe incorrect. Réessayez.';

  @override
  String get demoCredentialsHint =>
      'Mode démo : un e-mail valide et un mot de passe de 6 caractères ou plus.';

  @override
  String get forgotPassword => 'Mot de passe oublié ?';

  @override
  String get navHome => 'Accueil';

  @override
  String get navControl => 'Contrôle';

  @override
  String get navAssistant => 'Assistant';

  @override
  String get navDiagnose => 'Diagnostic';

  @override
  String get navAlerts => 'Alertes';

  @override
  String get greetingMorning => 'Bonjour';

  @override
  String get greetingAfternoon => 'Bon après-midi';

  @override
  String get greetingEvening => 'Bonsoir';

  @override
  String get ledGreen => 'Tous les systèmes sont normaux';

  @override
  String get ledOrange => 'Attention requise';

  @override
  String get ledRed => 'Critique, intervenez';

  @override
  String get microclimate => 'Microclimat';

  @override
  String get airTemperature => 'Temp. air';

  @override
  String get airHumidity => 'Humidité air';

  @override
  String get luminosity => 'Lumière';

  @override
  String get soilMoisture => 'Humidité du sol';

  @override
  String get averageSoilMoisture => 'Humidité moyenne du sol';

  @override
  String get waterTank => 'Réservoir d\'eau';

  @override
  String tankLiters(int liters, int capacity) {
    return '$liters L sur $capacity L';
  }

  @override
  String get tankLowHint =>
      'Remplissez sous 20 % pour garder l\'irrigation active.';

  @override
  String get safetySensors => 'Sécurité';

  @override
  String get rainSensor => 'Pluie';

  @override
  String get rainDry => 'Sec';

  @override
  String get rainDetected => 'Pluie';

  @override
  String get coSensor => 'CO / fumée';

  @override
  String get coNormal => 'Normal';

  @override
  String get coDanger => 'Danger';

  @override
  String get zonesAndPots => 'Zones et pots';

  @override
  String get stageChild => 'Enfant';

  @override
  String get stageAdult => 'Adulte';

  @override
  String lightToday(String done, int target) {
    return '$done h sur $target h de lumière';
  }

  @override
  String updatedAgo(int seconds) {
    return 'En direct, mis à jour il y a $seconds s';
  }

  @override
  String get retry => 'Réessayer';

  @override
  String get connectionError => 'Serre injoignable';

  @override
  String get connectionErrorBody =>
      'La passerelle ESP32 ne répond pas. Vérifiez le pont Wi-Fi puis réessayez.';

  @override
  String get trend24h => 'Dernières 24 h';

  @override
  String get nextIrrigation => 'Prochaine irrigation IA';

  @override
  String nextIrrigationValue(int minutes) {
    return 'dans $minutes min';
  }

  @override
  String get speciesTomato => 'Tomates';

  @override
  String get speciesBasil => 'Basilic';

  @override
  String get speciesLettuce => 'Laitue';

  @override
  String get speciesStrawberry => 'Fraises';

  @override
  String get speciesPepper => 'Poivrons';

  @override
  String get moistureDry => 'Sec';

  @override
  String get moistureOk => 'Optimal';

  @override
  String get moistureWet => 'Saturé';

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
  String get controlTitle => 'Contrôle de la serre';

  @override
  String get controlSubtitle =>
      'Les commandes manuelles s\'ajoutent au pilote automatique IA.';

  @override
  String get waterNow => 'Arroser maintenant';

  @override
  String get stopWatering => 'Arrêter';

  @override
  String get wateringActive => 'Arrosage';

  @override
  String get safetyAutoStop => 'Arrêt de sécurité';

  @override
  String safetyAutoStopBody(int seconds) {
    return 'La pompe s\'arrête seule après $seconds s pour ne jamais noyer les racines.';
  }

  @override
  String get selectZone => 'Zone ciblée';

  @override
  String get wateringDuration => 'Durée';

  @override
  String secondsShort(int seconds) {
    return '$seconds s';
  }

  @override
  String get actuators => 'Actionneurs';

  @override
  String get actuatorPump => 'Pompe';

  @override
  String get actuatorValve => 'Électrovanne';

  @override
  String get actuatorLed => 'LED d\'appoint';

  @override
  String get actuatorRoof => 'Toit ouvrant';

  @override
  String get actuatorVents => 'Aération';

  @override
  String get modeAuto => 'Auto';

  @override
  String get modeManual => 'Manuel';

  @override
  String get stateOn => 'Allumé';

  @override
  String get stateOff => 'Éteint';

  @override
  String get stateOpen => 'Ouvert';

  @override
  String get stateClosed => 'Fermé';

  @override
  String get stateError => 'Panne';

  @override
  String get autoRuleLed =>
      'Suit la photopériode de chaque stade de croissance';

  @override
  String get autoRuleRoof => 'Se ferme automatiquement en cas de pluie';

  @override
  String get autoRuleVents => 'S\'ouvre au-delà de 30 °C ou 80 % d\'humidité';

  @override
  String get autoRulePump =>
      'Pilotée par l\'humidité du sol et le modèle d\'irrigation';

  @override
  String get autoRuleValve => 'S\'ouvre par zone pendant l\'irrigation';

  @override
  String get growthStage => 'Stade de croissance';

  @override
  String get growthStageBody =>
      'Définit la photopériode LED : enfant 16 h, adulte 14 h.';

  @override
  String photoperiod(int hours) {
    return '$hours h / jour';
  }

  @override
  String get wateringBlockedTank =>
      'Réservoir trop bas pour arroser en sécurité.';

  @override
  String get wateringStarted => 'Arrosage lancé';

  @override
  String get wateringStopped => 'Arrosage arrêté';

  @override
  String get manualOverrideNotice =>
      'Le mode manuel met l\'IA en pause pour cet actionneur.';

  @override
  String get alertsTitle => 'Alertes';

  @override
  String alertsSubtitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count alertes actives',
      one: '1 alerte active',
      zero: 'Rien ne requiert votre attention',
    );
    return '$_temp0';
  }

  @override
  String get filterAll => 'Toutes';

  @override
  String get severityCritical => 'Critique';

  @override
  String get severityWarning => 'Attention';

  @override
  String get severityInfo => 'Info';

  @override
  String get acknowledge => 'Acquitter';

  @override
  String get resolved => 'Résolue';

  @override
  String get noAlertsTitle => 'Tout est calme';

  @override
  String get noAlertsBody =>
      'Aucune alerte active. GreenCare surveille chaque capteur et vous prévient dès qu\'une valeur dérive.';

  @override
  String get alertLeakTitle => 'Fuite d\'eau détectée';

  @override
  String alertLeakBody(String zone) {
    return 'Le débit continue alors que les vannes sont fermées en $zone. Vanne principale coupée automatiquement.';
  }

  @override
  String get alertTankLowTitle => 'Réservoir presque vide';

  @override
  String alertTankLowBody(int percent) {
    return 'Il reste $percent %. Remplissez avant le prochain cycle d\'irrigation.';
  }

  @override
  String get alertCoTitle => 'CO / fumée détecté';

  @override
  String alertCoBody(int ppm) {
    return '$ppm ppm mesurés. Aspersion d\'urgence activée automatiquement.';
  }

  @override
  String get alertRainTitle => 'Pluie détectée, toit fermé';

  @override
  String get alertRainBody =>
      'Le toit ouvrant s\'est fermé pour protéger les cultures.';

  @override
  String get alertHeatTitle => 'Température élevée';

  @override
  String alertHeatBody(String temp) {
    return '$temp °C à l\'intérieur. Aération ouverte automatiquement.';
  }

  @override
  String get alertWateringDoneTitle => 'Irrigation terminée';

  @override
  String alertWateringDoneBody(String zone, int seconds) {
    return '$zone a reçu $seconds s d\'arrosage.';
  }

  @override
  String get justNow => 'À l\'instant';

  @override
  String minutesAgo(int minutes) {
    return 'il y a $minutes min';
  }

  @override
  String hoursAgo(int hours) {
    return 'il y a $hours h';
  }

  @override
  String get emergencyTitle => 'Urgence incendie / CO';

  @override
  String get emergencyBody =>
      'L\'aspersion forcée est active. Éloignez-vous de la serre et vérifiez sur place.';

  @override
  String get emergencyDismiss => 'Je m\'en occupe';

  @override
  String get assistantTitle => 'Agronome';

  @override
  String get assistantSubtitle => 'Assistant IA connecté à vos capteurs';

  @override
  String get askHint => 'Arrosage, climat, maladies';

  @override
  String get send => 'Envoyer';

  @override
  String get listening => 'À l\'écoute';

  @override
  String get voiceInput => 'Saisie vocale';

  @override
  String get stopListening => 'Arrêter l\'écoute';

  @override
  String get playAnswer => 'Lire à voix haute';

  @override
  String get stopPlayback => 'Arrêter la lecture';

  @override
  String get suggestion1 => 'Faut-il arroser aujourd\'hui ?';

  @override
  String get suggestion2 => 'Pourquoi la zone B s\'assèche ?';

  @override
  String get suggestion3 => 'Fait-il trop chaud pour les tomates ?';

  @override
  String get proposedAction => 'Action proposée';

  @override
  String actionWaterZone(String zone, int seconds) {
    return 'Arroser $zone pendant $seconds s';
  }

  @override
  String get confirmExecute => 'Valider et exécuter';

  @override
  String get cancel => 'Annuler';

  @override
  String get actionExecuted => 'Exécutée';

  @override
  String get actionCancelled => 'Annulée';

  @override
  String get history => 'Historique';

  @override
  String get newConversation => 'Nouvelle conversation';

  @override
  String get deleteConversation => 'Supprimer la conversation';

  @override
  String get deleteConversationConfirmTitle => 'Supprimer cette conversation ?';

  @override
  String get deleteConversationConfirmBody =>
      'Elle sera définitivement supprimée de votre historique.';

  @override
  String get deleteAction => 'Supprimer';

  @override
  String get deleteConversationError =>
      'Impossible de supprimer la conversation. Réessayez.';

  @override
  String get activeConversationBadge => 'En cours';

  @override
  String get noHistoryTitle => 'Aucune conversation passée';

  @override
  String get noHistoryBody =>
      'Vos échanges avec l\'agronome sont enregistrés ici pour les reprendre plus tard.';

  @override
  String get thinking => 'Lecture des capteurs';

  @override
  String assistantWelcome(String name, String greenhouse) {
    return 'Bonjour $name. Je surveille $greenhouse en temps réel. Posez-moi vos questions sur vos cultures.';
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
  String get diagnoseTitle => 'Diagnostic foliaire';

  @override
  String get diagnoseSubtitle =>
      'Photographiez une feuille suspecte. L\'IA de vision identifie la maladie, l\'agronome rédige le traitement.';

  @override
  String get takePhoto => 'Prendre une photo';

  @override
  String get fromGallery => 'Galerie';

  @override
  String get linkedPlant => 'Plante liée';

  @override
  String get analyzing => 'Analyse de la feuille';

  @override
  String get analyzeStep1 => 'Envoi de l\'image';

  @override
  String get analyzeStep2 => 'Détection des symptômes';

  @override
  String get analyzeStep3 => 'Rédaction du plan de traitement';

  @override
  String get resultDetected => 'Détecté';

  @override
  String confidence(int percent) {
    return 'Confiance $percent %';
  }

  @override
  String get treatmentPlan => 'Plan de traitement';

  @override
  String get diseaseMildew => 'Mildiou';

  @override
  String get diseaseMildewBody =>
      'Infection favorisée par les nuits humides. Taches jaunes dessus, duvet gris dessous.';

  @override
  String get diseaseBlight => 'Alternariose';

  @override
  String get diseaseBlightBody =>
      'Anneaux bruns concentriques sur les feuilles âgées, progression vers le haut par temps chaud et humide.';

  @override
  String get diseaseHealthy => 'Feuille saine';

  @override
  String get diseaseHealthyBody =>
      'Aucun motif de maladie détecté. Couleur et texture dans la norme.';

  @override
  String get treatIsolate => 'Isolez le pot atteint des plantes voisines.';

  @override
  String get treatHumidity =>
      'Baissez l\'humidité de l\'air sous 70 % : aération passée en auto.';

  @override
  String get treatFoliar =>
      'Stoppez l\'arrosage foliaire ; arrosez uniquement au pied.';

  @override
  String get treatRemove =>
      'Retirez les feuilles infectées et jetez-les, sans compost.';

  @override
  String get treatCopper =>
      'Appliquez un traitement à base de cuivre en soirée.';

  @override
  String get treatMonitor =>
      'Refaites un scan dans 72 h pour suivre l\'évolution.';

  @override
  String get treatKeep =>
      'Conservez le programme d\'arrosage et d\'éclairage actuel.';

  @override
  String get applyAdjustments => 'Appliquer les réglages climatiques';

  @override
  String get adjustmentsApplied => 'Réglages climatiques appliqués';

  @override
  String get newScan => 'Nouveau scan';

  @override
  String get diagnosticHistory => 'Scans précédents';

  @override
  String get noDiagnosticsTitle => 'Aucun scan pour l\'instant';

  @override
  String get noDiagnosticsBody =>
      'Vos analyses de feuilles apparaîtront ici avec leurs plans de traitement.';

  @override
  String get mockImageNotice =>
      'Image de démonstration, la caméra arrive avec la phase backend.';

  @override
  String get settingsTitle => 'Paramètres';

  @override
  String get language => 'Langue';

  @override
  String get languageFr => 'Français';

  @override
  String get languageEn => 'English';

  @override
  String get theme => 'Apparence';

  @override
  String get themeLight => 'Clair';

  @override
  String get themeDark => 'Sombre';

  @override
  String get themeSystem => 'Système';

  @override
  String get account => 'Compte';

  @override
  String get greenhouseLabel => 'Serre';

  @override
  String get signOut => 'Se déconnecter';

  @override
  String get demoSimulator => 'Simulateur de démo';

  @override
  String get demoSimulatorBody =>
      'Prévisualisez les états limites pendant la revue du design.';

  @override
  String get simulateLoading => 'Recharger (état squelette)';

  @override
  String get simulateError => 'Erreur de connexion';

  @override
  String get simulateCo => 'Urgence CO / incendie';

  @override
  String get simulateLeak => 'Fuite d\'eau';

  @override
  String get simulateTankLow => 'Réservoir bas';

  @override
  String get simulateRain => 'Averse';

  @override
  String get resetDemo => 'Réinitialiser la démo';

  @override
  String get mockDataNotice =>
      'Données de démonstration synthétiques, aucune serre réelle connectée.';

  @override
  String get settingsOpen => 'Ouvrir les paramètres';

  @override
  String get openAlerts => 'Ouvrir les alertes';
}
