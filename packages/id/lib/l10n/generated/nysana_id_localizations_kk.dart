// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'nysana_id_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Kazakh (`kk`).
class NysanaIdLocalizationsKk extends NysanaIdLocalizations {
  NysanaIdLocalizationsKk([String locale = 'kk']) : super(locale);

  @override
  String get errorInvalidEmail =>
      'Пошта мекенжайы қате сияқты. Тексеріп, қайта көріңіз.';

  @override
  String get errorCodeInvalid => 'Код қате. Тексеріп, қайта көріңіз.';

  @override
  String get errorCodeExpired => 'Кодтың мерзімі өтті. Жаңа код сұраңыз.';

  @override
  String get errorRateLimited =>
      'Әрекет тым көп. Бір минут күтіп, қайта көріңіз.';

  @override
  String get errorNetwork =>
      'Байланыс жоқ. Интернетті тексеріп, қайта көріңіз.';

  @override
  String get errorCancelled => 'Кіру тоқтатылды.';

  @override
  String get errorGoogleUnavailable =>
      'Google арқылы кіру қазір қолжетімсіз. Пошта арқылы кіріңіз.';

  @override
  String get errorSessionExpired => 'Сеанс аяқталды. Қайта кіріңіз.';

  @override
  String get errorUnknown => 'Бірдеңе дұрыс болмады. Қайта көріңіз.';
}
