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
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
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
    Locale('tr'),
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
  /// **'Reading speed'**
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
  /// **'Red focus letter'**
  String get highlightPivot;

  /// No description provided for @pivotPosition.
  ///
  /// In en, this message translates to:
  /// **'Focus letter position'**
  String get pivotPosition;

  /// No description provided for @crosshairs.
  ///
  /// In en, this message translates to:
  /// **'Guide marks'**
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
  /// **'End of a sentence'**
  String get sentenceEndPause;

  /// No description provided for @clausePause.
  ///
  /// In en, this message translates to:
  /// **'Commas and colons'**
  String get clausePause;

  /// No description provided for @longWordSlowdown.
  ///
  /// In en, this message translates to:
  /// **'Long words'**
  String get longWordSlowdown;

  /// No description provided for @commonWordSpeedup.
  ///
  /// In en, this message translates to:
  /// **'Common words'**
  String get commonWordSpeedup;

  /// No description provided for @nameNumberCare.
  ///
  /// In en, this message translates to:
  /// **'Names and numbers'**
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
  /// **'Guided'**
  String get readingModeBook;

  /// No description provided for @readingModeNormal.
  ///
  /// In en, this message translates to:
  /// **'Read'**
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
  /// **'Hide controls while playing'**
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
  /// **'Highlight'**
  String get bookHighlight;

  /// No description provided for @focusModeOnPlayDesc.
  ///
  /// In en, this message translates to:
  /// **'Only the words stay on screen. Tap to pause and bring the controls back.'**
  String get focusModeOnPlayDesc;

  /// No description provided for @targetSpeedDesc.
  ///
  /// In en, this message translates to:
  /// **'Words per minute in Ka-Chaow and Guided.'**
  String get targetSpeedDesc;

  /// No description provided for @speedStepDesc.
  ///
  /// In en, this message translates to:
  /// **'How much each faster or slower tap changes the speed.'**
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
  /// **'Pins every word on one letter, so your eyes don\'t have to move.'**
  String get highlightPivotDesc;

  /// No description provided for @pivotPositionDesc.
  ///
  /// In en, this message translates to:
  /// **'How far into each word the red letter sits.'**
  String get pivotPositionDesc;

  /// No description provided for @crosshairsDesc.
  ///
  /// In en, this message translates to:
  /// **'Small ticks above and below the focus letter.'**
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
  /// **'Bolds the start of each word to lead your eye.'**
  String get bionicReadingDesc;

  /// No description provided for @bionicStrengthDesc.
  ///
  /// In en, this message translates to:
  /// **''**
  String get bionicStrengthDesc;

  /// No description provided for @sentenceEndPauseDesc.
  ///
  /// In en, this message translates to:
  /// **'Extra time after . ! ?'**
  String get sentenceEndPauseDesc;

  /// No description provided for @clausePauseDesc.
  ///
  /// In en, this message translates to:
  /// **'Extra time after , ; :'**
  String get clausePauseDesc;

  /// No description provided for @longWordSlowdownDesc.
  ///
  /// In en, this message translates to:
  /// **'More time for words of 12 letters or more.'**
  String get longWordSlowdownDesc;

  /// No description provided for @commonWordSpeedupDesc.
  ///
  /// In en, this message translates to:
  /// **'Less time for everyday words like “the” and “of”.'**
  String get commonWordSpeedupDesc;

  /// No description provided for @nameNumberCareDesc.
  ///
  /// In en, this message translates to:
  /// **'More time for names and figures.'**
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
  /// **'Read in focused rounds with short breaks.'**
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
  /// **'Ka-Chaow'**
  String get readingModeKaChaow;

  /// No description provided for @readingModeAudio.
  ///
  /// In en, this message translates to:
  /// **'Listen'**
  String get readingModeAudio;

  /// No description provided for @kaChaowGranularity.
  ///
  /// In en, this message translates to:
  /// **'Flash'**
  String get kaChaowGranularity;

  /// No description provided for @sleepTimer.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer'**
  String get sleepTimer;

  /// No description provided for @sleepTimerOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get sleepTimerOff;

  /// No description provided for @sleepTimerMinutes.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String sleepTimerMinutes(int minutes);

  /// No description provided for @sleepTimerEndOfChapter.
  ///
  /// In en, this message translates to:
  /// **'End of chapter'**
  String get sleepTimerEndOfChapter;

  /// No description provided for @sleepTimerChapterChip.
  ///
  /// In en, this message translates to:
  /// **'Ch. end'**
  String get sleepTimerChapterChip;

  /// No description provided for @settingsReadingBlurb.
  ///
  /// In en, this message translates to:
  /// **'Mode, focus point, highlights'**
  String get settingsReadingBlurb;

  /// No description provided for @settingsSpeedBlurb.
  ///
  /// In en, this message translates to:
  /// **'Target pace, resume, fine-tuning'**
  String get settingsSpeedBlurb;

  /// No description provided for @settingsAppearanceBlurb.
  ///
  /// In en, this message translates to:
  /// **'Theme, font, size, overlays'**
  String get settingsAppearanceBlurb;

  /// No description provided for @settingsSoundBlurb.
  ///
  /// In en, this message translates to:
  /// **'Transition clicks, background noise'**
  String get settingsSoundBlurb;

  /// No description provided for @settingsWellbeingBlurb.
  ///
  /// In en, this message translates to:
  /// **'Daily goal, rest reminders, Pomodoro'**
  String get settingsWellbeingBlurb;

  /// No description provided for @statsYourReading.
  ///
  /// In en, this message translates to:
  /// **'Your reading'**
  String get statsYourReading;

  /// No description provided for @statsFailedToLoad.
  ///
  /// In en, this message translates to:
  /// **'Stats failed to load: {error}'**
  String statsFailedToLoad(String error);

  /// No description provided for @statsLast14Days.
  ///
  /// In en, this message translates to:
  /// **'LAST 14 DAYS'**
  String get statsLast14Days;

  /// No description provided for @statsDailyGoalTitle.
  ///
  /// In en, this message translates to:
  /// **'Daily goal (minutes)'**
  String get statsDailyGoalTitle;

  /// No description provided for @statsSetGoal.
  ///
  /// In en, this message translates to:
  /// **'Set goal'**
  String get statsSetGoal;

  /// No description provided for @statsMinToday.
  ///
  /// In en, this message translates to:
  /// **'MIN TODAY'**
  String get statsMinToday;

  /// No description provided for @statsGoalMet.
  ///
  /// In en, this message translates to:
  /// **'Goal met — {minutes} min · edit'**
  String statsGoalMet(int minutes);

  /// No description provided for @statsOfGoal.
  ///
  /// In en, this message translates to:
  /// **'of a {minutes} min goal · edit'**
  String statsOfGoal(int minutes);

  /// No description provided for @statsStreakDays.
  ///
  /// In en, this message translates to:
  /// **'{days}-day streak'**
  String statsStreakDays(int days);

  /// No description provided for @statsNoStreak.
  ///
  /// In en, this message translates to:
  /// **'No streak yet'**
  String get statsNoStreak;

  /// No description provided for @statsStreakKeepAlive.
  ///
  /// In en, this message translates to:
  /// **'Read a minute each day to keep it alive.'**
  String get statsStreakKeepAlive;

  /// No description provided for @statsStreakLight.
  ///
  /// In en, this message translates to:
  /// **'Read for a minute today to light the flame.'**
  String get statsStreakLight;

  /// No description provided for @statsBest.
  ///
  /// In en, this message translates to:
  /// **'BEST'**
  String get statsBest;

  /// No description provided for @statsTotalTime.
  ///
  /// In en, this message translates to:
  /// **'TOTAL TIME'**
  String get statsTotalTime;

  /// No description provided for @statsWordsRead.
  ///
  /// In en, this message translates to:
  /// **'WORDS READ'**
  String get statsWordsRead;

  /// No description provided for @statsAvgWpm.
  ///
  /// In en, this message translates to:
  /// **'AVG WPM'**
  String get statsAvgWpm;

  /// No description provided for @statsBooksFinished.
  ///
  /// In en, this message translates to:
  /// **'BOOKS FINISHED'**
  String get statsBooksFinished;

  /// No description provided for @statsLastWeeks.
  ///
  /// In en, this message translates to:
  /// **'LAST {weeks} WEEKS'**
  String statsLastWeeks(int weeks);

  /// No description provided for @statsTimePerBook.
  ///
  /// In en, this message translates to:
  /// **'TIME PER BOOK'**
  String get statsTimePerBook;

  /// No description provided for @statsRemovedBooks.
  ///
  /// In en, this message translates to:
  /// **'Removed books'**
  String get statsRemovedBooks;

  /// No description provided for @statsWeekdayLetters.
  ///
  /// In en, this message translates to:
  /// **'M,T,W,T,F,S,S'**
  String get statsWeekdayLetters;

  /// No description provided for @streakBadgeSemantics.
  ///
  /// In en, this message translates to:
  /// **'Reading stats: {days}-day streak, {minutes} minutes today'**
  String streakBadgeSemantics(int days, int minutes);

  /// No description provided for @unitHourShort.
  ///
  /// In en, this message translates to:
  /// **'h'**
  String get unitHourShort;

  /// No description provided for @unitMinuteShort.
  ///
  /// In en, this message translates to:
  /// **'m'**
  String get unitMinuteShort;

  /// No description provided for @swipeDownBook.
  ///
  /// In en, this message translates to:
  /// **'Swipe down · Book'**
  String get swipeDownBook;

  /// No description provided for @jumpedPosition.
  ///
  /// In en, this message translates to:
  /// **'Jumped position'**
  String get jumpedPosition;

  /// No description provided for @undo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get undo;

  /// No description provided for @nowReading.
  ///
  /// In en, this message translates to:
  /// **'Now reading'**
  String get nowReading;

  /// No description provided for @removeBookTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove book?'**
  String get removeBookTitle;

  /// No description provided for @removeBookMessage.
  ///
  /// In en, this message translates to:
  /// **'“{title}” will be removed from your library. You can import the file again at any time.'**
  String removeBookMessage(String title);

  /// No description provided for @remove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get remove;

  /// No description provided for @readerDataMissing.
  ///
  /// In en, this message translates to:
  /// **'The reading data for this book is missing.'**
  String get readerDataMissing;

  /// No description provided for @readerReimport.
  ///
  /// In en, this message translates to:
  /// **'Re-import the file to read it again.'**
  String get readerReimport;

  /// No description provided for @removeFromLibrary.
  ///
  /// In en, this message translates to:
  /// **'Remove from library'**
  String get removeFromLibrary;

  /// No description provided for @backToLibrary.
  ///
  /// In en, this message translates to:
  /// **'Back to library'**
  String get backToLibrary;

  /// No description provided for @tooltipLibrary.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get tooltipLibrary;

  /// No description provided for @tooltipBookmarks.
  ///
  /// In en, this message translates to:
  /// **'Bookmarks'**
  String get tooltipBookmarks;

  /// No description provided for @tooltipScrubLocked.
  ///
  /// In en, this message translates to:
  /// **'Scrubbing locked'**
  String get tooltipScrubLocked;

  /// No description provided for @tooltipLockScrub.
  ///
  /// In en, this message translates to:
  /// **'Lock scrubbing'**
  String get tooltipLockScrub;

  /// No description provided for @tooltipReadingMode.
  ///
  /// In en, this message translates to:
  /// **'Reading mode'**
  String get tooltipReadingMode;

  /// No description provided for @progressTapToChange.
  ///
  /// In en, this message translates to:
  /// **'Progress · tap to change'**
  String get progressTapToChange;

  /// No description provided for @bookTimeLeftTapToChange.
  ///
  /// In en, this message translates to:
  /// **'Time left in book · tap to change'**
  String get bookTimeLeftTapToChange;

  /// No description provided for @chapterTimeLeftTapToChange.
  ///
  /// In en, this message translates to:
  /// **'Time left in chapter · tap to change'**
  String get chapterTimeLeftTapToChange;

  /// No description provided for @timeLeftLabel.
  ///
  /// In en, this message translates to:
  /// **'{time} left'**
  String timeLeftLabel(String time);

  /// No description provided for @timeInChapterLabel.
  ///
  /// In en, this message translates to:
  /// **'{time} in ch'**
  String timeInChapterLabel(String time);

  /// No description provided for @bookmarksHeader.
  ///
  /// In en, this message translates to:
  /// **'BOOKMARKS'**
  String get bookmarksHeader;

  /// No description provided for @noBookmarksYet.
  ///
  /// In en, this message translates to:
  /// **'No bookmarks yet.\nLong-press a paragraph to keep your place.'**
  String get noBookmarksYet;

  /// No description provided for @bookmarkAdded.
  ///
  /// In en, this message translates to:
  /// **'Bookmarked'**
  String get bookmarkAdded;

  /// No description provided for @bookmarkRemoved.
  ///
  /// In en, this message translates to:
  /// **'Bookmark removed'**
  String get bookmarkRemoved;

  /// No description provided for @deleteBookmark.
  ///
  /// In en, this message translates to:
  /// **'Delete bookmark'**
  String get deleteBookmark;

  /// No description provided for @restYourEyes.
  ///
  /// In en, this message translates to:
  /// **'Rest your eyes'**
  String get restYourEyes;

  /// No description provided for @restYourEyesBody.
  ///
  /// In en, this message translates to:
  /// **'Look at something 20 feet away for 20 seconds.'**
  String get restYourEyesBody;

  /// No description provided for @takeABreak.
  ///
  /// In en, this message translates to:
  /// **'Take a break'**
  String get takeABreak;

  /// No description provided for @takeABreakBody.
  ///
  /// In en, this message translates to:
  /// **'You have read for {work} minutes. Rest for {rest}.'**
  String takeABreakBody(int work, int rest);

  /// No description provided for @colourOverlayDesc.
  ///
  /// In en, this message translates to:
  /// **'A tint over the whole app to ease visual stress.'**
  String get colourOverlayDesc;

  /// No description provided for @settingChanged.
  ///
  /// In en, this message translates to:
  /// **'Setting changed'**
  String get settingChanged;

  /// No description provided for @settingsChangedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} changes'**
  String settingsChangedCount(int count);

  /// No description provided for @libraryFailedToLoad.
  ///
  /// In en, this message translates to:
  /// **'Library failed to load: {error}'**
  String libraryFailedToLoad(String error);

  /// No description provided for @deleteBookTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete book?'**
  String get deleteBookTitle;

  /// No description provided for @deleteBookMessage.
  ///
  /// In en, this message translates to:
  /// **'“{title}” and its reading progress will be removed. Your reading history and streaks stay.'**
  String deleteBookMessage(String title);

  /// No description provided for @addToCollection.
  ///
  /// In en, this message translates to:
  /// **'Add to collection'**
  String get addToCollection;

  /// No description provided for @rename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get rename;

  /// No description provided for @deleteFromLibrary.
  ///
  /// In en, this message translates to:
  /// **'Delete from library'**
  String get deleteFromLibrary;

  /// No description provided for @all.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get all;

  /// No description provided for @newLabel.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get newLabel;

  /// No description provided for @create.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get create;

  /// No description provided for @renameCollection.
  ///
  /// In en, this message translates to:
  /// **'Rename collection'**
  String get renameCollection;

  /// No description provided for @deleteCollectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete “{name}”?'**
  String deleteCollectionTitle(String name);

  /// No description provided for @deleteCollectionMessage.
  ///
  /// In en, this message translates to:
  /// **'The books stay in your library — only the collection goes.'**
  String get deleteCollectionMessage;

  /// No description provided for @noCollectionsYet.
  ///
  /// In en, this message translates to:
  /// **'No collections yet — create one below.'**
  String get noCollectionsYet;

  /// No description provided for @newCollectionEllipsis.
  ///
  /// In en, this message translates to:
  /// **'New collection…'**
  String get newCollectionEllipsis;

  /// No description provided for @continueReading.
  ///
  /// In en, this message translates to:
  /// **'Continue reading'**
  String get continueReading;

  /// No description provided for @startReading.
  ///
  /// In en, this message translates to:
  /// **'Start reading'**
  String get startReading;

  /// No description provided for @finishedNicelyDone.
  ///
  /// In en, this message translates to:
  /// **'Finished — nicely done'**
  String get finishedNicelyDone;

  /// No description provided for @percentAboutLeft.
  ///
  /// In en, this message translates to:
  /// **'{percent}% · about {time} left at your pace'**
  String percentAboutLeft(int percent, String time);

  /// No description provided for @notStartedAbout.
  ///
  /// In en, this message translates to:
  /// **'Not started · about {time} at your pace'**
  String notStartedAbout(String time);

  /// No description provided for @timeInBook.
  ///
  /// In en, this message translates to:
  /// **'TIME IN BOOK'**
  String get timeInBook;

  /// No description provided for @sessionsLabel.
  ///
  /// In en, this message translates to:
  /// **'SESSIONS'**
  String get sessionsLabel;

  /// No description provided for @edit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get edit;

  /// No description provided for @metaAdded.
  ///
  /// In en, this message translates to:
  /// **'Added'**
  String get metaAdded;

  /// No description provided for @metaNotYet.
  ///
  /// In en, this message translates to:
  /// **'Not yet'**
  String get metaNotYet;

  /// No description provided for @metaWords.
  ///
  /// In en, this message translates to:
  /// **'Words'**
  String get metaWords;

  /// No description provided for @metaSentences.
  ///
  /// In en, this message translates to:
  /// **'Sentences'**
  String get metaSentences;

  /// No description provided for @metaParagraphs.
  ///
  /// In en, this message translates to:
  /// **'Paragraphs'**
  String get metaParagraphs;

  /// No description provided for @metaPublisher.
  ///
  /// In en, this message translates to:
  /// **'Publisher'**
  String get metaPublisher;

  /// No description provided for @aboutHeader.
  ///
  /// In en, this message translates to:
  /// **'ABOUT'**
  String get aboutHeader;

  /// No description provided for @ok.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get ok;

  /// No description provided for @back.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get back;

  /// No description provided for @pagesEyebrow.
  ///
  /// In en, this message translates to:
  /// **'{pages} PAGES'**
  String pagesEyebrow(int pages);

  /// No description provided for @chaptersEyebrow.
  ///
  /// In en, this message translates to:
  /// **'{count} CHAPTERS'**
  String chaptersEyebrow(int count);

  /// No description provided for @narrationVoice.
  ///
  /// In en, this message translates to:
  /// **'Narration voice'**
  String get narrationVoice;

  /// No description provided for @voiceAuto.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get voiceAuto;

  /// No description provided for @voiceAutoDesc.
  ///
  /// In en, this message translates to:
  /// **'The best voice installed on this device'**
  String get voiceAutoDesc;

  /// No description provided for @neuralVoicesHeader.
  ///
  /// In en, this message translates to:
  /// **'NEURAL VOICES'**
  String get neuralVoicesHeader;

  /// No description provided for @deviceVoicesHeader.
  ///
  /// In en, this message translates to:
  /// **'DEVICE VOICES'**
  String get deviceVoicesHeader;

  /// No description provided for @voiceDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Download failed — tap to retry'**
  String get voiceDownloadFailed;

  /// No description provided for @deleteVoiceTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete voice?'**
  String get deleteVoiceTitle;

  /// No description provided for @deleteVoiceMessage.
  ///
  /// In en, this message translates to:
  /// **'The downloaded voice files will be removed. You can download it again anytime.'**
  String get deleteVoiceMessage;

  /// No description provided for @voicePreviewText.
  ///
  /// In en, this message translates to:
  /// **'This is how your book will sound.'**
  String get voicePreviewText;

  /// No description provided for @voicePlaySample.
  ///
  /// In en, this message translates to:
  /// **'Play sample'**
  String get voicePlaySample;

  /// No description provided for @moreVoicesHint.
  ///
  /// In en, this message translates to:
  /// **'Higher-quality device voices can be downloaded in iOS Settings → Accessibility → Spoken Content → Voices.'**
  String get moreVoicesHint;

  /// No description provided for @qualityPremium.
  ///
  /// In en, this message translates to:
  /// **'PREMIUM'**
  String get qualityPremium;

  /// No description provided for @qualityEnhanced.
  ///
  /// In en, this message translates to:
  /// **'ENHANCED'**
  String get qualityEnhanced;

  /// No description provided for @readerPageOfTotal.
  ///
  /// In en, this message translates to:
  /// **'{page} of {total}'**
  String readerPageOfTotal(int page, int total);

  /// No description provided for @readerPagesLeftInChapter.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 page left in chapter} other{{count} pages left in chapter}}'**
  String readerPagesLeftInChapter(int count);

  /// No description provided for @readerLastPageInChapter.
  ///
  /// In en, this message translates to:
  /// **'Last page in chapter'**
  String get readerLastPageInChapter;

  /// No description provided for @readerPageTurnHint.
  ///
  /// In en, this message translates to:
  /// **'Swipe, or tap the edges, to turn the page'**
  String get readerPageTurnHint;

  /// No description provided for @readerPageLabel.
  ///
  /// In en, this message translates to:
  /// **'Page {page}'**
  String readerPageLabel(int page);

  /// No description provided for @readerMenu.
  ///
  /// In en, this message translates to:
  /// **'Reader menu'**
  String get readerMenu;

  /// No description provided for @readerContents.
  ///
  /// In en, this message translates to:
  /// **'Contents'**
  String get readerContents;

  /// No description provided for @readerBookmarks.
  ///
  /// In en, this message translates to:
  /// **'Bookmarks'**
  String get readerBookmarks;

  /// No description provided for @readerSearch.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get readerSearch;

  /// No description provided for @readerSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search this book'**
  String get readerSearchHint;

  /// No description provided for @readerSearchNoResults.
  ///
  /// In en, this message translates to:
  /// **'No matches'**
  String get readerSearchNoResults;

  /// No description provided for @readerSearchResults.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 match} other{{count} matches}}'**
  String readerSearchResults(int count);

  /// No description provided for @readerSearchManyResults.
  ///
  /// In en, this message translates to:
  /// **'{count}+ matches'**
  String readerSearchManyResults(int count);

  /// No description provided for @readerSearchTooShort.
  ///
  /// In en, this message translates to:
  /// **'Type at least two letters'**
  String get readerSearchTooShort;

  /// No description provided for @readerAppearance.
  ///
  /// In en, this message translates to:
  /// **'Themes & Settings'**
  String get readerAppearance;

  /// No description provided for @readerTextSize.
  ///
  /// In en, this message translates to:
  /// **'Text size'**
  String get readerTextSize;

  /// No description provided for @readerLineSpacing.
  ///
  /// In en, this message translates to:
  /// **'Line spacing'**
  String get readerLineSpacing;

  /// No description provided for @readerMargins.
  ///
  /// In en, this message translates to:
  /// **'Margins'**
  String get readerMargins;

  /// No description provided for @readerJustify.
  ///
  /// In en, this message translates to:
  /// **'Justify text'**
  String get readerJustify;

  /// No description provided for @readerPageTurn.
  ///
  /// In en, this message translates to:
  /// **'Page turn'**
  String get readerPageTurn;

  /// No description provided for @readerPageTurnCurl.
  ///
  /// In en, this message translates to:
  /// **'Curl'**
  String get readerPageTurnCurl;

  /// No description provided for @readerPageTurnSlide.
  ///
  /// In en, this message translates to:
  /// **'Slide'**
  String get readerPageTurnSlide;

  /// No description provided for @readerPageTurnFade.
  ///
  /// In en, this message translates to:
  /// **'Fade'**
  String get readerPageTurnFade;

  /// No description provided for @readerPageTurnScroll.
  ///
  /// In en, this message translates to:
  /// **'Scroll'**
  String get readerPageTurnScroll;

  /// No description provided for @readerLineGuide.
  ///
  /// In en, this message translates to:
  /// **'Line Guide'**
  String get readerLineGuide;

  /// No description provided for @readerLineGuideDesc.
  ///
  /// In en, this message translates to:
  /// **'Dims the page around the lines you\'re reading. Tap above or below the band to move it, or hold it and drag.'**
  String get readerLineGuideDesc;

  /// No description provided for @readerLineGuideLines.
  ///
  /// In en, this message translates to:
  /// **'Lines in focus'**
  String get readerLineGuideLines;

  /// No description provided for @readerLineGuideDim.
  ///
  /// In en, this message translates to:
  /// **'Dimming'**
  String get readerLineGuideDim;

  /// No description provided for @readerLineGuideAutoPace.
  ///
  /// In en, this message translates to:
  /// **'Advance at my pace'**
  String get readerLineGuideAutoPace;

  /// No description provided for @readerLineGuideAutoPaceDesc.
  ///
  /// In en, this message translates to:
  /// **'Moves the guide on by itself at {wpm} wpm. Tap the band to start or pause.'**
  String readerLineGuideAutoPaceDesc(int wpm);

  /// No description provided for @readerAllSettings.
  ///
  /// In en, this message translates to:
  /// **'All settings'**
  String get readerAllSettings;

  /// No description provided for @readerBookmarkPage.
  ///
  /// In en, this message translates to:
  /// **'Bookmark this page'**
  String get readerBookmarkPage;

  /// No description provided for @readerRemoveBookmark.
  ///
  /// In en, this message translates to:
  /// **'Remove bookmark'**
  String get readerRemoveBookmark;

  /// No description provided for @readerBeginning.
  ///
  /// In en, this message translates to:
  /// **'Beginning'**
  String get readerBeginning;

  /// No description provided for @readerYouAreHere.
  ///
  /// In en, this message translates to:
  /// **'You\'re here'**
  String get readerYouAreHere;

  /// No description provided for @readerNoChapters.
  ///
  /// In en, this message translates to:
  /// **'This book has no chapter headings, so it reads as one long chapter.'**
  String get readerNoChapters;

  /// No description provided for @readerFocusLine.
  ///
  /// In en, this message translates to:
  /// **'Line Guide on'**
  String get readerFocusLine;

  /// No description provided for @readerFocusLineOff.
  ///
  /// In en, this message translates to:
  /// **'Line Guide off'**
  String get readerFocusLineOff;

  /// No description provided for @readerReadModeDesc.
  ///
  /// In en, this message translates to:
  /// **'Pages or scroll, at your own pace'**
  String get readerReadModeDesc;

  /// No description provided for @readerKaChaowModeDesc.
  ///
  /// In en, this message translates to:
  /// **'Paced: word, sentence, or guided page'**
  String get readerKaChaowModeDesc;

  /// No description provided for @readerListenModeDesc.
  ///
  /// In en, this message translates to:
  /// **'Narrated, with the text following along'**
  String get readerListenModeDesc;

  /// No description provided for @readerScrubToPage.
  ///
  /// In en, this message translates to:
  /// **'Drag to move through the book'**
  String get readerScrubToPage;

  /// No description provided for @readerUndoPageSkip.
  ///
  /// In en, this message translates to:
  /// **'Back to page {page}'**
  String readerUndoPageSkip(int page);

  /// No description provided for @uiNavLibrary.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get uiNavLibrary;

  /// No description provided for @uiNavStats.
  ///
  /// In en, this message translates to:
  /// **'Stats'**
  String get uiNavStats;

  /// No description provided for @uiNavSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get uiNavSettings;

  /// No description provided for @uiUnitSecondsShort.
  ///
  /// In en, this message translates to:
  /// **'s'**
  String get uiUnitSecondsShort;

  /// No description provided for @uiUnitPt.
  ///
  /// In en, this message translates to:
  /// **'pt'**
  String get uiUnitPt;

  /// No description provided for @uiDemoWords.
  ///
  /// In en, this message translates to:
  /// **'reading,faster,flows,kachaow'**
  String get uiDemoWords;

  /// No description provided for @uiContinueReadingEyebrow.
  ///
  /// In en, this message translates to:
  /// **'CONTINUE READING'**
  String get uiContinueReadingEyebrow;

  /// No description provided for @uiPercentRead.
  ///
  /// In en, this message translates to:
  /// **'{percent}% read'**
  String uiPercentRead(int percent);

  /// No description provided for @uiContinueReadingSemantics.
  ///
  /// In en, this message translates to:
  /// **'Continue reading {title}, {percent}% read'**
  String uiContinueReadingSemantics(String title, int percent);

  /// No description provided for @uiManageCollection.
  ///
  /// In en, this message translates to:
  /// **'Manage {name}'**
  String uiManageCollection(String name);

  /// No description provided for @uiStatsEditGoal.
  ///
  /// In en, this message translates to:
  /// **'Edit goal'**
  String get uiStatsEditGoal;

  /// No description provided for @uiStatsLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading your reading…'**
  String get uiStatsLoading;

  /// No description provided for @uiStatsBarChartSemantics.
  ///
  /// In en, this message translates to:
  /// **'Bar chart of reading time over the last 14 days. {daysRead} days with reading, {daysMet} met the {goal}-minute goal. Today: {today} minutes.'**
  String uiStatsBarChartSemantics(
    int daysRead,
    int daysMet,
    int goal,
    int today,
  );

  /// No description provided for @uiStatsHeatmapSemantics.
  ///
  /// In en, this message translates to:
  /// **'Reading calendar for the last {weeks} weeks. {daysRead} days with reading, {daysMet} met the daily goal.'**
  String uiStatsHeatmapSemantics(int weeks, int daysRead, int daysMet);

  /// No description provided for @uiStatsRingSemantics.
  ///
  /// In en, this message translates to:
  /// **'{minutes} of {goal} minutes read today'**
  String uiStatsRingSemantics(int minutes, int goal);

  /// No description provided for @uiVoiceStopSample.
  ///
  /// In en, this message translates to:
  /// **'Stop sample'**
  String get uiVoiceStopSample;

  /// No description provided for @uiVoiceDownload.
  ///
  /// In en, this message translates to:
  /// **'Download voice'**
  String get uiVoiceDownload;

  /// No description provided for @uiVoiceRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry download'**
  String get uiVoiceRetry;

  /// No description provided for @uiVoiceDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete voice'**
  String get uiVoiceDelete;

  /// No description provided for @uiAbout.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get uiAbout;

  /// No description provided for @uiAboutBlurb.
  ///
  /// In en, this message translates to:
  /// **'Version, licenses and contact'**
  String get uiAboutBlurb;

  /// No description provided for @uiVersion.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get uiVersion;

  /// No description provided for @uiLicenses.
  ///
  /// In en, this message translates to:
  /// **'Licenses'**
  String get uiLicenses;

  /// No description provided for @uiLicensesDesc.
  ///
  /// In en, this message translates to:
  /// **'Open-source software and fonts, including OpenDyslexic (OFL).'**
  String get uiLicensesDesc;

  /// No description provided for @contactUs.
  ///
  /// In en, this message translates to:
  /// **'Contact us'**
  String get contactUs;

  /// No description provided for @contactUsDesc.
  ///
  /// In en, this message translates to:
  /// **'Questions, ideas or a bug? We read every message.'**
  String get contactUsDesc;

  /// No description provided for @contactUsKeywords.
  ///
  /// In en, this message translates to:
  /// **'contact support help feedback email mail bug'**
  String get contactUsKeywords;

  /// No description provided for @contactUsCopied.
  ///
  /// In en, this message translates to:
  /// **'No mail app here, so we copied {email} for you.'**
  String contactUsCopied(String email);

  /// No description provided for @proBadgeLocked.
  ///
  /// In en, this message translates to:
  /// **'Pro feature'**
  String get proBadgeLocked;

  /// No description provided for @proBadgeUnlocked.
  ///
  /// In en, this message translates to:
  /// **'Pro feature, unlocked'**
  String get proBadgeUnlocked;

  /// No description provided for @appLanguage.
  ///
  /// In en, this message translates to:
  /// **'App language'**
  String get appLanguage;

  /// No description provided for @appLanguageSystem.
  ///
  /// In en, this message translates to:
  /// **'System default'**
  String get appLanguageSystem;

  /// No description provided for @setSecReading.
  ///
  /// In en, this message translates to:
  /// **'Reading'**
  String get setSecReading;

  /// No description provided for @setSecListening.
  ///
  /// In en, this message translates to:
  /// **'Listening'**
  String get setSecListening;

  /// No description provided for @setSecGoals.
  ///
  /// In en, this message translates to:
  /// **'Goals & reminders'**
  String get setSecGoals;

  /// No description provided for @setSecApp.
  ///
  /// In en, this message translates to:
  /// **'App'**
  String get setSecApp;

  /// No description provided for @setSecGettingStarted.
  ///
  /// In en, this message translates to:
  /// **'Getting started'**
  String get setSecGettingStarted;

  /// No description provided for @setSecSupport.
  ///
  /// In en, this message translates to:
  /// **'Support'**
  String get setSecSupport;

  /// No description provided for @setSecAbout.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get setSecAbout;

  /// No description provided for @uiAboutTagline.
  ///
  /// In en, this message translates to:
  /// **'An offline reader that paces words to your eye.'**
  String get uiAboutTagline;

  /// No description provided for @uiCatReading.
  ///
  /// In en, this message translates to:
  /// **'Reading'**
  String get uiCatReading;

  /// No description provided for @uiCatReadingBlurb.
  ///
  /// In en, this message translates to:
  /// **'Reading mode, speed and focus point'**
  String get uiCatReadingBlurb;

  /// No description provided for @uiCatPages.
  ///
  /// In en, this message translates to:
  /// **'Pages'**
  String get uiCatPages;

  /// No description provided for @uiCatPagesBlurb.
  ///
  /// In en, this message translates to:
  /// **'Page turns, text size, margins, Line Guide'**
  String get uiCatPagesBlurb;

  /// No description provided for @uiCatPacing.
  ///
  /// In en, this message translates to:
  /// **'Pacing'**
  String get uiCatPacing;

  /// No description provided for @uiCatPacingBlurb.
  ///
  /// In en, this message translates to:
  /// **'Where words linger: pauses, long words, names'**
  String get uiCatPacingBlurb;

  /// No description provided for @uiCatDisplay.
  ///
  /// In en, this message translates to:
  /// **'Display'**
  String get uiCatDisplay;

  /// No description provided for @uiCatDisplayBlurb.
  ///
  /// In en, this message translates to:
  /// **'Theme, overlay, fonts, language'**
  String get uiCatDisplayBlurb;

  /// No description provided for @uiCatAudio.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get uiCatAudio;

  /// No description provided for @uiCatAudioBlurb.
  ///
  /// In en, this message translates to:
  /// **'Narration voice, clicks, background noise'**
  String get uiCatAudioBlurb;

  /// No description provided for @uiCatGoals.
  ///
  /// In en, this message translates to:
  /// **'Goals & wellbeing'**
  String get uiCatGoals;

  /// No description provided for @uiGroupModeDefaults.
  ///
  /// In en, this message translates to:
  /// **'Mode defaults'**
  String get uiGroupModeDefaults;

  /// No description provided for @uiGroupSpeedResume.
  ///
  /// In en, this message translates to:
  /// **'Speed & resume'**
  String get uiGroupSpeedResume;

  /// No description provided for @uiGroupText.
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get uiGroupText;

  /// No description provided for @uiGroupFlashWord.
  ///
  /// In en, this message translates to:
  /// **'Flash word'**
  String get uiGroupFlashWord;

  /// No description provided for @uiGroupAdvancedPacing.
  ///
  /// In en, this message translates to:
  /// **'Advanced multipliers'**
  String get uiGroupAdvancedPacing;

  /// No description provided for @uiPacingIntro.
  ///
  /// In en, this message translates to:
  /// **'In Ka-Chaow and Guided, some words get a little more time. Watch the bars change as you adjust.'**
  String get uiPacingIntro;

  /// No description provided for @uiPageTurn.
  ///
  /// In en, this message translates to:
  /// **'Page turn'**
  String get uiPageTurn;

  /// No description provided for @uiPageTurnDesc.
  ///
  /// In en, this message translates to:
  /// **'How Read mode moves through the book.'**
  String get uiPageTurnDesc;

  /// No description provided for @uiPageTurnCurl.
  ///
  /// In en, this message translates to:
  /// **'Curl'**
  String get uiPageTurnCurl;

  /// No description provided for @uiPageTurnSlide.
  ///
  /// In en, this message translates to:
  /// **'Slide'**
  String get uiPageTurnSlide;

  /// No description provided for @uiPageTurnFade.
  ///
  /// In en, this message translates to:
  /// **'Fade'**
  String get uiPageTurnFade;

  /// No description provided for @uiPageTurnScroll.
  ///
  /// In en, this message translates to:
  /// **'Scroll'**
  String get uiPageTurnScroll;

  /// No description provided for @uiBookTextSize.
  ///
  /// In en, this message translates to:
  /// **'Text size'**
  String get uiBookTextSize;

  /// No description provided for @uiBookTextSizeDesc.
  ///
  /// In en, this message translates to:
  /// **'Body text on book pages.'**
  String get uiBookTextSizeDesc;

  /// No description provided for @uiBookLineSpacing.
  ///
  /// In en, this message translates to:
  /// **'Line spacing'**
  String get uiBookLineSpacing;

  /// No description provided for @uiBookMargins.
  ///
  /// In en, this message translates to:
  /// **'Margins'**
  String get uiBookMargins;

  /// No description provided for @uiBookJustify.
  ///
  /// In en, this message translates to:
  /// **'Justify text'**
  String get uiBookJustify;

  /// No description provided for @uiBookJustifyDesc.
  ///
  /// In en, this message translates to:
  /// **'Even edges on both sides of the page.'**
  String get uiBookJustifyDesc;

  /// No description provided for @uiLineGuide.
  ///
  /// In en, this message translates to:
  /// **'Line Guide'**
  String get uiLineGuide;

  /// No description provided for @uiLineGuideDesc.
  ///
  /// In en, this message translates to:
  /// **'A reading ruler: keeps a band of lines lit and dims the rest.'**
  String get uiLineGuideDesc;

  /// No description provided for @uiLineGuideLines.
  ///
  /// In en, this message translates to:
  /// **'Lines in the band'**
  String get uiLineGuideLines;

  /// No description provided for @uiLineGuideDim.
  ///
  /// In en, this message translates to:
  /// **'Dimming'**
  String get uiLineGuideDim;

  /// No description provided for @uiLineGuideAutoPace.
  ///
  /// In en, this message translates to:
  /// **'Auto-pace'**
  String get uiLineGuideAutoPace;

  /// No description provided for @uiLineGuideAutoPaceDesc.
  ///
  /// In en, this message translates to:
  /// **'Moves the band on its own at your target speed.'**
  String get uiLineGuideAutoPaceDesc;

  /// No description provided for @uiThemeHint.
  ///
  /// In en, this message translates to:
  /// **'Obsidian and Velocity are dark; Atelier is light.'**
  String get uiThemeHint;

  /// No description provided for @uiReadingFontDesc.
  ///
  /// In en, this message translates to:
  /// **'The typeface of the flashed words.'**
  String get uiReadingFontDesc;

  /// No description provided for @uiWordSizeDesc.
  ///
  /// In en, this message translates to:
  /// **'How big the flashed word is.'**
  String get uiWordSizeDesc;

  /// No description provided for @uiBionicStrengthDesc.
  ///
  /// In en, this message translates to:
  /// **'How much of each word is bolded.'**
  String get uiBionicStrengthDesc;

  /// No description provided for @uiPagePreviewText.
  ///
  /// In en, this message translates to:
  /// **'The lamp on the desk had burned low, but she kept reading. Each line pulled her a little further from the quiet room, until the city outside, the rain and the late hour had all fallen away and only the story remained.'**
  String get uiPagePreviewText;

  /// No description provided for @hlHighlight.
  ///
  /// In en, this message translates to:
  /// **'Highlight'**
  String get hlHighlight;

  /// No description provided for @hlUnderline.
  ///
  /// In en, this message translates to:
  /// **'Underline'**
  String get hlUnderline;

  /// No description provided for @hlNote.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get hlNote;

  /// No description provided for @hlAddNote.
  ///
  /// In en, this message translates to:
  /// **'Add note'**
  String get hlAddNote;

  /// No description provided for @hlEditNote.
  ///
  /// In en, this message translates to:
  /// **'Edit note'**
  String get hlEditNote;

  /// No description provided for @hlCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get hlCopy;

  /// No description provided for @hlLookUp.
  ///
  /// In en, this message translates to:
  /// **'Look Up'**
  String get hlLookUp;

  /// No description provided for @hlTranslate.
  ///
  /// In en, this message translates to:
  /// **'Translate'**
  String get hlTranslate;

  /// No description provided for @hlShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get hlShare;

  /// No description provided for @hlSearch.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get hlSearch;

  /// No description provided for @hlBookmark.
  ///
  /// In en, this message translates to:
  /// **'Bookmark'**
  String get hlBookmark;

  /// No description provided for @hlDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get hlDelete;

  /// No description provided for @hlColorYellow.
  ///
  /// In en, this message translates to:
  /// **'Yellow'**
  String get hlColorYellow;

  /// No description provided for @hlColorGreen.
  ///
  /// In en, this message translates to:
  /// **'Green'**
  String get hlColorGreen;

  /// No description provided for @hlColorBlue.
  ///
  /// In en, this message translates to:
  /// **'Blue'**
  String get hlColorBlue;

  /// No description provided for @hlColorPink.
  ///
  /// In en, this message translates to:
  /// **'Pink'**
  String get hlColorPink;

  /// No description provided for @hlColorPurple.
  ///
  /// In en, this message translates to:
  /// **'Purple'**
  String get hlColorPurple;

  /// No description provided for @hlColorSemantics.
  ///
  /// In en, this message translates to:
  /// **'{color} highlight'**
  String hlColorSemantics(String color);

  /// No description provided for @hlCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get hlCopied;

  /// No description provided for @hlHighlightRemoved.
  ///
  /// In en, this message translates to:
  /// **'Highlight removed'**
  String get hlHighlightRemoved;

  /// No description provided for @hlNoteHint.
  ///
  /// In en, this message translates to:
  /// **'Write a note…'**
  String get hlNoteHint;

  /// No description provided for @hlDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get hlDone;

  /// No description provided for @hlNotesTab.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get hlNotesTab;

  /// No description provided for @hlNotesEmpty.
  ///
  /// In en, this message translates to:
  /// **'Highlights and notes you make while reading gather here. Long-press a word to begin.'**
  String get hlNotesEmpty;

  /// No description provided for @hlNotesFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get hlNotesFilterAll;

  /// No description provided for @hlNotesFilteredEmpty.
  ///
  /// In en, this message translates to:
  /// **'No highlights in this colour.'**
  String get hlNotesFilteredEmpty;

  /// No description provided for @hlExport.
  ///
  /// In en, this message translates to:
  /// **'Export notes'**
  String get hlExport;

  /// No description provided for @hlExportShare.
  ///
  /// In en, this message translates to:
  /// **'Share as Markdown'**
  String get hlExportShare;

  /// No description provided for @hlExportCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy as Markdown'**
  String get hlExportCopy;

  /// No description provided for @hlExportCopied.
  ///
  /// In en, this message translates to:
  /// **'Notes copied as Markdown'**
  String get hlExportCopied;

  /// No description provided for @hlCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 highlight} other{{count} highlights}}'**
  String hlCount(int count);

  /// No description provided for @hlLookupUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Look Up isn\'t available on this device'**
  String get hlLookupUnavailable;

  /// No description provided for @hlTranslateUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Translate isn\'t available on this device'**
  String get hlTranslateUnavailable;

  /// No description provided for @hlSelectionMenu.
  ///
  /// In en, this message translates to:
  /// **'Selection actions'**
  String get hlSelectionMenu;

  /// No description provided for @hlDeleteNote.
  ///
  /// In en, this message translates to:
  /// **'Delete note'**
  String get hlDeleteNote;

  /// No description provided for @rdPagesOfTotal.
  ///
  /// In en, this message translates to:
  /// **'{first}–{last} of {total}'**
  String rdPagesOfTotal(int first, int last, int total);

  /// No description provided for @rdLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get rdLight;

  /// No description provided for @rdBrightness.
  ///
  /// In en, this message translates to:
  /// **'Brightness'**
  String get rdBrightness;

  /// No description provided for @rdBrightnessDesc.
  ///
  /// In en, this message translates to:
  /// **'Dims the page inside the app only.'**
  String get rdBrightnessDesc;

  /// No description provided for @rdWarmLight.
  ///
  /// In en, this message translates to:
  /// **'Warm light'**
  String get rdWarmLight;

  /// No description provided for @rdWarmLightDesc.
  ///
  /// In en, this message translates to:
  /// **'An amber wash that is gentler on the eyes at night. Text stays crisp.'**
  String get rdWarmLightDesc;

  /// No description provided for @rdAutoWarm.
  ///
  /// In en, this message translates to:
  /// **'Switch to warm colors after sunset'**
  String get rdAutoWarm;

  /// No description provided for @rdAutoWarmDesc.
  ///
  /// In en, this message translates to:
  /// **'Warm light turns on by itself at 19:00 and off at 07:00, easing in and out over ten minutes.'**
  String get rdAutoWarmDesc;

  /// No description provided for @rdSpacing.
  ///
  /// In en, this message translates to:
  /// **'Spacing'**
  String get rdSpacing;

  /// No description provided for @rdPageLayout.
  ///
  /// In en, this message translates to:
  /// **'Page layout'**
  String get rdPageLayout;

  /// No description provided for @rdSpread.
  ///
  /// In en, this message translates to:
  /// **'Pages on screen'**
  String get rdSpread;

  /// No description provided for @rdSpreadDesc.
  ///
  /// In en, this message translates to:
  /// **'Auto shows two facing pages, like an open book, on a wide landscape screen.'**
  String get rdSpreadDesc;

  /// No description provided for @rdSpreadAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get rdSpreadAuto;

  /// No description provided for @rdSpreadSingle.
  ///
  /// In en, this message translates to:
  /// **'One'**
  String get rdSpreadSingle;

  /// No description provided for @rdSpreadDouble.
  ///
  /// In en, this message translates to:
  /// **'Two'**
  String get rdSpreadDouble;

  /// No description provided for @rdDimmer.
  ///
  /// In en, this message translates to:
  /// **'Dimmer'**
  String get rdDimmer;

  /// No description provided for @rdBrighter.
  ///
  /// In en, this message translates to:
  /// **'Brighter'**
  String get rdBrighter;

  /// No description provided for @impUnsupportedFormat.
  ///
  /// In en, this message translates to:
  /// **'Files of type “.{ext}” can’t be imported.'**
  String impUnsupportedFormat(String ext);

  /// No description provided for @impFileUnreadable.
  ///
  /// In en, this message translates to:
  /// **'Could not read the selected file.'**
  String get impFileUnreadable;

  /// No description provided for @impNoReadableText.
  ///
  /// In en, this message translates to:
  /// **'No readable text could be recovered from this file. If it is a scanned PDF, it contains images rather than text.'**
  String get impNoReadableText;

  /// No description provided for @impLittleText.
  ///
  /// In en, this message translates to:
  /// **'Very little text was recovered — the file may be mostly images or unsupported layout.'**
  String get impLittleText;

  /// No description provided for @impCancelled.
  ///
  /// In en, this message translates to:
  /// **'Import cancelled.'**
  String get impCancelled;

  /// No description provided for @impPdfScannedNoOcr.
  ///
  /// In en, this message translates to:
  /// **'This PDF is scanned images (no selectable text), and text recognition isn’t available on this device.'**
  String get impPdfScannedNoOcr;

  /// No description provided for @impPdfPassword.
  ///
  /// In en, this message translates to:
  /// **'This PDF is password-protected. Remove the password (for example by printing it to a new PDF) and import it again.'**
  String get impPdfPassword;

  /// No description provided for @impPdfDamaged.
  ///
  /// In en, this message translates to:
  /// **'This PDF could not be opened — the file looks damaged.'**
  String get impPdfDamaged;

  /// No description provided for @impPdfUnreadable.
  ///
  /// In en, this message translates to:
  /// **'This PDF couldn’t be read.'**
  String get impPdfUnreadable;

  /// No description provided for @impPdfNoPages.
  ///
  /// In en, this message translates to:
  /// **'This PDF has no pages.'**
  String get impPdfNoPages;

  /// No description provided for @impPdfRecovered.
  ///
  /// In en, this message translates to:
  /// **'The file is damaged; it was read in recovery mode.'**
  String get impPdfRecovered;

  /// No description provided for @impPdfOcrPages.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 page was read with text recognition; expect occasional misread words.} other{{count} pages were read with text recognition; expect occasional misread words.}}'**
  String impPdfOcrPages(int count);

  /// No description provided for @impPdfOcrCapped.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Only the first scanned page was recognized.} other{Only the first {count} scanned pages were recognized.}}'**
  String impPdfOcrCapped(int count);

  /// No description provided for @impPdfImagePagesSkipped.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 page is an image; text recognition isn’t available on this device, so it was skipped.} other{{count} pages are images; text recognition isn’t available on this device, so they were skipped.}}'**
  String impPdfImagePagesSkipped(int count);

  /// No description provided for @impPdfScannedNothingRecognized.
  ///
  /// In en, this message translates to:
  /// **'This PDF is scanned images, and no text could be recognized in them.'**
  String get impPdfScannedNothingRecognized;

  /// No description provided for @impPdfGarbledPages.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 page uses a font without a text map; its text may be garbled or missing.} other{{count} pages use fonts without a text map; their text may be garbled or missing.}}'**
  String impPdfGarbledPages(int count);

  /// No description provided for @impPdfUnreadablePages.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 damaged page could not be read.} other{{count} damaged pages could not be read.}}'**
  String impPdfUnreadablePages(int count);

  /// No description provided for @impNotesMoved.
  ///
  /// In en, this message translates to:
  /// **'Footnotes, margin notes and captions were moved to the end of their section.'**
  String get impNotesMoved;

  /// No description provided for @impHtmlNoText.
  ///
  /// In en, this message translates to:
  /// **'This page has no readable text.'**
  String get impHtmlNoText;

  /// No description provided for @impEpubOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'This EPUB could not be opened. The file may be damaged or not actually an EPUB.'**
  String get impEpubOpenFailed;

  /// No description provided for @impEpubUnreadable.
  ///
  /// In en, this message translates to:
  /// **'This EPUB could not be read. It may be corrupt, empty, or use an unsupported structure.'**
  String get impEpubUnreadable;

  /// No description provided for @impEpubNoText.
  ///
  /// In en, this message translates to:
  /// **'This EPUB has no readable text. It may contain only images.'**
  String get impEpubNoText;

  /// No description provided for @impEpubDrm.
  ///
  /// In en, this message translates to:
  /// **'This EPUB is DRM-protected and cannot be imported.'**
  String get impEpubDrm;

  /// No description provided for @impEpubFixedLayout.
  ///
  /// In en, this message translates to:
  /// **'This is a fixed-layout book whose text is stored in scattered pieces; some words or line breaks may be out of place.'**
  String get impEpubFixedLayout;

  /// No description provided for @impDocxOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'This DOCX could not be opened.'**
  String get impDocxOpenFailed;

  /// No description provided for @impNotDocx.
  ///
  /// In en, this message translates to:
  /// **'This file is not a valid Word document (no document.xml).'**
  String get impNotDocx;

  /// No description provided for @impDocxDamaged.
  ///
  /// In en, this message translates to:
  /// **'This Word document is damaged and could not be read.'**
  String get impDocxDamaged;

  /// No description provided for @impOdtOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'This document could not be opened.'**
  String get impOdtOpenFailed;

  /// No description provided for @impOdtDamaged.
  ///
  /// In en, this message translates to:
  /// **'This document is damaged and could not be read.'**
  String get impOdtDamaged;

  /// No description provided for @impNotOdt.
  ///
  /// In en, this message translates to:
  /// **'This file is not a valid OpenDocument text (no content.xml).'**
  String get impNotOdt;

  /// No description provided for @impNotRtf.
  ///
  /// In en, this message translates to:
  /// **'This file is not a valid RTF document.'**
  String get impNotRtf;

  /// No description provided for @impNoTextInDocument.
  ///
  /// In en, this message translates to:
  /// **'No readable text was found in this document.'**
  String get impNoTextInDocument;

  /// No description provided for @impNotFb2.
  ///
  /// In en, this message translates to:
  /// **'This file is not a FictionBook (FB2) document.'**
  String get impNotFb2;

  /// No description provided for @impFb2NoText.
  ///
  /// In en, this message translates to:
  /// **'No readable text was found in this FB2 book.'**
  String get impFb2NoText;

  /// No description provided for @impFb2ArchiveOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'This archive could not be opened.'**
  String get impFb2ArchiveOpenFailed;

  /// No description provided for @impNoFb2InArchive.
  ///
  /// In en, this message translates to:
  /// **'This archive does not contain a FictionBook (FB2) book.'**
  String get impNoFb2InArchive;

  /// No description provided for @impFb2Damaged.
  ///
  /// In en, this message translates to:
  /// **'This FB2 book is damaged and could not be read.'**
  String get impFb2Damaged;

  /// No description provided for @impPalmUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This Palm e-book format ({type}) is not supported.'**
  String impPalmUnsupported(String type);

  /// No description provided for @impKindleDrm.
  ///
  /// In en, this message translates to:
  /// **'This Kindle book is DRM-protected and cannot be imported.'**
  String get impKindleDrm;

  /// No description provided for @impEbookDrm.
  ///
  /// In en, this message translates to:
  /// **'This e-book is DRM-protected and cannot be imported.'**
  String get impEbookDrm;

  /// No description provided for @impKindleDamaged.
  ///
  /// In en, this message translates to:
  /// **'This Kindle book is damaged and could not be read.'**
  String get impKindleDamaged;

  /// No description provided for @impNoTextInBook.
  ///
  /// In en, this message translates to:
  /// **'No readable text was found in this book.'**
  String get impNoTextInBook;

  /// No description provided for @impEbookTooShort.
  ///
  /// In en, this message translates to:
  /// **'This file is too short to be an e-book.'**
  String get impEbookTooShort;

  /// No description provided for @impNotKindle.
  ///
  /// In en, this message translates to:
  /// **'This file is not a valid Kindle/Palm e-book.'**
  String get impNotKindle;

  /// No description provided for @impMobiUnsupportedCompression.
  ///
  /// In en, this message translates to:
  /// **'This MOBI uses an unsupported compression.'**
  String get impMobiUnsupportedCompression;

  /// No description provided for @impReadingPages.
  ///
  /// In en, this message translates to:
  /// **'Reading pages…'**
  String get impReadingPages;

  /// No description provided for @impRecognizing.
  ///
  /// In en, this message translates to:
  /// **'Recognizing text (page {done} of {total})…'**
  String impRecognizing(int done, int total);

  /// No description provided for @impRepairing.
  ///
  /// In en, this message translates to:
  /// **'Repairing…'**
  String get impRepairing;

  /// No description provided for @impChapters.
  ///
  /// In en, this message translates to:
  /// **'chapters'**
  String get impChapters;

  /// No description provided for @impPagesRecognized.
  ///
  /// In en, this message translates to:
  /// **'Pages read with text recognition'**
  String get impPagesRecognized;

  /// No description provided for @impDropCapsRepaired.
  ///
  /// In en, this message translates to:
  /// **'Drop caps repaired'**
  String get impDropCapsRepaired;

  /// No description provided for @impHeadingsFound.
  ///
  /// In en, this message translates to:
  /// **'Headings found'**
  String get impHeadingsFound;

  /// No description provided for @impGarbledRemoved.
  ///
  /// In en, this message translates to:
  /// **'Garbled characters removed'**
  String get impGarbledRemoved;

  /// No description provided for @impUnreadablePagesRow.
  ///
  /// In en, this message translates to:
  /// **'Unreadable pages'**
  String get impUnreadablePagesRow;

  /// No description provided for @impRepHeaders.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 running header/footer removed} other{{count} running headers/footers removed}}'**
  String impRepHeaders(int count);

  /// No description provided for @impRepPageNumbers.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 page number removed} other{{count} page numbers removed}}'**
  String impRepPageNumbers(int count);

  /// No description provided for @impRepTocLines.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 TOC line removed} other{{count} TOC lines removed}}'**
  String impRepTocLines(int count);

  /// No description provided for @impRepFootnotes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 footnote marker stripped} other{{count} footnote markers stripped}}'**
  String impRepFootnotes(int count);

  /// No description provided for @impRepHyphens.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 broken word rejoined} other{{count} broken words rejoined}}'**
  String impRepHyphens(int count);

  /// No description provided for @impRepLines.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 wrapped line merged into its paragraph} other{{count} wrapped lines merged into paragraphs}}'**
  String impRepLines(int count);

  /// No description provided for @impDegradedTitle.
  ///
  /// In en, this message translates to:
  /// **'Some pages didn’t come through cleanly'**
  String get impDegradedTitle;

  /// No description provided for @impDegradedBody.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 page may be garbled or missing. The rest of the book reads normally — you can still add it.} other{{count} pages may be garbled or missing. The rest of the book reads normally — you can still add it.}}'**
  String impDegradedBody(int count);

  /// No description provided for @impWorthKnowing.
  ///
  /// In en, this message translates to:
  /// **'Worth knowing'**
  String get impWorthKnowing;

  /// No description provided for @lib2LibraryTitle.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get lib2LibraryTitle;

  /// No description provided for @lib2AddBook.
  ///
  /// In en, this message translates to:
  /// **'Add a book'**
  String get lib2AddBook;

  /// No description provided for @lib2New.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get lib2New;

  /// No description provided for @lib2Finished.
  ///
  /// In en, this message translates to:
  /// **'Finished'**
  String get lib2Finished;

  /// No description provided for @lib2Percent.
  ///
  /// In en, this message translates to:
  /// **'{percent}%'**
  String lib2Percent(int percent);

  /// No description provided for @lib2Continue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get lib2Continue;

  /// No description provided for @lib2BookCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 book} other{{count} books}}'**
  String lib2BookCount(int count);

  /// No description provided for @lib2EmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Your shelf is waiting'**
  String get lib2EmptyTitle;

  /// No description provided for @lib2EmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Bring in a book you love, then flash through it word by word, turn its pages, or listen along.'**
  String get lib2EmptyBody;

  /// No description provided for @lib2AddFirstBook.
  ///
  /// In en, this message translates to:
  /// **'Add your first book'**
  String get lib2AddFirstBook;

  /// No description provided for @lib2WorksWith.
  ///
  /// In en, this message translates to:
  /// **'Works with'**
  String get lib2WorksWith;

  /// No description provided for @lib2EmptyCover1.
  ///
  /// In en, this message translates to:
  /// **'Chapter One'**
  String get lib2EmptyCover1;

  /// No description provided for @lib2EmptyCover2.
  ///
  /// In en, this message translates to:
  /// **'Once Upon a Time'**
  String get lib2EmptyCover2;

  /// No description provided for @lib2EmptyCover3.
  ///
  /// In en, this message translates to:
  /// **'The Long Afternoon'**
  String get lib2EmptyCover3;

  /// No description provided for @lib2EmptyCollectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing here yet'**
  String get lib2EmptyCollectionTitle;

  /// No description provided for @lib2Details.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get lib2Details;

  /// No description provided for @lib2About.
  ///
  /// In en, this message translates to:
  /// **'About this book'**
  String get lib2About;

  /// No description provided for @lib2YourReading.
  ///
  /// In en, this message translates to:
  /// **'Your reading'**
  String get lib2YourReading;

  /// No description provided for @lib2CardSemantics.
  ///
  /// In en, this message translates to:
  /// **'{title}, {status}'**
  String lib2CardSemantics(String title, String status);

  /// No description provided for @sh2SettingsVersion.
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String sh2SettingsVersion(String version);

  /// No description provided for @sh2FactPace.
  ///
  /// In en, this message translates to:
  /// **'{wpm} wpm'**
  String sh2FactPace(int wpm);

  /// No description provided for @sh2FactGoal.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min a day'**
  String sh2FactGoal(int minutes);

  /// No description provided for @sh2StatsToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get sh2StatsToday;

  /// No description provided for @sh2StatsMinUnit.
  ///
  /// In en, this message translates to:
  /// **'min'**
  String get sh2StatsMinUnit;

  /// No description provided for @sh2StatsToGo.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min to go'**
  String sh2StatsToGo(int minutes);

  /// No description provided for @sh2StatsOfGoal.
  ///
  /// In en, this message translates to:
  /// **'of your {minutes}-minute daily goal'**
  String sh2StatsOfGoal(int minutes);

  /// No description provided for @sh2StatsGoalMet.
  ///
  /// In en, this message translates to:
  /// **'Goal met'**
  String get sh2StatsGoalMet;

  /// No description provided for @sh2StatsGoalMetBody.
  ///
  /// In en, this message translates to:
  /// **'{minutes} of {goal} minutes. Anything more is a bonus.'**
  String sh2StatsGoalMetBody(int minutes, int goal);

  /// No description provided for @sh2StatsCurrentStreak.
  ///
  /// In en, this message translates to:
  /// **'Current streak'**
  String get sh2StatsCurrentStreak;

  /// No description provided for @sh2StatsBestStreak.
  ///
  /// In en, this message translates to:
  /// **'Best streak'**
  String get sh2StatsBestStreak;

  /// No description provided for @sh2StatsDaysUnit.
  ///
  /// In en, this message translates to:
  /// **'{days, plural, =1{day} other{days}}'**
  String sh2StatsDaysUnit(int days);

  /// No description provided for @sh2StatsStreakStart.
  ///
  /// In en, this message translates to:
  /// **'Read a minute today to start one'**
  String get sh2StatsStreakStart;

  /// No description provided for @sh2StatsLast14.
  ///
  /// In en, this message translates to:
  /// **'Last 14 days'**
  String get sh2StatsLast14;

  /// No description provided for @sh2StatsLast7.
  ///
  /// In en, this message translates to:
  /// **'Last 7 days'**
  String get sh2StatsLast7;

  /// No description provided for @stProTeaserBody.
  ///
  /// In en, this message translates to:
  /// **'See where your reading time goes, compare your weeks and watch yourself improve.'**
  String get stProTeaserBody;

  /// No description provided for @stProTeaserCta.
  ///
  /// In en, this message translates to:
  /// **'See with Pro'**
  String get stProTeaserCta;

  /// No description provided for @sh2StatsGoalLabel.
  ///
  /// In en, this message translates to:
  /// **'goal'**
  String get sh2StatsGoalLabel;

  /// No description provided for @sh2StatsAllTime.
  ///
  /// In en, this message translates to:
  /// **'All time'**
  String get sh2StatsAllTime;

  /// No description provided for @sh2StatsTotalTime.
  ///
  /// In en, this message translates to:
  /// **'Total time'**
  String get sh2StatsTotalTime;

  /// No description provided for @sh2StatsWords.
  ///
  /// In en, this message translates to:
  /// **'Words read'**
  String get sh2StatsWords;

  /// No description provided for @sh2StatsPace.
  ///
  /// In en, this message translates to:
  /// **'Average pace'**
  String get sh2StatsPace;

  /// No description provided for @sh2StatsWpmUnit.
  ///
  /// In en, this message translates to:
  /// **'wpm'**
  String get sh2StatsWpmUnit;

  /// No description provided for @sh2StatsFinished.
  ///
  /// In en, this message translates to:
  /// **'Books finished'**
  String get sh2StatsFinished;

  /// No description provided for @sh2StatsLastWeeks.
  ///
  /// In en, this message translates to:
  /// **'Last {weeks} weeks'**
  String sh2StatsLastWeeks(int weeks);

  /// No description provided for @sh2StatsLess.
  ///
  /// In en, this message translates to:
  /// **'Less'**
  String get sh2StatsLess;

  /// No description provided for @sh2StatsMore.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get sh2StatsMore;

  /// No description provided for @sh2StatsPerBook.
  ///
  /// In en, this message translates to:
  /// **'Time per book'**
  String get sh2StatsPerBook;

  /// No description provided for @sh2StatsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Your reading story starts here'**
  String get sh2StatsEmptyTitle;

  /// No description provided for @sh2StatsEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Open a book and read for a few minutes. Your ring, streak and pace fill in as you go.'**
  String get sh2StatsEmptyBody;

  /// No description provided for @sh2StatsEmptyChart.
  ///
  /// In en, this message translates to:
  /// **'Your last two weeks will take shape here'**
  String get sh2StatsEmptyChart;

  /// No description provided for @sh2StatsWhatYoullSee.
  ///
  /// In en, this message translates to:
  /// **'What you\'ll see'**
  String get sh2StatsWhatYoullSee;

  /// No description provided for @sh2StatsTrackTime.
  ///
  /// In en, this message translates to:
  /// **'Every minute you spend reading, across all your books'**
  String get sh2StatsTrackTime;

  /// No description provided for @sh2StatsTrackWords.
  ///
  /// In en, this message translates to:
  /// **'How many words have passed before your eyes'**
  String get sh2StatsTrackWords;

  /// No description provided for @sh2StatsTrackPace.
  ///
  /// In en, this message translates to:
  /// **'Your average speed in words per minute'**
  String get sh2StatsTrackPace;

  /// No description provided for @sh2StatsTrackFinished.
  ///
  /// In en, this message translates to:
  /// **'Books you have read to the very last page'**
  String get sh2StatsTrackFinished;

  /// No description provided for @sh2StatsDailyGoal.
  ///
  /// In en, this message translates to:
  /// **'Daily goal'**
  String get sh2StatsDailyGoal;

  /// No description provided for @rs2Layout.
  ///
  /// In en, this message translates to:
  /// **'Layout'**
  String get rs2Layout;

  /// No description provided for @rs2Pages.
  ///
  /// In en, this message translates to:
  /// **'Pages'**
  String get rs2Pages;

  /// No description provided for @rs2Scroll.
  ///
  /// In en, this message translates to:
  /// **'Scroll'**
  String get rs2Scroll;

  /// No description provided for @rs2PagesHint.
  ///
  /// In en, this message translates to:
  /// **'Turn pages, like a printed book.'**
  String get rs2PagesHint;

  /// No description provided for @rs2ScrollHint.
  ///
  /// In en, this message translates to:
  /// **'One continuous page. Scroll at your own pace.'**
  String get rs2ScrollHint;

  /// No description provided for @rs2TurnStyle.
  ///
  /// In en, this message translates to:
  /// **'Page turn'**
  String get rs2TurnStyle;

  /// No description provided for @rs2Theme.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get rs2Theme;

  /// No description provided for @rs2Text.
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get rs2Text;

  /// No description provided for @rs2Font.
  ///
  /// In en, this message translates to:
  /// **'Font'**
  String get rs2Font;

  /// No description provided for @rs2Smaller.
  ///
  /// In en, this message translates to:
  /// **'Smaller text'**
  String get rs2Smaller;

  /// No description provided for @rs2Larger.
  ///
  /// In en, this message translates to:
  /// **'Larger text'**
  String get rs2Larger;

  /// No description provided for @rs2TextSizeValue.
  ///
  /// In en, this message translates to:
  /// **'{size} pt'**
  String rs2TextSizeValue(int size);

  /// No description provided for @rs2Customize.
  ///
  /// In en, this message translates to:
  /// **'Customize'**
  String get rs2Customize;

  /// No description provided for @rs2CustomizeDesc.
  ///
  /// In en, this message translates to:
  /// **'Line spacing, margins, justification'**
  String get rs2CustomizeDesc;

  /// No description provided for @rs2Close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get rs2Close;

  /// No description provided for @rs2MenuContentsDesc.
  ///
  /// In en, this message translates to:
  /// **'Chapters, bookmarks and notes'**
  String get rs2MenuContentsDesc;

  /// No description provided for @rs2MenuSearchDesc.
  ///
  /// In en, this message translates to:
  /// **'Find any word in this book'**
  String get rs2MenuSearchDesc;

  /// No description provided for @rs2MenuAppearanceDesc.
  ///
  /// In en, this message translates to:
  /// **'Theme, text, light and layout'**
  String get rs2MenuAppearanceDesc;

  /// No description provided for @rs2MenuLineGuideDesc.
  ///
  /// In en, this message translates to:
  /// **'Dim all but the lines you’re reading'**
  String get rs2MenuLineGuideDesc;

  /// No description provided for @rs2MenuLayout.
  ///
  /// In en, this message translates to:
  /// **'Reading layout'**
  String get rs2MenuLayout;

  /// No description provided for @rs2EmptyBookmarksTitle.
  ///
  /// In en, this message translates to:
  /// **'No bookmarks yet'**
  String get rs2EmptyBookmarksTitle;

  /// No description provided for @rs2EmptyBookmarksBody.
  ///
  /// In en, this message translates to:
  /// **'Tap the ribbon at the top of a page, or choose Bookmark after selecting text, to keep your place.'**
  String get rs2EmptyBookmarksBody;

  /// No description provided for @rs2EmptyNotesTitle.
  ///
  /// In en, this message translates to:
  /// **'Your notebook is empty'**
  String get rs2EmptyNotesTitle;

  /// No description provided for @rs2EmptyChaptersTitle.
  ///
  /// In en, this message translates to:
  /// **'No chapters'**
  String get rs2EmptyChaptersTitle;

  /// No description provided for @rs2SearchEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Search the whole book'**
  String get rs2SearchEmptyTitle;

  /// No description provided for @rs2SearchEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Matches appear in reading order, each in its own sentence.'**
  String get rs2SearchEmptyBody;

  /// No description provided for @rs2SearchNoneBody.
  ///
  /// In en, this message translates to:
  /// **'Try a shorter word, or check the spelling.'**
  String get rs2SearchNoneBody;

  /// No description provided for @rs2ClearSearch.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get rs2ClearSearch;

  /// No description provided for @rs2PageShort.
  ///
  /// In en, this message translates to:
  /// **'p. {page}'**
  String rs2PageShort(int page);

  /// No description provided for @rs2Highlights.
  ///
  /// In en, this message translates to:
  /// **'Highlights'**
  String get rs2Highlights;

  /// No description provided for @rs2MoreActions.
  ///
  /// In en, this message translates to:
  /// **'More actions'**
  String get rs2MoreActions;

  /// No description provided for @rc2LayoutPages.
  ///
  /// In en, this message translates to:
  /// **'Pages'**
  String get rc2LayoutPages;

  /// No description provided for @rc2LayoutScroll.
  ///
  /// In en, this message translates to:
  /// **'Scroll'**
  String get rc2LayoutScroll;

  /// No description provided for @rc2LayoutLabel.
  ///
  /// In en, this message translates to:
  /// **'Page layout'**
  String get rc2LayoutLabel;

  /// No description provided for @rc2LayoutNowPages.
  ///
  /// In en, this message translates to:
  /// **'Pages — swipe or tap the edges to turn'**
  String get rc2LayoutNowPages;

  /// No description provided for @rc2LayoutNowScroll.
  ///
  /// In en, this message translates to:
  /// **'Scrolling — one continuous page'**
  String get rc2LayoutNowScroll;

  /// No description provided for @rc2EnterFullscreen.
  ///
  /// In en, this message translates to:
  /// **'Full screen'**
  String get rc2EnterFullscreen;

  /// No description provided for @rc2ExitFullscreen.
  ///
  /// In en, this message translates to:
  /// **'Exit full screen'**
  String get rc2ExitFullscreen;

  /// No description provided for @rc2FullscreenHintPage.
  ///
  /// In en, this message translates to:
  /// **'Tap the middle of the page to show controls'**
  String get rc2FullscreenHintPage;

  /// No description provided for @rc2FullscreenHintAny.
  ///
  /// In en, this message translates to:
  /// **'Tap the screen to show controls'**
  String get rc2FullscreenHintAny;

  /// No description provided for @rc2FullscreenHintGuide.
  ///
  /// In en, this message translates to:
  /// **'Tap the highlighted line to show controls'**
  String get rc2FullscreenHintGuide;

  /// No description provided for @rc2CloseBook.
  ///
  /// In en, this message translates to:
  /// **'Close book'**
  String get rc2CloseBook;

  /// No description provided for @rc2Speed.
  ///
  /// In en, this message translates to:
  /// **'Reading speed'**
  String get rc2Speed;

  /// No description provided for @rc2Slower.
  ///
  /// In en, this message translates to:
  /// **'Slower'**
  String get rc2Slower;

  /// No description provided for @rc2Faster.
  ///
  /// In en, this message translates to:
  /// **'Faster'**
  String get rc2Faster;

  /// Listen mode, under the speed readout when the chosen on-device voice is at its fastest clean pace.
  ///
  /// In en, this message translates to:
  /// **'This voice reads up to {wpm} words per minute'**
  String listenVoiceMaxWpm(int wpm);

  /// No description provided for @rc2Play.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get rc2Play;

  /// No description provided for @rc2Pause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get rc2Pause;

  /// No description provided for @rc2PrevSentence.
  ///
  /// In en, this message translates to:
  /// **'Previous sentence'**
  String get rc2PrevSentence;

  /// No description provided for @rc2NextSentence.
  ///
  /// In en, this message translates to:
  /// **'Next sentence'**
  String get rc2NextSentence;

  /// No description provided for @rc2FlashStyle.
  ///
  /// In en, this message translates to:
  /// **'Flash style'**
  String get rc2FlashStyle;

  /// No description provided for @rc2Dismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get rc2Dismiss;

  /// No description provided for @rc2NowListening.
  ///
  /// In en, this message translates to:
  /// **'Now listening'**
  String get rc2NowListening;

  /// No description provided for @ty3Page.
  ///
  /// In en, this message translates to:
  /// **'Page'**
  String get ty3Page;

  /// No description provided for @ty3ThemeAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get ty3ThemeAuto;

  /// No description provided for @ty3ThemePaper.
  ///
  /// In en, this message translates to:
  /// **'Paper'**
  String get ty3ThemePaper;

  /// No description provided for @ty3ThemeIvory.
  ///
  /// In en, this message translates to:
  /// **'Ivory'**
  String get ty3ThemeIvory;

  /// No description provided for @ty3ThemeSepia.
  ///
  /// In en, this message translates to:
  /// **'Sepia'**
  String get ty3ThemeSepia;

  /// No description provided for @ty3ThemeCalm.
  ///
  /// In en, this message translates to:
  /// **'Calm'**
  String get ty3ThemeCalm;

  /// No description provided for @ty3ThemeGray.
  ///
  /// In en, this message translates to:
  /// **'Gray'**
  String get ty3ThemeGray;

  /// No description provided for @ty3ThemeNight.
  ///
  /// In en, this message translates to:
  /// **'Night'**
  String get ty3ThemeNight;

  /// No description provided for @ty3ThemeBlack.
  ///
  /// In en, this message translates to:
  /// **'Black'**
  String get ty3ThemeBlack;

  /// No description provided for @ty3AutoDesc.
  ///
  /// In en, this message translates to:
  /// **'Auto uses your app theme\'s page.'**
  String get ty3AutoDesc;

  /// No description provided for @ty3Font.
  ///
  /// In en, this message translates to:
  /// **'Font'**
  String get ty3Font;

  /// No description provided for @ty3FontDyslexia.
  ///
  /// In en, this message translates to:
  /// **'Dyslexia'**
  String get ty3FontDyslexia;

  /// No description provided for @ty3FontLegible.
  ///
  /// In en, this message translates to:
  /// **'Legible'**
  String get ty3FontLegible;

  /// No description provided for @ty3Presets.
  ///
  /// In en, this message translates to:
  /// **'Quick styles'**
  String get ty3Presets;

  /// No description provided for @ty3PresetClassic.
  ///
  /// In en, this message translates to:
  /// **'Classic'**
  String get ty3PresetClassic;

  /// No description provided for @ty3PresetComfort.
  ///
  /// In en, this message translates to:
  /// **'Comfort'**
  String get ty3PresetComfort;

  /// No description provided for @ty3PresetCompact.
  ///
  /// In en, this message translates to:
  /// **'Compact'**
  String get ty3PresetCompact;

  /// No description provided for @ty3PresetLargePrint.
  ///
  /// In en, this message translates to:
  /// **'Large print'**
  String get ty3PresetLargePrint;

  /// No description provided for @ty3PresetDyslexia.
  ///
  /// In en, this message translates to:
  /// **'Dyslexia-friendly'**
  String get ty3PresetDyslexia;

  /// No description provided for @ty3ResetDefaults.
  ///
  /// In en, this message translates to:
  /// **'Reset to defaults'**
  String get ty3ResetDefaults;

  /// No description provided for @ty3CustomizeDesc.
  ///
  /// In en, this message translates to:
  /// **'Spacing, indent, weight, margins'**
  String get ty3CustomizeDesc;

  /// No description provided for @ty3LetterSpacing.
  ///
  /// In en, this message translates to:
  /// **'Letter spacing'**
  String get ty3LetterSpacing;

  /// No description provided for @ty3WordSpacing.
  ///
  /// In en, this message translates to:
  /// **'Word spacing'**
  String get ty3WordSpacing;

  /// No description provided for @ty3ParagraphSpacing.
  ///
  /// In en, this message translates to:
  /// **'Paragraph spacing'**
  String get ty3ParagraphSpacing;

  /// No description provided for @ty3Indent.
  ///
  /// In en, this message translates to:
  /// **'First-line indent'**
  String get ty3Indent;

  /// No description provided for @ty3IndentDesc.
  ///
  /// In en, this message translates to:
  /// **'Never after a heading or scene break, as in printed books.'**
  String get ty3IndentDesc;

  /// No description provided for @ty3IndentNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get ty3IndentNone;

  /// No description provided for @ty3IndentSmall.
  ///
  /// In en, this message translates to:
  /// **'Small'**
  String get ty3IndentSmall;

  /// No description provided for @ty3IndentBook.
  ///
  /// In en, this message translates to:
  /// **'Book'**
  String get ty3IndentBook;

  /// No description provided for @ty3Weight.
  ///
  /// In en, this message translates to:
  /// **'Text weight'**
  String get ty3Weight;

  /// No description provided for @ty3WeightLight.
  ///
  /// In en, this message translates to:
  /// **'Lighter'**
  String get ty3WeightLight;

  /// No description provided for @ty3WeightRegular.
  ///
  /// In en, this message translates to:
  /// **'Regular'**
  String get ty3WeightRegular;

  /// No description provided for @ty3WeightBold.
  ///
  /// In en, this message translates to:
  /// **'Bolder'**
  String get ty3WeightBold;

  /// No description provided for @ty3Normal.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get ty3Normal;

  /// No description provided for @ty3None.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get ty3None;

  /// No description provided for @ty3Preview.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get ty3Preview;

  /// No description provided for @ty3SampleTitle.
  ///
  /// In en, this message translates to:
  /// **'The Lighthouse'**
  String get ty3SampleTitle;

  /// No description provided for @ty3SampleText1.
  ///
  /// In en, this message translates to:
  /// **'The lamp on the desk had burned low, but she kept reading. Each line pulled her a little further from the quiet room.'**
  String get ty3SampleText1;

  /// No description provided for @ty3SampleText2.
  ///
  /// In en, this message translates to:
  /// **'Outside, the rain and the late hour had fallen away, and only the story remained, clear and close as a voice.'**
  String get ty3SampleText2;

  /// No description provided for @ty3TypeGroup.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get ty3TypeGroup;

  /// No description provided for @ty3PageThemeDesc.
  ///
  /// In en, this message translates to:
  /// **'The paper and ink of every reading mode.'**
  String get ty3PageThemeDesc;

  /// No description provided for @ty3PresetDefault.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get ty3PresetDefault;

  /// No description provided for @ty3FontDesc.
  ///
  /// In en, this message translates to:
  /// **'Used on every reading surface.'**
  String get ty3FontDesc;

  /// No description provided for @lg3PageOf.
  ///
  /// In en, this message translates to:
  /// **'Page {page} of {total}'**
  String lg3PageOf(String page, String total);

  /// No description provided for @lg3PagesOf.
  ///
  /// In en, this message translates to:
  /// **'Pages {first}–{last} of {total}'**
  String lg3PagesOf(String first, String last, String total);

  /// No description provided for @lg3PageOnly.
  ///
  /// In en, this message translates to:
  /// **'Page {page}'**
  String lg3PageOnly(String page);

  /// No description provided for @lg3AboutPage.
  ///
  /// In en, this message translates to:
  /// **'About p. {page} of {total}'**
  String lg3AboutPage(String page, String total);

  /// No description provided for @lg3Counting.
  ///
  /// In en, this message translates to:
  /// **'Counting pages…'**
  String get lg3Counting;

  /// No description provided for @lg3Joined.
  ///
  /// In en, this message translates to:
  /// **'{first} · {second}'**
  String lg3Joined(String first, String second);

  /// No description provided for @lg3LeftInChapter.
  ///
  /// In en, this message translates to:
  /// **'{time} left in chapter'**
  String lg3LeftInChapter(String time);

  /// No description provided for @lg3LeftInBook.
  ///
  /// In en, this message translates to:
  /// **'{time} left in book'**
  String lg3LeftInBook(String time);

  /// No description provided for @lg3LessThanMinute.
  ///
  /// In en, this message translates to:
  /// **'<1 min'**
  String get lg3LessThanMinute;

  /// No description provided for @lg3Minutes.
  ///
  /// In en, this message translates to:
  /// **'{count} min'**
  String lg3Minutes(int count);

  /// No description provided for @lg3Hours.
  ///
  /// In en, this message translates to:
  /// **'{hours} h'**
  String lg3Hours(int hours);

  /// No description provided for @lg3HoursMinutes.
  ///
  /// In en, this message translates to:
  /// **'{hours} h {minutes} min'**
  String lg3HoursMinutes(int hours, int minutes);

  /// No description provided for @lg3ReadoutTap.
  ///
  /// In en, this message translates to:
  /// **'Tap to switch between pages, time left and percentage'**
  String get lg3ReadoutTap;

  /// No description provided for @lg3Readout.
  ///
  /// In en, this message translates to:
  /// **'Bottom bar'**
  String get lg3Readout;

  /// No description provided for @lg3ReadoutDesc.
  ///
  /// In en, this message translates to:
  /// **'What the bar under the page shows. Tap it while reading to switch.'**
  String get lg3ReadoutDesc;

  /// No description provided for @lg3ReadoutPages.
  ///
  /// In en, this message translates to:
  /// **'Pages'**
  String get lg3ReadoutPages;

  /// No description provided for @lg3ReadoutTime.
  ///
  /// In en, this message translates to:
  /// **'Time left'**
  String get lg3ReadoutTime;

  /// No description provided for @lg3ReadoutPercent.
  ///
  /// In en, this message translates to:
  /// **'Percent'**
  String get lg3ReadoutPercent;

  /// No description provided for @lg3Style.
  ///
  /// In en, this message translates to:
  /// **'Style'**
  String get lg3Style;

  /// No description provided for @lg3StyleDim.
  ///
  /// In en, this message translates to:
  /// **'Dim'**
  String get lg3StyleDim;

  /// No description provided for @lg3StyleTint.
  ///
  /// In en, this message translates to:
  /// **'Tint'**
  String get lg3StyleTint;

  /// No description provided for @lg3StyleUnderline.
  ///
  /// In en, this message translates to:
  /// **'Underline'**
  String get lg3StyleUnderline;

  /// No description provided for @lg3StyleWindow.
  ///
  /// In en, this message translates to:
  /// **'Window'**
  String get lg3StyleWindow;

  /// No description provided for @lg3Color.
  ///
  /// In en, this message translates to:
  /// **'Colour'**
  String get lg3Color;

  /// No description provided for @lg3TintYellow.
  ///
  /// In en, this message translates to:
  /// **'Yellow'**
  String get lg3TintYellow;

  /// No description provided for @lg3TintBlue.
  ///
  /// In en, this message translates to:
  /// **'Blue'**
  String get lg3TintBlue;

  /// No description provided for @lg3TintGreen.
  ///
  /// In en, this message translates to:
  /// **'Green'**
  String get lg3TintGreen;

  /// No description provided for @lg3TintRose.
  ///
  /// In en, this message translates to:
  /// **'Rose'**
  String get lg3TintRose;

  /// No description provided for @lg3TintNeutral.
  ///
  /// In en, this message translates to:
  /// **'Grey'**
  String get lg3TintNeutral;

  /// No description provided for @lg3Lines.
  ///
  /// In en, this message translates to:
  /// **'Lines'**
  String get lg3Lines;

  /// No description provided for @lg3Strength.
  ///
  /// In en, this message translates to:
  /// **'Strength'**
  String get lg3Strength;

  /// No description provided for @lg3SoftEdges.
  ///
  /// In en, this message translates to:
  /// **'Soft edges'**
  String get lg3SoftEdges;

  /// No description provided for @lg3SoftEdgesDesc.
  ///
  /// In en, this message translates to:
  /// **'Feathered, or a crisp cut.'**
  String get lg3SoftEdgesDesc;

  /// No description provided for @lg3Padding.
  ///
  /// In en, this message translates to:
  /// **'Band padding'**
  String get lg3Padding;

  /// No description provided for @lg3AutoAdvance.
  ///
  /// In en, this message translates to:
  /// **'Auto-advance'**
  String get lg3AutoAdvance;

  /// No description provided for @lg3AutoAdvanceDesc.
  ///
  /// In en, this message translates to:
  /// **'Walks the band down the page by itself. Tap the band to start or pause.'**
  String get lg3AutoAdvanceDesc;

  /// No description provided for @lg3Speed.
  ///
  /// In en, this message translates to:
  /// **'Speed'**
  String get lg3Speed;

  /// No description provided for @lg3PaceMine.
  ///
  /// In en, this message translates to:
  /// **'My pace'**
  String get lg3PaceMine;

  /// No description provided for @lg3PaceOwn.
  ///
  /// In en, this message translates to:
  /// **'Own speed'**
  String get lg3PaceOwn;

  /// No description provided for @lg3Wpm.
  ///
  /// In en, this message translates to:
  /// **'{wpm} wpm'**
  String lg3Wpm(int wpm);

  /// No description provided for @lg3NewPage.
  ///
  /// In en, this message translates to:
  /// **'On a new page'**
  String get lg3NewPage;

  /// No description provided for @lg3NewPageTop.
  ///
  /// In en, this message translates to:
  /// **'Back to top'**
  String get lg3NewPageTop;

  /// No description provided for @lg3NewPageSame.
  ///
  /// In en, this message translates to:
  /// **'Stay in place'**
  String get lg3NewPageSame;

  /// No description provided for @lg3TapToMove.
  ///
  /// In en, this message translates to:
  /// **'Tap to move'**
  String get lg3TapToMove;

  /// No description provided for @lg3TapToMoveDesc.
  ///
  /// In en, this message translates to:
  /// **'Tap above or below the band to move it a line. Off: taps turn pages as usual.'**
  String get lg3TapToMoveDesc;

  /// No description provided for @lg3More.
  ///
  /// In en, this message translates to:
  /// **'More options'**
  String get lg3More;

  /// No description provided for @lg3MoreDesc.
  ///
  /// In en, this message translates to:
  /// **'Edges, padding, speed and gestures'**
  String get lg3MoreDesc;

  /// No description provided for @lg3Hints.
  ///
  /// In en, this message translates to:
  /// **'Shortcuts'**
  String get lg3Hints;

  /// No description provided for @lg3HintKeys.
  ///
  /// In en, this message translates to:
  /// **'Move the band'**
  String get lg3HintKeys;

  /// No description provided for @lg3HintSpace.
  ///
  /// In en, this message translates to:
  /// **'Start or pause'**
  String get lg3HintSpace;

  /// No description provided for @lg3HintTap.
  ///
  /// In en, this message translates to:
  /// **'Tap above or below'**
  String get lg3HintTap;

  /// No description provided for @lg3HintHold.
  ///
  /// In en, this message translates to:
  /// **'Hold the band, then drag'**
  String get lg3HintHold;

  /// No description provided for @lg3PreviewHint.
  ///
  /// In en, this message translates to:
  /// **'Tap the sample to move the band'**
  String get lg3PreviewHint;

  /// No description provided for @lg3PreviewLabel.
  ///
  /// In en, this message translates to:
  /// **'Line Guide preview'**
  String get lg3PreviewLabel;

  /// No description provided for @lg3ScrubTo.
  ///
  /// In en, this message translates to:
  /// **'Go to {page}'**
  String lg3ScrubTo(String page);

  /// No description provided for @lg3Desc.
  ///
  /// In en, this message translates to:
  /// **'A reading ruler that marks the lines you\'re reading.'**
  String get lg3Desc;

  /// No description provided for @lg3KeySpace.
  ///
  /// In en, this message translates to:
  /// **'Space'**
  String get lg3KeySpace;

  /// No description provided for @pv3TryIt.
  ///
  /// In en, this message translates to:
  /// **'Try it'**
  String get pv3TryIt;

  /// No description provided for @pv3Done.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get pv3Done;

  /// No description provided for @pv3On.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get pv3On;

  /// No description provided for @pv3Advanced.
  ///
  /// In en, this message translates to:
  /// **'Advanced'**
  String get pv3Advanced;

  /// No description provided for @pv3AdvancedDesc.
  ///
  /// In en, this message translates to:
  /// **'Rarely needed fine-tuning'**
  String get pv3AdvancedDesc;

  /// No description provided for @pv3HowYouRead.
  ///
  /// In en, this message translates to:
  /// **'How you read'**
  String get pv3HowYouRead;

  /// No description provided for @pv3HowYouReadKeywords.
  ///
  /// In en, this message translates to:
  /// **'reading mode read listen guided ka-chaow'**
  String get pv3HowYouReadKeywords;

  /// No description provided for @pv3ModeReadBlurb.
  ///
  /// In en, this message translates to:
  /// **'Turn real pages at your own pace.'**
  String get pv3ModeReadBlurb;

  /// No description provided for @pv3ModeListenBlurb.
  ///
  /// In en, this message translates to:
  /// **'The book is read aloud; each word lights up as it\'s spoken.'**
  String get pv3ModeListenBlurb;

  /// No description provided for @pv3ModeGuidedBlurb.
  ///
  /// In en, this message translates to:
  /// **'A soft highlight glides through the page at your speed.'**
  String get pv3ModeGuidedBlurb;

  /// No description provided for @pv3ModeKaChaowBlurb.
  ///
  /// In en, this message translates to:
  /// **'Words flash one at a time on a fixed point. Your eyes stay still.'**
  String get pv3ModeKaChaowBlurb;

  /// No description provided for @pv3OptionsFor.
  ///
  /// In en, this message translates to:
  /// **'{mode} options'**
  String pv3OptionsFor(String mode);

  /// No description provided for @pv3FlashDesc.
  ///
  /// In en, this message translates to:
  /// **'One word at a time, or a whole sentence at once.'**
  String get pv3FlashDesc;

  /// No description provided for @pv3GuidedHighlightDesc.
  ///
  /// In en, this message translates to:
  /// **'Follow the page word by word, or a sentence at a time.'**
  String get pv3GuidedHighlightDesc;

  /// No description provided for @pv3PagesLink.
  ///
  /// In en, this message translates to:
  /// **'Page turns and text'**
  String get pv3PagesLink;

  /// No description provided for @pv3PagesLinkDesc.
  ///
  /// In en, this message translates to:
  /// **'Curl, slide or scroll; page colour, font and size.'**
  String get pv3PagesLinkDesc;

  /// No description provided for @pv3GroupSpeed.
  ///
  /// In en, this message translates to:
  /// **'Speed'**
  String get pv3GroupSpeed;

  /// No description provided for @pv3Speed.
  ///
  /// In en, this message translates to:
  /// **'Speed'**
  String get pv3Speed;

  /// No description provided for @pv3FocusCaption.
  ///
  /// In en, this message translates to:
  /// **'The red letter stays put; every word lines up on it.'**
  String get pv3FocusCaption;

  /// No description provided for @pv3TurnKeywords.
  ///
  /// In en, this message translates to:
  /// **'curl slide fade scroll page turn'**
  String get pv3TurnKeywords;

  /// No description provided for @pv3TurnCurlBlurb.
  ///
  /// In en, this message translates to:
  /// **'The page curls under your finger, like paper.'**
  String get pv3TurnCurlBlurb;

  /// No description provided for @pv3TurnSlideBlurb.
  ///
  /// In en, this message translates to:
  /// **'Pages glide sideways, side by side.'**
  String get pv3TurnSlideBlurb;

  /// No description provided for @pv3TurnFadeBlurb.
  ///
  /// In en, this message translates to:
  /// **'One page softly dissolves into the next. The calmest.'**
  String get pv3TurnFadeBlurb;

  /// No description provided for @pv3TurnScrollBlurb.
  ///
  /// In en, this message translates to:
  /// **'One long page you scroll, no turning at all.'**
  String get pv3TurnScrollBlurb;

  /// No description provided for @pv3GroupPauses.
  ///
  /// In en, this message translates to:
  /// **'Pauses at punctuation'**
  String get pv3GroupPauses;

  /// No description provided for @pv3GroupTricky.
  ///
  /// In en, this message translates to:
  /// **'Tricky words'**
  String get pv3GroupTricky;

  /// No description provided for @pv3GroupCommon.
  ///
  /// In en, this message translates to:
  /// **'Everyday words'**
  String get pv3GroupCommon;

  /// No description provided for @pv3ResetPacing.
  ///
  /// In en, this message translates to:
  /// **'Reset pacing to defaults'**
  String get pv3ResetPacing;

  /// No description provided for @pv3LegendPause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get pv3LegendPause;

  /// No description provided for @pv3LegendLong.
  ///
  /// In en, this message translates to:
  /// **'Long word'**
  String get pv3LegendLong;

  /// No description provided for @pv3LegendName.
  ///
  /// In en, this message translates to:
  /// **'Name or number'**
  String get pv3LegendName;

  /// No description provided for @pv3LegendCommon.
  ///
  /// In en, this message translates to:
  /// **'Common word'**
  String get pv3LegendCommon;

  /// No description provided for @pv3IconsDesc.
  ///
  /// In en, this message translates to:
  /// **'The style of the app\'s icons.'**
  String get pv3IconsDesc;

  /// No description provided for @pv3GroupGoal.
  ///
  /// In en, this message translates to:
  /// **'Daily goal'**
  String get pv3GroupGoal;

  /// No description provided for @pv3GroupBreaks.
  ///
  /// In en, this message translates to:
  /// **'Breaks'**
  String get pv3GroupBreaks;

  /// No description provided for @pv3GoalLine.
  ///
  /// In en, this message translates to:
  /// **'{minutes} minutes a day'**
  String pv3GoalLine(int minutes);

  /// No description provided for @pv3GoalKeywords.
  ///
  /// In en, this message translates to:
  /// **'daily goal minutes streak'**
  String get pv3GoalKeywords;

  /// No description provided for @pv3RestEvery.
  ///
  /// In en, this message translates to:
  /// **'Every 20 minutes'**
  String get pv3RestEvery;

  /// No description provided for @pv3RestLook.
  ///
  /// In en, this message translates to:
  /// **'look 20 feet away'**
  String get pv3RestLook;

  /// No description provided for @pv3RestFor.
  ///
  /// In en, this message translates to:
  /// **'for 20 seconds'**
  String get pv3RestFor;

  /// No description provided for @pv3PomodoroFocus.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min reading'**
  String pv3PomodoroFocus(int minutes);

  /// No description provided for @pv3PomodoroBreak.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min break'**
  String pv3PomodoroBreak(int minutes);

  /// No description provided for @pv3NarrationVoice.
  ///
  /// In en, this message translates to:
  /// **'Narration voice'**
  String get pv3NarrationVoice;

  /// No description provided for @pv3NarrationKeywords.
  ///
  /// In en, this message translates to:
  /// **'voice speech text to speech tts listen'**
  String get pv3NarrationKeywords;

  /// No description provided for @pv3SearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search settings'**
  String get pv3SearchHint;

  /// No description provided for @pv3SearchClear.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get pv3SearchClear;

  /// No description provided for @pv3SearchClose.
  ///
  /// In en, this message translates to:
  /// **'Close search'**
  String get pv3SearchClose;

  /// No description provided for @pv3SearchResults.
  ///
  /// In en, this message translates to:
  /// **'Results'**
  String get pv3SearchResults;

  /// No description provided for @pv3SearchEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing matches “{query}”.'**
  String pv3SearchEmpty(String query);

  /// No description provided for @pv3DemoTurnTitle.
  ///
  /// In en, this message translates to:
  /// **'Turn a page'**
  String get pv3DemoTurnTitle;

  /// No description provided for @pv3DemoTurnHint.
  ///
  /// In en, this message translates to:
  /// **'Swipe the page from its right edge, or tap it.'**
  String get pv3DemoTurnHint;

  /// No description provided for @pv3DemoSwipeTip.
  ///
  /// In en, this message translates to:
  /// **'Swipe left to turn'**
  String get pv3DemoSwipeTip;

  /// No description provided for @pv3DemoScrollTip.
  ///
  /// In en, this message translates to:
  /// **'Drag up to scroll'**
  String get pv3DemoScrollTip;

  /// No description provided for @pv3UseThis.
  ///
  /// In en, this message translates to:
  /// **'Use {name}'**
  String pv3UseThis(String name);

  /// No description provided for @pv3DemoSpeedTitle.
  ///
  /// In en, this message translates to:
  /// **'Find your speed'**
  String get pv3DemoSpeedTitle;

  /// No description provided for @pv3DemoSpeedHint.
  ///
  /// In en, this message translates to:
  /// **'Tap to play or pause, then drag the speed until it feels easy.'**
  String get pv3DemoSpeedHint;

  /// No description provided for @pv3UseSpeed.
  ///
  /// In en, this message translates to:
  /// **'Use {wpm} wpm'**
  String pv3UseSpeed(int wpm);

  /// No description provided for @pv3TapToPlay.
  ///
  /// In en, this message translates to:
  /// **'Tap to play'**
  String get pv3TapToPlay;

  /// No description provided for @pv3TapToPause.
  ///
  /// In en, this message translates to:
  /// **'Tap to pause'**
  String get pv3TapToPause;

  /// No description provided for @pv3DemoFocusTitle.
  ///
  /// In en, this message translates to:
  /// **'Move the focus point'**
  String get pv3DemoFocusTitle;

  /// No description provided for @pv3DemoFocusHint.
  ///
  /// In en, this message translates to:
  /// **'Drag sideways to move the red letter. Tap for another word.'**
  String get pv3DemoFocusHint;

  /// No description provided for @pv3DemoFocusTip.
  ///
  /// In en, this message translates to:
  /// **'Most readers like it about a third of the way in.'**
  String get pv3DemoFocusTip;

  /// No description provided for @pv3FocusReadout.
  ///
  /// In en, this message translates to:
  /// **'{percent} in · “{letter}”'**
  String pv3FocusReadout(String percent, String letter);

  /// No description provided for @pv3UseMode.
  ///
  /// In en, this message translates to:
  /// **'Read this way'**
  String get pv3UseMode;

  /// No description provided for @pv3DemoPacingTitle.
  ///
  /// In en, this message translates to:
  /// **'Hear the rhythm'**
  String get pv3DemoPacingTitle;

  /// No description provided for @pv3DemoPacingHint.
  ///
  /// In en, this message translates to:
  /// **'Each bar is how long a word stays on screen. Compare with an even beat.'**
  String get pv3DemoPacingHint;

  /// No description provided for @pv3WithPauses.
  ///
  /// In en, this message translates to:
  /// **'With pauses'**
  String get pv3WithPauses;

  /// No description provided for @pv3EvenBeat.
  ///
  /// In en, this message translates to:
  /// **'Even beat'**
  String get pv3EvenBeat;

  /// No description provided for @pv3SampleText3.
  ///
  /// In en, this message translates to:
  /// **'Somewhere below, a door closed and footsteps faded down the stairs. She turned the page and the lighthouse came back into view.'**
  String get pv3SampleText3;

  /// No description provided for @pv3RsvpSample.
  ///
  /// In en, this message translates to:
  /// **'Reading one word at a time keeps your eyes still, so the story can move.'**
  String get pv3RsvpSample;

  /// No description provided for @pv3PacingSample.
  ///
  /// In en, this message translates to:
  /// **'At dawn, Captain Elena Ruiz sailed 1,200 extraordinary miles north. The sea was calm.'**
  String get pv3PacingSample;

  /// No description provided for @pv3FocusWords.
  ///
  /// In en, this message translates to:
  /// **'recognition the lighthouse a remarkable read extraordinarily calm'**
  String get pv3FocusWords;

  /// No description provided for @pv3BionicSample.
  ///
  /// In en, this message translates to:
  /// **'The quiet room fell away and only the story remained.'**
  String get pv3BionicSample;

  /// No description provided for @fx4LicensesTitle.
  ///
  /// In en, this message translates to:
  /// **'Licenses'**
  String get fx4LicensesTitle;

  /// No description provided for @fx4LicensesIntro.
  ///
  /// In en, this message translates to:
  /// **'Ka-Chaow Reader is built on open-source software and set in open typefaces. Thank you to everyone who made them.'**
  String get fx4LicensesIntro;

  /// No description provided for @fx4LicensesVersion.
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String fx4LicensesVersion(String version);

  /// No description provided for @fx4LicensesPackageCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 package} other{{count} packages}}'**
  String fx4LicensesPackageCount(int count);

  /// No description provided for @fx4LicensesFontCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 font} other{{count} fonts}}'**
  String fx4LicensesFontCount(int count);

  /// No description provided for @fx4LicensesEntryCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 license} other{{count} licenses}}'**
  String fx4LicensesEntryCount(int count);

  /// No description provided for @fx4LicensesSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search packages and license text'**
  String get fx4LicensesSearchHint;

  /// No description provided for @fx4LicensesSearchClear.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get fx4LicensesSearchClear;

  /// No description provided for @fx4LicensesSectionFonts.
  ///
  /// In en, this message translates to:
  /// **'Fonts'**
  String get fx4LicensesSectionFonts;

  /// No description provided for @fx4LicensesSectionPackages.
  ///
  /// In en, this message translates to:
  /// **'Packages'**
  String get fx4LicensesSectionPackages;

  /// No description provided for @fx4LicensesTextMatch.
  ///
  /// In en, this message translates to:
  /// **'Matches in license text'**
  String get fx4LicensesTextMatch;

  /// No description provided for @fx4LicensesLoading.
  ///
  /// In en, this message translates to:
  /// **'Gathering licenses…'**
  String get fx4LicensesLoading;

  /// No description provided for @fx4LicensesEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No matches'**
  String get fx4LicensesEmptyTitle;

  /// No description provided for @fx4LicensesEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Nothing matches “{query}”. Try a package name or a phrase from a license.'**
  String fx4LicensesEmptyBody(String query);

  /// No description provided for @fx4LicensesNone.
  ///
  /// In en, this message translates to:
  /// **'No licenses are registered.'**
  String get fx4LicensesNone;

  /// No description provided for @fx4LicenseKindOther.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get fx4LicenseKindOther;

  /// No description provided for @fx4LicensesEntryOf.
  ///
  /// In en, this message translates to:
  /// **'License {index} of {count}'**
  String fx4LicensesEntryOf(int index, int count);

  /// No description provided for @fx4LicensesFontSpecimen.
  ///
  /// In en, this message translates to:
  /// **'The quick brown fox jumps over the lazy dog.'**
  String get fx4LicensesFontSpecimen;

  /// No description provided for @fx4Hyphenation.
  ///
  /// In en, this message translates to:
  /// **'Hyphenation'**
  String get fx4Hyphenation;

  /// No description provided for @fx4HyphenationDesc.
  ///
  /// In en, this message translates to:
  /// **'Breaks long words at line ends so spacing stays even. On automatically with justified text.'**
  String get fx4HyphenationDesc;

  /// No description provided for @rx4ModeButton.
  ///
  /// In en, this message translates to:
  /// **'Reading mode: {mode}'**
  String rx4ModeButton(String mode);

  /// No description provided for @rx4ModeGuidedDesc.
  ///
  /// In en, this message translates to:
  /// **'The page lights up word by word at your pace'**
  String get rx4ModeGuidedDesc;

  /// No description provided for @rx4ModeKaChaowDesc.
  ///
  /// In en, this message translates to:
  /// **'One word or one sentence at a time, at speed'**
  String get rx4ModeKaChaowDesc;

  /// No description provided for @rx4MenuFullscreenDesc.
  ///
  /// In en, this message translates to:
  /// **'Just the page, nothing else on screen'**
  String get rx4MenuFullscreenDesc;

  /// No description provided for @rx4MenuFullscreenExitDesc.
  ///
  /// In en, this message translates to:
  /// **'Bring back the status bar and controls'**
  String get rx4MenuFullscreenExitDesc;

  /// No description provided for @rx4ShowControls.
  ///
  /// In en, this message translates to:
  /// **'Show controls'**
  String get rx4ShowControls;

  /// No description provided for @gl4EyebrowGoal.
  ///
  /// In en, this message translates to:
  /// **'Daily goal'**
  String get gl4EyebrowGoal;

  /// No description provided for @gl4EyebrowStreak.
  ///
  /// In en, this message translates to:
  /// **'Streak milestone'**
  String get gl4EyebrowStreak;

  /// No description provided for @gl4EyebrowBook.
  ///
  /// In en, this message translates to:
  /// **'Book finished'**
  String get gl4EyebrowBook;

  /// No description provided for @gl4TitleGoal.
  ///
  /// In en, this message translates to:
  /// **'Goal reached'**
  String get gl4TitleGoal;

  /// No description provided for @gl4TitleStreak.
  ///
  /// In en, this message translates to:
  /// **'{days} days strong'**
  String gl4TitleStreak(int days);

  /// No description provided for @gl4TitleBook.
  ///
  /// In en, this message translates to:
  /// **'You finished it'**
  String get gl4TitleBook;

  /// No description provided for @gl4MinutesToday.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{minute read today} other{minutes read today}}'**
  String gl4MinutesToday(int count);

  /// No description provided for @gl4DaysInARow.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{day in a row} other{days in a row}}'**
  String gl4DaysInARow(int count);

  /// No description provided for @gl4MinutesWithBook.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{minute with this book} other{minutes with this book}}'**
  String gl4MinutesWithBook(int count);

  /// No description provided for @gl4BodyGoal.
  ///
  /// In en, this message translates to:
  /// **'You read past your {goal}-minute goal today. Keep the rhythm going.'**
  String gl4BodyGoal(int goal);

  /// No description provided for @gl4BodyStreak7.
  ///
  /// In en, this message translates to:
  /// **'A full week of reading, every single day. That\'s a habit taking root.'**
  String get gl4BodyStreak7;

  /// No description provided for @gl4BodyStreak30.
  ///
  /// In en, this message translates to:
  /// **'Thirty days without a gap. Reading is part of your days now.'**
  String get gl4BodyStreak30;

  /// No description provided for @gl4BodyStreak100.
  ///
  /// In en, this message translates to:
  /// **'One hundred days in a row. Truly remarkable.'**
  String get gl4BodyStreak100;

  /// No description provided for @gl4BodyStreakOther.
  ///
  /// In en, this message translates to:
  /// **'{days} days in a row. Keep it going.'**
  String gl4BodyStreakOther(int days);

  /// No description provided for @gl4BodyBook.
  ///
  /// In en, this message translates to:
  /// **'“{title}” is done. Every page, read.'**
  String gl4BodyBook(String title);

  /// No description provided for @gl4WeekSemantics.
  ///
  /// In en, this message translates to:
  /// **'This week: goal met on {count} of 7 days'**
  String gl4WeekSemantics(int count);

  /// No description provided for @gl4Share.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get gl4Share;

  /// No description provided for @gl4AdjustGoal.
  ///
  /// In en, this message translates to:
  /// **'Adjust goal'**
  String get gl4AdjustGoal;

  /// No description provided for @gl4Done.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get gl4Done;

  /// No description provided for @gl4Close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get gl4Close;

  /// No description provided for @gl4PickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Daily reading goal'**
  String get gl4PickerTitle;

  /// No description provided for @gl4PickerUnit.
  ///
  /// In en, this message translates to:
  /// **'min/day'**
  String get gl4PickerUnit;

  /// No description provided for @gl4PickerHint.
  ///
  /// In en, this message translates to:
  /// **'Small and steady beats big and rare. Most readers start with 15 to 30 minutes.'**
  String get gl4PickerHint;

  /// No description provided for @gl4SaveGoal.
  ///
  /// In en, this message translates to:
  /// **'Save goal'**
  String get gl4SaveGoal;

  /// No description provided for @gl4GoalSaved.
  ///
  /// In en, this message translates to:
  /// **'Goal saved: {minutes} min a day'**
  String gl4GoalSaved(int minutes);

  /// No description provided for @gl4ToastGoal.
  ///
  /// In en, this message translates to:
  /// **'Daily goal reached'**
  String get gl4ToastGoal;

  /// No description provided for @gl4ToastStreak.
  ///
  /// In en, this message translates to:
  /// **'{days}-day streak'**
  String gl4ToastStreak(int days);

  /// No description provided for @gl4ToastBook.
  ///
  /// In en, this message translates to:
  /// **'Book finished'**
  String get gl4ToastBook;

  /// No description provided for @gl4ToastMinutes.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min today · Tap to celebrate'**
  String gl4ToastMinutes(int minutes);

  /// No description provided for @gl4ToastTap.
  ///
  /// In en, this message translates to:
  /// **'Tap to celebrate'**
  String get gl4ToastTap;

  /// No description provided for @gl4NotifGoalBody.
  ///
  /// In en, this message translates to:
  /// **'{minutes} minutes of reading today. Nicely done.'**
  String gl4NotifGoalBody(int minutes);

  /// No description provided for @gl4NotifStreakBody.
  ///
  /// In en, this message translates to:
  /// **'You\'ve read every day for {days} days. Tap to celebrate.'**
  String gl4NotifStreakBody(int days);

  /// No description provided for @gl4NotifBookBody.
  ///
  /// In en, this message translates to:
  /// **'You finished “{title}”.'**
  String gl4NotifBookBody(String title);

  /// No description provided for @gl4NotifChannel.
  ///
  /// In en, this message translates to:
  /// **'Reading goals'**
  String get gl4NotifChannel;

  /// No description provided for @gl4NotifChannelDesc.
  ///
  /// In en, this message translates to:
  /// **'When you reach your daily goal, a streak milestone or the end of a book'**
  String get gl4NotifChannelDesc;

  /// No description provided for @gl4CardMinToday.
  ///
  /// In en, this message translates to:
  /// **'min today'**
  String get gl4CardMinToday;

  /// No description provided for @gl4CardDayStreak.
  ///
  /// In en, this message translates to:
  /// **'day streak'**
  String get gl4CardDayStreak;

  /// No description provided for @gl4CardGoal.
  ///
  /// In en, this message translates to:
  /// **'min goal'**
  String get gl4CardGoal;

  /// No description provided for @gl4CardWithBook.
  ///
  /// In en, this message translates to:
  /// **'min with this book'**
  String get gl4CardWithBook;

  /// No description provided for @gl4ShareText.
  ///
  /// In en, this message translates to:
  /// **'{title} · Ka-Chaow Reader'**
  String gl4ShareText(String title);

  /// No description provided for @gl4HistoryTitle.
  ///
  /// In en, this message translates to:
  /// **'Milestones'**
  String get gl4HistoryTitle;

  /// No description provided for @gl4HistoryEmpty.
  ///
  /// In en, this message translates to:
  /// **'Reach your daily goal and it will be kept here, along with streaks and finished books.'**
  String get gl4HistoryEmpty;

  /// No description provided for @gl4HistoryGoal.
  ///
  /// In en, this message translates to:
  /// **'Daily goal · {minutes} min'**
  String gl4HistoryGoal(int minutes);

  /// No description provided for @gl4HistoryStreak.
  ///
  /// In en, this message translates to:
  /// **'{days}-day streak'**
  String gl4HistoryStreak(int days);

  /// No description provided for @gl4HistoryBook.
  ///
  /// In en, this message translates to:
  /// **'Finished {title}'**
  String gl4HistoryBook(String title);

  /// No description provided for @gl4GoalDays.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 day at goal} other{{count} days at goal}}'**
  String gl4GoalDays(int count);

  /// No description provided for @gl4ThisWeek.
  ///
  /// In en, this message translates to:
  /// **'This week'**
  String get gl4ThisWeek;

  /// No description provided for @gl4ShowAll.
  ///
  /// In en, this message translates to:
  /// **'Show all'**
  String get gl4ShowAll;

  /// No description provided for @gl4ShowLess.
  ///
  /// In en, this message translates to:
  /// **'Show less'**
  String get gl4ShowLess;

  /// No description provided for @gl4TitleStreak7.
  ///
  /// In en, this message translates to:
  /// **'One full week'**
  String get gl4TitleStreak7;

  /// No description provided for @gl4TitleStreak30.
  ///
  /// In en, this message translates to:
  /// **'A month of reading'**
  String get gl4TitleStreak30;

  /// No description provided for @gl4TitleStreak100.
  ///
  /// In en, this message translates to:
  /// **'One hundred days'**
  String get gl4TitleStreak100;

  /// No description provided for @ob4Back.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get ob4Back;

  /// No description provided for @ob4Skip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get ob4Skip;

  /// No description provided for @ob4Next.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get ob4Next;

  /// No description provided for @ob4NextNice.
  ///
  /// In en, this message translates to:
  /// **'Nicely done. Next'**
  String get ob4NextNice;

  /// No description provided for @ob4Done.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get ob4Done;

  /// No description provided for @ob4Close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get ob4Close;

  /// No description provided for @ob4Continue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get ob4Continue;

  /// No description provided for @ob4NotNow.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get ob4NotNow;

  /// No description provided for @ob4Off.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get ob4Off;

  /// No description provided for @ob4Play.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get ob4Play;

  /// No description provided for @ob4Pause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get ob4Pause;

  /// No description provided for @ob4Progress.
  ///
  /// In en, this message translates to:
  /// **'Step {step} of {total}'**
  String ob4Progress(int step, int total);

  /// No description provided for @ob4Wpm.
  ///
  /// In en, this message translates to:
  /// **'{wpm} wpm'**
  String ob4Wpm(int wpm);

  /// No description provided for @ob4Minutes.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String ob4Minutes(int minutes);

  /// No description provided for @ob4WelcomeTitle.
  ///
  /// In en, this message translates to:
  /// **'Read the way your mind wants to'**
  String get ob4WelcomeTitle;

  /// No description provided for @ob4WelcomeBody.
  ///
  /// In en, this message translates to:
  /// **'Four ways to read any book: turn real pages, listen, follow a guide, or let Ka-Chaow flash it one word at a time.'**
  String get ob4WelcomeBody;

  /// No description provided for @ob4WelcomeCta.
  ///
  /// In en, this message translates to:
  /// **'Show me'**
  String get ob4WelcomeCta;

  /// No description provided for @ob4TourEyebrow.
  ///
  /// In en, this message translates to:
  /// **'The tour'**
  String get ob4TourEyebrow;

  /// No description provided for @ob4TourTitle.
  ///
  /// In en, this message translates to:
  /// **'Four ways to read, in one minute'**
  String get ob4TourTitle;

  /// No description provided for @ob4TourStart.
  ///
  /// In en, this message translates to:
  /// **'Start the tour'**
  String get ob4TourStart;

  /// No description provided for @ob4FlashRead.
  ///
  /// In en, this message translates to:
  /// **'Read'**
  String get ob4FlashRead;

  /// No description provided for @ob4FlashListen.
  ///
  /// In en, this message translates to:
  /// **'Listen'**
  String get ob4FlashListen;

  /// No description provided for @ob4FlashGuided.
  ///
  /// In en, this message translates to:
  /// **'Follow'**
  String get ob4FlashGuided;

  /// No description provided for @ob4FlashKaChaow.
  ///
  /// In en, this message translates to:
  /// **'Ka-Chaow'**
  String get ob4FlashKaChaow;

  /// No description provided for @ob4FlashFly.
  ///
  /// In en, this message translates to:
  /// **'Fly'**
  String get ob4FlashFly;

  /// No description provided for @ob4ModeEyebrow.
  ///
  /// In en, this message translates to:
  /// **'Way {n} of {total}'**
  String ob4ModeEyebrow(int n, int total);

  /// No description provided for @ob4KaChaowTitle.
  ///
  /// In en, this message translates to:
  /// **'Ka-Chaow: one word at a time'**
  String get ob4KaChaowTitle;

  /// No description provided for @ob4KaChaowBody.
  ///
  /// In en, this message translates to:
  /// **'Words come to where your eyes already are, each one centred on its red letter. No eye travel, so you read faster without trying. Tap to pause.'**
  String get ob4KaChaowBody;

  /// No description provided for @ob4ReadTitle.
  ///
  /// In en, this message translates to:
  /// **'Read: turn real pages'**
  String get ob4ReadTitle;

  /// No description provided for @ob4ReadStageLabel.
  ///
  /// In en, this message translates to:
  /// **'Practice page. Swipe or tap the sides to turn, hold to highlight, tap the middle for controls.'**
  String get ob4ReadStageLabel;

  /// No description provided for @ob4TaskSwipe.
  ///
  /// In en, this message translates to:
  /// **'Swipe the page to the left to turn it. The paper follows your finger.'**
  String get ob4TaskSwipe;

  /// No description provided for @ob4TaskTapRight.
  ///
  /// In en, this message translates to:
  /// **'Tap the right side of the page to go forward.'**
  String get ob4TaskTapRight;

  /// No description provided for @ob4TaskTapLeft.
  ///
  /// In en, this message translates to:
  /// **'Tap the left side to go back a page.'**
  String get ob4TaskTapLeft;

  /// No description provided for @ob4TaskHold.
  ///
  /// In en, this message translates to:
  /// **'Touch and hold a line to highlight it.'**
  String get ob4TaskHold;

  /// No description provided for @ob4TaskTapMiddle.
  ///
  /// In en, this message translates to:
  /// **'Tap the middle of the page to show the controls.'**
  String get ob4TaskTapMiddle;

  /// No description provided for @ob4TaskNice.
  ///
  /// In en, this message translates to:
  /// **'Nice!'**
  String get ob4TaskNice;

  /// No description provided for @ob4TaskAllDone.
  ///
  /// In en, this message translates to:
  /// **'You know every gesture. The same ones work in every book.'**
  String get ob4TaskAllDone;

  /// No description provided for @ob4ChipSwipe.
  ///
  /// In en, this message translates to:
  /// **'Swipe'**
  String get ob4ChipSwipe;

  /// No description provided for @ob4ChipTapRight.
  ///
  /// In en, this message translates to:
  /// **'Tap right'**
  String get ob4ChipTapRight;

  /// No description provided for @ob4ChipTapLeft.
  ///
  /// In en, this message translates to:
  /// **'Tap left'**
  String get ob4ChipTapLeft;

  /// No description provided for @ob4ChipHold.
  ///
  /// In en, this message translates to:
  /// **'Hold'**
  String get ob4ChipHold;

  /// No description provided for @ob4ChipMiddle.
  ///
  /// In en, this message translates to:
  /// **'Tap middle'**
  String get ob4ChipMiddle;

  /// No description provided for @ob4ZoneNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get ob4ZoneNext;

  /// No description provided for @ob4ZoneBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get ob4ZoneBack;

  /// No description provided for @ob4ZoneMenu.
  ///
  /// In en, this message translates to:
  /// **'Controls'**
  String get ob4ZoneMenu;

  /// No description provided for @ob4ListenTitle.
  ///
  /// In en, this message translates to:
  /// **'Listen: any book, read aloud'**
  String get ob4ListenTitle;

  /// No description provided for @ob4ListenBody.
  ///
  /// In en, this message translates to:
  /// **'A natural voice reads to you while each word lights up, so you can follow along or close your eyes.'**
  String get ob4ListenBody;

  /// No description provided for @ob4ListenPlay.
  ///
  /// In en, this message translates to:
  /// **'Hear it'**
  String get ob4ListenPlay;

  /// No description provided for @ob4ListenStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get ob4ListenStop;

  /// No description provided for @ob4VoicesSystem.
  ///
  /// In en, this message translates to:
  /// **'System voices · free'**
  String get ob4VoicesSystem;

  /// No description provided for @ob4VoicesNeural.
  ///
  /// In en, this message translates to:
  /// **'Downloadable voices · free'**
  String get ob4VoicesNeural;

  /// No description provided for @ob4VoicesPro.
  ///
  /// In en, this message translates to:
  /// **'Studio Voices'**
  String get ob4VoicesPro;

  /// No description provided for @ob4GuidedTitle.
  ///
  /// In en, this message translates to:
  /// **'Guided: a pace-setter on the page'**
  String get ob4GuidedTitle;

  /// No description provided for @ob4GuidedBody.
  ///
  /// In en, this message translates to:
  /// **'A soft highlight moves through the page at your speed. It keeps your place and gently pulls you forward.'**
  String get ob4GuidedBody;

  /// No description provided for @ob4GuidedWord.
  ///
  /// In en, this message translates to:
  /// **'Word by word'**
  String get ob4GuidedWord;

  /// No description provided for @ob4GuidedSentence.
  ///
  /// In en, this message translates to:
  /// **'Sentence by sentence'**
  String get ob4GuidedSentence;

  /// No description provided for @ob4PersonalEyebrow.
  ///
  /// In en, this message translates to:
  /// **'Make it yours'**
  String get ob4PersonalEyebrow;

  /// No description provided for @ob4RhythmTitle.
  ///
  /// In en, this message translates to:
  /// **'Your reading rhythm'**
  String get ob4RhythmTitle;

  /// No description provided for @ob4RhythmBody.
  ///
  /// In en, this message translates to:
  /// **'A small daily goal builds a lasting habit. You can change both any time.'**
  String get ob4RhythmBody;

  /// No description provided for @ob4GoalLabel.
  ///
  /// In en, this message translates to:
  /// **'Daily goal'**
  String get ob4GoalLabel;

  /// No description provided for @ob4FavouriteLabel.
  ///
  /// In en, this message translates to:
  /// **'Open books in'**
  String get ob4FavouriteLabel;

  /// No description provided for @ob4ModeReadLine.
  ///
  /// In en, this message translates to:
  /// **'Pages you turn yourself'**
  String get ob4ModeReadLine;

  /// No description provided for @ob4ModeListenLine.
  ///
  /// In en, this message translates to:
  /// **'Read aloud with the words lit'**
  String get ob4ModeListenLine;

  /// No description provided for @ob4ModeGuidedLine.
  ///
  /// In en, this message translates to:
  /// **'A highlight sets the pace'**
  String get ob4ModeGuidedLine;

  /// No description provided for @ob4ModeKaChaowLine.
  ///
  /// In en, this message translates to:
  /// **'One word at a time, fast'**
  String get ob4ModeKaChaowLine;

  /// No description provided for @ob4LookTitle.
  ///
  /// In en, this message translates to:
  /// **'Your look'**
  String get ob4LookTitle;

  /// No description provided for @ob4LookBody.
  ///
  /// In en, this message translates to:
  /// **'Pick an identity for the app and a paper for your books.'**
  String get ob4LookBody;

  /// No description provided for @ob4ThemeLabel.
  ///
  /// In en, this message translates to:
  /// **'App theme'**
  String get ob4ThemeLabel;

  /// No description provided for @ob4ThemeObsidianLine.
  ///
  /// In en, this message translates to:
  /// **'Dark and warm, for night reading'**
  String get ob4ThemeObsidianLine;

  /// No description provided for @ob4ThemeAtelierLine.
  ///
  /// In en, this message translates to:
  /// **'Light paper, like a printed book'**
  String get ob4ThemeAtelierLine;

  /// No description provided for @ob4ThemeVelocityLine.
  ///
  /// In en, this message translates to:
  /// **'Dark and crisp, built for speed'**
  String get ob4ThemeVelocityLine;

  /// No description provided for @ob4PageLabel.
  ///
  /// In en, this message translates to:
  /// **'Page'**
  String get ob4PageLabel;

  /// No description provided for @ob4LookFootnote.
  ///
  /// In en, this message translates to:
  /// **'Fonts, spacing and more live in Settings → Pages. Pro adds more pages and all 10 fonts.'**
  String get ob4LookFootnote;

  /// No description provided for @ob4SpeedTitle.
  ///
  /// In en, this message translates to:
  /// **'How fast do you read?'**
  String get ob4SpeedTitle;

  /// No description provided for @ob4SpeedBody.
  ///
  /// In en, this message translates to:
  /// **'Read a short passage at your normal pace and tap Done at the end. We\'ll set Ka-Chaow\'s starting speed from it.'**
  String get ob4SpeedBody;

  /// No description provided for @ob4SpeedReading.
  ///
  /// In en, this message translates to:
  /// **'Read at your normal pace, then tap Done.'**
  String get ob4SpeedReading;

  /// No description provided for @ob4SpeedHidden.
  ///
  /// In en, this message translates to:
  /// **'The passage appears when you start.'**
  String get ob4SpeedHidden;

  /// No description provided for @ob4SpeedTooFast.
  ///
  /// In en, this message translates to:
  /// **'That was very quick. Did you read it all? Try once more at your usual pace.'**
  String get ob4SpeedTooFast;

  /// No description provided for @ob4SpeedStart.
  ///
  /// In en, this message translates to:
  /// **'Start reading'**
  String get ob4SpeedStart;

  /// No description provided for @ob4SpeedDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get ob4SpeedDone;

  /// No description provided for @ob4SpeedSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip this'**
  String get ob4SpeedSkip;

  /// No description provided for @ob4SpeedAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get ob4SpeedAgain;

  /// No description provided for @ob4SpeedUse.
  ///
  /// In en, this message translates to:
  /// **'Start Ka-Chaow at {wpm} wpm'**
  String ob4SpeedUse(int wpm);

  /// No description provided for @ob4SpeedResult.
  ///
  /// In en, this message translates to:
  /// **'You read about {wpm} words a minute'**
  String ob4SpeedResult(int wpm);

  /// No description provided for @ob4SpeedResultBody.
  ///
  /// In en, this message translates to:
  /// **'With no eye travel, Ka-Chaow usually feels easy a little faster, so we\'ll start you at {wpm} wpm. Change it any time.'**
  String ob4SpeedResultBody(int wpm);

  /// No description provided for @ob4CalibrationText.
  ///
  /// In en, this message translates to:
  /// **'The lighthouse keeper climbed the spiral stairs every evening at the same hour. He counted the steps out of habit, not because he needed to, and paused at the small window halfway up to look at the sea. Some nights it was calm and silver; some nights it threw itself against the rocks as if it had somewhere urgent to be. At the top he wound the clockwork, trimmed the wick and lit the great lamp. Then he sat with a book until morning, reading a few pages at a time and looking up, now and then, to make sure the light was still turning.'**
  String get ob4CalibrationText;

  /// No description provided for @ob4ReminderTitle.
  ///
  /// In en, this message translates to:
  /// **'A gentle daily nudge?'**
  String get ob4ReminderTitle;

  /// No description provided for @ob4ReminderBody.
  ///
  /// In en, this message translates to:
  /// **'One reminder a day to reach your {minutes}-minute goal. Nothing else, ever.'**
  String ob4ReminderBody(int minutes);

  /// No description provided for @ob4ReminderCta.
  ///
  /// In en, this message translates to:
  /// **'Remind me'**
  String get ob4ReminderCta;

  /// No description provided for @ob4ReminderDenied.
  ///
  /// In en, this message translates to:
  /// **'Notifications are off for Ka-Chaow. You can allow them in your device settings.'**
  String get ob4ReminderDenied;

  /// No description provided for @ob4ReminderNoteTitle.
  ///
  /// In en, this message translates to:
  /// **'Time to read'**
  String get ob4ReminderNoteTitle;

  /// No description provided for @ob4ReminderNoteBody.
  ///
  /// In en, this message translates to:
  /// **'{minutes} minutes today keeps your streak alive.'**
  String ob4ReminderNoteBody(int minutes);

  /// No description provided for @ob4ReminderRow.
  ///
  /// In en, this message translates to:
  /// **'Daily reminder'**
  String get ob4ReminderRow;

  /// No description provided for @ob4ReminderSheetLine.
  ///
  /// In en, this message translates to:
  /// **'Once a day, toward your goal'**
  String get ob4ReminderSheetLine;

  /// No description provided for @ob4ReminderSheetFoot.
  ///
  /// In en, this message translates to:
  /// **'Pick a time. Ka-Chaow never sends anything else.'**
  String get ob4ReminderSheetFoot;

  /// No description provided for @ob4AlmostEyebrow.
  ///
  /// In en, this message translates to:
  /// **'Almost there'**
  String get ob4AlmostEyebrow;

  /// No description provided for @ob4BookTitle.
  ///
  /// In en, this message translates to:
  /// **'Your first book'**
  String get ob4BookTitle;

  /// No description provided for @ob4BookBody.
  ///
  /// In en, this message translates to:
  /// **'Bring your own, or start with a short sampler of five classic fables.'**
  String get ob4BookBody;

  /// No description provided for @ob4BookSample.
  ///
  /// In en, this message translates to:
  /// **'Try the sample book'**
  String get ob4BookSample;

  /// No description provided for @ob4BookSampleLine.
  ///
  /// In en, this message translates to:
  /// **'Five Fables from Aesop · a few minutes'**
  String get ob4BookSampleLine;

  /// No description provided for @ob4BookImport.
  ///
  /// In en, this message translates to:
  /// **'Import a book'**
  String get ob4BookImport;

  /// No description provided for @ob4BookImportLine.
  ///
  /// In en, this message translates to:
  /// **'EPUB, PDF, Word, Markdown, text and more'**
  String get ob4BookImportLine;

  /// No description provided for @ob4BookAdding.
  ///
  /// In en, this message translates to:
  /// **'Adding to your library…'**
  String get ob4BookAdding;

  /// No description provided for @ob4BookAdded.
  ///
  /// In en, this message translates to:
  /// **'“{title}” is in your library'**
  String ob4BookAdded(String title);

  /// No description provided for @ob4BookLater.
  ///
  /// In en, this message translates to:
  /// **'I\'ll add one later'**
  String get ob4BookLater;

  /// No description provided for @ob4SampleTitle.
  ///
  /// In en, this message translates to:
  /// **'Five Fables from Aesop'**
  String get ob4SampleTitle;

  /// No description provided for @ob4SampleFailed.
  ///
  /// In en, this message translates to:
  /// **'The sample couldn\'t be added. Try importing a book instead.'**
  String get ob4SampleFailed;

  /// No description provided for @ob4OfferTitle.
  ///
  /// In en, this message translates to:
  /// **'New: a one-minute tour'**
  String get ob4OfferTitle;

  /// No description provided for @ob4OfferBody.
  ///
  /// In en, this message translates to:
  /// **'See the four ways to read and every page gesture, hands-on.'**
  String get ob4OfferBody;

  /// No description provided for @ob4OfferCta.
  ///
  /// In en, this message translates to:
  /// **'Take the tour'**
  String get ob4OfferCta;

  /// No description provided for @ob4ReplayTour.
  ///
  /// In en, this message translates to:
  /// **'Replay the tour'**
  String get ob4ReplayTour;

  /// No description provided for @ob4ReplayTourLine.
  ///
  /// In en, this message translates to:
  /// **'The four ways to read and the gestures'**
  String get ob4ReplayTourLine;

  /// No description provided for @ob4RedoPersonal.
  ///
  /// In en, this message translates to:
  /// **'Redo personalisation'**
  String get ob4RedoPersonal;

  /// No description provided for @ob4RedoPersonalLine.
  ///
  /// In en, this message translates to:
  /// **'Goal, favourite mode, look, speed'**
  String get ob4RedoPersonalLine;

  /// No description provided for @ob4PaywallHeadline.
  ///
  /// In en, this message translates to:
  /// **'Read more. Enjoy every listen.'**
  String get ob4PaywallHeadline;

  /// No description provided for @ob4PaywallSub.
  ///
  /// In en, this message translates to:
  /// **'Pro adds a monthly taste of Studio Voices, exports, your whole reading story and every font. Reading and every downloadable voice stay free.'**
  String get ob4PaywallSub;

  /// No description provided for @ob4WhatYouGet.
  ///
  /// In en, this message translates to:
  /// **'What you get'**
  String get ob4WhatYouGet;

  /// No description provided for @ob4FreeStaysFree.
  ///
  /// In en, this message translates to:
  /// **'Reading stays free: all four modes, Ka-Chaow speed reading included, plus imports, highlights and every downloadable voice.'**
  String get ob4FreeStaysFree;

  /// No description provided for @ob4BenefitElevenLabs.
  ///
  /// In en, this message translates to:
  /// **'Studio Voices'**
  String get ob4BenefitElevenLabs;

  /// No description provided for @ob4BenefitElevenLabsBody.
  ///
  /// In en, this message translates to:
  /// **'Listen to any book in voices that sound truly human. Pro includes a monthly preview, and Ultra brings hours of listening every month.'**
  String get ob4BenefitElevenLabsBody;

  /// No description provided for @ob4BenefitExport.
  ///
  /// In en, this message translates to:
  /// **'Export highlights'**
  String get ob4BenefitExport;

  /// No description provided for @ob4BenefitExportBody.
  ///
  /// In en, this message translates to:
  /// **'Save highlights and notes as Markdown, or send them to your favourite notes app.'**
  String get ob4BenefitExportBody;

  /// No description provided for @ob4BenefitStats.
  ///
  /// In en, this message translates to:
  /// **'Your whole reading story'**
  String get ob4BenefitStats;

  /// No description provided for @ob4BenefitStatsBody.
  ///
  /// In en, this message translates to:
  /// **'See where your reading time goes, compare your weeks and watch yourself improve. Today, the last 7 days and your streak are always free.'**
  String get ob4BenefitStatsBody;

  /// No description provided for @ob4BenefitType.
  ///
  /// In en, this message translates to:
  /// **'All 10 fonts and page colours'**
  String get ob4BenefitType;

  /// No description provided for @ob4BenefitTypeBody.
  ///
  /// In en, this message translates to:
  /// **'4 fonts are free, including OpenDyslexic and Atkinson. Pro adds 6 more, plus the Ivory, Calm and Gray pages.'**
  String get ob4BenefitTypeBody;

  /// No description provided for @ob4BenefitCollections.
  ///
  /// In en, this message translates to:
  /// **'Unlimited collections'**
  String get ob4BenefitCollections;

  /// No description provided for @ob4BenefitCollectionsBody.
  ///
  /// In en, this message translates to:
  /// **'Organise your library beyond {count} shelves.'**
  String ob4BenefitCollectionsBody(int count);

  /// No description provided for @ob4HeadlineElevenLabs.
  ///
  /// In en, this message translates to:
  /// **'Hear every book in a voice that sounds human'**
  String get ob4HeadlineElevenLabs;

  /// No description provided for @ob4HeadlineExport.
  ///
  /// In en, this message translates to:
  /// **'Take your highlights anywhere'**
  String get ob4HeadlineExport;

  /// No description provided for @ob4HeadlineStats.
  ///
  /// In en, this message translates to:
  /// **'See your whole reading story'**
  String get ob4HeadlineStats;

  /// No description provided for @ob4HeadlineType.
  ///
  /// In en, this message translates to:
  /// **'Every font, every page'**
  String get ob4HeadlineType;

  /// No description provided for @ob4HeadlineCollections.
  ///
  /// In en, this message translates to:
  /// **'Shelves without limits'**
  String get ob4HeadlineCollections;

  /// No description provided for @ob4PlanMonthly.
  ///
  /// In en, this message translates to:
  /// **'Monthly'**
  String get ob4PlanMonthly;

  /// No description provided for @ob4PlanYearly.
  ///
  /// In en, this message translates to:
  /// **'Yearly'**
  String get ob4PlanYearly;

  /// No description provided for @ob4PlanLifetime.
  ///
  /// In en, this message translates to:
  /// **'Lifetime'**
  String get ob4PlanLifetime;

  /// No description provided for @ob4PerMonth.
  ///
  /// In en, this message translates to:
  /// **'per month'**
  String get ob4PerMonth;

  /// No description provided for @ob4PerYear.
  ///
  /// In en, this message translates to:
  /// **'per year'**
  String get ob4PerYear;

  /// No description provided for @ob4Once.
  ///
  /// In en, this message translates to:
  /// **'one time'**
  String get ob4Once;

  /// No description provided for @ob4PerMonthEquivalent.
  ///
  /// In en, this message translates to:
  /// **'{price} a month, billed yearly'**
  String ob4PerMonthEquivalent(String price);

  /// No description provided for @ob4MonthlyLine.
  ///
  /// In en, this message translates to:
  /// **'Cancel any time.'**
  String get ob4MonthlyLine;

  /// No description provided for @ob4LifetimeLine.
  ///
  /// In en, this message translates to:
  /// **'Pay once and keep every on-device Pro feature for good.'**
  String get ob4LifetimeLine;

  /// No description provided for @ob4Save.
  ///
  /// In en, this message translates to:
  /// **'Save {percent}%'**
  String ob4Save(int percent);

  /// No description provided for @ob4TrialBadge.
  ///
  /// In en, this message translates to:
  /// **'{days}-day free trial'**
  String ob4TrialBadge(int days);

  /// No description provided for @ob4IntroBadge.
  ///
  /// In en, this message translates to:
  /// **'Intro offer'**
  String get ob4IntroBadge;

  /// No description provided for @ob4CtaTrial.
  ///
  /// In en, this message translates to:
  /// **'Start {days}-day free trial'**
  String ob4CtaTrial(int days);

  /// No description provided for @ob4CtaSubscribe.
  ///
  /// In en, this message translates to:
  /// **'Subscribe'**
  String get ob4CtaSubscribe;

  /// No description provided for @ob4CtaLifetime.
  ///
  /// In en, this message translates to:
  /// **'Pay once, get Pro'**
  String get ob4CtaLifetime;

  /// No description provided for @ob4ContinueFree.
  ///
  /// In en, this message translates to:
  /// **'Continue with the free app'**
  String get ob4ContinueFree;

  /// No description provided for @ob4TermsTrial.
  ///
  /// In en, this message translates to:
  /// **'{days} days free, then {price} {period}. Your subscription renews automatically until you cancel. Cancel in {store} at least 24 hours before the trial ends and you won\'t be charged.'**
  String ob4TermsTrial(int days, String price, String period, String store);

  /// No description provided for @ob4TermsIntro.
  ///
  /// In en, this message translates to:
  /// **'{introPrice} for the first {days} days, then {price} {period}. Your subscription renews automatically until you cancel. To avoid the next charge, cancel in {store} at least 24 hours before it renews.'**
  String ob4TermsIntro(
    String introPrice,
    int days,
    String price,
    String period,
    String store,
  );

  /// No description provided for @ob4TermsRenew.
  ///
  /// In en, this message translates to:
  /// **'{price} {period}. Your subscription renews automatically until you cancel. To avoid the next charge, cancel in {store} at least 24 hours before it renews.'**
  String ob4TermsRenew(String price, String period, String store);

  /// No description provided for @ob4TermsLifetime.
  ///
  /// In en, this message translates to:
  /// **'A single payment of {price}. There\'s no subscription and nothing renews. Every on-device Pro feature stays yours for good. While we offer it, you also get a monthly Studio Voices preview. For hours of Studio Voices every month, choose Ultra.'**
  String ob4TermsLifetime(String price);

  /// No description provided for @ob4StoreApple.
  ///
  /// In en, this message translates to:
  /// **'your App Store settings'**
  String get ob4StoreApple;

  /// No description provided for @ob4StoreGoogle.
  ///
  /// In en, this message translates to:
  /// **'Google Play'**
  String get ob4StoreGoogle;

  /// No description provided for @ob4StoreGeneric.
  ///
  /// In en, this message translates to:
  /// **'your store settings'**
  String get ob4StoreGeneric;

  /// No description provided for @ob4Restore.
  ///
  /// In en, this message translates to:
  /// **'Restore purchases'**
  String get ob4Restore;

  /// No description provided for @ob4Restoring.
  ///
  /// In en, this message translates to:
  /// **'Restoring…'**
  String get ob4Restoring;

  /// No description provided for @ob4RestoreLine.
  ///
  /// In en, this message translates to:
  /// **'Bought Pro before? Restore it here.'**
  String get ob4RestoreLine;

  /// No description provided for @ob4RestoreDone.
  ///
  /// In en, this message translates to:
  /// **'Pro restored. Welcome back!'**
  String get ob4RestoreDone;

  /// No description provided for @ob4RestoreNothing.
  ///
  /// In en, this message translates to:
  /// **'No previous Pro purchase was found for this account.'**
  String get ob4RestoreNothing;

  /// No description provided for @ob4RestoreFailed.
  ///
  /// In en, this message translates to:
  /// **'Restoring didn\'t work. Please try again.'**
  String get ob4RestoreFailed;

  /// No description provided for @ob4Terms.
  ///
  /// In en, this message translates to:
  /// **'Terms of Use'**
  String get ob4Terms;

  /// No description provided for @ob4Privacy.
  ///
  /// In en, this message translates to:
  /// **'Privacy Policy'**
  String get ob4Privacy;

  /// No description provided for @ob4LinkFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open the link.'**
  String get ob4LinkFailed;

  /// No description provided for @ob4Retry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get ob4Retry;

  /// No description provided for @ob4Working.
  ///
  /// In en, this message translates to:
  /// **'Working…'**
  String get ob4Working;

  /// No description provided for @ob4LoadingPlans.
  ///
  /// In en, this message translates to:
  /// **'Loading plans'**
  String get ob4LoadingPlans;

  /// No description provided for @ob4StoreUnavailableTitle.
  ///
  /// In en, this message translates to:
  /// **'The store isn\'t available here'**
  String get ob4StoreUnavailableTitle;

  /// No description provided for @ob4StoreUnavailableBody.
  ///
  /// In en, this message translates to:
  /// **'Purchases can\'t be made on this device right now. Everything in the free app keeps working.'**
  String get ob4StoreUnavailableBody;

  /// No description provided for @ob4StoreUnavailableShort.
  ///
  /// In en, this message translates to:
  /// **'The store isn\'t available on this device.'**
  String get ob4StoreUnavailableShort;

  /// No description provided for @ob4StoreErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t reach the store'**
  String get ob4StoreErrorTitle;

  /// No description provided for @ob4StoreErrorBody.
  ///
  /// In en, this message translates to:
  /// **'Check your connection and try again.'**
  String get ob4StoreErrorBody;

  /// No description provided for @ob4StoreEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'No plans are available right now. Please try again in a moment.'**
  String get ob4StoreEmptyBody;

  /// No description provided for @ob4PurchasePending.
  ///
  /// In en, this message translates to:
  /// **'Your purchase is waiting for approval. Pro unlocks as soon as it\'s approved.'**
  String get ob4PurchasePending;

  /// No description provided for @ob4PurchaseOwned.
  ///
  /// In en, this message translates to:
  /// **'You already own Pro. Restoring it…'**
  String get ob4PurchaseOwned;

  /// No description provided for @ob4PurchaseNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'Purchases are turned off on this device.'**
  String get ob4PurchaseNotAllowed;

  /// No description provided for @ob4PurchaseNetwork.
  ///
  /// In en, this message translates to:
  /// **'No connection to the store. Check your internet and try again.'**
  String get ob4PurchaseNetwork;

  /// No description provided for @ob4PurchaseFailed.
  ///
  /// In en, this message translates to:
  /// **'The purchase didn\'t go through. You haven\'t been charged.'**
  String get ob4PurchaseFailed;

  /// No description provided for @ob4WelcomePro.
  ///
  /// In en, this message translates to:
  /// **'Welcome to Pro'**
  String get ob4WelcomePro;

  /// No description provided for @ob4AlreadyPro.
  ///
  /// In en, this message translates to:
  /// **'You\'re Pro'**
  String get ob4AlreadyPro;

  /// No description provided for @ob4WelcomeProBody.
  ///
  /// In en, this message translates to:
  /// **'Every Pro feature is now yours. Thank you for supporting Ka-Chaow.'**
  String get ob4WelcomeProBody;

  /// No description provided for @ob4ProCardTitle.
  ///
  /// In en, this message translates to:
  /// **'Ka-Chaow Pro'**
  String get ob4ProCardTitle;

  /// No description provided for @ob4ProCardBody.
  ///
  /// In en, this message translates to:
  /// **'Try Studio Voices, export your highlights and see your whole reading story.'**
  String get ob4ProCardBody;

  /// No description provided for @ob4ProCardCta.
  ///
  /// In en, this message translates to:
  /// **'Try Pro'**
  String get ob4ProCardCta;

  /// No description provided for @ob4ProActive.
  ///
  /// In en, this message translates to:
  /// **'Ka-Chaow Pro is active'**
  String get ob4ProActive;

  /// No description provided for @ob4ProInactive.
  ///
  /// In en, this message translates to:
  /// **'You\'re on the free app'**
  String get ob4ProInactive;

  /// No description provided for @ob4ProDebugLine.
  ///
  /// In en, this message translates to:
  /// **'Forced on (developer)'**
  String get ob4ProDebugLine;

  /// No description provided for @ob4Renews.
  ///
  /// In en, this message translates to:
  /// **'{plan} · renews {date}'**
  String ob4Renews(String plan, String date);

  /// No description provided for @ob4Expires.
  ///
  /// In en, this message translates to:
  /// **'{plan} · ends {date}'**
  String ob4Expires(String plan, String date);

  /// No description provided for @ob4TrialEnds.
  ///
  /// In en, this message translates to:
  /// **'{plan} trial · ends {date}'**
  String ob4TrialEnds(String plan, String date);

  /// No description provided for @ob4SeePlans.
  ///
  /// In en, this message translates to:
  /// **'See plans'**
  String get ob4SeePlans;

  /// No description provided for @ob4Manage.
  ///
  /// In en, this message translates to:
  /// **'Manage subscription'**
  String get ob4Manage;

  /// No description provided for @ob4ManageLine.
  ///
  /// In en, this message translates to:
  /// **'Change your plan or cancel in the store.'**
  String get ob4ManageLine;

  /// No description provided for @ob4DevTitle.
  ///
  /// In en, this message translates to:
  /// **'Developer'**
  String get ob4DevTitle;

  /// No description provided for @ob4DevStore.
  ///
  /// In en, this message translates to:
  /// **'Store status: {status}'**
  String ob4DevStore(String status);

  /// No description provided for @ob4DevProDebug.
  ///
  /// In en, this message translates to:
  /// **'Pro (debug)'**
  String get ob4DevProDebug;

  /// No description provided for @ob4DevFollowStore.
  ///
  /// In en, this message translates to:
  /// **'Store'**
  String get ob4DevFollowStore;

  /// No description provided for @ob4DevForcePro.
  ///
  /// In en, this message translates to:
  /// **'Pro'**
  String get ob4DevForcePro;

  /// No description provided for @ob4DevForceFree.
  ///
  /// In en, this message translates to:
  /// **'Free'**
  String get ob4DevForceFree;

  /// No description provided for @ob4DevShowPaywall.
  ///
  /// In en, this message translates to:
  /// **'Show the paywall'**
  String get ob4DevShowPaywall;

  /// No description provided for @ob4DevResetOnboarding.
  ///
  /// In en, this message translates to:
  /// **'Reset onboarding'**
  String get ob4DevResetOnboarding;

  /// No description provided for @ob4DevResetDone.
  ///
  /// In en, this message translates to:
  /// **'Onboarding will show on the next launch.'**
  String get ob4DevResetDone;

  /// No description provided for @au4ChapterOf.
  ///
  /// In en, this message translates to:
  /// **'Chapter {current} of {total}'**
  String au4ChapterOf(int current, int total);

  /// No description provided for @au4Wpm.
  ///
  /// In en, this message translates to:
  /// **'{wpm} wpm'**
  String au4Wpm(int wpm);

  /// No description provided for @au4SleepIn.
  ///
  /// In en, this message translates to:
  /// **'Sleep in {minutes} min'**
  String au4SleepIn(int minutes);

  /// No description provided for @au4SleepAtChapterEnd.
  ///
  /// In en, this message translates to:
  /// **'Sleeps at chapter end'**
  String get au4SleepAtChapterEnd;

  /// No description provided for @au4SleepOff.
  ///
  /// In en, this message translates to:
  /// **'No sleep timer'**
  String get au4SleepOff;

  /// No description provided for @au4Play.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get au4Play;

  /// No description provided for @au4Pause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get au4Pause;

  /// No description provided for @au4SkipBack.
  ///
  /// In en, this message translates to:
  /// **'Back 15 seconds'**
  String get au4SkipBack;

  /// No description provided for @au4SkipForward.
  ///
  /// In en, this message translates to:
  /// **'Forward 15 seconds'**
  String get au4SkipForward;

  /// No description provided for @au4SleepMinus.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer minus 5 minutes'**
  String get au4SleepMinus;

  /// No description provided for @au4SleepPlus.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer plus 5 minutes'**
  String get au4SleepPlus;

  /// No description provided for @au4Speed.
  ///
  /// In en, this message translates to:
  /// **'Change speed'**
  String get au4Speed;

  /// No description provided for @au4Close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get au4Close;

  /// No description provided for @au4ChannelName.
  ///
  /// In en, this message translates to:
  /// **'Listening'**
  String get au4ChannelName;

  /// No description provided for @au4SleepTimer.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer'**
  String get au4SleepTimer;

  /// No description provided for @au4SleepFineTune.
  ///
  /// In en, this message translates to:
  /// **'Fine-tune'**
  String get au4SleepFineTune;

  /// No description provided for @au4SleepLeft.
  ///
  /// In en, this message translates to:
  /// **'{time} left'**
  String au4SleepLeft(String time);

  /// No description provided for @au4SleepAddMinutes.
  ///
  /// In en, this message translates to:
  /// **'+{minutes} min'**
  String au4SleepAddMinutes(int minutes);

  /// No description provided for @au4SleepRemoveMinutes.
  ///
  /// In en, this message translates to:
  /// **'−{minutes} min'**
  String au4SleepRemoveMinutes(int minutes);

  /// No description provided for @au4SleepLockScreenHint.
  ///
  /// In en, this message translates to:
  /// **'You can also adjust it from the lock screen.'**
  String get au4SleepLockScreenHint;

  /// No description provided for @vo4TierSystem.
  ///
  /// In en, this message translates to:
  /// **'Device voices'**
  String get vo4TierSystem;

  /// No description provided for @vo4TierSystemDesc.
  ///
  /// In en, this message translates to:
  /// **'Built into your device, always available.'**
  String get vo4TierSystemDesc;

  /// No description provided for @vo4TierNeural.
  ///
  /// In en, this message translates to:
  /// **'Neural voices'**
  String get vo4TierNeural;

  /// No description provided for @vo4TierNeuralDesc.
  ///
  /// In en, this message translates to:
  /// **'Natural on-device voices. Download once, then they work offline.'**
  String get vo4TierNeuralDesc;

  /// No description provided for @vo4TierAdvanced.
  ///
  /// In en, this message translates to:
  /// **'Advanced voices'**
  String get vo4TierAdvanced;

  /// No description provided for @vo4TierAdvancedDesc.
  ///
  /// In en, this message translates to:
  /// **'Larger on-device models with richer, more expressive reading. Offline and private.'**
  String get vo4TierAdvancedDesc;

  /// No description provided for @vo4TierCloud.
  ///
  /// In en, this message translates to:
  /// **'Studio Voices'**
  String get vo4TierCloud;

  /// No description provided for @vo4TierCloudDesc.
  ///
  /// In en, this message translates to:
  /// **'Voices that read like a professional narrator. Pro includes a monthly preview and Ultra a large monthly allowance. They need an internet connection.'**
  String get vo4TierCloudDesc;

  /// No description provided for @vo4BadgePro.
  ///
  /// In en, this message translates to:
  /// **'PRO'**
  String get vo4BadgePro;

  /// No description provided for @vo4BadgeFree.
  ///
  /// In en, this message translates to:
  /// **'FREE'**
  String get vo4BadgeFree;

  /// No description provided for @vo4QualityPersonal.
  ///
  /// In en, this message translates to:
  /// **'PERSONAL'**
  String get vo4QualityPersonal;

  /// No description provided for @vo4ShowAllVoices.
  ///
  /// In en, this message translates to:
  /// **'Show all {count} voices'**
  String vo4ShowAllVoices(int count);

  /// No description provided for @vo4ShowFewerVoices.
  ///
  /// In en, this message translates to:
  /// **'Show fewer'**
  String get vo4ShowFewerVoices;

  /// No description provided for @vo4BetterVoicesTitle.
  ///
  /// In en, this message translates to:
  /// **'Get better device voices'**
  String get vo4BetterVoicesTitle;

  /// No description provided for @vo4BetterVoicesIos.
  ///
  /// In en, this message translates to:
  /// **'Enhanced and Premium voices are free from Apple. In Settings, go to Accessibility › Spoken Content › Voices, pick a language and download one. It appears here automatically.'**
  String get vo4BetterVoicesIos;

  /// No description provided for @vo4BetterVoicesAndroid.
  ///
  /// In en, this message translates to:
  /// **'More natural voices can be installed in your device’s text-to-speech settings (Google › Install voice data).'**
  String get vo4BetterVoicesAndroid;

  /// No description provided for @vo4OpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open Settings'**
  String get vo4OpenSettings;

  /// No description provided for @vo4PersonalVoiceTitle.
  ///
  /// In en, this message translates to:
  /// **'Your Personal Voice'**
  String get vo4PersonalVoiceTitle;

  /// No description provided for @vo4PersonalVoiceDesc.
  ///
  /// In en, this message translates to:
  /// **'Let Ka-Chaow read in the voice you created on this device.'**
  String get vo4PersonalVoiceDesc;

  /// No description provided for @vo4PersonalVoiceAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get vo4PersonalVoiceAllow;

  /// No description provided for @vo4PersonalVoiceDenied.
  ///
  /// In en, this message translates to:
  /// **'Access is off. Turn on “Allow Apps to Request to Use” in Settings › Accessibility › Personal Voice.'**
  String get vo4PersonalVoiceDenied;

  /// No description provided for @vo4PersonalVoiceNone.
  ///
  /// In en, this message translates to:
  /// **'Allowed. Create a Personal Voice in Settings › Accessibility › Personal Voice and it will appear here.'**
  String get vo4PersonalVoiceNone;

  /// No description provided for @vo4ModelLanguages.
  ///
  /// In en, this message translates to:
  /// **'{languages} · {size} MB'**
  String vo4ModelLanguages(String languages, int size);

  /// No description provided for @vo4LangEnTr.
  ///
  /// In en, this message translates to:
  /// **'English, Turkish + 29 more'**
  String get vo4LangEnTr;

  /// No description provided for @vo4LangEn.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get vo4LangEn;

  /// No description provided for @vo4DownloadModel.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get vo4DownloadModel;

  /// No description provided for @vo4ResumeDownload.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get vo4ResumeDownload;

  /// No description provided for @vo4PauseDownload.
  ///
  /// In en, this message translates to:
  /// **'Pause download'**
  String get vo4PauseDownload;

  /// No description provided for @vo4Paused.
  ///
  /// In en, this message translates to:
  /// **'Paused at {percent}%'**
  String vo4Paused(String percent);

  /// No description provided for @vo4Downloading.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total} MB'**
  String vo4Downloading(int done, int total);

  /// No description provided for @vo4Unpacking.
  ///
  /// In en, this message translates to:
  /// **'Unpacking…'**
  String get vo4Unpacking;

  /// No description provided for @vo4DeleteModelTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this model?'**
  String get vo4DeleteModelTitle;

  /// No description provided for @vo4DeleteModelMessage.
  ///
  /// In en, this message translates to:
  /// **'Its voices will stop working until you download it again.'**
  String get vo4DeleteModelMessage;

  /// No description provided for @vo4DownloadFirst.
  ///
  /// In en, this message translates to:
  /// **'Download the model to use this voice'**
  String get vo4DownloadFirst;

  /// No description provided for @vo4AccentUs.
  ///
  /// In en, this message translates to:
  /// **'American'**
  String get vo4AccentUs;

  /// No description provided for @vo4AccentGb.
  ///
  /// In en, this message translates to:
  /// **'British'**
  String get vo4AccentGb;

  /// No description provided for @vo4Female.
  ///
  /// In en, this message translates to:
  /// **'Female'**
  String get vo4Female;

  /// No description provided for @vo4Male.
  ///
  /// In en, this message translates to:
  /// **'Male'**
  String get vo4Male;

  /// No description provided for @vo4CloudAllowance.
  ///
  /// In en, this message translates to:
  /// **'Monthly allowance'**
  String get vo4CloudAllowance;

  /// No description provided for @vo4CloudAllowanceUnknown.
  ///
  /// In en, this message translates to:
  /// **'Shown here once you’re online'**
  String get vo4CloudAllowanceUnknown;

  /// No description provided for @vo4CloudGetPro.
  ///
  /// In en, this message translates to:
  /// **'Get Pro'**
  String get vo4CloudGetPro;

  /// No description provided for @vo4ErrNotPro.
  ///
  /// In en, this message translates to:
  /// **'Studio Voices come with Ka-Chaow Pro. Until then, narration uses the device voice.'**
  String get vo4ErrNotPro;

  /// No description provided for @vo4ErrQuotaReset.
  ///
  /// In en, this message translates to:
  /// **'You’ve used this month’s Studio Voices allowance. Narration continues with the device voice until it renews on {date}.'**
  String vo4ErrQuotaReset(String date);

  /// No description provided for @vo4ErrUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Studio Voices can’t be used on this device right now. Narration continues with the device voice.'**
  String get vo4ErrUnavailable;

  /// No description provided for @vo4CloudVoicesLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading voices…'**
  String get vo4CloudVoicesLoading;

  /// No description provided for @vo4CloudNoVoices.
  ///
  /// In en, this message translates to:
  /// **'Studio Voices aren’t available right now. Please try again a little later.'**
  String get vo4CloudNoVoices;

  /// No description provided for @vo4CloudPausedTitle.
  ///
  /// In en, this message translates to:
  /// **'Studio Voices are taking a short break'**
  String get vo4CloudPausedTitle;

  /// No description provided for @vo4CloudPausedBody.
  ///
  /// In en, this message translates to:
  /// **'They’ll be back shortly. Meanwhile, you can listen with any other voice on this page.'**
  String get vo4CloudPausedBody;

  /// No description provided for @vo4CloudPrivacy.
  ///
  /// In en, this message translates to:
  /// **'With a Studio Voice, the sentences being read are sent to our server and to our voice partner, which turns them into audio. Nothing else from your library is shared.'**
  String get vo4CloudPrivacy;

  /// No description provided for @vo4CloudRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get vo4CloudRetry;

  /// No description provided for @vo4CloudClearCache.
  ///
  /// In en, this message translates to:
  /// **'Clear saved audio'**
  String get vo4CloudClearCache;

  /// No description provided for @vo4CloudCacheSize.
  ///
  /// In en, this message translates to:
  /// **'{size} MB saved for replay'**
  String vo4CloudCacheSize(String size);

  /// No description provided for @vo4ErrQuota.
  ///
  /// In en, this message translates to:
  /// **'You’ve used this month’s Studio Voices allowance. Narration continues with the device voice until it renews.'**
  String get vo4ErrQuota;

  /// No description provided for @vo4ErrRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Studio Voices are busy right now. Narration continues with the device voice and tries again shortly.'**
  String get vo4ErrRateLimited;

  /// No description provided for @vo4ErrVoiceMissing.
  ///
  /// In en, this message translates to:
  /// **'This voice isn’t offered anymore. Please pick another one.'**
  String get vo4ErrVoiceMissing;

  /// No description provided for @vo4ErrOffline.
  ///
  /// In en, this message translates to:
  /// **'You’re offline. Narration uses the device voice until you reconnect.'**
  String get vo4ErrOffline;

  /// No description provided for @vo4ErrServer.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong with Studio Voices. Narration continues with the device voice for now.'**
  String get vo4ErrServer;

  /// No description provided for @vo4FallbackNote.
  ///
  /// In en, this message translates to:
  /// **'Narrating with the device voice'**
  String get vo4FallbackNote;

  /// No description provided for @vo4SampleUnavailable.
  ///
  /// In en, this message translates to:
  /// **'No sample for this voice'**
  String get vo4SampleUnavailable;

  /// No description provided for @vo4LangTr.
  ///
  /// In en, this message translates to:
  /// **'Turkish'**
  String get vo4LangTr;

  /// No description provided for @vo4VoiceSize.
  ///
  /// In en, this message translates to:
  /// **'{language} · {size} MB'**
  String vo4VoiceSize(String language, int size);

  /// No description provided for @dupSimilarTitle.
  ///
  /// In en, this message translates to:
  /// **'Looks like a book you have'**
  String get dupSimilarTitle;

  /// No description provided for @dupExactBody.
  ///
  /// In en, this message translates to:
  /// **'This is the exact same file you imported before.'**
  String get dupExactBody;

  /// No description provided for @dupSimilarBody.
  ///
  /// In en, this message translates to:
  /// **'A book with the same title and length is already in your library — most likely another copy or edition of it.'**
  String get dupSimilarBody;

  /// No description provided for @dupInLibrary.
  ///
  /// In en, this message translates to:
  /// **'In your library'**
  String get dupInLibrary;

  /// No description provided for @dupPercentRead.
  ///
  /// In en, this message translates to:
  /// **'{percent}% read'**
  String dupPercentRead(int percent);

  /// No description provided for @dupNotStarted.
  ///
  /// In en, this message translates to:
  /// **'Not started'**
  String get dupNotStarted;

  /// No description provided for @dupLastOpened.
  ///
  /// In en, this message translates to:
  /// **'Last opened {date}'**
  String dupLastOpened(String date);

  /// No description provided for @dupAdded.
  ///
  /// In en, this message translates to:
  /// **'Added {date}'**
  String dupAdded(String date);

  /// No description provided for @dupOpenExisting.
  ///
  /// In en, this message translates to:
  /// **'Open existing'**
  String get dupOpenExisting;

  /// No description provided for @dupOpenExistingSub.
  ///
  /// In en, this message translates to:
  /// **'Pick up where you left off'**
  String get dupOpenExistingSub;

  /// No description provided for @dupReplace.
  ///
  /// In en, this message translates to:
  /// **'Replace'**
  String get dupReplace;

  /// No description provided for @dupReplaceSubExact.
  ///
  /// In en, this message translates to:
  /// **'Import the file again; keep your place, bookmarks and highlights'**
  String get dupReplaceSubExact;

  /// No description provided for @dupReplaceSubSimilar.
  ///
  /// In en, this message translates to:
  /// **'Use the new file instead; keep your place, bookmarks and highlights'**
  String get dupReplaceSubSimilar;

  /// No description provided for @dupKeepBoth.
  ///
  /// In en, this message translates to:
  /// **'Keep both'**
  String get dupKeepBoth;

  /// No description provided for @dupKeepBothSub.
  ///
  /// In en, this message translates to:
  /// **'Add this one as a separate copy'**
  String get dupKeepBothSub;

  /// No description provided for @dupChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking your library…'**
  String get dupChecking;

  /// No description provided for @dupReplacing.
  ///
  /// In en, this message translates to:
  /// **'Replacing…'**
  String get dupReplacing;

  /// No description provided for @dupReplacedKept.
  ///
  /// In en, this message translates to:
  /// **'“{title}” replaced — your place and notes were kept'**
  String dupReplacedKept(String title);

  /// No description provided for @dupReplacedApprox.
  ///
  /// In en, this message translates to:
  /// **'“{title}” replaced — your place was moved to the closest spot in the new text'**
  String dupReplacedApprox(String title);

  /// No description provided for @dupBatchTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 book is already in your library} other{{count} books are already in your library}}'**
  String dupBatchTitle(int count);

  /// No description provided for @dupBatchBody.
  ///
  /// In en, this message translates to:
  /// **'They were skipped. Tap one to review it.'**
  String get dupBatchBody;

  /// No description provided for @dupBatchAdded.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No new books were added.} =1{1 new book was added.} other{{count} new books were added.}}'**
  String dupBatchAdded(int count);

  /// No description provided for @dupBatchFailed.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 file couldn\'t be read.} other{{count} files couldn\'t be read.}}'**
  String dupBatchFailed(int count);

  /// No description provided for @dupSameFile.
  ///
  /// In en, this message translates to:
  /// **'Same file'**
  String get dupSameFile;

  /// No description provided for @dupLooksSame.
  ///
  /// In en, this message translates to:
  /// **'Looks like the same book'**
  String get dupLooksSame;

  /// No description provided for @dupBatchChecking.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Checking 1 file…} other{Checking {count} files…}}'**
  String dupBatchChecking(int count);

  /// No description provided for @dupBatchStep.
  ///
  /// In en, this message translates to:
  /// **'Book {done} of {total}'**
  String dupBatchStep(int done, int total);

  /// No description provided for @dupBatchAddedToast.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 book added to library} other{{count} books added to library}}'**
  String dupBatchAddedToast(int count);

  /// No description provided for @lgmStatusLabel.
  ///
  /// In en, this message translates to:
  /// **'Line Guide:'**
  String get lgmStatusLabel;

  /// No description provided for @lgmStatusOn.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get lgmStatusOn;

  /// No description provided for @lgmStatusHint.
  ///
  /// In en, this message translates to:
  /// **'Shows the Line Guide options'**
  String get lgmStatusHint;

  /// No description provided for @lgmTitle.
  ///
  /// In en, this message translates to:
  /// **'Line Guide'**
  String get lgmTitle;

  /// No description provided for @lgmCollapse.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get lgmCollapse;

  /// No description provided for @lgmDimming.
  ///
  /// In en, this message translates to:
  /// **'Background Dimming'**
  String get lgmDimming;

  /// No description provided for @lgmDimHigh.
  ///
  /// In en, this message translates to:
  /// **'High'**
  String get lgmDimHigh;

  /// No description provided for @lgmDimMedium.
  ///
  /// In en, this message translates to:
  /// **'Medium'**
  String get lgmDimMedium;

  /// No description provided for @lgmDimLow.
  ///
  /// In en, this message translates to:
  /// **'Low'**
  String get lgmDimLow;

  /// No description provided for @lgmDimNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get lgmDimNone;

  /// No description provided for @lgmTurnOff.
  ///
  /// In en, this message translates to:
  /// **'Turn Off Line Guide'**
  String get lgmTurnOff;

  /// No description provided for @lgmMoreSettings.
  ///
  /// In en, this message translates to:
  /// **'More settings'**
  String get lgmMoreSettings;

  /// Toast when another app sends a file the importer can't read.
  ///
  /// In en, this message translates to:
  /// **'“{name}” isn’t a format Ka-Chaow can read. Try EPUB, PDF, Word, plain text, Markdown, HTML, RTF, ODT, FB2, MOBI or AZW3 files.'**
  String incomingUnsupported(String name);

  /// No description provided for @incomingUnsupportedMany.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 file isn’t in a format Ka-Chaow can read.} other{{count} files aren’t in a format Ka-Chaow can read.}}'**
  String incomingUnsupportedMany(int count);

  /// No description provided for @incomingUnreadable.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t read “{name}”. Try sending it again.'**
  String incomingUnreadable(String name);

  /// Accessibility label for a picture in a book that has no description of its own.
  ///
  /// In en, this message translates to:
  /// **'Illustration'**
  String get figureLabel;

  /// Accessibility hint on a book picture: tapping shows it full screen to zoom.
  ///
  /// In en, this message translates to:
  /// **'Opens the picture full screen'**
  String get figureOpenHint;

  /// Tooltip of the button that closes the full-screen picture viewer.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get figureClose;

  /// Shown under a voice when its downloaded file failed the integrity check and was deleted.
  ///
  /// In en, this message translates to:
  /// **'The download arrived damaged, so we removed it. Please try again.'**
  String get vinfraDownloadDamaged;

  /// Title while a short test measures how fast an on-device voice model runs.
  ///
  /// In en, this message translates to:
  /// **'Checking this device…'**
  String get vinfraSpeedChecking;

  /// No description provided for @vinfraSpeedCheckingBody.
  ///
  /// In en, this message translates to:
  /// **'Reading a short test sentence to see how smoothly {model} runs here.'**
  String vinfraSpeedCheckingBody(String model);

  /// No description provided for @vinfraSpeedGreat.
  ///
  /// In en, this message translates to:
  /// **'Runs great on this device'**
  String get vinfraSpeedGreat;

  /// No description provided for @vinfraSpeedGreatBody.
  ///
  /// In en, this message translates to:
  /// **'Reads smoothly with room to spare, even at faster speeds.'**
  String get vinfraSpeedGreatBody;

  /// No description provided for @vinfraSpeedOk.
  ///
  /// In en, this message translates to:
  /// **'Runs well on this device'**
  String get vinfraSpeedOk;

  /// No description provided for @vinfraSpeedOkBody.
  ///
  /// In en, this message translates to:
  /// **'Keeps up at a normal pace. At very fast speeds you may hear short pauses.'**
  String get vinfraSpeedOkBody;

  /// No description provided for @vinfraSpeedTooSlow.
  ///
  /// In en, this message translates to:
  /// **'Too slow for this device'**
  String get vinfraSpeedTooSlow;

  /// Gentle warning; {other} is another voice model that ran well on this device.
  ///
  /// In en, this message translates to:
  /// **'{model} needs more power than this device has, so you’d hear pauses between sentences. {other} will sound smoother here.'**
  String vinfraSpeedTooSlowTryModel(String model, String other);

  /// No description provided for @vinfraSpeedTooSlowTryNeural.
  ///
  /// In en, this message translates to:
  /// **'{model} needs more power than this device has, so you’d hear pauses between sentences. Neural voices will sound smoother here.'**
  String vinfraSpeedTooSlowTryNeural(String model);

  /// No description provided for @vinfraSpeedUnknown.
  ///
  /// In en, this message translates to:
  /// **'How smooth is it here?'**
  String get vinfraSpeedUnknown;

  /// No description provided for @vinfraSpeedUnknownBody.
  ///
  /// In en, this message translates to:
  /// **'A quick test shows how well {model} keeps up on this device.'**
  String vinfraSpeedUnknownBody(String model);

  /// No description provided for @vinfraSpeedFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t check this device'**
  String get vinfraSpeedFailed;

  /// No description provided for @vinfraSpeedFailedBody.
  ///
  /// In en, this message translates to:
  /// **'Something got in the way. Try again in a moment.'**
  String get vinfraSpeedFailedBody;

  /// Button that runs the device speed test for a voice model.
  ///
  /// In en, this message translates to:
  /// **'Check speed'**
  String get vinfraSpeedCheckAction;

  /// No description provided for @vinfraSpeedCheckAgain.
  ///
  /// In en, this message translates to:
  /// **'Check again'**
  String get vinfraSpeedCheckAgain;

  /// No description provided for @vinfraKokoroHeadsUp.
  ///
  /// In en, this message translates to:
  /// **'Needs a fast device'**
  String get vinfraKokoroHeadsUp;

  /// No description provided for @vinfraKokoroHeadsUpBody.
  ///
  /// In en, this message translates to:
  /// **'Kokoro is demanding and runs slowly on many phones. We’ll check yours as soon as it downloads.'**
  String get vinfraKokoroHeadsUpBody;

  /// Notebook export menu: share highlights as plain text (for Notes and similar apps).
  ///
  /// In en, this message translates to:
  /// **'Share as text'**
  String get hxShareText;

  /// Notebook export menu: export highlights as a CSV spreadsheet file.
  ///
  /// In en, this message translates to:
  /// **'Export as CSV'**
  String get hxCsv;

  /// Notebook export menu: write a Markdown note into the user's Obsidian folder.
  ///
  /// In en, this message translates to:
  /// **'Save to Obsidian'**
  String get hxObsidian;

  /// Notebook export menu: send highlights to the user's Readwise account.
  ///
  /// In en, this message translates to:
  /// **'Send to Readwise'**
  String get hxReadwise;

  /// Label before a highlight's note in the plain-text export ("Note: …").
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get hxNotePrefix;

  /// Author line in the plain-text export.
  ///
  /// In en, this message translates to:
  /// **'by {author}'**
  String hxByAuthor(String author);

  /// Toast after the Obsidian note was written; folder is the chosen folder's name.
  ///
  /// In en, this message translates to:
  /// **'Saved to {folder}'**
  String hxObsidianSaved(String folder);

  /// Toast when the remembered Obsidian folder was moved, deleted or its permission revoked.
  ///
  /// In en, this message translates to:
  /// **'That folder can\'t be reached anymore. Choose it again.'**
  String get hxObsidianLost;

  /// Toast when writing the Obsidian note failed.
  ///
  /// In en, this message translates to:
  /// **'The note couldn\'t be saved. Try again.'**
  String get hxObsidianFailed;

  /// Progress card while highlights upload to Readwise.
  ///
  /// In en, this message translates to:
  /// **'Sending to Readwise…'**
  String get hxSending;

  /// Toast after highlights were sent to Readwise.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 highlight sent to Readwise} other{{count} highlights sent to Readwise}}'**
  String hxReadwiseSent(int count);

  /// Toast when every highlight was already sent and nothing changed.
  ///
  /// In en, this message translates to:
  /// **'Readwise already has all of these'**
  String get hxReadwiseUpToDate;

  /// Toast when no Readwise token is saved; has a Connect action.
  ///
  /// In en, this message translates to:
  /// **'Connect Readwise first to send highlights'**
  String get hxReadwiseNotConnected;

  /// Toast when the saved Readwise token was refused.
  ///
  /// In en, this message translates to:
  /// **'Readwise didn\'t accept your token. Check it in Settings.'**
  String get hxReadwiseBadToken;

  /// Toast when Readwise rate-limits the upload.
  ///
  /// In en, this message translates to:
  /// **'Readwise is busy right now. Try again in a minute.'**
  String get hxReadwiseRateLimited;

  /// Toast when an export needs the internet and there is none.
  ///
  /// In en, this message translates to:
  /// **'No connection. Try again when you\'re online.'**
  String get hxOffline;

  /// Toast for an unexpected Readwise error.
  ///
  /// In en, this message translates to:
  /// **'Readwise couldn\'t take the highlights just now. Try again later.'**
  String get hxReadwiseServer;

  /// Button / toast action to connect Readwise.
  ///
  /// In en, this message translates to:
  /// **'Connect'**
  String get hxConnect;

  /// Settings row that opens the highlights export settings.
  ///
  /// In en, this message translates to:
  /// **'Highlights export'**
  String get hxSettingsRow;

  /// Description under the highlights export settings row.
  ///
  /// In en, this message translates to:
  /// **'Readwise and Obsidian'**
  String get hxSettingsRowDesc;

  /// Title of the highlights export settings page.
  ///
  /// In en, this message translates to:
  /// **'Highlights export'**
  String get hxSettingsTitle;

  /// Intro line of the highlights export settings page.
  ///
  /// In en, this message translates to:
  /// **'Send your highlights and notes to the apps you keep them in.'**
  String get hxSettingsIntro;

  /// Readwise section: label of the connection status row.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get hxReadwiseStatus;

  /// Readwise status: a token is saved.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get hxReadwiseConnected;

  /// Readwise status: no token saved.
  ///
  /// In en, this message translates to:
  /// **'Not connected'**
  String get hxReadwiseNotConnectedShort;

  /// Row / dialog title to paste a Readwise access token.
  ///
  /// In en, this message translates to:
  /// **'Add access token'**
  String get hxReadwiseAddToken;

  /// Hint in the Readwise token field.
  ///
  /// In en, this message translates to:
  /// **'Paste your token'**
  String get hxReadwiseTokenHint;

  /// Row that opens the Readwise access token page.
  ///
  /// In en, this message translates to:
  /// **'Get your token'**
  String get hxReadwiseGetToken;

  /// Footer of the Readwise section.
  ///
  /// In en, this message translates to:
  /// **'Your token is on readwise.io/access_token. It\'s kept in this device\'s keychain, and each highlight is sent only once unless you change it.'**
  String get hxReadwiseHelp;

  /// Progress card while the Readwise token is checked.
  ///
  /// In en, this message translates to:
  /// **'Checking your token…'**
  String get hxReadwiseVerifying;

  /// Toast after a valid Readwise token was saved.
  ///
  /// In en, this message translates to:
  /// **'Readwise connected'**
  String get hxReadwiseTokenSaved;

  /// Toast when the pasted Readwise token was refused.
  ///
  /// In en, this message translates to:
  /// **'That token didn\'t work. Copy it again from Readwise.'**
  String get hxReadwiseTokenInvalid;

  /// Toast when the keychain refused to store the token.
  ///
  /// In en, this message translates to:
  /// **'The token couldn\'t be saved on this device.'**
  String get hxReadwiseSaveFailed;

  /// Row that removes the saved Readwise token.
  ///
  /// In en, this message translates to:
  /// **'Disconnect'**
  String get hxReadwiseDisconnect;

  /// Toast after the Readwise token was removed.
  ///
  /// In en, this message translates to:
  /// **'Readwise disconnected'**
  String get hxReadwiseDisconnected;

  /// Obsidian section: the export folder row label.
  ///
  /// In en, this message translates to:
  /// **'Folder'**
  String get hxObsidianFolder;

  /// Obsidian folder value when none is chosen.
  ///
  /// In en, this message translates to:
  /// **'Not chosen'**
  String get hxObsidianNoFolderSet;

  /// Row that opens the folder picker for Obsidian exports.
  ///
  /// In en, this message translates to:
  /// **'Choose folder'**
  String get hxObsidianChoose;

  /// Row showing the chosen Obsidian folder; tapping changes it.
  ///
  /// In en, this message translates to:
  /// **'Folder'**
  String get hxObsidianChange;

  /// Row that forgets the Obsidian export folder.
  ///
  /// In en, this message translates to:
  /// **'Forget folder'**
  String get hxObsidianForget;

  /// Footer of the Obsidian section.
  ///
  /// In en, this message translates to:
  /// **'Pick your vault or a folder inside it. Each book becomes one note, updated every time you export it.'**
  String get hxObsidianHelp;

  /// Footer of the Obsidian section where folders can't be remembered.
  ///
  /// In en, this message translates to:
  /// **'On this device the note is shared as a Markdown file. Save it into your vault from the share sheet.'**
  String get hxObsidianUnsupported;

  /// Obsidian folder value where the note is shared as a file instead.
  ///
  /// In en, this message translates to:
  /// **'Share sheet'**
  String get hxObsidianShareFallback;

  /// Import menu: pick a book file.
  ///
  /// In en, this message translates to:
  /// **'Choose a file'**
  String get webImportChooseFile;

  /// Import menu: add an article from a link.
  ///
  /// In en, this message translates to:
  /// **'Add a web article'**
  String get webImportAddLink;

  /// Title of the paste-a-link dialog.
  ///
  /// In en, this message translates to:
  /// **'Add a web article'**
  String get webLinkDialogTitle;

  /// Hint in the link field.
  ///
  /// In en, this message translates to:
  /// **'Paste a link'**
  String get webLinkDialogHint;

  /// Confirm button of the link dialog.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get webLinkDialogAction;

  /// Toast when the pasted text has no link.
  ///
  /// In en, this message translates to:
  /// **'That doesn’t look like a web link.'**
  String get webLinkInvalid;

  /// Toast when shared text has no link.
  ///
  /// In en, this message translates to:
  /// **'There was no web link in what you shared.'**
  String get webSharedNoLink;

  /// Progress while downloading a web page.
  ///
  /// In en, this message translates to:
  /// **'Fetching the article…'**
  String get webFetching;

  /// Progress while downloading pictures.
  ///
  /// In en, this message translates to:
  /// **'Saving pictures ({done} of {total})…'**
  String webSavingPictures(int done, int total);

  /// Network failure.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t reach the page. Check your connection and try again.'**
  String get webErrOffline;

  /// HTTP 404.
  ///
  /// In en, this message translates to:
  /// **'That page doesn’t exist anymore.'**
  String get webErrNotFound;

  /// HTTP 401/403/429.
  ///
  /// In en, this message translates to:
  /// **'This site doesn’t let apps read its pages.'**
  String get webErrBlocked;

  /// HTTP 5xx.
  ///
  /// In en, this message translates to:
  /// **'The site is having trouble right now. Try again in a little while.'**
  String get webErrServer;

  /// Page over the size cap.
  ///
  /// In en, this message translates to:
  /// **'This page is too large to add.'**
  String get webErrTooLarge;

  /// Link to an unsupported file type.
  ///
  /// In en, this message translates to:
  /// **'This link isn’t an article or a book Ka-Chaow can open.'**
  String get webErrUnsupported;

  /// No article text found.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t find an article on this page.'**
  String get webErrNotArticle;

  /// Paywalled page.
  ///
  /// In en, this message translates to:
  /// **'This article looks like it’s for subscribers only, so there wasn’t enough text to add.'**
  String get webErrPaywall;

  /// Script-built page.
  ///
  /// In en, this message translates to:
  /// **'This page builds its text inside the browser, so Ka-Chaow can’t read it. Saving it as a PDF and adding that works instead.'**
  String get webErrJavascript;

  /// Book details: where a web article came from.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get webSourceLabel;

  /// Book details: open the article in the browser.
  ///
  /// In en, this message translates to:
  /// **'Open original'**
  String get webOpenOriginal;

  /// No description provided for @widgetContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get widgetContinue;

  /// No description provided for @widgetEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing open yet'**
  String get widgetEmptyTitle;

  /// No description provided for @widgetEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Open a book and it waits for you here.'**
  String get widgetEmptyBody;

  /// No description provided for @widgetOpenLibrary.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get widgetOpenLibrary;

  /// No description provided for @widgetMinuteUnit.
  ///
  /// In en, this message translates to:
  /// **'min'**
  String get widgetMinuteUnit;

  /// No description provided for @widgetGoalMet.
  ///
  /// In en, this message translates to:
  /// **'Goal met'**
  String get widgetGoalMet;

  /// No description provided for @widgetNoStreak.
  ///
  /// In en, this message translates to:
  /// **'Read today to start a streak'**
  String get widgetNoStreak;

  /// No description provided for @widgetBookGone.
  ///
  /// In en, this message translates to:
  /// **'That book is no longer in your library.'**
  String get widgetBookGone;

  /// Accessibility: action that opens the whole-book view from the Ka-Chaow stage.
  ///
  /// In en, this message translates to:
  /// **'Open Book view'**
  String get a11yOpenBookView;

  /// Accessibility: what the Ka-Chaow stage reads as while words are flashing.
  ///
  /// In en, this message translates to:
  /// **'Playing'**
  String get a11yStagePlaying;

  /// Accessibility hint on the paused Ka-Chaow stage. 'More actions' refers to the screen reader's actions menu.
  ///
  /// In en, this message translates to:
  /// **'Plays from this sentence. More actions step by sentence.'**
  String get a11yStageHintPaused;

  /// Accessibility hint on the Ka-Chaow stage while it plays.
  ///
  /// In en, this message translates to:
  /// **'Pauses'**
  String get a11yStageHintPlaying;

  /// Title of a card shown in Ka-Chaow when a screen reader is on.
  ///
  /// In en, this message translates to:
  /// **'Ka-Chaow is a visual mode'**
  String get a11yRsvpNoticeTitle;

  /// Body of the card shown in Ka-Chaow when a screen reader is on.
  ///
  /// In en, this message translates to:
  /// **'It flashes words faster than a screen reader can speak them. Listen reads the book aloud at your pace.'**
  String get a11yRsvpNoticeBody;

  /// Button: switch the reader to Listen mode.
  ///
  /// In en, this message translates to:
  /// **'Switch to Listen'**
  String get a11yRsvpNoticeListen;

  /// Button: dismiss the screen-reader card and keep Ka-Chaow.
  ///
  /// In en, this message translates to:
  /// **'Stay here'**
  String get a11yRsvpNoticeStay;

  /// Accessibility action: turn to the next page.
  ///
  /// In en, this message translates to:
  /// **'Next page'**
  String get a11yNextPage;

  /// Accessibility action: turn to the previous page.
  ///
  /// In en, this message translates to:
  /// **'Previous page'**
  String get a11yPreviousPage;

  /// Caption over the recap of the pages read before a break.
  ///
  /// In en, this message translates to:
  /// **'Previously in this book'**
  String get recapPreviouslyLabel;

  /// Title of the card shown when reopening a book after a break.
  ///
  /// In en, this message translates to:
  /// **'Welcome back'**
  String get recapWelcomeBack;

  /// Body of the reopen card. days is always 3 or more.
  ///
  /// In en, this message translates to:
  /// **'It’s been {days} days. Want a quick recap of the last pages before you go on?'**
  String recapWelcomeBackBody(int days);

  /// No description provided for @recapShowRecap.
  ///
  /// In en, this message translates to:
  /// **'Show recap'**
  String get recapShowRecap;

  /// No description provided for @recapNotNow.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get recapNotNow;

  /// No description provided for @recapChapterLabel.
  ///
  /// In en, this message translates to:
  /// **'Chapter recap'**
  String get recapChapterLabel;

  /// Shown under a chapter recap that stops at the reader's position.
  ///
  /// In en, this message translates to:
  /// **'So far, up to where you are'**
  String get recapSoFar;

  /// Small pill shown when the reader finishes a chapter.
  ///
  /// In en, this message translates to:
  /// **'Chapter done. Want a recap?'**
  String get recapChapterEnd;

  /// Button on the chapter-end pill.
  ///
  /// In en, this message translates to:
  /// **'Recap'**
  String get recapAction;

  /// No description provided for @recapTocTooltip.
  ///
  /// In en, this message translates to:
  /// **'Recap this chapter'**
  String get recapTocTooltip;

  /// No description provided for @recapReading.
  ///
  /// In en, this message translates to:
  /// **'Reading the pages ({done}/{total})'**
  String recapReading(int done, int total);

  /// No description provided for @recapWriting.
  ///
  /// In en, this message translates to:
  /// **'Writing your recap…'**
  String get recapWriting;

  /// No description provided for @recapPrivacyNote.
  ///
  /// In en, this message translates to:
  /// **'Written on your device with Apple Intelligence. Nothing leaves your phone, and only pages you’ve read are used.'**
  String get recapPrivacyNote;

  /// book and used are language names in the app's language, e.g. Türkçe, İngilizce.
  ///
  /// In en, this message translates to:
  /// **'Apple Intelligence doesn’t support this book’s language ({book}) yet, so the recap is in {used}.'**
  String recapLanguageFallback(String book, String used);

  /// No description provided for @recapWriteAgain.
  ///
  /// In en, this message translates to:
  /// **'Write again'**
  String get recapWriteAgain;

  /// No description provided for @recapOffTitle.
  ///
  /// In en, this message translates to:
  /// **'Turn on Apple Intelligence'**
  String get recapOffTitle;

  /// No description provided for @recapOffBody.
  ///
  /// In en, this message translates to:
  /// **'Recaps are written on your device by Apple Intelligence. Turn it on in Settings › Apple Intelligence & Siri, then come back here.'**
  String get recapOffBody;

  /// No description provided for @recapNotReadyTitle.
  ///
  /// In en, this message translates to:
  /// **'Almost ready'**
  String get recapNotReadyTitle;

  /// No description provided for @recapNotReadyBody.
  ///
  /// In en, this message translates to:
  /// **'Apple Intelligence is still getting ready on this device. Try again in a little while.'**
  String get recapNotReadyBody;

  /// No description provided for @recapCheckAgain.
  ///
  /// In en, this message translates to:
  /// **'Check again'**
  String get recapCheckAgain;

  /// No description provided for @recapErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t write a recap'**
  String get recapErrorTitle;

  /// No description provided for @recapErrorBody.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong on the device. Try again in a moment.'**
  String get recapErrorBody;

  /// No description provided for @recapErrorSensitive.
  ///
  /// In en, this message translates to:
  /// **'Apple Intelligence couldn’t summarize these pages. Some passages may be too sensitive for it.'**
  String get recapErrorSensitive;

  /// No description provided for @recapErrorBusy.
  ///
  /// In en, this message translates to:
  /// **'Apple Intelligence is busy right now. Try again in a moment.'**
  String get recapErrorBusy;

  /// No description provided for @recapErrorLanguage.
  ///
  /// In en, this message translates to:
  /// **'Apple Intelligence can’t write in this language on your device yet.'**
  String get recapErrorLanguage;

  /// No description provided for @recapTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get recapTryAgain;

  /// No description provided for @recapStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get recapStop;

  /// No description provided for @recapNothingTitle.
  ///
  /// In en, this message translates to:
  /// **'Read a little first'**
  String get recapNothingTitle;

  /// No description provided for @recapNothingBody.
  ///
  /// In en, this message translates to:
  /// **'Recaps only cover what you’ve already read, so there’s nothing to recap here yet.'**
  String get recapNothingBody;

  /// Pro benefit title.
  ///
  /// In en, this message translates to:
  /// **'Recaps'**
  String get recapBenefit;

  /// Pro benefit body.
  ///
  /// In en, this message translates to:
  /// **'Catch up on the last pages or any chapter you’ve read. Written on your device by Apple Intelligence, on supported iPhones and iPads.'**
  String get recapBenefitBody;

  /// Paywall headline when opened from recaps.
  ///
  /// In en, this message translates to:
  /// **'Pick up right where you left off'**
  String get recapBenefitHeadline;

  /// Friends tab and screen title.
  ///
  /// In en, this message translates to:
  /// **'Friends'**
  String get socialFriends;

  /// No description provided for @socialSignedOutIntro.
  ///
  /// In en, this message translates to:
  /// **'See what your friends are reading right now. Optional, and private by design.'**
  String get socialSignedOutIntro;

  /// No description provided for @socialPointNowTitle.
  ///
  /// In en, this message translates to:
  /// **'Reading now'**
  String get socialPointNowTitle;

  /// No description provided for @socialPointNowBody.
  ///
  /// In en, this message translates to:
  /// **'Friends see the book you have open, and you see theirs. Nothing else leaves your phone.'**
  String get socialPointNowBody;

  /// No description provided for @socialPointAddTitle.
  ///
  /// In en, this message translates to:
  /// **'Only people you accept'**
  String get socialPointAddTitle;

  /// No description provided for @socialPointAddBody.
  ///
  /// In en, this message translates to:
  /// **'Add friends by link, QR code or username. Both of you have to say yes.'**
  String get socialPointAddBody;

  /// No description provided for @socialPointPrivacyTitle.
  ///
  /// In en, this message translates to:
  /// **'You decide'**
  String get socialPointPrivacyTitle;

  /// No description provided for @socialPointPrivacyBody.
  ///
  /// In en, this message translates to:
  /// **'Turn sharing off any time, keep a book private, or read in a private session.'**
  String get socialPointPrivacyBody;

  /// No description provided for @socialContinueApple.
  ///
  /// In en, this message translates to:
  /// **'Continue with Apple'**
  String get socialContinueApple;

  /// No description provided for @socialContinueGoogle.
  ///
  /// In en, this message translates to:
  /// **'Continue with Google'**
  String get socialContinueGoogle;

  /// No description provided for @socialSigningIn.
  ///
  /// In en, this message translates to:
  /// **'Signing in…'**
  String get socialSigningIn;

  /// No description provided for @socialSignInOptional.
  ///
  /// In en, this message translates to:
  /// **'An account is optional. Reading and listening work the same without one.'**
  String get socialSignInOptional;

  /// No description provided for @socialFinishSetupIntro.
  ///
  /// In en, this message translates to:
  /// **'One more step: pick a name and a username so friends can find you.'**
  String get socialFinishSetupIntro;

  /// No description provided for @socialFinishSetup.
  ///
  /// In en, this message translates to:
  /// **'Set up my profile'**
  String get socialFinishSetup;

  /// No description provided for @socialSetupTitle.
  ///
  /// In en, this message translates to:
  /// **'Your profile'**
  String get socialSetupTitle;

  /// No description provided for @socialSetupIntro.
  ///
  /// In en, this message translates to:
  /// **'This is how friends see you. You can change it later.'**
  String get socialSetupIntro;

  /// No description provided for @socialDisplayName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get socialDisplayName;

  /// No description provided for @socialDisplayNameHint.
  ///
  /// In en, this message translates to:
  /// **'Your name'**
  String get socialDisplayNameHint;

  /// No description provided for @socialDisplayNameNote.
  ///
  /// In en, this message translates to:
  /// **'Up to 40 characters. It doesn\'t have to be unique.'**
  String get socialDisplayNameNote;

  /// No description provided for @socialUsername.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get socialUsername;

  /// No description provided for @socialUsernameHint.
  ///
  /// In en, this message translates to:
  /// **'username'**
  String get socialUsernameHint;

  /// No description provided for @socialUsernameRules.
  ///
  /// In en, this message translates to:
  /// **'3 to 20 characters: letters a–z, numbers, dot and underscore.'**
  String get socialUsernameRules;

  /// No description provided for @socialUsernameChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking…'**
  String get socialUsernameChecking;

  /// No description provided for @socialUsernameAvailable.
  ///
  /// In en, this message translates to:
  /// **'Available'**
  String get socialUsernameAvailable;

  /// No description provided for @socialUsernameYours.
  ///
  /// In en, this message translates to:
  /// **'This is your username'**
  String get socialUsernameYours;

  /// No description provided for @socialUsernameTaken.
  ///
  /// In en, this message translates to:
  /// **'Already taken'**
  String get socialUsernameTaken;

  /// No description provided for @socialUsernameTooShort.
  ///
  /// In en, this message translates to:
  /// **'Use at least 3 characters.'**
  String get socialUsernameTooShort;

  /// No description provided for @socialUsernameTooLong.
  ///
  /// In en, this message translates to:
  /// **'Use at most 20 characters.'**
  String get socialUsernameTooLong;

  /// No description provided for @socialUsernameChars.
  ///
  /// In en, this message translates to:
  /// **'Only letters a–z, numbers, dot and underscore.'**
  String get socialUsernameChars;

  /// No description provided for @socialUsernameDotEdge.
  ///
  /// In en, this message translates to:
  /// **'A username can\'t start or end with a dot.'**
  String get socialUsernameDotEdge;

  /// No description provided for @socialUsernameDotDouble.
  ///
  /// In en, this message translates to:
  /// **'Use one dot at a time.'**
  String get socialUsernameDotDouble;

  /// No description provided for @socialUsernameReserved.
  ///
  /// In en, this message translates to:
  /// **'This name is reserved.'**
  String get socialUsernameReserved;

  /// No description provided for @socialUsernameNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'This name isn\'t allowed.'**
  String get socialUsernameNotAllowed;

  /// No description provided for @socialShareActivity.
  ///
  /// In en, this message translates to:
  /// **'Share my activity'**
  String get socialShareActivity;

  /// No description provided for @socialShareActivityDesc.
  ///
  /// In en, this message translates to:
  /// **'Friends see the book you\'re reading now'**
  String get socialShareActivityDesc;

  /// No description provided for @socialShareActivitySetupDesc.
  ///
  /// In en, this message translates to:
  /// **'Friends can see the book you\'re reading now. Only friends you accept.'**
  String get socialShareActivitySetupDesc;

  /// No description provided for @socialAgeConfirm.
  ///
  /// In en, this message translates to:
  /// **'I\'m 16 or older'**
  String get socialAgeConfirm;

  /// No description provided for @socialAgeConfirmDesc.
  ///
  /// In en, this message translates to:
  /// **'Friends is for readers aged 16 and up.'**
  String get socialAgeConfirmDesc;

  /// No description provided for @socialAgeRequired.
  ///
  /// In en, this message translates to:
  /// **'Friends is available from age 16.'**
  String get socialAgeRequired;

  /// No description provided for @socialSetupDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get socialSetupDone;

  /// No description provided for @socialSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get socialSaving;

  /// No description provided for @socialSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get socialSave;

  /// No description provided for @socialRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get socialRetry;

  /// No description provided for @socialRequests.
  ///
  /// In en, this message translates to:
  /// **'Friend requests'**
  String get socialRequests;

  /// No description provided for @socialWantsToBeFriends.
  ///
  /// In en, this message translates to:
  /// **'wants to be friends'**
  String get socialWantsToBeFriends;

  /// No description provided for @socialAccept.
  ///
  /// In en, this message translates to:
  /// **'Accept'**
  String get socialAccept;

  /// No description provided for @socialDecline.
  ///
  /// In en, this message translates to:
  /// **'Decline'**
  String get socialDecline;

  /// No description provided for @socialNow.
  ///
  /// In en, this message translates to:
  /// **'Now'**
  String get socialNow;

  /// No description provided for @socialEarlierToday.
  ///
  /// In en, this message translates to:
  /// **'Earlier today'**
  String get socialEarlierToday;

  /// No description provided for @socialReadingNow.
  ///
  /// In en, this message translates to:
  /// **'Reading now'**
  String get socialReadingNow;

  /// No description provided for @socialListeningNow.
  ///
  /// In en, this message translates to:
  /// **'Listening now'**
  String get socialListeningNow;

  /// No description provided for @socialFinished.
  ///
  /// In en, this message translates to:
  /// **'Finished'**
  String get socialFinished;

  /// No description provided for @socialReadMinutes.
  ///
  /// In en, this message translates to:
  /// **'Read {minutes} min'**
  String socialReadMinutes(int minutes);

  /// No description provided for @socialListenedMinutes.
  ///
  /// In en, this message translates to:
  /// **'Listened {minutes} min'**
  String socialListenedMinutes(int minutes);

  /// No description provided for @socialAgoNow.
  ///
  /// In en, this message translates to:
  /// **'now'**
  String get socialAgoNow;

  /// No description provided for @socialAgoMinutes.
  ///
  /// In en, this message translates to:
  /// **'{minutes}m'**
  String socialAgoMinutes(int minutes);

  /// No description provided for @socialAgoHours.
  ///
  /// In en, this message translates to:
  /// **'{hours}h'**
  String socialAgoHours(int hours);

  /// No description provided for @socialNotInLibrary.
  ///
  /// In en, this message translates to:
  /// **'\"{title}\" isn\'t in your library yet.'**
  String socialNotInLibrary(String title);

  /// No description provided for @socialEmptyNoFriends.
  ///
  /// In en, this message translates to:
  /// **'No friends yet'**
  String get socialEmptyNoFriends;

  /// No description provided for @socialEmptyNoFriendsBody.
  ///
  /// In en, this message translates to:
  /// **'Send a friend your invite link or show them your QR code.'**
  String get socialEmptyNoFriendsBody;

  /// No description provided for @socialEmptyQuiet.
  ///
  /// In en, this message translates to:
  /// **'All quiet for now'**
  String get socialEmptyQuiet;

  /// No description provided for @socialEmptyQuietBody.
  ///
  /// In en, this message translates to:
  /// **'When a friend opens a book, you\'ll see it here.'**
  String get socialEmptyQuietBody;

  /// No description provided for @socialAddFriend.
  ///
  /// In en, this message translates to:
  /// **'Add a friend'**
  String get socialAddFriend;

  /// No description provided for @socialYourFriends.
  ///
  /// In en, this message translates to:
  /// **'Your friends'**
  String get socialYourFriends;

  /// No description provided for @socialFriendCount.
  ///
  /// In en, this message translates to:
  /// **'{count} of {cap} friends'**
  String socialFriendCount(int count, int cap);

  /// No description provided for @socialAccount.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get socialAccount;

  /// No description provided for @socialFind.
  ///
  /// In en, this message translates to:
  /// **'Find'**
  String get socialFind;

  /// No description provided for @socialFindNote.
  ///
  /// In en, this message translates to:
  /// **'Type the exact username. Nobody can browse the list of readers.'**
  String get socialFindNote;

  /// No description provided for @socialAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get socialAdd;

  /// No description provided for @socialAddNamed.
  ///
  /// In en, this message translates to:
  /// **'Add {name}'**
  String socialAddNamed(String name);

  /// No description provided for @socialRequested.
  ///
  /// In en, this message translates to:
  /// **'Request sent'**
  String get socialRequested;

  /// No description provided for @socialAlreadyFriends.
  ///
  /// In en, this message translates to:
  /// **'You\'re already friends'**
  String get socialAlreadyFriends;

  /// No description provided for @socialThatsYou.
  ///
  /// In en, this message translates to:
  /// **'That\'s you'**
  String get socialThatsYou;

  /// No description provided for @socialRequestSent.
  ///
  /// In en, this message translates to:
  /// **'Request sent to {name}'**
  String socialRequestSent(String name);

  /// No description provided for @socialNowFriends.
  ///
  /// In en, this message translates to:
  /// **'You and {name} are now friends'**
  String socialNowFriends(String name);

  /// No description provided for @socialInviteHeader.
  ///
  /// In en, this message translates to:
  /// **'Invite link'**
  String get socialInviteHeader;

  /// No description provided for @socialInviteFooter.
  ///
  /// In en, this message translates to:
  /// **'Anyone with your link can send you a request. You still decide who to accept.'**
  String get socialInviteFooter;

  /// No description provided for @socialShareInvite.
  ///
  /// In en, this message translates to:
  /// **'Share invite link'**
  String get socialShareInvite;

  /// No description provided for @socialShowQr.
  ///
  /// In en, this message translates to:
  /// **'Show QR code'**
  String get socialShowQr;

  /// No description provided for @socialHideQr.
  ///
  /// In en, this message translates to:
  /// **'Hide QR code'**
  String get socialHideQr;

  /// No description provided for @socialInviteFriends.
  ///
  /// In en, this message translates to:
  /// **'Invite friends'**
  String get socialInviteFriends;

  /// No description provided for @socialInviteScanHint.
  ///
  /// In en, this message translates to:
  /// **'A friend can scan this with their phone\'s camera to add you.'**
  String get socialInviteScanHint;

  /// No description provided for @socialInviteShareText.
  ///
  /// In en, this message translates to:
  /// **'Let\'s be friends on Ka-Chaow and see what each other is reading: {url}'**
  String socialInviteShareText(String url);

  /// No description provided for @socialInviteBody.
  ///
  /// In en, this message translates to:
  /// **'Wants to be friends on Ka-Chaow. Friends only see the book you\'re reading now.'**
  String get socialInviteBody;

  /// No description provided for @socialInviteExpired.
  ///
  /// In en, this message translates to:
  /// **'This invite has expired'**
  String get socialInviteExpired;

  /// No description provided for @socialInviteExpiredBody.
  ///
  /// In en, this message translates to:
  /// **'Ask your friend for a new link.'**
  String get socialInviteExpiredBody;

  /// No description provided for @socialClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get socialClose;

  /// No description provided for @socialMuted.
  ///
  /// In en, this message translates to:
  /// **'muted'**
  String get socialMuted;

  /// No description provided for @socialSentRequests.
  ///
  /// In en, this message translates to:
  /// **'Sent requests'**
  String get socialSentRequests;

  /// No description provided for @socialCancelRequest.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get socialCancelRequest;

  /// No description provided for @socialBlocked.
  ///
  /// In en, this message translates to:
  /// **'Blocked'**
  String get socialBlocked;

  /// No description provided for @socialBlockedFooter.
  ///
  /// In en, this message translates to:
  /// **'Blocked people can\'t find you or add you, and they aren\'t told.'**
  String get socialBlockedFooter;

  /// No description provided for @socialUnblock.
  ///
  /// In en, this message translates to:
  /// **'Unblock'**
  String get socialUnblock;

  /// No description provided for @socialMute.
  ///
  /// In en, this message translates to:
  /// **'Mute'**
  String get socialMute;

  /// No description provided for @socialUnmute.
  ///
  /// In en, this message translates to:
  /// **'Unmute'**
  String get socialUnmute;

  /// No description provided for @socialMuteDesc.
  ///
  /// In en, this message translates to:
  /// **'Hide their reading from your list. They aren\'t told.'**
  String get socialMuteDesc;

  /// No description provided for @socialMutedToast.
  ///
  /// In en, this message translates to:
  /// **'{name} is muted'**
  String socialMutedToast(String name);

  /// No description provided for @socialUnmutedToast.
  ///
  /// In en, this message translates to:
  /// **'{name} is unmuted'**
  String socialUnmutedToast(String name);

  /// No description provided for @socialRemoveFriend.
  ///
  /// In en, this message translates to:
  /// **'Remove friend'**
  String get socialRemoveFriend;

  /// No description provided for @socialRemoveDesc.
  ///
  /// In en, this message translates to:
  /// **'You stop seeing each other\'s reading. They aren\'t told.'**
  String get socialRemoveDesc;

  /// No description provided for @socialRemoveConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}?'**
  String socialRemoveConfirmTitle(String name);

  /// No description provided for @socialRemovedToast.
  ///
  /// In en, this message translates to:
  /// **'{name} is no longer a friend'**
  String socialRemovedToast(String name);

  /// No description provided for @socialBlock.
  ///
  /// In en, this message translates to:
  /// **'Block'**
  String get socialBlock;

  /// No description provided for @socialBlockDesc.
  ///
  /// In en, this message translates to:
  /// **'They can\'t find you or add you again, and they aren\'t told.'**
  String get socialBlockDesc;

  /// No description provided for @socialBlockConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Block {name}?'**
  String socialBlockConfirmTitle(String name);

  /// No description provided for @socialBlockedToast.
  ///
  /// In en, this message translates to:
  /// **'{name} is blocked'**
  String socialBlockedToast(String name);

  /// No description provided for @socialReport.
  ///
  /// In en, this message translates to:
  /// **'Report'**
  String get socialReport;

  /// No description provided for @socialReportTitle.
  ///
  /// In en, this message translates to:
  /// **'Report {name}'**
  String socialReportTitle(String name);

  /// No description provided for @socialReportName.
  ///
  /// In en, this message translates to:
  /// **'Offensive name or username'**
  String get socialReportName;

  /// No description provided for @socialReportSpam.
  ///
  /// In en, this message translates to:
  /// **'Spam'**
  String get socialReportSpam;

  /// No description provided for @socialReportHarassment.
  ///
  /// In en, this message translates to:
  /// **'Harassment'**
  String get socialReportHarassment;

  /// No description provided for @socialReportImpersonation.
  ///
  /// In en, this message translates to:
  /// **'Pretending to be someone else'**
  String get socialReportImpersonation;

  /// No description provided for @socialReportOther.
  ///
  /// In en, this message translates to:
  /// **'Something else'**
  String get socialReportOther;

  /// No description provided for @socialReportDetailsHint.
  ///
  /// In en, this message translates to:
  /// **'Anything we should know? (optional)'**
  String get socialReportDetailsHint;

  /// No description provided for @socialReportAlsoBlock.
  ///
  /// In en, this message translates to:
  /// **'Also block them'**
  String get socialReportAlsoBlock;

  /// No description provided for @socialReportSend.
  ///
  /// In en, this message translates to:
  /// **'Send report'**
  String get socialReportSend;

  /// No description provided for @socialReportSent.
  ///
  /// In en, this message translates to:
  /// **'Thanks. We\'ll take a look.'**
  String get socialReportSent;

  /// No description provided for @socialProfile.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get socialProfile;

  /// No description provided for @socialPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Privacy'**
  String get socialPrivacy;

  /// No description provided for @socialPrivacyFooter.
  ///
  /// In en, this message translates to:
  /// **'Only friends you accept ever see your activity. To hide one book, use \"Keep this one private\" in its menu. For a single sitting, start a private session from the reader menu.'**
  String get socialPrivacyFooter;

  /// No description provided for @socialSignInMethods.
  ///
  /// In en, this message translates to:
  /// **'Sign-in methods'**
  String get socialSignInMethods;

  /// No description provided for @socialLinked.
  ///
  /// In en, this message translates to:
  /// **'Linked'**
  String get socialLinked;

  /// No description provided for @socialLinkApple.
  ///
  /// In en, this message translates to:
  /// **'Link Apple'**
  String get socialLinkApple;

  /// No description provided for @socialLinkGoogle.
  ///
  /// In en, this message translates to:
  /// **'Link Google'**
  String get socialLinkGoogle;

  /// No description provided for @socialLinkFooter.
  ///
  /// In en, this message translates to:
  /// **'Link both to sign in either way, on any phone.'**
  String get socialLinkFooter;

  /// No description provided for @socialLinkedToast.
  ///
  /// In en, this message translates to:
  /// **'Linked to your account'**
  String get socialLinkedToast;

  /// No description provided for @socialResetInvite.
  ///
  /// In en, this message translates to:
  /// **'Make a new invite link'**
  String get socialResetInvite;

  /// No description provided for @socialResetInviteFooter.
  ///
  /// In en, this message translates to:
  /// **'Your old link and QR code stop working.'**
  String get socialResetInviteFooter;

  /// No description provided for @socialResetInviteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Make new link'**
  String get socialResetInviteConfirm;

  /// No description provided for @socialResetInviteDone.
  ///
  /// In en, this message translates to:
  /// **'New invite link ready'**
  String get socialResetInviteDone;

  /// No description provided for @socialHelp.
  ///
  /// In en, this message translates to:
  /// **'Help'**
  String get socialHelp;

  /// No description provided for @socialContactDesc.
  ///
  /// In en, this message translates to:
  /// **'Report a problem or ask anything'**
  String get socialContactDesc;

  /// No description provided for @socialSignOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get socialSignOut;

  /// No description provided for @socialSignOutConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign out?'**
  String get socialSignOutConfirmTitle;

  /// No description provided for @socialSignOutConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Your books and progress stay on this device. Friends just won\'t see your activity until you sign in again.'**
  String get socialSignOutConfirmBody;

  /// No description provided for @socialDeleteAccount.
  ///
  /// In en, this message translates to:
  /// **'Delete account'**
  String get socialDeleteAccount;

  /// No description provided for @socialDeleteConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete your account?'**
  String get socialDeleteConfirmTitle;

  /// No description provided for @socialDeleteConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'This removes your profile, friends and activity for good. Your books and reading stay on this device.'**
  String get socialDeleteConfirmBody;

  /// No description provided for @socialDeleteNeedsApple.
  ///
  /// In en, this message translates to:
  /// **'Confirm with Apple to delete your account.'**
  String get socialDeleteNeedsApple;

  /// No description provided for @socialDeletedToast.
  ///
  /// In en, this message translates to:
  /// **'Your account is deleted'**
  String get socialDeletedToast;

  /// No description provided for @socialUsernameChangeIntro.
  ///
  /// In en, this message translates to:
  /// **'You can change your username once every 30 days. Your old one stays yours for 30 days, so nobody else can take it.'**
  String get socialUsernameChangeIntro;

  /// No description provided for @socialUsernameHeld.
  ///
  /// In en, this message translates to:
  /// **'@{username} is held for you until {date}. You can take it back until then.'**
  String socialUsernameHeld(String username, String date);

  /// No description provided for @socialUsernameNextChange.
  ///
  /// In en, this message translates to:
  /// **'You can change it again on {date}.'**
  String socialUsernameNextChange(String date);

  /// No description provided for @socialUsernameSaved.
  ///
  /// In en, this message translates to:
  /// **'Username saved'**
  String get socialUsernameSaved;

  /// No description provided for @socialSettingsHeader.
  ///
  /// In en, this message translates to:
  /// **'Account & friends'**
  String get socialSettingsHeader;

  /// No description provided for @socialSettingsSignedOut.
  ///
  /// In en, this message translates to:
  /// **'Sign in to add friends'**
  String get socialSettingsSignedOut;

  /// No description provided for @socialKeepBookPrivate.
  ///
  /// In en, this message translates to:
  /// **'Keep this one private'**
  String get socialKeepBookPrivate;

  /// No description provided for @socialShowBookToFriends.
  ///
  /// In en, this message translates to:
  /// **'Show to friends'**
  String get socialShowBookToFriends;

  /// No description provided for @socialBookPrivateToast.
  ///
  /// In en, this message translates to:
  /// **'Friends won\'t see this book'**
  String get socialBookPrivateToast;

  /// No description provided for @socialBookSharedToast.
  ///
  /// In en, this message translates to:
  /// **'Friends can see this book again'**
  String get socialBookSharedToast;

  /// No description provided for @socialPrivateSession.
  ///
  /// In en, this message translates to:
  /// **'Private session'**
  String get socialPrivateSession;

  /// No description provided for @socialPrivateSessionOffDesc.
  ///
  /// In en, this message translates to:
  /// **'Read without appearing to friends'**
  String get socialPrivateSessionOffDesc;

  /// No description provided for @socialPrivateSessionOnDesc.
  ///
  /// In en, this message translates to:
  /// **'On until you close this book'**
  String get socialPrivateSessionOnDesc;

  /// No description provided for @socialPrivateSessionOnToast.
  ///
  /// In en, this message translates to:
  /// **'Private session on. Friends won\'t see this book until you close it.'**
  String get socialPrivateSessionOnToast;

  /// No description provided for @socialPrivateSessionOffToast.
  ///
  /// In en, this message translates to:
  /// **'Private session off'**
  String get socialPrivateSessionOffToast;

  /// No description provided for @socialErrOffline.
  ///
  /// In en, this message translates to:
  /// **'Can\'t reach the server. Check your connection and try again.'**
  String get socialErrOffline;

  /// No description provided for @socialErrSignedOut.
  ///
  /// In en, this message translates to:
  /// **'You\'ve been signed out. Sign in again to continue.'**
  String get socialErrSignedOut;

  /// No description provided for @socialErrCooldown.
  ///
  /// In en, this message translates to:
  /// **'You can change your username once every 30 days.'**
  String get socialErrCooldown;

  /// No description provided for @socialErrNotFound.
  ///
  /// In en, this message translates to:
  /// **'No one found with that username.'**
  String get socialErrNotFound;

  /// No description provided for @socialErrFriendLimit.
  ///
  /// In en, this message translates to:
  /// **'You\'ve reached the friend limit.'**
  String get socialErrFriendLimit;

  /// No description provided for @socialErrTheirFriendLimit.
  ///
  /// In en, this message translates to:
  /// **'They\'ve reached the friend limit.'**
  String get socialErrTheirFriendLimit;

  /// No description provided for @socialErrRateLimited.
  ///
  /// In en, this message translates to:
  /// **'That\'s a lot at once. Try again in a little while.'**
  String get socialErrRateLimited;

  /// No description provided for @socialErrAlreadyLinked.
  ///
  /// In en, this message translates to:
  /// **'That account is already linked to another profile.'**
  String get socialErrAlreadyLinked;

  /// No description provided for @socialErrNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'This sign-in method isn\'t available yet.'**
  String get socialErrNotConfigured;

  /// No description provided for @socialErrSignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign-in didn\'t work. Please try again.'**
  String get socialErrSignIn;

  /// No description provided for @socialErrGeneric.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get socialErrGeneric;

  /// No description provided for @vo4CloudAllowanceMinutes.
  ///
  /// In en, this message translates to:
  /// **'{standard} Standard or {premium} Premium left this month'**
  String vo4CloudAllowanceMinutes(String standard, String premium);

  /// No description provided for @vo4CloudAllowanceRenews.
  ///
  /// In en, this message translates to:
  /// **'Renews {date}'**
  String vo4CloudAllowanceRenews(String date);

  /// No description provided for @vo4CloudAllowanceUsedUp.
  ///
  /// In en, this message translates to:
  /// **'Used up this month'**
  String get vo4CloudAllowanceUsedUp;

  /// No description provided for @vo4DurationHm.
  ///
  /// In en, this message translates to:
  /// **'{hours} h {minutes} min'**
  String vo4DurationHm(int hours, int minutes);

  /// No description provided for @vo4DurationM.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String vo4DurationM(int minutes);

  /// No description provided for @vo4CloudTier.
  ///
  /// In en, this message translates to:
  /// **'Quality'**
  String get vo4CloudTier;

  /// No description provided for @vo4CloudTierStandard.
  ///
  /// In en, this message translates to:
  /// **'Standard'**
  String get vo4CloudTierStandard;

  /// No description provided for @vo4CloudTierPremium.
  ///
  /// In en, this message translates to:
  /// **'Premium'**
  String get vo4CloudTierPremium;

  /// No description provided for @vo4CloudTierNote.
  ///
  /// In en, this message translates to:
  /// **'Premium sounds richer and uses your allowance twice as fast.'**
  String get vo4CloudTierNote;

  /// No description provided for @vo4CloudDevices.
  ///
  /// In en, this message translates to:
  /// **'Your devices'**
  String get vo4CloudDevices;

  /// No description provided for @listenSpeedTitle.
  ///
  /// In en, this message translates to:
  /// **'Listening speed'**
  String get listenSpeedTitle;

  /// No description provided for @listenSpeedSuggested.
  ///
  /// In en, this message translates to:
  /// **'Suggested'**
  String get listenSpeedSuggested;

  /// No description provided for @listenSpeedSuggestedValue.
  ///
  /// In en, this message translates to:
  /// **'Suggested speed for this voice: {speed}'**
  String listenSpeedSuggestedValue(String speed);

  /// No description provided for @listenSpeedBackToSuggested.
  ///
  /// In en, this message translates to:
  /// **'Back to suggested ({speed})'**
  String listenSpeedBackToSuggested(String speed);

  /// No description provided for @listenSpeedVoiceMax.
  ///
  /// In en, this message translates to:
  /// **'This voice sounds clearest up to {speed}.'**
  String listenSpeedVoiceMax(String speed);

  /// No description provided for @listenSpeedPerVoice.
  ///
  /// In en, this message translates to:
  /// **'Each voice remembers its own speed, separate from your reading speed.'**
  String get listenSpeedPerVoice;

  /// No description provided for @listenVoiceButton.
  ///
  /// In en, this message translates to:
  /// **'Voice'**
  String get listenVoiceButton;

  /// No description provided for @listenVoiceSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Voice and speed'**
  String get listenVoiceSheetTitle;

  /// No description provided for @listenVoiceNow.
  ///
  /// In en, this message translates to:
  /// **'Reading now'**
  String get listenVoiceNow;

  /// No description provided for @listenVoiceKindDevice.
  ///
  /// In en, this message translates to:
  /// **'Device voice'**
  String get listenVoiceKindDevice;

  /// No description provided for @listenVoiceKindOnDevice.
  ///
  /// In en, this message translates to:
  /// **'On-device voice'**
  String get listenVoiceKindOnDevice;

  /// No description provided for @listenVoiceKindStudio.
  ///
  /// In en, this message translates to:
  /// **'Studio Voice · {quality}'**
  String listenVoiceKindStudio(String quality);

  /// No description provided for @listenVoiceSwitch.
  ///
  /// In en, this message translates to:
  /// **'Switch voice'**
  String get listenVoiceSwitch;

  /// No description provided for @listenVoiceAll.
  ///
  /// In en, this message translates to:
  /// **'All voices'**
  String get listenVoiceAll;

  /// No description provided for @listenVoiceAllBody.
  ///
  /// In en, this message translates to:
  /// **'Download more voices and manage them'**
  String get listenVoiceAllBody;

  /// No description provided for @listenVoiceStudioLeft.
  ///
  /// In en, this message translates to:
  /// **'Studio listening left this month: {time}'**
  String listenVoiceStudioLeft(String time);

  /// No description provided for @studioQualityIntro.
  ///
  /// In en, this message translates to:
  /// **'Quality changes how the narrator sounds, not which voices you can choose. Every Studio Voice reads in both.'**
  String get studioQualityIntro;

  /// No description provided for @studioQualityStandardBody.
  ///
  /// In en, this message translates to:
  /// **'Clear and natural. The best value for long listening.'**
  String get studioQualityStandardBody;

  /// No description provided for @studioQualityPremiumBody.
  ///
  /// In en, this message translates to:
  /// **'Richer and more expressive. It uses your allowance twice as fast.'**
  String get studioQualityPremiumBody;

  /// No description provided for @studioQualityTimeLeft.
  ///
  /// In en, this message translates to:
  /// **'About {time} left'**
  String studioQualityTimeLeft(String time);

  /// No description provided for @studioQualityHear.
  ///
  /// In en, this message translates to:
  /// **'Hear {voice} in {quality}'**
  String studioQualityHear(String voice, String quality);

  /// No description provided for @studioQualityPickVoice.
  ///
  /// In en, this message translates to:
  /// **'Choose a Studio Voice to hear the difference.'**
  String get studioQualityPickVoice;

  /// No description provided for @studioVoiceStyle.
  ///
  /// In en, this message translates to:
  /// **'{style, select, warmStoryteller{Warm storyteller} clearEducator{Clear educator} deepComforting{Deep and comforting} calmReassuring{Calm and reassuring} steadyBroadcaster{Steady broadcaster} velvetyActress{Velvety and expressive} warmBright{Warm and bright} knowledgeable{Knowledgeable and professional} wiseMature{Wise and mature} smoothTrustworthy{Smooth and trustworthy} playfulWarm{Playful and warm} energetic{Energetic} other{}}'**
  String studioVoiceStyle(String style);

  /// No description provided for @studioVoiceAccent.
  ///
  /// In en, this message translates to:
  /// **'{accent, select, british{British} american{American} australian{Australian} irish{Irish} scottish{Scottish} indian{Indian} swedish{Swedish} transatlantic{Transatlantic} other{}}'**
  String studioVoiceAccent(String accent);

  /// No description provided for @studioVoiceGender.
  ///
  /// In en, this message translates to:
  /// **'{gender, select, male{Male} female{Female} neutral{Neutral} other{}}'**
  String studioVoiceGender(String gender);

  /// No description provided for @vo4ErrDeviceLimit.
  ///
  /// In en, this message translates to:
  /// **'Studio Voices are already in use on {max} devices. Narration continues with the device voice.'**
  String vo4ErrDeviceLimit(int max);

  /// No description provided for @vo4ErrDeviceRemoved.
  ///
  /// In en, this message translates to:
  /// **'This device was removed from your Studio Voices devices. It can join again on {date}. Until then, narration uses the device voice.'**
  String vo4ErrDeviceRemoved(String date);

  /// No description provided for @vo4ErrDeviceRemovedSoon.
  ///
  /// In en, this message translates to:
  /// **'This device was removed from your Studio Voices devices. Until it can join again, narration uses the device voice.'**
  String get vo4ErrDeviceRemovedSoon;

  /// No description provided for @devicesTitle.
  ///
  /// In en, this message translates to:
  /// **'Your devices'**
  String get devicesTitle;

  /// No description provided for @devicesIntro.
  ///
  /// In en, this message translates to:
  /// **'Studio Voices work on up to {max} devices. A device you don’t use for 30 days leaves the list by itself.'**
  String devicesIntro(int max);

  /// No description provided for @devicesThisDevice.
  ///
  /// In en, this message translates to:
  /// **'This device'**
  String get devicesThisDevice;

  /// No description provided for @devicesLastUsed.
  ///
  /// In en, this message translates to:
  /// **'Last used {date}'**
  String devicesLastUsed(String date);

  /// No description provided for @devicesRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get devicesRemove;

  /// No description provided for @devicesRemoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}?'**
  String devicesRemoveTitle(String name);

  /// No description provided for @devicesRemoveBody.
  ///
  /// In en, this message translates to:
  /// **'It can’t use Studio Voices with this purchase for the next 30 days. Everything else on it keeps working.'**
  String get devicesRemoveBody;

  /// No description provided for @devicesFullBody.
  ///
  /// In en, this message translates to:
  /// **'Studio Voices are already in use on {max} devices. To listen here, open Ka-Chaow on one of them and remove a device you no longer use.'**
  String devicesFullBody(int max);

  /// No description provided for @devicesOnlyFromList.
  ///
  /// In en, this message translates to:
  /// **'Devices can be removed only from a device on this list.'**
  String get devicesOnlyFromList;

  /// No description provided for @devicesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No devices yet. This device joins the list the first time you listen with a Studio Voice.'**
  String get devicesEmpty;

  /// No description provided for @devicesLoadError.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load your devices. Check your connection and try again.'**
  String get devicesLoadError;

  /// No description provided for @devicesRemoved.
  ///
  /// In en, this message translates to:
  /// **'{name} removed'**
  String devicesRemoved(String name);

  /// No description provided for @socialErrCooldownUntil.
  ///
  /// In en, this message translates to:
  /// **'You can change your username again on {date}.'**
  String socialErrCooldownUntil(String date);

  /// No description provided for @vo4CloudUsage.
  ///
  /// In en, this message translates to:
  /// **'{left} of {limit} characters left this month'**
  String vo4CloudUsage(String left, String limit);

  /// No description provided for @vo4CloudAllowanceLeft.
  ///
  /// In en, this message translates to:
  /// **'{left} of {limit} characters left · renews {date}'**
  String vo4CloudAllowanceLeft(String left, String limit, String date);

  /// No description provided for @vo4CloudModel.
  ///
  /// In en, this message translates to:
  /// **'Model'**
  String get vo4CloudModel;

  /// No description provided for @vo4CloudModelQuality.
  ///
  /// In en, this message translates to:
  /// **'Best quality'**
  String get vo4CloudModelQuality;

  /// No description provided for @vo4CloudModelFast.
  ///
  /// In en, this message translates to:
  /// **'Faster start'**
  String get vo4CloudModelFast;

  /// Reader top bar button that opens Ask, a chat about the current book.
  ///
  /// In en, this message translates to:
  /// **'Ask'**
  String get askButton;

  /// No description provided for @askTooltip.
  ///
  /// In en, this message translates to:
  /// **'Ask about this book'**
  String get askTooltip;

  /// No description provided for @askGreeting.
  ///
  /// In en, this message translates to:
  /// **'Ask me anything about what you’ve read so far.'**
  String get askGreeting;

  /// Quiet line in the Ask sheet: answers never use pages past the reader's position.
  ///
  /// In en, this message translates to:
  /// **'Only uses the pages you’ve reached'**
  String get askSpoilerNote;

  /// No description provided for @askQuickSummary.
  ///
  /// In en, this message translates to:
  /// **'Summarize what I’ve read so far'**
  String get askQuickSummary;

  /// No description provided for @askQuickChapter.
  ///
  /// In en, this message translates to:
  /// **'Main points of this chapter'**
  String get askQuickChapter;

  /// No description provided for @askQuickExplainRead.
  ///
  /// In en, this message translates to:
  /// **'Explain the part I just read'**
  String get askQuickExplainRead;

  /// No description provided for @askQuickExplainHeard.
  ///
  /// In en, this message translates to:
  /// **'Explain the part I just heard'**
  String get askQuickExplainHeard;

  /// No description provided for @askFieldHint.
  ///
  /// In en, this message translates to:
  /// **'Ask about the book…'**
  String get askFieldHint;

  /// No description provided for @askSend.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get askSend;

  /// No description provided for @askStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get askStop;

  /// No description provided for @askThinking.
  ///
  /// In en, this message translates to:
  /// **'Thinking…'**
  String get askThinking;

  /// No description provided for @askCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get askCopy;

  /// No description provided for @askCopied.
  ///
  /// In en, this message translates to:
  /// **'Answer copied'**
  String get askCopied;

  /// No description provided for @askReadAloud.
  ///
  /// In en, this message translates to:
  /// **'Read aloud'**
  String get askReadAloud;

  /// No description provided for @askStopReading.
  ///
  /// In en, this message translates to:
  /// **'Stop reading'**
  String get askStopReading;

  /// No description provided for @askClear.
  ///
  /// In en, this message translates to:
  /// **'Clear conversation'**
  String get askClear;

  /// No description provided for @askClearTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear this conversation?'**
  String get askClearTitle;

  /// No description provided for @askClearBody.
  ///
  /// In en, this message translates to:
  /// **'The questions and answers for this book will be removed from this device.'**
  String get askClearBody;

  /// No description provided for @askClearAction.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get askClearAction;

  /// No description provided for @askYou.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get askYou;

  /// No description provided for @askAnswer.
  ///
  /// In en, this message translates to:
  /// **'Answer'**
  String get askAnswer;

  /// Free questions left today in Ask.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 free question left today} other{{count} free questions left today}}'**
  String askRemaining(int count);

  /// No description provided for @askOutTitle.
  ///
  /// In en, this message translates to:
  /// **'That’s today’s free questions'**
  String get askOutTitle;

  /// Free daily Ask allowance used up.
  ///
  /// In en, this message translates to:
  /// **'You can ask {count} questions a day for free. With Pro you can ask as much as you like.'**
  String askOutBody(int count);

  /// No description provided for @askSeePro.
  ///
  /// In en, this message translates to:
  /// **'See Pro'**
  String get askSeePro;

  /// No description provided for @askErrorBody.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t answer that one. Try again in a moment.'**
  String get askErrorBody;

  /// No description provided for @askErrorSensitive.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t answer about this part. It may be too sensitive.'**
  String get askErrorSensitive;

  /// No description provided for @askErrorLanguage.
  ///
  /// In en, this message translates to:
  /// **'Answers in this language aren’t available on this device yet.'**
  String get askErrorLanguage;

  /// No description provided for @askErrorBusy.
  ///
  /// In en, this message translates to:
  /// **'It’s busy right now. Try again in a moment.'**
  String get askErrorBusy;

  /// No description provided for @askErrorNetwork.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t connect. Check your connection and try again.'**
  String get askErrorNetwork;

  /// No description provided for @askTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get askTryAgain;

  /// No description provided for @askOffTitle.
  ///
  /// In en, this message translates to:
  /// **'Turn on Apple Intelligence'**
  String get askOffTitle;

  /// No description provided for @askOffBody.
  ///
  /// In en, this message translates to:
  /// **'Answers are written on your device by Apple Intelligence. Turn it on in Settings › Apple Intelligence & Siri, then come back here.'**
  String get askOffBody;

  /// No description provided for @askNotReadyTitle.
  ///
  /// In en, this message translates to:
  /// **'Almost ready'**
  String get askNotReadyTitle;

  /// No description provided for @askNotReadyBody.
  ///
  /// In en, this message translates to:
  /// **'The model that writes answers is still getting ready on this device. Try again in a little while.'**
  String get askNotReadyBody;

  /// No description provided for @askLimitTitle.
  ///
  /// In en, this message translates to:
  /// **'That’s all for today'**
  String get askLimitTitle;

  /// No description provided for @askLimitBody.
  ///
  /// In en, this message translates to:
  /// **'You’ve reached today’s limit on this device. Try again tomorrow.'**
  String get askLimitBody;

  /// No description provided for @askUltraTitle.
  ///
  /// In en, this message translates to:
  /// **'Ask needs Ultra on this device'**
  String get askUltraTitle;

  /// No description provided for @askUltraBody.
  ///
  /// In en, this message translates to:
  /// **'This device can’t write answers on its own. With Ultra, answers come from our servers instead.'**
  String get askUltraBody;

  /// No description provided for @askUnsupportedTitle.
  ///
  /// In en, this message translates to:
  /// **'Not on this device yet'**
  String get askUnsupportedTitle;

  /// No description provided for @askUnsupportedBody.
  ///
  /// In en, this message translates to:
  /// **'Ask needs a phone that can write answers on its own, and this one can’t yet.'**
  String get askUnsupportedBody;

  /// No description provided for @askCheckAgain.
  ///
  /// In en, this message translates to:
  /// **'Check again'**
  String get askCheckAgain;

  /// No description provided for @uxNowPlaying.
  ///
  /// In en, this message translates to:
  /// **'Now playing: {title}'**
  String uxNowPlaying(String title);

  /// No description provided for @uxOpenPlayer.
  ///
  /// In en, this message translates to:
  /// **'Open the player'**
  String get uxOpenPlayer;

  /// No description provided for @uxStopListening.
  ///
  /// In en, this message translates to:
  /// **'Stop listening'**
  String get uxStopListening;

  /// No description provided for @uxMinimizePlayer.
  ///
  /// In en, this message translates to:
  /// **'Keep listening and browse'**
  String get uxMinimizePlayer;

  /// No description provided for @uxBackToBook.
  ///
  /// In en, this message translates to:
  /// **'Back to the book'**
  String get uxBackToBook;

  /// No description provided for @uxPaused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get uxPaused;

  /// No description provided for @uxPercentListened.
  ///
  /// In en, this message translates to:
  /// **'{percent}% listened'**
  String uxPercentListened(int percent);

  /// No description provided for @uxTierPro.
  ///
  /// In en, this message translates to:
  /// **'Pro'**
  String get uxTierPro;

  /// No description provided for @uxTierUltra.
  ///
  /// In en, this message translates to:
  /// **'Ultra'**
  String get uxTierUltra;

  /// No description provided for @uxTierPicker.
  ///
  /// In en, this message translates to:
  /// **'Choose a plan'**
  String get uxTierPicker;

  /// No description provided for @uxTierProTagline.
  ///
  /// In en, this message translates to:
  /// **'Everything you need to read and listen more'**
  String get uxTierProTagline;

  /// No description provided for @uxTierUltraTagline.
  ///
  /// In en, this message translates to:
  /// **'Everything in Pro, plus hours of Studio Voices'**
  String get uxTierUltraTagline;

  /// No description provided for @uxPaywallSubTiers.
  ///
  /// In en, this message translates to:
  /// **'Pro adds Studio Voices to try each month, unlimited questions, every font and your whole reading story. Ultra adds hours of Studio Voices and deeper answers from the cloud.'**
  String get uxPaywallSubTiers;

  /// No description provided for @uxFeatRecaps.
  ///
  /// In en, this message translates to:
  /// **'Recaps'**
  String get uxFeatRecaps;

  /// No description provided for @uxFeatAskDevice.
  ///
  /// In en, this message translates to:
  /// **'Ask your book as much as you like'**
  String get uxFeatAskDevice;

  /// No description provided for @uxFeatStudioPreview.
  ///
  /// In en, this message translates to:
  /// **'Try Studio Voices for 30 minutes a month'**
  String get uxFeatStudioPreview;

  /// No description provided for @uxFeatEverythingInPro.
  ///
  /// In en, this message translates to:
  /// **'Everything in Pro'**
  String get uxFeatEverythingInPro;

  /// No description provided for @uxFeatStudioHours.
  ///
  /// In en, this message translates to:
  /// **'5 hours of Studio Voices a month'**
  String get uxFeatStudioHours;

  /// No description provided for @uxFeatAskCloud.
  ///
  /// In en, this message translates to:
  /// **'Deeper answers from the cloud'**
  String get uxFeatAskCloud;

  /// No description provided for @uxCompareTitle.
  ///
  /// In en, this message translates to:
  /// **'Compare plans'**
  String get uxCompareTitle;

  /// No description provided for @uxCmpStudio.
  ///
  /// In en, this message translates to:
  /// **'Studio Voices'**
  String get uxCmpStudio;

  /// No description provided for @uxCmpStudioPro.
  ///
  /// In en, this message translates to:
  /// **'30 min a month'**
  String get uxCmpStudioPro;

  /// No description provided for @uxCmpStudioUltra.
  ///
  /// In en, this message translates to:
  /// **'5 h a month'**
  String get uxCmpStudioUltra;

  /// No description provided for @uxCmpAsk.
  ///
  /// In en, this message translates to:
  /// **'Ask your book'**
  String get uxCmpAsk;

  /// No description provided for @uxCmpOnDevice.
  ///
  /// In en, this message translates to:
  /// **'On device, unlimited'**
  String get uxCmpOnDevice;

  /// No description provided for @uxCmpCloud.
  ///
  /// In en, this message translates to:
  /// **'Device + cloud'**
  String get uxCmpCloud;

  /// No description provided for @uxCmpIncluded.
  ///
  /// In en, this message translates to:
  /// **'Included'**
  String get uxCmpIncluded;

  /// No description provided for @uxCmpNotIncluded.
  ///
  /// In en, this message translates to:
  /// **'Not included'**
  String get uxCmpNotIncluded;

  /// No description provided for @uxUltraBadge.
  ///
  /// In en, this message translates to:
  /// **'Most powerful'**
  String get uxUltraBadge;

  /// No description provided for @uxPlanFor.
  ///
  /// In en, this message translates to:
  /// **'{tier} {plan}'**
  String uxPlanFor(String tier, String plan);

  /// No description provided for @uxSearchLibrary.
  ///
  /// In en, this message translates to:
  /// **'Search your library'**
  String get uxSearchLibrary;

  /// No description provided for @uxSearchClear.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get uxSearchClear;

  /// No description provided for @uxNoSearchResults.
  ///
  /// In en, this message translates to:
  /// **'Nothing matches “{query}”'**
  String uxNoSearchResults(String query);

  /// No description provided for @uxNoSearchResultsHint.
  ///
  /// In en, this message translates to:
  /// **'Try a shorter word, or search by author.'**
  String get uxNoSearchResultsHint;

  /// No description provided for @uxShelfInProgress.
  ///
  /// In en, this message translates to:
  /// **'Jump back in'**
  String get uxShelfInProgress;

  /// No description provided for @uxShelfRecentlyAdded.
  ///
  /// In en, this message translates to:
  /// **'Recently added'**
  String get uxShelfRecentlyAdded;

  /// No description provided for @uxListen.
  ///
  /// In en, this message translates to:
  /// **'Listen'**
  String get uxListen;

  /// No description provided for @uxListenToBook.
  ///
  /// In en, this message translates to:
  /// **'Listen to {title}'**
  String uxListenToBook(String title);

  /// No description provided for @uxPercentShort.
  ///
  /// In en, this message translates to:
  /// **'{percent}%'**
  String uxPercentShort(int percent);

  /// No description provided for @uxNewBadge.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get uxNewBadge;

  /// No description provided for @uxSearchResults.
  ///
  /// In en, this message translates to:
  /// **'Results'**
  String get uxSearchResults;

  /// No description provided for @clsTitle.
  ///
  /// In en, this message translates to:
  /// **'Free classics'**
  String get clsTitle;

  /// No description provided for @clsIntro.
  ///
  /// In en, this message translates to:
  /// **'Public-domain books you can download and keep for free.'**
  String get clsIntro;

  /// No description provided for @clsSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search titles and authors'**
  String get clsSearchHint;

  /// No description provided for @clsLangEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get clsLangEnglish;

  /// No description provided for @clsLangTurkish.
  ///
  /// In en, this message translates to:
  /// **'Turkish'**
  String get clsLangTurkish;

  /// No description provided for @clsLanguage.
  ///
  /// In en, this message translates to:
  /// **'Book language'**
  String get clsLanguage;

  /// No description provided for @clsReady.
  ///
  /// In en, this message translates to:
  /// **'Ready to read, no download needed'**
  String get clsReady;

  /// No description provided for @clsPopular.
  ///
  /// In en, this message translates to:
  /// **'Popular on Project Gutenberg'**
  String get clsPopular;

  /// No description provided for @clsCollections.
  ///
  /// In en, this message translates to:
  /// **'Collections from Vikikaynak'**
  String get clsCollections;

  /// No description provided for @clsCollectionLine.
  ///
  /// In en, this message translates to:
  /// **'{author} · the whole collection in one book'**
  String clsCollectionLine(String author);

  /// No description provided for @clsNoResults.
  ///
  /// In en, this message translates to:
  /// **'No free books match “{query}”. Try an author\'s name or a shorter word.'**
  String clsNoResults(String query);

  /// No description provided for @clsOffline.
  ///
  /// In en, this message translates to:
  /// **'You\'re offline right now. The books that come with the app are still here, and the catalog will be back once you reconnect.'**
  String get clsOffline;

  /// No description provided for @clsError.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t reach the catalog. Please try again in a moment.'**
  String get clsError;

  /// No description provided for @clsDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading “{title}”…'**
  String clsDownloading(String title);

  /// No description provided for @clsNotFree.
  ///
  /// In en, this message translates to:
  /// **'This book isn\'t marked as public domain, so we can\'t offer it here.'**
  String get clsNotFree;

  /// No description provided for @clsTooLarge.
  ///
  /// In en, this message translates to:
  /// **'This book is too large to download in the app.'**
  String get clsTooLarge;

  /// No description provided for @clsAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get clsAdd;

  /// No description provided for @clsAddBook.
  ///
  /// In en, this message translates to:
  /// **'Add {title} to your library'**
  String clsAddBook(String title);

  /// No description provided for @clsInLibrary.
  ///
  /// In en, this message translates to:
  /// **'In library'**
  String get clsInLibrary;

  /// No description provided for @clsGutenbergNote.
  ///
  /// In en, this message translates to:
  /// **'Project Gutenberg marks these books as public domain in the USA. They\'re free to read wherever they\'re in the public domain, so if you live elsewhere, please check your local copyright law.'**
  String get clsGutenbergNote;

  /// No description provided for @clsWikisourceNote.
  ///
  /// In en, this message translates to:
  /// **'Turkish texts come from Vikikaynak, the Turkish Wikisource built by volunteers. We only list authors whose works are in the public domain.'**
  String get clsWikisourceNote;

  /// No description provided for @clsEmptyTry.
  ///
  /// In en, this message translates to:
  /// **'Try a free sample book'**
  String get clsEmptyTry;

  /// No description provided for @clsSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Start with a free book'**
  String get clsSheetTitle;

  /// No description provided for @clsSheetBody.
  ///
  /// In en, this message translates to:
  /// **'These classic stories come with the app. Nothing is added to your library until you pick one.'**
  String get clsSheetBody;

  /// No description provided for @clsBrowse.
  ///
  /// In en, this message translates to:
  /// **'Browse free classics'**
  String get clsBrowse;

  /// No description provided for @clsBrowseLine.
  ///
  /// In en, this message translates to:
  /// **'Thousands of public-domain books to download'**
  String get clsBrowseLine;

  /// No description provided for @clubsHeader.
  ///
  /// In en, this message translates to:
  /// **'Book clubs'**
  String get clubsHeader;

  /// No description provided for @clubsEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Read together'**
  String get clubsEmptyTitle;

  /// No description provided for @clubsEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Start a small club, pick a book and invite people with a link or a QR code. Nobody sees a post about a part of the book they haven\'t reached yet.'**
  String get clubsEmptyBody;

  /// No description provided for @clubStart.
  ///
  /// In en, this message translates to:
  /// **'Start a club'**
  String get clubStart;

  /// No description provided for @clubJoinWithCode.
  ///
  /// In en, this message translates to:
  /// **'Join with a code'**
  String get clubJoinWithCode;

  /// No description provided for @clubLimitBody.
  ///
  /// In en, this message translates to:
  /// **'You can be in up to {cap} clubs at once. Leave one to start another.'**
  String clubLimitBody(int cap);

  /// No description provided for @clubStartIntro.
  ///
  /// In en, this message translates to:
  /// **'A club is a small private group reading one book together. Once it\'s ready, you can invite people with a link or a QR code.'**
  String get clubStartIntro;

  /// No description provided for @clubName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get clubName;

  /// No description provided for @clubNameHint.
  ///
  /// In en, this message translates to:
  /// **'Sunday Readers'**
  String get clubNameHint;

  /// No description provided for @clubBook.
  ///
  /// In en, this message translates to:
  /// **'Book'**
  String get clubBook;

  /// No description provided for @clubPickBook.
  ///
  /// In en, this message translates to:
  /// **'Pick a book'**
  String get clubPickBook;

  /// No description provided for @clubPickBookLater.
  ///
  /// In en, this message translates to:
  /// **'You can also pick one later.'**
  String get clubPickBookLater;

  /// No description provided for @clubChangeAnyTime.
  ///
  /// In en, this message translates to:
  /// **'You can change it any time.'**
  String get clubChangeAnyTime;

  /// No description provided for @clubChosenBook.
  ///
  /// In en, this message translates to:
  /// **'Book: {title}'**
  String clubChosenBook(String title);

  /// No description provided for @clubBrowseClassics.
  ///
  /// In en, this message translates to:
  /// **'Browse Free classics'**
  String get clubBrowseClassics;

  /// No description provided for @clubOwnCopyNote.
  ///
  /// In en, this message translates to:
  /// **'Only the title and author are shared. Every member reads their own copy.'**
  String get clubOwnCopyNote;

  /// No description provided for @clubCreate.
  ///
  /// In en, this message translates to:
  /// **'Create club'**
  String get clubCreate;

  /// No description provided for @clubTitle.
  ///
  /// In en, this message translates to:
  /// **'Book club'**
  String get clubTitle;

  /// No description provided for @clubGoneTitle.
  ///
  /// In en, this message translates to:
  /// **'This club isn\'t here any more'**
  String get clubGoneTitle;

  /// No description provided for @clubGoneBody.
  ///
  /// In en, this message translates to:
  /// **'It may have been deleted, or you\'re no longer a member.'**
  String get clubGoneBody;

  /// No description provided for @clubNoBookTitle.
  ///
  /// In en, this message translates to:
  /// **'No book yet'**
  String get clubNoBookTitle;

  /// No description provided for @clubNoBookManager.
  ///
  /// In en, this message translates to:
  /// **'Pick the book the club will read first.'**
  String get clubNoBookManager;

  /// No description provided for @clubNoBookMember.
  ///
  /// In en, this message translates to:
  /// **'The club\'s owner will pick a book soon.'**
  String get clubNoBookMember;

  /// No description provided for @clubNoBookYet.
  ///
  /// In en, this message translates to:
  /// **'The club hasn\'t picked a book yet.'**
  String get clubNoBookYet;

  /// No description provided for @clubNoBookShort.
  ///
  /// In en, this message translates to:
  /// **'No book yet'**
  String get clubNoBookShort;

  /// No description provided for @clubWhereEveryoneIs.
  ///
  /// In en, this message translates to:
  /// **'Where everyone is'**
  String get clubWhereEveryoneIs;

  /// No description provided for @clubMembers.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 member} other{{count} members}}'**
  String clubMembers(int count);

  /// No description provided for @clubInvite.
  ///
  /// In en, this message translates to:
  /// **'Invite'**
  String get clubInvite;

  /// No description provided for @clubJustYou.
  ///
  /// In en, this message translates to:
  /// **'It\'s just you for now. Invite people with a link or a QR code.'**
  String get clubJustYou;

  /// No description provided for @clubDiscussion.
  ///
  /// In en, this message translates to:
  /// **'Discussion'**
  String get clubDiscussion;

  /// No description provided for @clubYouFinished.
  ///
  /// In en, this message translates to:
  /// **'You finished'**
  String get clubYouFinished;

  /// No description provided for @clubUpTo.
  ///
  /// In en, this message translates to:
  /// **'Visible up to {pct}'**
  String clubUpTo(String pct);

  /// No description provided for @clubPct.
  ///
  /// In en, this message translates to:
  /// **'{value}%'**
  String clubPct(String value);

  /// No description provided for @clubSpoilerNote.
  ///
  /// In en, this message translates to:
  /// **'Every post is pinned to the place in the book where it was written. You only see the ones up to your place.'**
  String get clubSpoilerNote;

  /// No description provided for @clubWritePost.
  ///
  /// In en, this message translates to:
  /// **'Write a post'**
  String get clubWritePost;

  /// No description provided for @clubSettings.
  ///
  /// In en, this message translates to:
  /// **'Club settings'**
  String get clubSettings;

  /// No description provided for @clubReadingNow.
  ///
  /// In en, this message translates to:
  /// **'Reading now'**
  String get clubReadingNow;

  /// No description provided for @clubYourPlace.
  ///
  /// In en, this message translates to:
  /// **'You\'re at {pct}'**
  String clubYourPlace(String pct);

  /// No description provided for @clubOpenBook.
  ///
  /// In en, this message translates to:
  /// **'Open book'**
  String get clubOpenBook;

  /// No description provided for @clubChangeMyCopy.
  ///
  /// In en, this message translates to:
  /// **'Use a different copy'**
  String get clubChangeMyCopy;

  /// No description provided for @clubGetStarterBody.
  ///
  /// In en, this message translates to:
  /// **'This book comes with the app. Add it to your library to read along.'**
  String get clubGetStarterBody;

  /// No description provided for @clubAddToLibrary.
  ///
  /// In en, this message translates to:
  /// **'Add to my library'**
  String get clubAddToLibrary;

  /// No description provided for @clubGetClassicBody.
  ///
  /// In en, this message translates to:
  /// **'This is a free classic. Download it to your library to read along.'**
  String get clubGetClassicBody;

  /// No description provided for @clubDownloadFree.
  ///
  /// In en, this message translates to:
  /// **'Download free'**
  String get clubDownloadFree;

  /// No description provided for @clubGetOwnBody.
  ///
  /// In en, this message translates to:
  /// **'You don\'t have this book yet. Get your own copy and add it to your library, and it shows up here on its own. If it\'s a free classic, we can look for it.'**
  String get clubGetOwnBody;

  /// No description provided for @clubLookInClassics.
  ///
  /// In en, this message translates to:
  /// **'Look in Free classics'**
  String get clubLookInClassics;

  /// No description provided for @clubIHaveIt.
  ///
  /// In en, this message translates to:
  /// **'It\'s already in my library'**
  String get clubIHaveIt;

  /// No description provided for @clubNotInClassics.
  ///
  /// In en, this message translates to:
  /// **'This book isn\'t in Free classics. Add your own copy to your library.'**
  String get clubNotInClassics;

  /// No description provided for @clubWhichIsClubBook.
  ///
  /// In en, this message translates to:
  /// **'Which one is the club\'s book?'**
  String get clubWhichIsClubBook;

  /// No description provided for @clubLibraryEmpty.
  ///
  /// In en, this message translates to:
  /// **'Your library is empty'**
  String get clubLibraryEmpty;

  /// No description provided for @clubLibraryEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Add a book first, or start the club and pick a book later.'**
  String get clubLibraryEmptyBody;

  /// No description provided for @clubReadingTitle.
  ///
  /// In en, this message translates to:
  /// **'Reading {title}'**
  String clubReadingTitle(String title);

  /// No description provided for @clubReadingTitleBy.
  ///
  /// In en, this message translates to:
  /// **'Reading {title} by {author}'**
  String clubReadingTitleBy(String title, String author);

  /// No description provided for @clubStartedBy.
  ///
  /// In en, this message translates to:
  /// **'Started by {name}'**
  String clubStartedBy(String name);

  /// No description provided for @clubAlreadyMember.
  ///
  /// In en, this message translates to:
  /// **'You\'re already in this club.'**
  String get clubAlreadyMember;

  /// No description provided for @clubJoinBody.
  ///
  /// In en, this message translates to:
  /// **'Posts stay hidden until you reach the part of the book they\'re about. Joining doesn\'t make you friends with anyone.'**
  String get clubJoinBody;

  /// No description provided for @clubRemovedBody.
  ///
  /// In en, this message translates to:
  /// **'You were removed from this club. Ask for a new link if you\'d like to come back.'**
  String get clubRemovedBody;

  /// No description provided for @clubFullBody.
  ///
  /// In en, this message translates to:
  /// **'This club is full. A club can have up to {cap} members.'**
  String clubFullBody(int cap);

  /// No description provided for @clubOpen.
  ///
  /// In en, this message translates to:
  /// **'Open club'**
  String get clubOpen;

  /// No description provided for @clubJoin.
  ///
  /// In en, this message translates to:
  /// **'Join club'**
  String get clubJoin;

  /// No description provided for @clubJoinedToast.
  ///
  /// In en, this message translates to:
  /// **'You\'re in. Welcome to the club!'**
  String get clubJoinedToast;

  /// No description provided for @clubInviteExpired.
  ///
  /// In en, this message translates to:
  /// **'This invite has expired'**
  String get clubInviteExpired;

  /// No description provided for @clubInviteExpiredBody.
  ///
  /// In en, this message translates to:
  /// **'Ask the club for a new link or code.'**
  String get clubInviteExpiredBody;

  /// No description provided for @clubInviteTitle.
  ///
  /// In en, this message translates to:
  /// **'Invite to the club'**
  String get clubInviteTitle;

  /// No description provided for @clubQrLabel.
  ///
  /// In en, this message translates to:
  /// **'QR code to join {name}'**
  String clubQrLabel(String name);

  /// No description provided for @clubInviteHint.
  ///
  /// In en, this message translates to:
  /// **'Someone next to you can scan this code. You can also share the link or read out the code below.'**
  String get clubInviteHint;

  /// No description provided for @clubCopyCode.
  ///
  /// In en, this message translates to:
  /// **'Club code {code}. Copy'**
  String clubCopyCode(String code);

  /// No description provided for @clubCodeCopied.
  ///
  /// In en, this message translates to:
  /// **'Code copied'**
  String get clubCodeCopied;

  /// No description provided for @clubShareLink.
  ///
  /// In en, this message translates to:
  /// **'Share invite link'**
  String get clubShareLink;

  /// No description provided for @clubShareText.
  ///
  /// In en, this message translates to:
  /// **'Join {name}, my book club on Ka-Chaow: {url}\nOr enter the code {code} in the app.'**
  String clubShareText(String name, String url, String code);

  /// No description provided for @clubCodeHint.
  ///
  /// In en, this message translates to:
  /// **'abcde-fghij'**
  String get clubCodeHint;

  /// No description provided for @clubContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get clubContinue;

  /// No description provided for @clubCodeInvalid.
  ///
  /// In en, this message translates to:
  /// **'That doesn\'t look like a club code. Check it and try again.'**
  String get clubCodeInvalid;

  /// No description provided for @clubChapter.
  ///
  /// In en, this message translates to:
  /// **'Chapter {number}'**
  String clubChapter(int number);

  /// No description provided for @clubAroundPct.
  ///
  /// In en, this message translates to:
  /// **'Around {pct}'**
  String clubAroundPct(String pct);

  /// No description provided for @clubMemberAt.
  ///
  /// In en, this message translates to:
  /// **'{name} at {pct}'**
  String clubMemberAt(String name, String pct);

  /// No description provided for @clubMemberFinished.
  ///
  /// In en, this message translates to:
  /// **'{name} finished'**
  String clubMemberFinished(String name);

  /// No description provided for @clubMemberReading.
  ///
  /// In en, this message translates to:
  /// **'{name} is reading'**
  String clubMemberReading(String name);

  /// No description provided for @clubMemberNotStarted.
  ///
  /// In en, this message translates to:
  /// **'{name} hasn\'t started'**
  String clubMemberNotStarted(String name);

  /// No description provided for @clubNotStartedLine.
  ///
  /// In en, this message translates to:
  /// **'Not started yet: {names}'**
  String clubNotStartedLine(String names);

  /// No description provided for @clubYou.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get clubYou;

  /// No description provided for @clubYouNamed.
  ///
  /// In en, this message translates to:
  /// **'{name} (you)'**
  String clubYouNamed(String name);

  /// No description provided for @clubFormerMember.
  ///
  /// In en, this message translates to:
  /// **'Former member'**
  String get clubFormerMember;

  /// No description provided for @clubRemovedByModerator.
  ///
  /// In en, this message translates to:
  /// **'A moderator removed this post.'**
  String get clubRemovedByModerator;

  /// No description provided for @clubDeletedPost.
  ///
  /// In en, this message translates to:
  /// **'The writer deleted this post.'**
  String get clubDeletedPost;

  /// No description provided for @clubPostSemantics.
  ///
  /// In en, this message translates to:
  /// **'{name}, {place}, {when}'**
  String clubPostSemantics(String name, String place, String when);

  /// No description provided for @clubAheadOfYou.
  ///
  /// In en, this message translates to:
  /// **'Ahead of you'**
  String get clubAheadOfYou;

  /// No description provided for @clubPostActions.
  ///
  /// In en, this message translates to:
  /// **'Post options'**
  String get clubPostActions;

  /// No description provided for @clubReply.
  ///
  /// In en, this message translates to:
  /// **'Reply'**
  String get clubReply;

  /// No description provided for @clubRevealTitle.
  ///
  /// In en, this message translates to:
  /// **'Show posts further ahead?'**
  String get clubRevealTitle;

  /// No description provided for @clubRevealBody.
  ///
  /// In en, this message translates to:
  /// **'These posts are about {place}, which you haven\'t reached yet. They may give away what happens.'**
  String clubRevealBody(String place);

  /// No description provided for @clubRevealConfirm.
  ///
  /// In en, this message translates to:
  /// **'Show them'**
  String get clubRevealConfirm;

  /// No description provided for @clubAheadCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 post further ahead} other{{count} posts further ahead}}'**
  String clubAheadCount(int count);

  /// No description provided for @clubAheadSemantics.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 post further ahead} other{{count} posts further ahead}}, {place}. Hidden until you get there.'**
  String clubAheadSemantics(int count, String place);

  /// No description provided for @clubShowAnyway.
  ///
  /// In en, this message translates to:
  /// **'Show anyway'**
  String get clubShowAnyway;

  /// No description provided for @clubBlockedHidden.
  ///
  /// In en, this message translates to:
  /// **'Posts from people you blocked are hidden.'**
  String get clubBlockedHidden;

  /// No description provided for @clubNoPostsTitle.
  ///
  /// In en, this message translates to:
  /// **'No posts yet'**
  String get clubNoPostsTitle;

  /// No description provided for @clubNoPostsBody.
  ///
  /// In en, this message translates to:
  /// **'Share a thought about the page you\'re on. People behind you only see it when they get there.'**
  String get clubNoPostsBody;

  /// No description provided for @clubNewPost.
  ///
  /// In en, this message translates to:
  /// **'New post'**
  String get clubNewPost;

  /// No description provided for @clubReplyTo.
  ///
  /// In en, this message translates to:
  /// **'Reply to {name}'**
  String clubReplyTo(String name);

  /// No description provided for @clubPostingAt.
  ///
  /// In en, this message translates to:
  /// **'Pinned to {place}'**
  String clubPostingAt(String place);

  /// No description provided for @clubPostingHint.
  ///
  /// In en, this message translates to:
  /// **'Readers behind you see this when they reach this place.'**
  String get clubPostingHint;

  /// No description provided for @clubReplyHint.
  ///
  /// In en, this message translates to:
  /// **'A reply is pinned to your place or the post\'s place, whichever is further on, so it never gives anything away.'**
  String get clubReplyHint;

  /// No description provided for @clubComposerHint.
  ///
  /// In en, this message translates to:
  /// **'What do you think so far?'**
  String get clubComposerHint;

  /// No description provided for @clubPost.
  ///
  /// In en, this message translates to:
  /// **'Post'**
  String get clubPost;

  /// No description provided for @clubDeletePost.
  ///
  /// In en, this message translates to:
  /// **'Delete post'**
  String get clubDeletePost;

  /// No description provided for @clubRemovePost.
  ///
  /// In en, this message translates to:
  /// **'Remove post'**
  String get clubRemovePost;

  /// No description provided for @clubDeletePostTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this post?'**
  String get clubDeletePostTitle;

  /// No description provided for @clubDeletePostBody.
  ///
  /// In en, this message translates to:
  /// **'It\'s deleted for everyone.'**
  String get clubDeletePostBody;

  /// No description provided for @clubRemovePostTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove this post?'**
  String get clubRemovePostTitle;

  /// No description provided for @clubRemovePostBody.
  ///
  /// In en, this message translates to:
  /// **'Its text is deleted for everyone. The writer sees that a moderator removed it.'**
  String get clubRemovePostBody;

  /// No description provided for @clubRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get clubRemove;

  /// No description provided for @clubReportPost.
  ///
  /// In en, this message translates to:
  /// **'Report post'**
  String get clubReportPost;

  /// No description provided for @clubReportClub.
  ///
  /// In en, this message translates to:
  /// **'Report club'**
  String get clubReportClub;

  /// No description provided for @clubReportSpoiler.
  ///
  /// In en, this message translates to:
  /// **'Gives away the story'**
  String get clubReportSpoiler;

  /// No description provided for @clubReportOffTopic.
  ///
  /// In en, this message translates to:
  /// **'Off topic'**
  String get clubReportOffTopic;

  /// No description provided for @clubAlsoBlock.
  ///
  /// In en, this message translates to:
  /// **'Also block {name}'**
  String clubAlsoBlock(String name);

  /// No description provided for @clubChangeBookTitle.
  ///
  /// In en, this message translates to:
  /// **'Start reading {title}?'**
  String clubChangeBookTitle(String title);

  /// No description provided for @clubChangeBookBody.
  ///
  /// In en, this message translates to:
  /// **'Everyone\'s progress starts over. Posts about {old} stay with that book.'**
  String clubChangeBookBody(String old);

  /// No description provided for @clubChangeBookConfirm.
  ///
  /// In en, this message translates to:
  /// **'Start the new book'**
  String get clubChangeBookConfirm;

  /// No description provided for @clubSectionClub.
  ///
  /// In en, this message translates to:
  /// **'Club'**
  String get clubSectionClub;

  /// No description provided for @clubBookFooter.
  ///
  /// In en, this message translates to:
  /// **'Changing the book starts everyone\'s progress over.'**
  String get clubBookFooter;

  /// No description provided for @clubSectionInvite.
  ///
  /// In en, this message translates to:
  /// **'Invite'**
  String get clubSectionInvite;

  /// No description provided for @clubInviteFooter.
  ///
  /// In en, this message translates to:
  /// **'Anyone with the link or the code can join. Joining doesn\'t make people friends.'**
  String get clubInviteFooter;

  /// No description provided for @clubResetLink.
  ///
  /// In en, this message translates to:
  /// **'Make a new link'**
  String get clubResetLink;

  /// No description provided for @clubResetLinkTitle.
  ///
  /// In en, this message translates to:
  /// **'Make a new invite link?'**
  String get clubResetLinkTitle;

  /// No description provided for @clubResetLinkBody.
  ///
  /// In en, this message translates to:
  /// **'The old link, QR code and code stop working. Members stay in the club.'**
  String get clubResetLinkBody;

  /// No description provided for @clubResetLinkDone.
  ///
  /// In en, this message translates to:
  /// **'New link ready'**
  String get clubResetLinkDone;

  /// No description provided for @clubSectionYou.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get clubSectionYou;

  /// No description provided for @clubYourCopy.
  ///
  /// In en, this message translates to:
  /// **'Your copy'**
  String get clubYourCopy;

  /// No description provided for @clubNotInLibrary.
  ///
  /// In en, this message translates to:
  /// **'Not in your library'**
  String get clubNotInLibrary;

  /// No description provided for @clubShowProgress.
  ///
  /// In en, this message translates to:
  /// **'Show my progress'**
  String get clubShowProgress;

  /// No description provided for @clubShowProgressDesc.
  ///
  /// In en, this message translates to:
  /// **'When it\'s off, others see that you\'re reading but not how far you are.'**
  String get clubShowProgressDesc;

  /// No description provided for @clubNudges.
  ///
  /// In en, this message translates to:
  /// **'Remind me about new posts'**
  String get clubNudges;

  /// No description provided for @clubNudgesDesc.
  ///
  /// In en, this message translates to:
  /// **'At most once a day, and only about parts you\'ve read.'**
  String get clubNudgesDesc;

  /// No description provided for @clubNudgesDenied.
  ///
  /// In en, this message translates to:
  /// **'Notifications are off for Ka-Chaow. You can turn them on in your phone\'s settings.'**
  String get clubNudgesDenied;

  /// No description provided for @clubMembersHeader.
  ///
  /// In en, this message translates to:
  /// **'Members ({count} of {cap})'**
  String clubMembersHeader(int count, int cap);

  /// No description provided for @clubRolesFooter.
  ///
  /// In en, this message translates to:
  /// **'Moderators can rename the club, change the book, and remove posts and members. Only you can delete the club or make a new link.'**
  String get clubRolesFooter;

  /// No description provided for @clubRoleOwner.
  ///
  /// In en, this message translates to:
  /// **'Owner'**
  String get clubRoleOwner;

  /// No description provided for @clubRoleModerator.
  ///
  /// In en, this message translates to:
  /// **'Moderator'**
  String get clubRoleModerator;

  /// No description provided for @clubFinished.
  ///
  /// In en, this message translates to:
  /// **'Finished'**
  String get clubFinished;

  /// No description provided for @clubReading.
  ///
  /// In en, this message translates to:
  /// **'Reading'**
  String get clubReading;

  /// No description provided for @clubNotStarted.
  ///
  /// In en, this message translates to:
  /// **'Not started'**
  String get clubNotStarted;

  /// No description provided for @clubMakeModerator.
  ///
  /// In en, this message translates to:
  /// **'Make moderator'**
  String get clubMakeModerator;

  /// No description provided for @clubMakeModeratorDesc.
  ///
  /// In en, this message translates to:
  /// **'Up to three moderators can help look after the club.'**
  String get clubMakeModeratorDesc;

  /// No description provided for @clubNowModerator.
  ///
  /// In en, this message translates to:
  /// **'{name} is now a moderator.'**
  String clubNowModerator(String name);

  /// No description provided for @clubRemoveModerator.
  ///
  /// In en, this message translates to:
  /// **'Remove as moderator'**
  String get clubRemoveModerator;

  /// No description provided for @clubNoLongerModerator.
  ///
  /// In en, this message translates to:
  /// **'{name} is no longer a moderator.'**
  String clubNoLongerModerator(String name);

  /// No description provided for @clubMakeOwner.
  ///
  /// In en, this message translates to:
  /// **'Hand over the club'**
  String get clubMakeOwner;

  /// No description provided for @clubMakeOwnerTitle.
  ///
  /// In en, this message translates to:
  /// **'Hand the club over to {name}?'**
  String clubMakeOwnerTitle(String name);

  /// No description provided for @clubMakeOwnerBody.
  ///
  /// In en, this message translates to:
  /// **'They become the owner, and you become a moderator.'**
  String get clubMakeOwnerBody;

  /// No description provided for @clubNowOwner.
  ///
  /// In en, this message translates to:
  /// **'{name} now looks after the club.'**
  String clubNowOwner(String name);

  /// No description provided for @clubRemoveMember.
  ///
  /// In en, this message translates to:
  /// **'Remove from club'**
  String get clubRemoveMember;

  /// No description provided for @clubRemoveMemberDesc.
  ///
  /// In en, this message translates to:
  /// **'They can\'t rejoin with the current link.'**
  String get clubRemoveMemberDesc;

  /// No description provided for @clubRemoveMemberTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove {name} from the club?'**
  String clubRemoveMemberTitle(String name);

  /// No description provided for @clubRemovedToast.
  ///
  /// In en, this message translates to:
  /// **'{name} was removed.'**
  String clubRemovedToast(String name);

  /// No description provided for @clubRename.
  ///
  /// In en, this message translates to:
  /// **'Rename club'**
  String get clubRename;

  /// No description provided for @clubSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get clubSave;

  /// No description provided for @clubLeave.
  ///
  /// In en, this message translates to:
  /// **'Leave club'**
  String get clubLeave;

  /// No description provided for @clubLeaveTitle.
  ///
  /// In en, this message translates to:
  /// **'Leave {name}?'**
  String clubLeaveTitle(String name);

  /// No description provided for @clubLeaveBody.
  ///
  /// In en, this message translates to:
  /// **'Your posts stay. You can come back with the club\'s link.'**
  String get clubLeaveBody;

  /// No description provided for @clubLeaveOwnerBody.
  ///
  /// In en, this message translates to:
  /// **'The club passes to its longest-serving moderator, or else its longest-standing member. Your posts stay.'**
  String get clubLeaveOwnerBody;

  /// No description provided for @clubLeaveLastBody.
  ///
  /// In en, this message translates to:
  /// **'You\'re the only member, so the club and its posts are deleted.'**
  String get clubLeaveLastBody;

  /// No description provided for @clubLeftToast.
  ///
  /// In en, this message translates to:
  /// **'You left {name}.'**
  String clubLeftToast(String name);

  /// No description provided for @clubDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete club'**
  String get clubDelete;

  /// No description provided for @clubDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete {name}?'**
  String clubDeleteTitle(String name);

  /// No description provided for @clubDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'The club, its posts and everyone\'s progress are deleted for all members. This can\'t be undone.'**
  String get clubDeleteBody;

  /// No description provided for @clubDeletedToast.
  ///
  /// In en, this message translates to:
  /// **'{name} was deleted.'**
  String clubDeletedToast(String name);

  /// No description provided for @clubNewPosts.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 new post} other{{count} new posts}}'**
  String clubNewPosts(int count);

  /// No description provided for @clubErrFull.
  ///
  /// In en, this message translates to:
  /// **'This club is full.'**
  String get clubErrFull;

  /// No description provided for @clubErrLimit.
  ///
  /// In en, this message translates to:
  /// **'You\'re in as many clubs as you can be. Leave one to join another.'**
  String get clubErrLimit;

  /// No description provided for @clubErrModeratorLimit.
  ///
  /// In en, this message translates to:
  /// **'A club can have up to three moderators.'**
  String get clubErrModeratorLimit;

  /// No description provided for @clubErrTextNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'That wording isn\'t allowed. Please change it.'**
  String get clubErrTextNotAllowed;

  /// No description provided for @clubErrInvalid.
  ///
  /// In en, this message translates to:
  /// **'Something in there isn\'t quite right. Check it and try again.'**
  String get clubErrInvalid;

  /// No description provided for @clubNudgeTitle.
  ///
  /// In en, this message translates to:
  /// **'Your book club'**
  String get clubNudgeTitle;

  /// No description provided for @clubNudgeBody.
  ///
  /// In en, this message translates to:
  /// **'Your club posted about chapters you\'ve read.'**
  String get clubNudgeBody;

  /// No description provided for @clubDiscussPage.
  ///
  /// In en, this message translates to:
  /// **'Discuss in {name}'**
  String clubDiscussPage(String name);

  /// No description provided for @clubDiscussPageDesc.
  ///
  /// In en, this message translates to:
  /// **'Write about this page. Only readers who reached it see it.'**
  String get clubDiscussPageDesc;

  /// No description provided for @rptTitle.
  ///
  /// In en, this message translates to:
  /// **'Report an issue'**
  String get rptTitle;

  /// No description provided for @rptRowDesc.
  ///
  /// In en, this message translates to:
  /// **'Something broken or stuck? Tell us and send the app\'s logs with it.'**
  String get rptRowDesc;

  /// No description provided for @rptKeywords.
  ///
  /// In en, this message translates to:
  /// **'report issue problem bug freeze stuck crash logs screenshot feedback diagnostics'**
  String get rptKeywords;

  /// No description provided for @rptIntro.
  ///
  /// In en, this message translates to:
  /// **'Tell us what happened. We read every report and use it to fix the app.'**
  String get rptIntro;

  /// No description provided for @rptDescriptionHeader.
  ///
  /// In en, this message translates to:
  /// **'What happened?'**
  String get rptDescriptionHeader;

  /// No description provided for @rptDescriptionHint.
  ///
  /// In en, this message translates to:
  /// **'For example: I closed a book, and after that the app stopped reacting to taps.'**
  String get rptDescriptionHint;

  /// No description provided for @rptScreenshotsHeader.
  ///
  /// In en, this message translates to:
  /// **'Screenshots'**
  String get rptScreenshotsHeader;

  /// No description provided for @rptScreenshotsFooter.
  ///
  /// In en, this message translates to:
  /// **'Add up to three images. They help us see exactly what you saw.'**
  String get rptScreenshotsFooter;

  /// No description provided for @rptAddThisScreen.
  ///
  /// In en, this message translates to:
  /// **'Add a screenshot of this screen'**
  String get rptAddThisScreen;

  /// No description provided for @rptAddThisScreenDesc.
  ///
  /// In en, this message translates to:
  /// **'The screen you were on before you opened this page.'**
  String get rptAddThisScreenDesc;

  /// No description provided for @rptChoosePhotos.
  ///
  /// In en, this message translates to:
  /// **'Choose from photos'**
  String get rptChoosePhotos;

  /// No description provided for @rptScreenshotLabel.
  ///
  /// In en, this message translates to:
  /// **'Screenshot {n}'**
  String rptScreenshotLabel(int n);

  /// No description provided for @rptRemoveScreenshot.
  ///
  /// In en, this message translates to:
  /// **'Remove screenshot {n}'**
  String rptRemoveScreenshot(int n);

  /// No description provided for @rptScreenshotLimit.
  ///
  /// In en, this message translates to:
  /// **'You can attach up to three screenshots.'**
  String get rptScreenshotLimit;

  /// No description provided for @rptScreenshotFailed.
  ///
  /// In en, this message translates to:
  /// **'That image couldn\'t be added. Please try another one.'**
  String get rptScreenshotFailed;

  /// No description provided for @rptDiagnosticsHeader.
  ///
  /// In en, this message translates to:
  /// **'Diagnostics'**
  String get rptDiagnosticsHeader;

  /// No description provided for @rptAttachLogs.
  ///
  /// In en, this message translates to:
  /// **'Attach diagnostic logs'**
  String get rptAttachLogs;

  /// No description provided for @rptAttachLogsDesc.
  ///
  /// In en, this message translates to:
  /// **'A record of what the app did, such as the screens it opened and any errors.'**
  String get rptAttachLogsDesc;

  /// No description provided for @rptLogsFooter.
  ///
  /// In en, this message translates to:
  /// **'Logs never include the text of your books, your questions, your name or your email.'**
  String get rptLogsFooter;

  /// No description provided for @rptPreview.
  ///
  /// In en, this message translates to:
  /// **'View what will be sent'**
  String get rptPreview;

  /// No description provided for @rptPreviewTitle.
  ///
  /// In en, this message translates to:
  /// **'What will be sent'**
  String get rptPreviewTitle;

  /// No description provided for @rptPreviewIntro.
  ///
  /// In en, this message translates to:
  /// **'This is everything that goes with your report, apart from your description and screenshots.'**
  String get rptPreviewIntro;

  /// No description provided for @rptPreviewDetails.
  ///
  /// In en, this message translates to:
  /// **'Device details'**
  String get rptPreviewDetails;

  /// No description provided for @rptPreviewLogs.
  ///
  /// In en, this message translates to:
  /// **'Diagnostic logs'**
  String get rptPreviewLogs;

  /// No description provided for @rptPreviewNoLogs.
  ///
  /// In en, this message translates to:
  /// **'Logs are turned off for this report.'**
  String get rptPreviewNoLogs;

  /// No description provided for @rptPreviewTrimmed.
  ///
  /// In en, this message translates to:
  /// **'Showing the most recent part. The full log is {size}.'**
  String rptPreviewTrimmed(String size);

  /// No description provided for @rptOtherWays.
  ///
  /// In en, this message translates to:
  /// **'Other ways to send logs'**
  String get rptOtherWays;

  /// No description provided for @rptShareLogs.
  ///
  /// In en, this message translates to:
  /// **'Share logs'**
  String get rptShareLogs;

  /// No description provided for @rptShareLogsDesc.
  ///
  /// In en, this message translates to:
  /// **'Send the log file through another app, such as Mail.'**
  String get rptShareLogsDesc;

  /// No description provided for @rptCopyLogs.
  ///
  /// In en, this message translates to:
  /// **'Copy logs'**
  String get rptCopyLogs;

  /// No description provided for @rptLogsCopied.
  ///
  /// In en, this message translates to:
  /// **'The logs are copied. You can paste them anywhere.'**
  String get rptLogsCopied;

  /// No description provided for @rptSend.
  ///
  /// In en, this message translates to:
  /// **'Send report'**
  String get rptSend;

  /// No description provided for @rptSending.
  ///
  /// In en, this message translates to:
  /// **'Sending…'**
  String get rptSending;

  /// No description provided for @rptSent.
  ///
  /// In en, this message translates to:
  /// **'Thank you! We received your report.'**
  String get rptSent;

  /// No description provided for @rptQueued.
  ///
  /// In en, this message translates to:
  /// **'You seem to be offline. We\'ll send your report as soon as you\'re back online.'**
  String get rptQueued;

  /// No description provided for @rptRejected.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t send this report. Please try again with fewer screenshots or a shorter description.'**
  String get rptRejected;

  /// Small-caps label over the passage where the reader stopped, on the library home.
  ///
  /// In en, this message translates to:
  /// **'You left off here'**
  String get homeLeftOffEyebrow;

  /// Settings row: the app's visual style (shapes, depth, motion), independent of colour theme.
  ///
  /// In en, this message translates to:
  /// **'App style'**
  String get appStyle;

  /// Hint under the App style picker.
  ///
  /// In en, this message translates to:
  /// **'How the whole app looks and moves. Colours still come from the theme.'**
  String get appStyleHint;

  /// Name of the default app style: soft, warm, lit by the book.
  ///
  /// In en, this message translates to:
  /// **'Lamplit'**
  String get styleLamplit;

  /// One-line description of the Lamplit style.
  ///
  /// In en, this message translates to:
  /// **'Soft and warm, lit by the book you are reading.'**
  String get styleLamplitBlurb;

  /// Name of the printed, ruled app style.
  ///
  /// In en, this message translates to:
  /// **'Letterpress'**
  String get styleLetterpress;

  /// One-line description of the Letterpress style.
  ///
  /// In en, this message translates to:
  /// **'Printed on paper, with fine rules and torn edges.'**
  String get styleLetterpressBlurb;

  /// Name of an app style made of layered coloured paper.
  ///
  /// In en, this message translates to:
  /// **'Cut Paper'**
  String get styleCutPaper;

  /// One-line description of the Cut Paper style.
  ///
  /// In en, this message translates to:
  /// **'Layers of coloured paper, cut and stacked.'**
  String get styleCutPaperBlurb;

  /// Name of an app style made of light and glass.
  ///
  /// In en, this message translates to:
  /// **'Aura'**
  String get styleAura;

  /// One-line description of the Aura style.
  ///
  /// In en, this message translates to:
  /// **'Light and glass, glowing in the dark.'**
  String get styleAuraBlurb;

  /// Name of the bold comic-book app style (brand word, not translated).
  ///
  /// In en, this message translates to:
  /// **'Ka-Chaow!'**
  String get styleKachaow;

  /// One-line description of the Ka-Chaow! style.
  ///
  /// In en, this message translates to:
  /// **'Bold, loud and fast, like a comic book.'**
  String get styleKachaowBlurb;

  /// Name of the near-invisible, calm app style.
  ///
  /// In en, this message translates to:
  /// **'Still'**
  String get styleStill;

  /// One-line description of the Still style.
  ///
  /// In en, this message translates to:
  /// **'Almost nothing on screen but the words.'**
  String get styleStillBlurb;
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
      <String>['en', 'tr'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'tr':
      return AppLocalizationsTr();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
