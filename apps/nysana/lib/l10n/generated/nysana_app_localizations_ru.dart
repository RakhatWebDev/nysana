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

  @override
  String get onboardingTitle => 'Найдём вас в реестре';

  @override
  String get onboardingIntro =>
      'Возможно, вы уже есть в реестре: по результатам турниров или профиль завёл тренер или родитель. Введите имя и год рождения.';

  @override
  String get onboardingFamilyName => 'Фамилия';

  @override
  String get onboardingGivenName => 'Имя';

  @override
  String get onboardingPatronymic => 'Отчество (необязательно)';

  @override
  String get onboardingLatinHint => 'Латиницей, как в паспорте';

  @override
  String get onboardingBirthYear => 'Год рождения';

  @override
  String get onboardingSearch => 'Найти';

  @override
  String get onboardingRequired => 'Заполните поле';

  @override
  String get onboardingYearInvalid => 'Введите год четырьмя цифрами';

  @override
  String get onboardingResultsTitle => 'Кто-то из них — вы?';

  @override
  String get onboardingResultsRecheck =>
      'Мы нашли похожие записи. Проверьте их, прежде чем создавать новый профиль.';

  @override
  String get onboardingNoResults =>
      'Похожих записей нет. Создайте свой профиль.';

  @override
  String get onboardingThisIsMe => 'Это я';

  @override
  String get onboardingNotHere => 'Меня здесь нет';

  @override
  String get onboardingCreateProfile => 'Создать профиль';

  @override
  String get onboardingOwned => 'Уже привязан к аккаунту';

  @override
  String get onboardingNoName => 'Имя не указано';

  @override
  String get onboardingClaimTitle => 'Запросить этот профиль?';

  @override
  String get onboardingClaimMessage =>
      'Администратор платформы проверит, что это вы, и привяжет профиль к вашему аккаунту. До этого профиль остаётся как есть.';

  @override
  String get onboardingClaimConfirm => 'Отправить заявку';

  @override
  String get onboardingRequestedTitle => 'Заявка отправлена';

  @override
  String get onboardingRequestedMessage =>
      'Её рассмотрит администратор платформы. Профиль появится в вашем аккаунте, когда заявку одобрят.';

  @override
  String get onboardingRegisterTitle => 'Ваш профиль';

  @override
  String get onboardingBirthDate => 'Дата рождения';

  @override
  String get onboardingBirthDateHint => 'ДД.ММ.ГГГГ';

  @override
  String get onboardingBirthDateInvalid => 'Введите дату в виде ДД.ММ.ГГГГ';

  @override
  String get onboardingBirthDatePrivate => 'Дату рождения видите только вы.';

  @override
  String get onboardingSex => 'Пол';

  @override
  String get onboardingSexMale => 'Мужской';

  @override
  String get onboardingSexFemale => 'Женский';

  @override
  String get onboardingSexRequired => 'Выберите пол';

  @override
  String get onboardingCountry => 'Страна';

  @override
  String get onboardingCountryKZ => 'Казахстан';

  @override
  String get onboardingCountryKG => 'Кыргызстан';

  @override
  String get onboardingCountryUZ => 'Узбекистан';

  @override
  String get onboardingCountryRU => 'Россия';

  @override
  String get onboardingCountryMN => 'Монголия';

  @override
  String get onboardingCountryCN => 'Китай';

  @override
  String get onboardingCountryTR => 'Турция';

  @override
  String get onboardingRegister => 'Получить Nysana ID';

  @override
  String get onboardingRegisteredTitle => 'Ваш номер Nysana ID';

  @override
  String get onboardingRegisteredMessage =>
      'Он ваш навсегда: один и тот же на всех турнирах, в лиге и тренировках.';

  @override
  String get onboardingToProfile => 'В профиль';

  @override
  String get onboardingHasProfile => 'У вас уже есть профиль Nysana ID';

  @override
  String get profileFindSelf => 'Найти себя';

  @override
  String get profileNoneInvite =>
      'Найдите себя в реестре Nysana ID или создайте профиль';

  @override
  String get profileClaimPending =>
      'Ваша заявка на профиль ждёт администратора платформы';
}
