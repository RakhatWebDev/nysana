// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'admin_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Kazakh (`kk`).
class AdminLocalizationsKk extends AdminLocalizations {
  AdminLocalizationsKk([String locale = 'kk']) : super(locale);

  @override
  String get appTitle => 'Nysana Admin';

  @override
  String get navRequests => 'Өтінімдер';

  @override
  String get navPeople => 'Адамдар';

  @override
  String get refresh => 'Жаңарту';

  @override
  String get language => 'Тіл';

  @override
  String get languageKk => 'Қазақша';

  @override
  String get languageRu => 'Русский';

  @override
  String get languageEn => 'English';

  @override
  String get signOut => 'Шығу';

  @override
  String get cancel => 'Болдырмау';

  @override
  String signedInAs(String email) {
    return 'Сіз $email ретінде кірдіңіз';
  }

  @override
  String get signInTitle => 'Оператордың кіруі';

  @override
  String get signInSubtitle =>
      'Бұл басқару тақтасын тек платформа әкімшілері пайдаланады.';

  @override
  String get signInUnavailable => 'Бұл нұсқа серверге қосылмаған.';

  @override
  String get deniedTitle => 'Бұл аккаунт платформа әкімшісі емес';

  @override
  String get deniedMessage =>
      'Әкімші аккаунтымен кіріңіз. Әкімшілерді серверде тағайындайды.';

  @override
  String get statusPending => 'Шешім күтуде';

  @override
  String get statusApproved => 'Мақұлданған';

  @override
  String get statusRejected => 'Қабылданбаған';

  @override
  String get requestsEmptyPending => 'Күтудегі өтінім жоқ';

  @override
  String get requestsEmpty => 'Әзірге бос';

  @override
  String get requestKindClaim => 'Профильді беру';

  @override
  String get requestKindMerge => 'Қайталанғандарды біріктіру';

  @override
  String get requestKindNumberDispute => 'Даулы нөмір';

  @override
  String requestFrom(String email) {
    return 'Жіберген: $email';
  }

  @override
  String get requestFromUnknown => 'поштасыз аккаунт';

  @override
  String requestSubmitted(String date) {
    return 'Берілген күні: $date';
  }

  @override
  String requestNote(String note) {
    return 'Түсініктеме: $note';
  }

  @override
  String get requestManagersTitle => 'Профильді кім ашты және басқарады';

  @override
  String get requestNoManagers => 'Профильді ешкім басқармайды';

  @override
  String get relationCreator => 'профильді ашқан';

  @override
  String get relationParent => 'ата-ана';

  @override
  String get relationCoach => 'жаттықтырушы';

  @override
  String get relationOrganizer => 'ұйымдастырушы';

  @override
  String managerSince(String date) {
    return '$date бастап';
  }

  @override
  String managerEnded(String date) {
    return '$date дейін';
  }

  @override
  String requestResolved(String email, String date) {
    return 'Шешкен: $email, $date';
  }

  @override
  String requestReason(String reason) {
    return 'Себебі: $reason';
  }

  @override
  String get requestApprove => 'Мақұлдау';

  @override
  String get requestReject => 'Қабылдамау';

  @override
  String get requestOwnedWarning =>
      'Профильдің иесі бар: мақұлдау мүмкін емес.';

  @override
  String get requestRequesterHasProfile =>
      'Өтініш берушінің өз профилі бар: мақұлдау мүмкін емес.';

  @override
  String approveTitle(String name, String number, String email) {
    return '$name ($number) профилін $email аккаунтына беру керек пе?';
  }

  @override
  String get approveMessage =>
      'Аккаунт профильдің иесі болады. Өтініш берушінің қолданбасында профиль қайта іске қоспай-ақ шығады.';

  @override
  String get approveEndManagers =>
      'Қазіргі басқарушылардың қолжетімділігін жабу';

  @override
  String get approveConfirm => 'Мақұлдау';

  @override
  String rejectTitle(String email) {
    return '$email өтінімін қабылдамау керек пе?';
  }

  @override
  String get rejectReasonLabel => 'Себебі (өтініш беруші көреді)';

  @override
  String get rejectConfirm => 'Қабылдамау';

  @override
  String get approvedToast => 'Өтінім мақұлданды';

  @override
  String get rejectedToast => 'Өтінім қабылданбады';

