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

  @override
  String get registryErrorNamesRequired =>
      'Тегі мен атын кемінде бір тілде көрсетіңіз.';

  @override
  String get registryErrorNamesInvalid =>
      'Аты қате жазылған. Тексеріп, қайта көріңіз.';

  @override
  String get registryErrorBirthDateRequired => 'Туған күнді көрсетіңіз.';

  @override
  String get registryErrorAlreadyRegistered =>
      'Сізде Nysana ID профилі бұрыннан бар.';

  @override
  String get registryErrorMinorRequiresGuardian =>
      'Баланың профилін ата-анасы немесе өкілі ашады; кейін бала оны «Бұл мен» арқылы өзіне ала алады';

  @override
  String get registryErrorProfileOwned => 'Профиль басқа аккаунтқа байланған';

  @override
  String get registryErrorRequestPending =>
      'Бұл профильге өтінім бұрын жіберілген.';

  @override
  String get registryErrorUnknownPerson =>
      'Бұл жазба тізілімде енді жоқ. Өзіңізді қайта іздеңіз.';

  @override
  String get registryErrorGuardianConsentRequired =>
      'Бала профиліне ата-анасының немесе өкілінің келісім белгісі қажет.';

  @override
  String get registryErrorRelationInvalid =>
      'Бұл адамға кім болып келетініңізді көрсетіңіз.';

  @override
  String get registryErrorMinorBirthDateLocked =>
      'Бала профиліндегі туған күнді тек платформа әкімшісі өзгерте алады.';

  @override
  String get registryErrorNotAuthorized =>
      'Бұл әрекетке құқығыңыз жоқ. Қайта кіріп, қайталаңыз.';

  @override
  String get registryErrorNetwork =>
      'Байланыс жоқ. Интернетті тексеріп, қайта көріңіз.';

  @override
  String get registryErrorUnknown => 'Бірдеңе дұрыс болмады. Қайта көріңіз.';

  @override
  String get signInGoogle => 'Google арқылы кіру';

  @override
  String get signInOr => 'немесе пошта арқылы';

  @override
  String get signInEmailLabel => 'Пошта';

  @override
  String get signInEmailSend => 'Код алу';

  @override
  String signInCodeSent(String email) {
    return '$email поштасына 6 таңбалы код жібердік. Хат бір минуттай жүруі мүмкін; «Спам» қалтасын да тексеріңіз.';
  }

  @override
  String get signInCodeLabel => 'Хаттағы код';

  @override
  String get signInVerify => 'Кіру';

  @override
  String get signInResend => 'Кодты қайта жіберу';

  @override
  String get signInResent => 'Жаңа код жіберілді.';

  @override
  String get signInChangeEmail => 'Басқа пошта';

  @override
  String get registryErrorClaimCodeInvalid =>
      'Бұл код жарамсыз. Карточкамен салыстырыңыз немесе аккредитациядан жаңасын сұраңыз.';

  @override
  String get registryErrorClaimCodeUsed =>
      'Бұл код қолданылған. Егер сіз болмасаңыз, аккредитациядан жаңасын сұраңыз.';

  @override
  String get registryErrorAdultClaimsSelf =>
      'Ересек адамның профилін тек өзі, өз аккаунтынан алады.';
}
