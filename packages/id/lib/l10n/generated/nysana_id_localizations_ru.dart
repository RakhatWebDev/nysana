// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'nysana_id_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Russian (`ru`).
class NysanaIdLocalizationsRu extends NysanaIdLocalizations {
  NysanaIdLocalizationsRu([String locale = 'ru']) : super(locale);

  @override
  String get errorInvalidEmail =>
      'Похоже, в адресе почты ошибка. Проверьте его и попробуйте снова.';

  @override
  String get errorCodeInvalid =>
      'Неверный код. Проверьте его и попробуйте снова.';

  @override
  String get errorCodeExpired => 'Срок действия кода истёк. Запросите новый.';

  @override
  String get errorRateLimited =>
      'Слишком много попыток. Подождите минуту и попробуйте снова.';

  @override
  String get errorNetwork =>
      'Нет связи. Проверьте интернет и попробуйте снова.';

  @override
  String get errorCancelled => 'Вход отменён.';

  @override
  String get errorGoogleUnavailable =>
      'Вход через Google сейчас недоступен. Войдите по почте.';

  @override
  String get errorSessionExpired => 'Сеанс завершён. Войдите снова.';

  @override
  String get errorUnknown => 'Что-то пошло не так. Попробуйте снова.';

  @override
  String get registryErrorNamesRequired =>
      'Укажите фамилию и имя хотя бы на одном языке.';

  @override
  String get registryErrorNamesInvalid =>
      'Имя записано с ошибкой. Проверьте его и попробуйте снова.';

  @override
  String get registryErrorBirthDateRequired => 'Укажите дату рождения.';

  @override
  String get registryErrorAlreadyRegistered =>
      'У вас уже есть профиль Nysana ID.';

  @override
  String get registryErrorMinorRequiresGuardian =>
      'Профиль ребёнка создаёт родитель или представитель; позже ребёнок сможет забрать его через «Это я»';

  @override
  String get registryErrorProfileOwned =>
      'Профиль уже привязан к другому аккаунту';

  @override
  String get registryErrorRequestPending =>
      'Заявка на этот профиль уже отправлена.';

  @override
  String get registryErrorUnknownPerson =>
      'Этой записи больше нет в реестре. Поищите себя снова.';

  @override
  String get registryErrorGuardianConsentRequired =>
      'Для профиля ребёнка нужна отметка согласия родителя или представителя.';

  @override
  String get registryErrorRelationInvalid =>
      'Укажите, кем вы приходитесь этому человеку.';

  @override
  String get registryErrorMinorBirthDateLocked =>
      'Дату рождения в детском профиле может изменить только администратор платформы.';

  @override
  String get registryErrorNotAuthorized =>
      'Нет прав на это действие. Войдите снова и повторите.';

  @override
  String get registryErrorNetwork =>
      'Нет связи. Проверьте интернет и попробуйте снова.';

  @override
  String get registryErrorUnknown => 'Что-то пошло не так. Попробуйте снова.';

  @override
  String get signInGoogle => 'Войти через Google';

  @override
  String get signInOr => 'или по почте';

  @override
  String get signInEmailLabel => 'Почта';

  @override
  String get signInEmailSend => 'Получить код';

  @override
  String signInCodeSent(String email) {
    return 'Мы отправили 6-значный код на $email. Письмо может идти минуту; проверьте и папку «Спам».';
  }

  @override
  String get signInCodeLabel => 'Код из письма';

  @override
  String get signInVerify => 'Войти';

  @override
  String get signInResend => 'Отправить код ещё раз';

  @override
  String get signInResent => 'Новый код отправлен.';

  @override
  String get signInChangeEmail => 'Другая почта';

  @override
  String get registryErrorClaimCodeInvalid =>
      'Этот код не подходит. Сверьте его с карточкой или попросите новый на аккредитации.';

  @override
  String get registryErrorClaimCodeUsed =>
      'Этот код уже использован. Если это были не вы — попросите новый на аккредитации.';

  @override
  String get registryErrorAdultClaimsSelf =>
      'Профиль взрослого забирает только сам человек со своего аккаунта.';
}