  @override
  String get peopleSearchLabel => 'Аты немесе Nysana ID нөмірі';

  @override
  String get peopleSearchHint => 'мысалы, Тестов Альфа немесе KZ-10001';

  @override
  String get peopleStart => 'Аттың кемінде екі әрпін немесе нөмірді енгізіңіз';

  @override
  String get peopleNotFound => 'Ешкім табылмады';

  @override
  String get chipMerged => 'Біріктірілген';

  @override
  String get chipOwned => 'Аккаунты бар';

  @override
  String get chipMinor => 'Бала';

  @override
  String get chipAnonymized => 'Иесіздендірілген';

  @override
  String bornIn(String year) {
    return '$year ж. т.';
  }

  @override
  String get personTitle => 'Адам';

  @override
  String get personNames => 'Аттары';

  @override
  String get personBaseName => 'Тізілімдегі аты';

  @override
  String get personLatin => 'Латынша';

  @override
  String get personBirthDate => 'Туған күні';

  @override
  String get personSex => 'Жынысы';

  @override
  String get sexMale => 'ер';

  @override
  String get sexFemale => 'әйел';

  @override
  String get personCountry => 'Ел';

  @override
  String get personOwner => 'Аккаунт';

  @override
  String get personNoOwner => 'Аккаунт байланыстырылмаған';

  @override
  String get personCreated => 'Тізілімде';

  @override
  String get personManagers => 'Басқарушылар';

  @override
  String get personMergedInto => 'Біріктірілген жазба';

  @override
  String get personMergedFrom => 'Осы жазбаға біріктірілген қайталанғандар';

  @override
  String get personRequests => 'Өтінімдер';

  @override
  String get personMerge => 'Басқа жазбамен біріктіру…';

  @override
  String get personUnmerge => 'Біріктіруді болдырмау';

  @override
  String get mergePickTitle => 'Қай жазба қалады?';

  @override
  String mergePickHint(String number) {
    return '$number таңдалған жазбаға біріктіріледі; нөмір таңдалған жазбада қалады.';
  }

  @override
  String mergeConfirmTitle(String from, String into) {
    return '$from жазбасын $into жазбасына біріктіру керек пе?';
  }

  @override
  String mergeConfirmMessage(String from, String into) {
    return '$from іздеуден және жария беттерден жоғалады; $into нөмірі мен нәтижелерін сақтайды. Мұны болдырмауға болады.';
  }

  @override
  String get mergeConfirm => 'Біріктіру';

  @override
  String get mergedToast => 'Жазбалар біріктірілді';

  @override
  String unmergeConfirmTitle(String number) {
    return '$number біріктіруін болдырмау керек пе?';
  }

  @override
  String get unmergeConfirmMessage =>
      'Жазба қайтадан бөлек болып, іздеуге оралады.';

  @override
  String get unmergedToast => 'Біріктіру болдырылмады';

  @override
  String get opErrorNetwork => 'Сервермен байланыс жоқ. Қайталап көріңіз.';

  @override
  String get opErrorNotAuthorized => 'Мұны тек платформа әкімшісі жасай алады.';

  @override
  String get opErrorUnknownPerson => 'Мұндай адам тізілімде жоқ.';

  @override
  String get opErrorUnknownRequest => 'Мұндай өтінім енді жоқ.';

  @override
  String get opErrorRequestNotPending => 'Бұл өтінім шешіліп қойған.';

  @override
  String get opErrorProfileConflict =>
      'Профильдің иесі бар немесе өтініш берушінің профилі бар.';

  @override
  String get opErrorMergeInvalid => 'Басқа жазбаны таңдаңыз.';

  @override
  String get opErrorMergeSourceMerged =>
      'Бұл жазба біріктірілген. Алдымен біріктіруді болдырмаңыз.';

  @override
  String get opErrorMergeTargetMerged =>
      'Таңдалған жазба өзі біріктірілген. Ол біріктірілген жазбаны таңдаңыз.';

  @override
  String get opErrorMergeAnonymized =>
      'Иесіздендірілген жазбаларды біріктіруге болмайды.';

  @override
  String get opErrorNotMerged => 'Бұл жазба біріктірілмеген.';

  @override
  String get opErrorUnknown => 'Бірдеңе дұрыс болмады. Қайталап көріңіз.';
}
