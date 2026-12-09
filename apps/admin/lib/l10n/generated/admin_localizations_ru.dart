// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'admin_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Russian (`ru`).
class AdminLocalizationsRu extends AdminLocalizations {
  AdminLocalizationsRu([String locale = 'ru']) : super(locale);

  @override
  String get appTitle => 'Nysana Admin';

  @override
  String get navRequests => 'Заявки';

  @override
  String get navPeople => 'Люди';

  @override
  String get refresh => 'Обновить';

  @override
  String get language => 'Язык';

  @override
  String get languageKk => 'Қазақша';

  @override
  String get languageRu => 'Русский';

  @override
  String get languageEn => 'English';

  @override
  String get signOut => 'Выйти';

  @override
  String get cancel => 'Отмена';

  @override
  String signedInAs(String email) {
    return 'Вы вошли как $email';
  }

  @override
  String get signInTitle => 'Вход оператора';

  @override
  String get signInSubtitle =>
      'Админкой пользуются только администраторы платформы.';

  @override
  String get signInUnavailable => 'Эта сборка не подключена к серверу.';

  @override
  String get deniedTitle => 'Этот аккаунт — не администратор платформы';

  @override
  String get deniedMessage =>
      'Войдите аккаунтом администратора. Администраторов назначают на сервере.';

  @override
  String get statusPending => 'Ждут решения';

  @override
  String get statusApproved => 'Одобрены';

  @override
  String get statusRejected => 'Отклонены';

  @override
  String get requestsEmptyPending => 'Заявок в ожидании нет';

  @override
  String get requestsEmpty => 'Здесь пока пусто';

  @override
  String get requestKindClaim => 'Передача профиля';

  @override
  String get requestKindMerge => 'Слияние дублей';

  @override
  String get requestKindNumberDispute => 'Спорный номер';

  @override
  String requestFrom(String email) {
    return 'От $email';
  }

  @override
  String get requestFromUnknown => 'аккаунт без почты';

  @override
  String requestSubmitted(String date) {
    return 'Подана $date';
  }

  @override
  String requestNote(String note) {
    return 'Комментарий: $note';
  }

  @override
  String get requestManagersTitle => 'Кто завёл профиль и управляет им';

  @override
  String get requestNoManagers => 'Профилем никто не управляет';

  @override
  String get relationCreator => 'завёл профиль';

  @override
  String get relationParent => 'родитель';

  @override
  String get relationCoach => 'тренер';

  @override
  String get relationOrganizer => 'организатор';

  @override
  String managerSince(String date) {
    return 'с $date';
  }

  @override
  String managerEnded(String date) {
    return 'до $date';
  }

  @override
  String requestResolved(String email, String date) {
    return 'Решил $email, $date';
  }

  @override
  String requestReason(String reason) {
    return 'Причина: $reason';
  }

  @override
  String get requestApprove => 'Одобрить';

  @override
  String get requestReject => 'Отклонить';

  @override
  String get requestOwnedWarning =>
      'У профиля уже есть владелец: одобрить не получится.';

  @override
  String get requestRequesterHasProfile =>
      'У заявителя уже есть свой профиль: одобрить не получится.';

  @override
  String approveTitle(String name, String number, String email) {
    return 'Передать профиль $name ($number) аккаунту $email?';
  }

  @override
  String get approveMessage =>
      'Аккаунт станет владельцем профиля. В приложении заявителя профиль появится без перезапуска.';

  @override
  String get approveEndManagers => 'Закрыть доступ нынешним управляющим';

  @override
  String get approveConfirm => 'Одобрить';

  @override
  String rejectTitle(String email) {
    return 'Отклонить заявку от $email?';
  }

  @override
  String get rejectReasonLabel => 'Причина (её увидит заявитель)';

  @override
  String get rejectConfirm => 'Отклонить';

  @override
  String get approvedToast => 'Заявка одобрена';

  @override
  String get rejectedToast => 'Заявка отклонена';

  @override
  String get peopleSearchLabel => 'Имя или номер Nysana ID';

  @override
  String get peopleSearchHint => 'например, Тестов Альфа или KZ-10001';

  @override
  String get peopleStart => 'Введите хотя бы две буквы имени или номер';

  @override
  String get peopleNotFound => 'Никого не нашли';

  @override
  String get chipMerged => 'Слит';

  @override
  String get chipOwned => 'Есть аккаунт';

  @override
  String get chipMinor => 'Ребёнок';

  @override
  String get chipAnonymized => 'Обезличен';

  @override
  String bornIn(String year) {
    return '$year г. р.';
  }

  @override
  String get personTitle => 'Человек';

  @override
  String get personNames => 'Имена';

  @override
  String get personBaseName => 'Имя в реестре';

  @override
  String get personLatin => 'Латиница';

  @override
  String get personBirthDate => 'Дата рождения';

  @override
  String get personSex => 'Пол';

  @override
  String get sexMale => 'мужской';

  @override
  String get sexFemale => 'женский';

  @override
  String get personCountry => 'Страна';

  @override
  String get personOwner => 'Аккаунт';

  @override
  String get personNoOwner => 'Аккаунт не привязан';

  @override
  String get personCreated => 'В реестре с';

  @override
  String get personManagers => 'Управляющие';

  @override
  String get personMergedInto => 'Слит в запись';

  @override
  String get personMergedFrom => 'Дубли, слитые в эту запись';

  @override
  String get personRequests => 'Заявки';

  @override
  String get personMerge => 'Слить с другой записью…';

  @override
  String get personUnmerge => 'Разъединить';

  @override
  String get mergePickTitle => 'Какая запись остаётся?';

  @override
  String mergePickHint(String number) {
    return '$number сольётся с выбранной записью; номер останется у выбранной.';
  }

  @override
  String mergeConfirmTitle(String from, String into) {
    return 'Слить $from в $into?';
  }

  @override
  String mergeConfirmMessage(String from, String into) {
    return '$from пропадёт из поиска и публичных страниц; у $into останутся номер и результаты. Это можно отменить.';
  }

  @override
  String get mergeConfirm => 'Слить';

  @override
  String get mergedToast => 'Записи слиты';

  @override
  String unmergeConfirmTitle(String number) {
    return 'Разъединить $number?';
  }

  @override
  String get unmergeConfirmMessage =>
      'Запись снова станет отдельной и вернётся в поиск.';

  @override
  String get unmergedToast => 'Слияние отменено';

  @override
  String get opErrorNetwork => 'Нет связи с сервером. Попробуйте ещё раз.';

  @override
  String get opErrorNotAuthorized =>
      'Это может только администратор платформы.';

  @override
  String get opErrorUnknownPerson => 'Такого человека нет в реестре.';

  @override
  String get opErrorUnknownRequest => 'Такой заявки больше нет.';

  @override
  String get opErrorRequestNotPending => 'Эту заявку уже разобрали.';

  @override
  String get opErrorProfileConflict =>
      'У профиля уже есть владелец, или у заявителя уже есть профиль.';

  @override
  String get opErrorMergeInvalid => 'Выберите другую запись.';

  @override
  String get opErrorMergeSourceMerged =>
      'Эта запись уже слита. Сначала разъедините её.';

  @override
  String get opErrorMergeTargetMerged =>
      'Выбранная запись сама слита. Выберите запись, в которую её слили.';

  @override
  String get opErrorMergeAnonymized => 'Обезличенные записи сливать нельзя.';

  @override
  String get opErrorNotMerged => 'Эта запись не слита.';

  @override
  String get opErrorUnknown => 'Что-то пошло не так. Попробуйте ещё раз.';
}
