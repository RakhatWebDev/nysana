// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'nysana_app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Russian (`ru`).
class NysanaAppLocalizationsRu extends NysanaAppLocalizations {
  NysanaAppLocalizationsRu([String locale = 'ru']) : super(locale);

  @override
  String get appTitle => 'Nysana Live';

  @override
  String get shellTabHome => 'Главная';

  @override
  String get shellTabTournaments => 'Турниры';

  @override
  String get shellTabLeague => 'Лига';

  @override
  String get shellTabTraining => 'Тренировки';

  @override
  String get shellTabProfile => 'Профиль';

  @override
  String get shellNotFound => 'Такой страницы нет';

  @override
  String get shellNotFoundAction => 'На главную';

  @override
  String get homeTagline =>
      'Турниры, лига и тренировки лучников — в одном приложении';

  @override
  String get tournamentsEmpty =>
      'Здесь появятся официальные старты: заявки, сетки, судейство, итоги и протоколы';

  @override
  String get leagueEmpty =>
      'Здесь появятся регулярные круговые турниры по лигам: туры и таблицы';

  @override
  String get trainingEmpty =>
      'Здесь появится ваш дневник тренировок с аналитикой и связью с тренером';

  @override
  String get profileGuestInvite =>
      'Войдите, чтобы вести свой профиль и получить номер Nysana ID';

  @override
  String get profileSignIn => 'Войти';

  @override
  String get profilePlaceholder => 'Здесь будет ваш профиль Nysana ID';

  @override
  String get profileSignOut => 'Выйти';

  @override
  String get profileSignInTitle => 'Вход';

  @override
  String get profileSignInPlaceholder =>
      'Здесь будет вход по почте и через Google';

  @override
  String get profileSignInUnavailable =>
      'Эта сборка не подключена к серверу — вход недоступен';

  @override
  String get profilePublicPlaceholder =>
      'Здесь появится публичная страница спортсмена';

  @override
  String get profilePublicNotFound => 'Страница спортсмена не найдена';

  @override
  String get settingsLanguage => 'Язык';

  @override
  String get settingsLanguageKk => 'Қазақша';

  @override
  String get settingsLanguageRu => 'Русский';

  @override
  String get settingsLanguageEn => 'English';

  @override
  String get settingsTheme => 'Тема';

  @override
  String get settingsThemeSystem => 'Как в системе';

  @override
  String get settingsThemeLight => 'Светлая';

  @override
  String get settingsThemeDark => 'Тёмная';
}
