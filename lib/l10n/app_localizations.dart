import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_tr.dart';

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
  AppLocalizations(String locale) : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate = _AppLocalizationsDelegate();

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
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates = <LocalizationsDelegate<dynamic>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('tr')
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Ka-Chaow Reader'**
  String get appTitle;

  /// No description provided for @library.
  ///
  /// In en, this message translates to:
  /// **'LIBRARY'**
  String get library;

  /// No description provided for @addToLibrary.
  ///
  /// In en, this message translates to:
  /// **'Add to library'**
  String get addToLibrary;

  /// No description provided for @importBook.
  ///
  /// In en, this message translates to:
  /// **'Import book'**
  String get importBook;

  /// No description provided for @emptyLibraryTitle.
  ///
  /// In en, this message translates to:
  /// **'No books yet'**
  String get emptyLibraryTitle;

  /// No description provided for @emptyLibrarySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Tap the button below to import your first book'**
  String get emptyLibrarySubtitle;

  /// No description provided for @emptyCollectionTitle.
  ///
  /// In en, this message translates to:
  /// **'This collection is empty'**
  String get emptyCollectionTitle;

  /// No description provided for @emptyCollectionSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Add books to this collection from your library'**
  String get emptyCollectionSubtitle;

  /// No description provided for @sortLibrary.
  ///
  /// In en, this message translates to:
  /// **'Sort library'**
  String get sortLibrary;

  /// No description provided for @lastAdded.
  ///
  /// In en, this message translates to:
  /// **'Last added'**
  String get lastAdded;

  /// No description provided for @lastRead.
  ///
  /// In en, this message translates to:
  /// **'Last read'**
  String get lastRead;

  /// No description provided for @titleAZ.
  ///
  /// In en, this message translates to:
  /// **'Title A–Z'**
  String get titleAZ;

  /// No description provided for @byType.
  ///
  /// In en, this message translates to:
  /// **'File type'**
  String get byType;

  /// No description provided for @byProgress.
  ///
  /// In en, this message translates to:
  /// **'Progress'**
  String get byProgress;

  /// No description provided for @settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// No description provided for @readingModes.
  ///
  /// In en, this message translates to:
  /// **'Reading modes'**
  String get readingModes;

  /// No description provided for @speed.
  ///
  /// In en, this message translates to:
  /// **'Speed & resume'**
  String get speed;

  /// No description provided for @focusPoint.
  ///
  /// In en, this message translates to:
  /// **'Focus point'**
  String get focusPoint;

  /// No description provided for @readability.
  ///
  /// In en, this message translates to:
  /// **'Readability'**
  String get readability;

  /// No description provided for @appearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get appearance;

  /// No description provided for @pacing.
  ///
  /// In en, this message translates to:
  /// **'Pacing weights'**
  String get pacing;

  /// No description provided for @sound.
  ///
  /// In en, this message translates to:
  /// **'Sound'**
  String get sound;

  /// No description provided for @wellbeing.
  ///
  /// In en, this message translates to:
  /// **'Wellbeing'**
  String get wellbeing;

  /// No description provided for @theme.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get theme;

  /// No description provided for @obsidian.
  ///
  /// In en, this message translates to:
  /// **'Obsidian'**
  String get obsidian;

  /// No description provided for @atelier.
  ///
  /// In en, this message translates to:
  /// **'Atelier'**
  String get atelier;

  /// No description provided for @velocity.
  ///
  /// In en, this message translates to:
  /// **'Velocity'**
  String get velocity;

  /// No description provided for @colourOverlay.
  ///
  /// In en, this message translates to:
  /// **'Colour overlay'**
  String get colourOverlay;

  /// No description provided for @off.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get off;

  /// No description provided for @peach.
  ///
  /// In en, this message translates to:
  /// **'Peach'**
  String get peach;

  /// No description provided for @mint.
  ///
  /// In en, this message translates to:
  /// **'Mint'**
  String get mint;

  /// No description provided for @parchment.
  ///
  /// In en, this message translates to:
  /// **'Parchment'**
  String get parchment;

  /// No description provided for @icons.
  ///
  /// In en, this message translates to:
  /// **'Icons'**
  String get icons;

  /// No description provided for @phosphor.
  ///
  /// In en, this message translates to:
  /// **'Phosphor'**
  String get phosphor;

  /// No description provided for @material.
  ///
  /// In en, this message translates to:
  /// **'Material'**
  String get material;

  /// No description provided for @targetSpeed.
  ///
  /// In en, this message translates to:
  /// **'Target speed'**
  String get targetSpeed;

  /// No description provided for @speedStep.
  ///
  /// In en, this message translates to:
  /// **'Speed step'**
  String get speedStep;

  /// No description provided for @resumeRamp.
  ///
  /// In en, this message translates to:
  /// **'Resume ramp'**
  String get resumeRamp;

  /// No description provided for @rewindOnResume.
  ///
  /// In en, this message translates to:
  /// **'Rewind on resume'**
  String get rewindOnResume;

  /// No description provided for @highlightPivot.
  ///
  /// In en, this message translates to:
  /// **'Highlight pivot letter'**
  String get highlightPivot;

  /// No description provided for @pivotPosition.
  ///
  /// In en, this message translates to:
  /// **'Pivot position'**
  String get pivotPosition;

  /// No description provided for @crosshairs.
  ///
  /// In en, this message translates to:
  /// **'Crosshairs'**
  String get crosshairs;

  /// No description provided for @readingFont.
  ///
  /// In en, this message translates to:
  /// **'Reading font'**
  String get readingFont;

  /// No description provided for @serif.
  ///
  /// In en, this message translates to:
  /// **'Serif'**
  String get serif;

  /// No description provided for @sans.
  ///
  /// In en, this message translates to:
  /// **'Sans'**
  String get sans;

  /// No description provided for @dyslexic.
  ///
  /// In en, this message translates to:
  /// **'Dyslexic'**
  String get dyslexic;

  /// No description provided for @wordSize.
  ///
  /// In en, this message translates to:
  /// **'Word size'**
  String get wordSize;

  /// No description provided for @bionicReading.
  ///
  /// In en, this message translates to:
  /// **'Bionic reading'**
  String get bionicReading;

  /// No description provided for @bionicStrength.
  ///
  /// In en, this message translates to:
  /// **'Bionic strength'**
  String get bionicStrength;

  /// No description provided for @sentenceEndPause.
  ///
  /// In en, this message translates to:
  /// **'Sentence-end pause'**
  String get sentenceEndPause;

  /// No description provided for @clausePause.
  ///
  /// In en, this message translates to:
  /// **'Clause pause'**
  String get clausePause;

  /// No description provided for @longWordSlowdown.
  ///
  /// In en, this message translates to:
  /// **'Long-word slowdown'**
  String get longWordSlowdown;

  /// No description provided for @commonWordSpeedup.
  ///
  /// In en, this message translates to:
  /// **'Common-word speedup'**
  String get commonWordSpeedup;

  /// No description provided for @nameNumberCare.
  ///
  /// In en, this message translates to:
  /// **'Name & number care'**
  String get nameNumberCare;

  /// No description provided for @transitionClicks.
  ///
  /// In en, this message translates to:
  /// **'Transition clicks'**
  String get transitionClicks;

  /// No description provided for @clickPitch.
  ///
  /// In en, this message translates to:
  /// **'Click pitch'**
  String get clickPitch;

  /// No description provided for @backgroundNoise.
  ///
  /// In en, this message translates to:
  /// **'Background noise'**
  String get backgroundNoise;

  /// No description provided for @white.
  ///
  /// In en, this message translates to:
  /// **'White'**
  String get white;

  /// No description provided for @pink.
  ///
  /// In en, this message translates to:
  /// **'Pink'**
  String get pink;

  /// No description provided for @brown.
  ///
  /// In en, this message translates to:
  /// **'Brown'**
  String get brown;

  /// No description provided for @noiseVolume.
  ///
  /// In en, this message translates to:
  /// **'Noise volume'**
  String get noiseVolume;

  /// No description provided for @dailyGoal.
  ///
  /// In en, this message translates to:
  /// **'Daily reading goal'**
  String get dailyGoal;

  /// No description provided for @restReminders.
  ///
  /// In en, this message translates to:
  /// **'20-20-20 rest reminders'**
  String get restReminders;

  /// No description provided for @pomodoro.
  ///
  /// In en, this message translates to:
  /// **'Pomodoro cycles'**
  String get pomodoro;

  /// No description provided for @workInterval.
  ///
  /// In en, this message translates to:
  /// **'Work interval'**
  String get workInterval;

  /// No description provided for @breakInterval.
  ///
  /// In en, this message translates to:
  /// **'Break interval'**
  String get breakInterval;

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @english.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get english;

  /// No description provided for @turkish.
  ///
  /// In en, this message translates to:
  /// **'Türkçe'**
  String get turkish;

  /// No description provided for @importPreview.
  ///
  /// In en, this message translates to:
  /// **'IMPORT PREVIEW'**
  String get importPreview;

  /// No description provided for @renameBook.
  ///
  /// In en, this message translates to:
  /// **'Rename book'**
  String get renameBook;

  /// No description provided for @title.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get title;

  /// No description provided for @done.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get done;

  /// No description provided for @pages.
  ///
  /// In en, this message translates to:
  /// **'pages'**
  String get pages;

  /// No description provided for @words.
  ///
  /// In en, this message translates to:
  /// **'words'**
  String get words;

  /// No description provided for @sentences.
  ///
  /// In en, this message translates to:
  /// **'sentences'**
  String get sentences;

  /// No description provided for @paragraphs.
  ///
  /// In en, this message translates to:
  /// **'paragraphs'**
  String get paragraphs;

  /// No description provided for @repairs.
  ///
  /// In en, this message translates to:
  /// **'repairs'**
  String get repairs;

  /// No description provided for @discard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get discard;

  /// No description provided for @alreadyInLibrary.
  ///
  /// In en, this message translates to:
  /// **'Already in your library'**
  String get alreadyInLibrary;

  /// No description provided for @looksLikeSameBook.
  ///
  /// In en, this message translates to:
  /// **'looks like the same book.'**
  String get looksLikeSameBook;

  /// No description provided for @importAnyway.
  ///
  /// In en, this message translates to:
  /// **'Import anyway'**
  String get importAnyway;

  /// No description provided for @addedToLibrary.
  ///
  /// In en, this message translates to:
  /// **'\"%s\" added to library'**
  String get addedToLibrary;

  /// No description provided for @importFailed.
  ///
  /// In en, this message translates to:
  /// **'Import failed: %s'**
  String get importFailed;

  /// No description provided for @openingFileBrowser.
  ///
  /// In en, this message translates to:
  /// **'Opening file browser…'**
  String get openingFileBrowser;

  /// No description provided for @readingRepairing.
  ///
  /// In en, this message translates to:
  /// **'Reading & repairing…'**
  String get readingRepairing;

  /// No description provided for @addingToLibrary.
  ///
  /// In en, this message translates to:
  /// **'Adding to library…'**
  String get addingToLibrary;

  /// No description provided for @collections.
  ///
  /// In en, this message translates to:
  /// **'COLLECTIONS'**
  String get collections;

  /// No description provided for @allBooks.
  ///
  /// In en, this message translates to:
  /// **'All books'**
  String get allBooks;

  /// No description provided for @newCollection.
  ///
  /// In en, this message translates to:
  /// **'New collection'**
  String get newCollection;

  /// No description provided for @collectionName.
  ///
  /// In en, this message translates to:
  /// **'Collection name'**
  String get collectionName;

  /// No description provided for @createCollection.
  ///
  /// In en, this message translates to:
  /// **'Create collection'**
  String get createCollection;

  /// No description provided for @editCollection.
  ///
  /// In en, this message translates to:
  /// **'Edit collection'**
  String get editCollection;

  /// No description provided for @deleteCollection.
  ///
  /// In en, this message translates to:
  /// **'Delete collection'**
  String get deleteCollection;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @streak.
  ///
  /// In en, this message translates to:
  /// **'streak'**
  String get streak;

  /// No description provided for @day.
  ///
  /// In en, this message translates to:
  /// **'day'**
  String get day;

  /// No description provided for @days.
  ///
  /// In en, this message translates to:
  /// **'days'**
  String get days;

  /// No description provided for @min.
  ///
  /// In en, this message translates to:
  /// **'min'**
  String get min;

  /// No description provided for @wpm.
  ///
  /// In en, this message translates to:
  /// **'wpm'**
  String get wpm;

  /// No description provided for @readingModeWord.
  ///
  /// In en, this message translates to:
  /// **'Word'**
  String get readingModeWord;

  /// No description provided for @readingModeSentence.
  ///
  /// In en, this message translates to:
  /// **'Sentence'**
  String get readingModeSentence;

  /// No description provided for @readingModeBook.
  ///
  /// In en, this message translates to:
  /// **'Book'**
  String get readingModeBook;

  /// No description provided for @readingModeNormal.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get readingModeNormal;

  /// No description provided for @highlightGranularityWord.
  ///
  /// In en, this message translates to:
  /// **'Word'**
  String get highlightGranularityWord;

  /// No description provided for @highlightGranularitySentence.
  ///
  /// In en, this message translates to:
  /// **'Sentence'**
  String get highlightGranularitySentence;

  /// No description provided for @focusModeOnPlay.
  ///
  /// In en, this message translates to:
  /// **'Focus mode on play'**
  String get focusModeOnPlay;

  /// No description provided for @progressDisplayPercent.
  ///
  /// In en, this message translates to:
  /// **'Percent'**
  String get progressDisplayPercent;

  /// No description provided for @progressDisplayBookTimeLeft.
  ///
  /// In en, this message translates to:
  /// **'Book time left'**
  String get progressDisplayBookTimeLeft;

  /// No description provided for @progressDisplayChapterTimeLeft.
  ///
  /// In en, this message translates to:
  /// **'Chapter time left'**
  String get progressDisplayChapterTimeLeft;

  /// No description provided for @mode.
  ///
  /// In en, this message translates to:
  /// **'Mode'**
  String get mode;

  /// No description provided for @bookHighlight.
  ///
  /// In en, this message translates to:
  /// **'Book highlight'**
  String get bookHighlight;

  /// No description provided for @focusModeOnPlayDesc.
  ///
  /// In en, this message translates to:
  /// **'Hide everything but the word while reading; tap to pause and bring the controls back.'**
  String get focusModeOnPlayDesc;

  /// No description provided for @targetSpeedDesc.
  ///
  /// In en, this message translates to:
  /// **'Words per minute at full pace.'**
  String get targetSpeedDesc;

  /// No description provided for @speedStepDesc.
  ///
  /// In en, this message translates to:
  /// **'How much a swipe changes the pace.'**
  String get speedStepDesc;

  /// No description provided for @resumeRampDesc.
  ///
  /// In en, this message translates to:
  /// **'Ease back up to speed after a pause.'**
  String get resumeRampDesc;

  /// No description provided for @rewindOnResumeDesc.
  ///
  /// In en, this message translates to:
  /// **'Words to replay when you continue.'**
  String get rewindOnResumeDesc;

  /// No description provided for @highlightPivotDesc.
  ///
  /// In en, this message translates to:
  /// **'Anchor each word on its optimal recognition point.'**
  String get highlightPivotDesc;

  /// No description provided for @pivotPositionDesc.
  ///
  /// In en, this message translates to:
  /// **'How far into each word the anchor sits.'**
  String get pivotPositionDesc;

  /// No description provided for @crosshairsDesc.
  ///
  /// In en, this message translates to:
  /// **'Vertical guides on the focus axis.'**
  String get crosshairsDesc;

  /// No description provided for @readingFontDesc.
  ///
  /// In en, this message translates to:
  /// **''**
  String get readingFontDesc;

  /// No description provided for @wordSizeDesc.
  ///
  /// In en, this message translates to:
  /// **''**
  String get wordSizeDesc;

  /// No description provided for @bionicReadingDesc.
  ///
  /// In en, this message translates to:
  /// **'Bold the leading part of each word.'**
  String get bionicReadingDesc;

  /// No description provided for @bionicStrengthDesc.
  ///
  /// In en, this message translates to:
  /// **''**
  String get bionicStrengthDesc;

  /// No description provided for @sentenceEndPauseDesc.
  ///
  /// In en, this message translates to:
  /// **'Extra dwell on . ! ?'**
  String get sentenceEndPauseDesc;

  /// No description provided for @clausePauseDesc.
  ///
  /// In en, this message translates to:
  /// **'Extra dwell on , ; :'**
  String get clausePauseDesc;

  /// No description provided for @longWordSlowdownDesc.
  ///
  /// In en, this message translates to:
  /// **'Dwell for words of 12+ letters.'**
  String get longWordSlowdownDesc;

  /// No description provided for @commonWordSpeedupDesc.
  ///
  /// In en, this message translates to:
  /// **'Race through the 2000 most frequent words.'**
  String get commonWordSpeedupDesc;

  /// No description provided for @nameNumberCareDesc.
  ///
  /// In en, this message translates to:
  /// **'Slow for proper nouns and figures.'**
  String get nameNumberCareDesc;

  /// No description provided for @transitionClicksDesc.
  ///
  /// In en, this message translates to:
  /// **'A soft tick as each word advances.'**
  String get transitionClicksDesc;

  /// No description provided for @clickPitchDesc.
  ///
  /// In en, this message translates to:
  /// **''**
  String get clickPitchDesc;

  /// No description provided for @backgroundNoiseDesc.
  ///
  /// In en, this message translates to:
  /// **''**
  String get backgroundNoiseDesc;

  /// No description provided for @noiseVolumeDesc.
  ///
  /// In en, this message translates to:
  /// **''**
  String get noiseVolumeDesc;

  /// No description provided for @dailyGoalDesc.
  ///
  /// In en, this message translates to:
  /// **''**
  String get dailyGoalDesc;

  /// No description provided for @restRemindersDesc.
  ///
  /// In en, this message translates to:
  /// **'Every 20 min, a nudge to look 20 ft away for 20 s.'**
  String get restRemindersDesc;

  /// No description provided for @pomodoroDesc.
  ///
  /// In en, this message translates to:
  /// **'Structured work and break intervals.'**
  String get pomodoroDesc;

  /// No description provided for @workIntervalDesc.
  ///
  /// In en, this message translates to:
  /// **''**
  String get workIntervalDesc;

  /// No description provided for @breakIntervalDesc.
  ///
  /// In en, this message translates to:
  /// **''**
  String get breakIntervalDesc;

  /// No description provided for @readingModeKaChaow.
  ///
  /// In en, this message translates to:
  /// **'Ka-Chow'**
  String get readingModeKaChaow;

  /// No description provided for @readingModeAudio.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get readingModeAudio;

  /// No description provided for @kaChaowGranularity.
  ///
  /// In en, this message translates to:
  /// **'Ka-Chow selection'**
  String get kaChaowGranularity;
}

class _AppLocalizationsDelegate extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>['en', 'tr'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {


  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en': return AppLocalizationsEn();
    case 'tr': return AppLocalizationsTr();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.'
  );
}
