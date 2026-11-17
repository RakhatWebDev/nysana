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
}
