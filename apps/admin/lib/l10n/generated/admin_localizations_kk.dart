// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'admin_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Kazakh (`kk`).
class AdminLocalizationsKk extends AdminLocalizations {
  AdminLocalizationsKk([String locale = 'kk']) : super(locale);

  @override
  String get arenaBroadcast => 'Бейнеэфир';

  @override
  String get arenaBroadcastHint =>
      'Сілтеме көрермендерге тек ашық турнир кезінде көрінеді. Ол эфирді іске қоспайды және трансляция кілтін қамтымайды.';

  @override
  String get arenaVideoUrl => 'YouTube ашық сілтемесі';

  @override
  String get arenaPermission =>
      'Бейнені жариялау құқығын және қатысушылардың қажетті келісімдерін растаймын.';

  @override
  String get arenaInvalidUrl =>
      'Қосымша параметрлерсіз ашық YouTube сілтемесін енгізіңіз.';

  @override
  String get arenaSaved => 'Эфир баптауы сақталды';

  @override
  String get arenaSaveLink => 'Сілтемені сақтау';

  @override
  String get arenaRemoveLink => 'Сілтемені алып тастау';

  @override
  String get arenaNoLink => 'Сілтеме орнатылмаған';

  @override
  String get arenaLinkConfigured => 'Сілтеме орнатылған';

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

  @override
  String get navLists => 'Тізімдер';

  @override
  String get back => 'Артқа';

  @override
  String get listsTitle => 'Қатысушылар тізімдері';

  @override
  String get listsIntro =>
      'Ұйымдастырушының қатысушылар тізімі (Excel) Nysana ID-ге айналады: әркімге профиль және аккредитацияға QR-карточка беріледі, спортшы Google арқылы кіріп, профилін алады.';

  @override
  String get listsUpload => 'Тізімді жүктеу';

  @override
  String get listsTemplate => 'Excel үлгісі';

  @override
  String get listsTemplateFile => 'Nysana қатысушылар үлгісі.xlsx';

  @override
  String get listsEmpty => 'Әзірге тізім жоқ';

  @override
  String listsCounts(int rows, int claimed) {
    return '$rows адам · кірді $claimed';
  }

  @override
  String get importTitle => 'Тізімді жүктеу';

  @override
  String get importHowTo =>
      'Бағандары бар кесте: тегі, аты, әкесінің аты (немесе бір «Аты-жөні» бағаны), туған күні не жылы, жынысы, аймақ, команда, атын жариялауға келісім (иә/жоқ, бос болуы мүмкін — аккредитацияда белгілейсіз). Тақырыптар қазақша, орысша не ағылшынша, кез келген ретпен. .xlsx не .csv.';

  @override
  String get importPick => 'Файлды таңдау';

  @override
  String get importPickAnother => 'Басқа файл';

  @override
  String get importNoBirthColumn =>
      'Туған күні бағаны жоқ: онсыз балаларды ересектерден ажырату мүмкін емес, сондықтан барлық жол шегерілді.';

  @override
  String importSummary(int total, int valid, int invalid) {
    return 'Жолдар: $total · дайын: $valid · қатесі бар: $invalid';
  }

  @override
  String get importInvalidHint =>
      'Қатесі бар жолдар жүктелмейді. Файлда түзетіп, кейін бөлек тізім ретінде жүктеңіз.';

  @override
  String rowNo(int row) {
    return '$row-жол';
  }

  @override
  String get importListTitle => 'Тізім атауы';

  @override
  String get importListTitleHint => 'мысалы, ҚР чемпионаты, 2027 қаңтар';

  @override
  String importMatch(int count) {
    return '$count жолды тізіліммен салыстыру';
  }

  @override
  String importMatched(int similar, int fresh) {
    return 'Тізілімде ұқсастар: $similar жол. Жаңа адамдар: $fresh.';
  }

  @override
  String get importNew => 'жаңа профиль';

  @override
  String get importSame => 'Сол адам:';

  @override
  String get importYearMatch => 'туған жылы сәйкес';

  @override
  String get importNewAnyway => 'Басқа адам — жаңа профиль';

  @override
  String importUnresolved(int count) {
    return '$count жол үшін таңдаңыз: сол адам ба, жаңа профиль ме.';
  }

  @override
  String importCreate(int count) {
    return 'ID мен кодтарды жасау ($count)';
  }

  @override
  String get sheetFileUnsupported =>
      'Тек .xlsx және .csv файлдары. Ескі .xls файлын Excel-де .xlsx етіп сақтаңыз.';

  @override
  String get sheetFileUnreadable =>
      'Файл оқылмады. Excel-де ашып, қайта сақтаңыз.';

  @override
  String get sheetFileNoHeader =>
      'Аты-жөні бар тақырып жолы табылмады. Баған атауларын тексеріңіз не үлгіні алыңыз.';

  @override
  String get issueMissingName => 'тегі мен аты жоқ';

  @override
  String get issueMissingBirth => 'туған күні жоқ';

  @override
  String get issueBadBirth => 'туған күні танылмады';

  @override
  String get issueBadSex => 'жынысы танылмады';

  @override
  String get issueBadConsent => 'келісім: иә не жоқ деп жазыңыз';

  @override
  String get issueDuplicateInFile => 'файлда екі рет';

  @override
  String listStats(int rows, int claimed, int consented) {
    return '$rows адам · кірді $claimed · келісім $consented';
  }

  @override
  String listQrSheet(int count) {
    return 'QR парағы, PDF ($count карточка)';
  }

  @override
  String get listCsv => 'Nysana ID бар CSV';

  @override
  String get listNoPublicUrl =>
      'QR парағы үшін спортшылар қосымшасының мекенжайы керек: әкімшілікті NYSANA_PUBLIC_URL-мен жинаңыз.';

  @override
  String get listRowNew => 'Жаңа ID';

  @override
  String get listRowLinked => 'Тізілімнен';

  @override
  String get listRowClaimed => 'Профиль алынды';

  @override
  String get listRowManaged => 'Ата-анасы не жаттықтырушы алды';

  @override
  String listRowCode(String code) {
    return 'Код $code';
  }

  @override
  String get listConsentGranted => 'Аты: жарияланады';

  @override
  String get listConsentRefused => 'Аты: жасырын (бас тартты)';

  @override
  String get listConsentUnknown => 'Келісім алынбаған';

  @override
  String get listRowActions => 'Әрекеттер';

  @override
  String get listConsentYes => 'Қағаздағы келісім: иә';

  @override
  String get listConsentNo => 'Қағаздағы келісім: жоқ';

  @override
  String get listReissue => 'Жаңа код (ескісі жұмыс істемейді)';

  @override
  String get listOpenPerson => 'Карточканы ашу';

  @override
  String get csvRow => 'Жол';

  @override
  String get csvName => 'Аты-жөні';

  @override
  String get csvLatin => 'Латынша';

  @override
  String get csvBirthYear => 'Туған жылы';

  @override
  String get csvRegion => 'Аймақ';

  @override
  String get csvTeam => 'Команда';

  @override
  String get csvConsent => 'Келісім';

  @override
  String get opErrorListExists =>
      'Бұл тізім сақталған. Оны «Тізімдерде» ашыңыз.';

  @override
  String get opErrorListInvalid => 'Тізімге атау беріңіз.';

  @override
  String get opErrorRowsInvalid => 'Тізімде 1-ден 2000-ға дейін адам болады.';

  @override
  String get opErrorRowInvalid => 'Жолда қате дерек бар.';

  @override
  String get opErrorRowNamesInvalid => 'Жолда аты-жөні толық емес.';

  @override
  String get opErrorRowPersonInvalid =>
      'Таңдалған жазба жоқ немесе біріктірілген. Қайта салыстырыңыз.';

  @override
  String get opErrorRowDuplicate => 'Бір адам екі жолға таңдалған.';

  @override
  String get opErrorUnknownList => 'Мұндай тізім жоқ.';

  @override
  String get opErrorProfileOwned => 'Профиль алынған — код керек емес.';

  @override
  String get opErrorHideInvalid => 'Жазба 500 таңбадан аспауы керек.';

  @override
  String get personNameSection => 'Нәтижелердегі есім';

  @override
  String get personNameShown =>
      'Жалпы ережемен көрсетіледі (адамның келісімі не турнир ұйымдастырушысының негізі).';

  @override
  String personNameHiddenSince(String date, String email) {
    return 'Өтініш бойынша $date бастап жасырылған · $email';
  }

  @override
  String personNameHiddenNote(String note) {
    return 'Жазба: $note';
  }

  @override
  String get personHideName => 'Есімді жасыру';

  @override
  String get personShowName => 'Есімді көрсету';

  @override
  String hideNameTitle(String name) {
    return '$name есімін жасыру керек пе?';
  }

  @override
  String get hideNameMessage =>
      'Барлық турнирдің кестелері мен торларында «Қатысушы № N» тұрады, орны мен есебі қалады. Жеке парақ ашылмайды. Жасыру келісімнен де, ұйымдастырушы негізінен де күшті.';

  @override
  String get hideNameNoteLabel => 'Кім және қалай сұрады (міндетті емес)';

  @override
  String get hiddenToast => 'Есім жасырылды';

  @override
  String showNameTitle(String name) {
    return '$name есімін көрсету керек пе?';
  }

  @override
  String get showNameMessage =>
      'Есім қайтадан жалпы ережемен көрінеді: адамның келісімі не турнир ұйымдастырушысының негізі бойынша. Мұны тек адамның өзі сұраса ғана жасаңыз.';

  @override
  String get shownToast => 'Есім қайта көрсетіледі';

  @override
  String get personAnonymize => 'Иесіздендіру';

  @override
  String personAnonymizedSince(String date, String email) {
    return '$date иесіздендірілді · $email';
  }

  @override
  String personAnonymizedReason(String reason) {
    return 'Негіз: $reason';
  }

  @override
  String anonymizeTitle(String name) {
    return '$name иесіздендіру керек пе?';
  }

  @override
  String get anonymizeMessage =>
      'Мұны қайтару мүмкін емес. Аты-жөні, туған күні, елі, құжаттары мен QR-кодтары өшіріледі. Жаттығулары, клубтардағы мүшелігі және қосымшаға кіруі жойылады. Турнир нәтижелері қалады: кестелерде «Қатысушы № N» тұрады. Біріктірілген көшірмелерге де қатысты.';

  @override
  String get anonymizeReasonLabel => 'Негіз: өтініш қайдан келді, есімсіз';

  @override
  String anonymizeConfirmLabel(String no) {
    return 'Растау үшін $no теріңіз';
  }

  @override
  String get anonymizedToast => 'Адам иесіздендірілді';

  @override
  String get opErrorAnonymizeInvalid =>
      'Негізді көрсетіңіз, 200 таңбаға дейін.';

  @override
  String get opErrorAnonymizeConfirm => 'Нөмір қате терілді.';

  @override
  String get opErrorAnonymizeStaff =>
      'Бұл платформа қызметкері: алдымен оны операторлардан алып тастаңыз.';

  @override
  String get navTournaments => 'Турнирлер';

  @override
  String get tournamentsTitle => 'Турнирлер';

  @override
  String get tournamentsIntro =>
      '«Үлкен турнир» белгісі онда атқан әрбір адамға профильде белгі береді. 1–3 орындардың медальдары бағдарлама қорытындысы бойынша өздігінен беріледі.';

  @override
  String get tournamentsMajor => 'Үлкен турнир';

  @override
  String get tournamentsEmpty => 'Әзірге турнир жоқ.';

  @override
  String get tournamentsPrivate => 'жасырын';

  @override
  String get majorOnToast => 'Турнир үлкен деп белгіленді';

  @override
  String get majorOffToast => 'Белгі алынды';

  @override
  String get opErrorUnknownTournament => 'Мұндай турнир жоқ.';

  @override
  String get setupNewTitle => 'Жаңа турнир';

  @override
  String get setupNewOrg => 'Ұйымдастырушы';

  @override
  String get setupNewNameRu => 'Атауы (орыс.)';

  @override
  String get setupNewNameKk => 'Атауы (қаз.)';

  @override
  String get setupNewSlug => 'Сілтемедегі атау: a-z, 0-9, сызықша';

  @override
  String get setupNewStarts => 'Басталуы (ЖЖЖЖ-АА-КК)';

  @override
  String get setupNewEnds => 'Аяқталуы (ЖЖЖЖ-АА-КК)';

  @override
  String get setupNewVenue => 'Өтетін орны';

  @override
  String get setupNewCreate => 'Құру';

  @override
  String get setupNewIncomplete =>
      'Атауын, сілтемедегі атауды және екі күнді толтырыңыз.';

  @override
  String get setupTabPrograms => 'Бағдарламалар';

  @override
  String get setupTabEntries => 'Қатысушылар';

  @override
  String get setupTabTargets => 'Нысаналар';

  @override
  String get setupTabStaff => 'Төрешілер';

  @override
  String get setupAddProgram => 'Бағдарлама қосу';

  @override
  String get setupAdd => 'Қосу';

  @override
  String get setupSave => 'Сақтау';

  @override
  String get setupRemove => 'Алып тастау';

  @override
  String get setupNoPrograms => 'Әзірге бағдарлама жоқ. Үлгіден қосыңыз.';

  @override
  String get setupStarted => 'басталды';

  @override
  String get setupStartedReadOnly =>
      'Іріктеу басталды: бағдарламаны өзгертуге болмайды.';

  @override
  String setupEntriesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count қатысушы',
      zero: 'қатысушы жоқ',
    );
    return '$_temp0';
  }

  @override
  String get setupFromList => 'Қатысушылар тізімінен';

  @override
  String get setupAddPerson => 'Nysana ID бойынша қосу';

  @override
  String get setupNoEntries => 'Әзірге қатысушы жоқ.';

  @override
  String get setupNoLists => 'Тізім жоқ. «Тізімдер» бөлімінде жүктеңіз.';

  @override
  String setupListResult(int added, int existing, int wrongSex, int noSex) {
    return 'Қосылды $added, бұрыннан бар $existing, басқа жыныс $wrongSex, тізімде жынысы жоқ $noSex.';
  }

  @override
  String setupPlaceInOrder(int count) {
    return 'Ретімен орналастыру, нысанаға $count';
  }

  @override
  String setupTarget(int number) {
    return 'Нысана $number';
  }

  @override
  String get setupTargetLabel => 'Нысана нөмірі';

  @override
  String get setupUnplaced => 'Нысанасыз';

  @override
  String get setupAddStaff => 'Төреші тағайындау';

  @override
  String get setupNoStaff => 'Әзірге ешкім тағайындалмаған.';

  @override
  String setupTargets(String list) {
    return 'нысаналар $list';
  }

  @override
  String get setupTargetsLabel => 'Осы төрешінің нысаналары';

  @override
  String get setupPlaceFirst =>
      'Алдымен қатысушыларды нысаналарға орналастырыңыз.';

  @override
  String get setupFindPerson => 'Адамды табу';

  @override
  String get setupFindPersonHint => 'Nysana ID немесе аты';

  @override
  String get setupNobodyFound => 'Ешкім табылмады.';

  @override
  String get setupCategoryMen => 'Ерлер';

  @override
  String get setupCategoryWomen => 'Әйелдер';

  @override
  String get setupRoleDirector => 'Директор';

  @override
  String get setupRoleHeadJudge => 'Бас төреші';

  @override
  String get setupRoleJudge => 'Төреші';

  @override
  String get setupRoleSecretary => 'Хатшы';

  @override
  String get setupStatusDraft => 'жоба';

  @override
  String get setupStatusEntriesOpen => 'өтінімдер ашық';

  @override
  String get setupStatusRunning => 'өтуде';

  @override
  String get setupStatusClosed => 'жабылды';

  @override
  String get setupStatusArchived => 'мұрағатта';

  @override
  String get opErrorSlugTaken => 'Бұл сілтеме атауы бос емес.';

  @override
  String get opErrorBadSlug => 'Сілтеме атауы: 3–64 таңба a-z, 0-9, сызықша.';

  @override
  String get opErrorBadDates => 'Аяқталуы басталуынан ерте.';

  @override
  String get opErrorBadProgram =>
      'Бұл үлгіден бағдарлама құрастыру мүмкін емес.';

  @override
  String get opErrorProgramExists => 'Мұндай бағдарлама турнирде бар.';

  @override
  String get opErrorHasEntries =>
      'Бағдарламада қатысушылар бар: алдымен оларды алып тастаңыз.';

  @override
  String get opErrorEntryExists => 'Бұл адам бағдарламада бар.';

  @override
  String get opErrorAlreadyStarted => 'Іріктеу басталды: өзгертуге болмайды.';

  @override
  String get opErrorBadTargets => 'Нысана немесе орын қате.';

  @override
  String get opErrorBadRole => 'Белгісіз рөл.';

  @override
  String get opErrorJudgeScopeRequired =>
      'Төрешіге бағдарлама мен нысаналар керек.';

  @override
  String get opErrorNotFound => 'Табылмады: мүмкін, бұрын жойылған.';

  @override
  String get navConsole => 'Пульт';

  @override
  String get consoleTitle => 'Бас төреші пульті';

  @override
  String get consoleIntro =>
      'Бағдарлама іріктеуі қадаммен: ережелер, бастау, енгізу, жабу, тексеру, бекіту, жариялау. Әр қадам — сіздің қолыңыз қойылған журнал оқиғасы.';

  @override
  String get consoleEmpty => 'Пульт рөлі бар турнир жоқ.';

  @override
  String get consoleReadOnly => 'тек қарау';

  @override
  String get consoleQualification => 'іріктеу';

  @override
  String get consolePublished => 'Қорытынды жарияланды';

  @override
  String get consoleStepRules => 'Ережелер';

  @override
  String get consoleStepStart => 'Бастау';

  @override
  String get consoleStepClose => 'Енгізуді жабу';

  @override
  String get consoleStepValidate => 'Тексеру';

  @override
  String get consoleStepCertify => 'Бекіту';

  @override
  String get consoleStepPublish => 'Жариялау';

  @override
  String get consoleHintRules =>
      'Воркер бағдарлама ережелерін тексерді; техникалық делегат бекітеді. Содан кейін өзгертуге болмайды.';

  @override
  String get consoleHintStart =>
      'Бастау кім қай нысанада ататынын бекітеді. Содан кейін төрешілер сериялар енгізеді.';

  @override
  String get consoleHintClose =>
      'Төрешілер сериялар енгізуде. Барлығының сериялары тапсырылғанда енгізуді жабыңыз.';

  @override
  String get consoleHintValidate =>
      'Енгізу жабық. Кестені және воркер белгілерін тексеріп, кезеңді тексерілді деп белгілеңіз.';

  @override
  String get consoleHintCertify =>
      'Бекіту қорытындыны ресми етеді. Содан кейін тек кері қайтару арқылы өзгереді.';

  @override
  String get consoleHintPublish =>
      'Жариялау бекітілген қорытындыны турнирдің ашық бетінде көрсетеді.';

  @override
  String get consoleHintDone => 'Іріктеу аяқталды.';

  @override
  String get consoleActionRules => 'Ережелерді бекіту';

  @override
  String get consoleActionStart => 'Іріктеуді бастау';

  @override
  String get consoleActionClose => 'Енгізуді жабу';

  @override
  String get consoleActionValidate => 'Тексерілді деп белгілеу';

  @override
  String get consoleActionCertify => 'Қорытындыны бекіту';

  @override
  String get consoleActionPublish => 'Қорытындыны жариялау';

  @override
  String get consoleConfirmPlain => 'Бұл журналға сіздің қолыңызбен жазылады.';

  @override
  String get consoleConfirmStart =>
      'Орындар кестедегідей бекітіледі. Кейін өзгерту — бөлек шешім.';

  @override
  String get consoleConfirmClose =>
      'Төрешілер бұл кезеңнің серияларын енді енгізе алмайды.';

  @override
  String get consoleConfirmCertify => 'Қорытынды ресми болады.';

  @override
  String get consoleConfirmPublish => 'Қорытындыны турнир бетінде бәрі көреді.';

  @override
  String consoleSent(String step) {
    return 'Дайын: $step';
  }

  @override
  String get consoleQuarantined =>
      'Сервер шешімді карантинге жіберді: қаралуды күтеді.';

  @override
  String consoleOnlyRole(String role) {
    return 'Бұл қадамды жасайды: $role';
  }

  @override
  String get consoleBlockRulesNotChecked =>
      'Воркер ережелерді әлі тексермеді. Ол іске қосылған ба?';

  @override
  String get consoleBlockRulesInvalid =>
      'Воркер ережелерден қате тапты: бағдарламаны конструкторда түзетіңіз.';

  @override
  String get consoleBlockNoEntries => 'Бағдарламада қатысушы жоқ.';

  @override
  String get consoleBlockUnplaced =>
      'Алдымен барлығын нысаналарға орналастырыңыз (конструктор, «Нысаналар»).';

  @override
  String get consoleReasonNotAuthorized =>
      'Қабылданбады: бұл қадамға құқығыңыз жоқ.';

  @override
  String get consoleReasonRulesNotApproved =>
      'Қабылданбады: ережелер әлі бекітілмеген.';

  @override
  String get consoleReasonPreviousStage =>
      'Қабылданбады: алдыңғы кезең бекітілмеген.';

  @override
  String get consoleReasonSnapshot => 'Қабылданбады: орындар тізімі қате.';

  @override
  String get consoleReasonAlreadyStarted => 'Кезең басталып қойған.';

  @override
  String get consoleReasonNotOpen => 'Қабылданбады: кезең енді ашық емес.';

  @override
  String get consoleReasonStale =>
      'Қабылданбады: воркер журналды әлі қуып жетпеді. Бір минуттан кейін қайталаңыз.';

  @override
  String consoleReasonOther(String reason) {
    return 'Сервер қабылдамады: $reason';
  }

  @override
  String get consoleWorkerNotYet =>
      'Воркер кезеңді әлі өңдемеді: қосындылар мен орындар кейін шығады.';

  @override
  String consoleWorkerError(String error) {
    return 'Воркер қатесі: $error';
  }

  @override
  String get consoleFlagTie => 'Шекарада теңдік: жеребе керек.';

  @override
  String consoleFlagOther(String flag) {
    return 'Воркер белгісі: $flag';
  }

  @override
  String consoleQuarantineCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Карантинде $count оқиға',
    );
    return '$_temp0';
  }

  @override
  String get consoleColTarget => 'Нысана';

  @override
  String get consoleColArcher => 'Садақшы';

  @override
  String get consoleColEnds => 'Серия тапсырылды/енгізілді';

  @override
  String get consoleColTotal => 'Қосынды';

  @override
  String get consoleColRank => 'Орын';

  @override
  String get setupRoleTechnicalDelegate => 'Техникалық делегат';

  @override
  String get consoleRoleChiefSecretary => 'Бас хатшы';

  @override
  String get consoleDrawLots => 'Жеребе тарту';

  @override
  String get consoleLotsDrawn => 'Жеребе тартылды: воркер орындарды жаңартады.';

  @override
  String get consoleReasonProtestWindow =>
      'Қабылданбады: наразылық терезесі әлі ашық.';

  @override
  String consoleProtestWindow(String time) {
    return 'Наразылық терезесі $time дейін ашық: тексеру одан кейін.';
  }

  @override
  String get consoleBracket => 'Тор';

  @override
  String get bracketStepStart => 'Торды құру';

  @override
  String get bracketHintStart =>
      'Тор іріктеу орындары бойынша құрылып, бірден басталады. Содан кейін төрешілер сайыстарды енгізеді.';

  @override
  String get bracketHintClose =>
      'Төрешілер сайыстарды енгізеді. Барлық сайыс аяқталғанда енгізуді жап.';

  @override
  String bracketConfirmStart(int size) {
    return 'Іріктеу орындары бойынша $size орындық торды құрып, бастау керек пе? Оны қайта құру мүмкін емес.';
  }

  @override
  String get bracketBlockQualification => 'Алдымен іріктеуді бекіт.';

  @override
  String get bracketBlockSeeds =>
      'Воркер садақшыларды әлі орналастырмады. Ол іске қосылған ба?';

  @override
  String bracketBlockOpen(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count сайыс әлі аяқталмаған.',
    );
    return '$_temp0';
  }

  @override
  String get bracketFinal => 'Финал';

  @override
  String get bracketThird => '3-орын үшін';

  @override
  String bracketRoundOf(int n) {
    return '1/$n';
  }

  @override
  String get bracketNoMatches => 'Екі садақшысы бар сайыс әлі жоқ.';

  @override
  String get bracketStatusPending => 'күтуде';

  @override
  String get bracketStatusInProgress => 'жүріп жатыр';

  @override
  String get bracketStatusDecided => 'аяқталды';

  @override
  String get bracketStatusVoid => 'бос';

  @override
  String get bracketByShootoff => 'қайта ату';

  @override
  String get bracketByJudged => 'ортаға жақын';

  @override
  String get bracketJudgedHint =>
      'Раундтардан кейін тең. Қайта ату жебелері де тең болса, ортаға кім жақын екенін таңда:';

  @override
  String bracketJudgedConfirm(String name) {
    return '$name сайыста жеңеді: ортаға жақын. Жазу керек пе?';
  }

  @override
  String get bracketJudgedDone => 'Шешім жазылды.';

  @override
  String get bracketComplete => 'Сайысты аяқтау';

  @override
  String bracketCompleteConfirm(String a, String b) {
    return '$a — $b сайысын аяқтау керек пе? Одан кейін тек түзету өзгертеді.';
  }

  @override
  String get bracketCompleteDone => 'Сайыс аяқталды.';

  @override
  String get setupWholeProgram => 'бүкіл бағдарлама (тор)';

  @override
  String get setupTargetsNone =>
      'Нысана таңдалмаған: төреші бүкіл бағдарламада жұмыс істеп, тор сайыстарын өзі таңдайды.';

  @override
  String get consoleQueue => 'Даулы';

  @override
  String get queueQuarantine => 'Карантин';

  @override
  String get queueConflicts => 'Әртүрлі мәндер';

  @override
  String queueEnd(int n) {
    return '$n-сериясы';
  }

  @override
  String queueRound(int n) {
    return '$n-раунд';
  }

  @override
  String queueShootoff(int n) {
    return '$n-қайта ату';
  }

  @override
  String queueBy(String name) {
    return 'енгізген: $name';
  }

  @override
  String get queueReasonOutsideAssignment => 'төрешінің тағайындауынан тыс';

  @override
  String get queueReasonAuthority => 'растаудан кейінгі түзетуге негіз керек';

  @override
  String get queueReasonDevice => 'қайтарылған телефоннан';

  @override
  String get queueAccept => 'Қабылдау';

  @override
  String get queueReject => 'Қабылдамау';

  @override
  String get queueAcceptConfirm =>
      'Оқиғаны қабылдау керек пе? Ол есепке кіреді.';

  @override
  String get queueRejectConfirm =>
      'Оқиғаны қабылдамау керек пе? Ол есепке кірмейді.';

  @override
  String get queueResolved => 'Шешім жазылды.';

  @override
  String queueTake(String value) {
    return '$value алу';
  }

  @override
  String get queueOther => 'Басқа мән';

  @override
  String queueCorrectConfirm(String value, String name, String what) {
    return '$name, $what: $value жазу керек пе?';
  }

  @override
  String get queueCorrect => 'Жазу';

  @override
  String get queueCorrected => 'Түзетілді.';

  @override
  String get queueValueLabel => 'Мән';

  @override
  String get queueInvalid => 'рұқсат етілмеген мән';

  @override
  String get queueOnlyHeadJudge => 'Бас төреші шешеді.';

  @override
  String get setupLeagueTop => 'Жоғары лига';

  @override
  String setupLeagueLetter(String letter) {
    return '$letter лигасы';
  }

  @override
  String get consoleLeague => 'Лига';

  @override
  String get leagueStepStart => 'Лиганы бастау';

  @override
  String get leagueHintStart =>
      'Айналмалы турнир тізім ретімен құрылады: әр турда кім кіммен, қай нысанада атады. Содан кейін төрешілер матчтарды енгізеді.';

  @override
  String get leagueHintClose =>
      'Төрешілер матчтарды енгізеді. Барлық матч аяқталғанда енгізуді жап.';

  @override
  String leagueConfirmStart(int count, int matches) {
    return '$count қатысушы, $matches матч: лиганы бастау керек пе? Кестені қайта құруға болмайды.';
  }

  @override
  String get leagueBlockRules => 'Алдымен ережелерді бекіт.';

  @override
  String get leagueBlockFew => 'Лигада кемінде екі қатысушы болуы керек.';

  @override
  String leagueTour(int n) {
    return '$n-тур';
  }

  @override
  String leagueTarget(int n) {
    return '$n-нысана';
  }

  @override
  String get leagueTable => 'Кесте';

  @override
  String get leagueColPoints => 'Ұпай';

  @override
  String get leagueColSets => 'ЖПС';

  @override
  String get leagueColHits => 'ТОС';

  @override
  String get leagueColWdl => 'Ж-Т-Ұ';

  @override
  String get leagueStatusDraw => 'тең';

  @override
  String get leagueStatusUnconfirmed => 'растауды күтеді';

  @override
  String get navPilot => 'Пилот';

  @override
  String get pilotTitle => 'Пилот';

  @override
  String get pilotIntro =>
      'Пилоттағы садақшылар не хабарлайды, қолданбада не құлайды және апта сайын қанша адам пайдаланады. Күніне бір рет қарау.';

  @override
  String get pilotTabOpen => 'Жаңа';

  @override
  String get pilotTabResolved => 'Қаралған';

  @override
  String get pilotTabErrors => 'Құлаулар';

  @override
  String get pilotTabWeekly => 'Апталар бойынша';

  @override
  String get pilotOpenEmpty => 'Жаңа хабар жоқ';

  @override
  String get pilotResolvedEmpty => 'Әзірге қаралғаны жоқ';

  @override
  String get pilotGuest => 'қонақ';

  @override
  String pilotFromScreen(String screen) {
    return '$screen экранынан';
  }

  @override
  String get pilotOpenPerson => 'Адам';

  @override
  String get pilotResolve => 'Қаралды';

  @override
  String get pilotReopen => 'Жаңаға қайтару';

  @override
  String get pilotShowShot => 'Суретті көрсету';

  @override
  String get pilotErrorsEmpty => '7 күнде құлау жоқ';

  @override
  String get pilotErrorsIntro =>
      'Соңғы 7 күн, бірдей қателер бірге, жиілері жоғарыда. Жазбалар 90 күн сақталады.';

  @override
  String pilotErrorInstalls(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count телефонда',
    );
    return '$_temp0';
  }

  @override
  String pilotErrorLast(String when) {
    return 'соңғысы $when';
  }

  @override
  String get pilotWeeklyEmpty => 'Әзірге дерек жоқ';

  @override
  String get pilotWeeklyIntro =>
      'Анонимді есептегіш: телефондар (орнатулар), атсыз. Апта — дүйсенбіден жексенбіге дейін, Қазақстан уақыты.';

  @override
  String pilotWeekOf(String date) {
    return '$date аптасы';
  }

  @override
  String pilotWeekActive(int active, int trained) {
    return 'Қолданбаны ашқандар: $active · жаттығу жазғандар: $trained';
  }

  @override
  String get pilotBackTitle => 'Қайта ала ма';

  @override
  String get pilotBackIntro =>
      'Алғаш ашылған аптасы бойынша телефондар: 1, 2 және 4 аптадан кейін олардың нешеуі қолданбаны ашып, жаттығу жазды. Ортақ тақтадағы жаттығу тек тақтаны жүргізген адамда көрінеді.';

  @override
  String pilotBackCohort(String date, int size) {
    return 'Алғаш ашылғаны: $date аптасы · телефон: $size';
  }

  @override
  String pilotBackLine(int weeks, int active, int trained) {
    return '$weeks аптадан кейін: ашқандар $active, жаттығу жазғандар $trained';
  }

  @override
  String pilotBackEarly(int weeks) {
    return '$weeks аптадан кейін: әлі ерте';
  }

  @override
  String get pilotTopScreens => 'Жиі ашылатын экрандар';

  @override
  String pilotScreenLine(int installs, int views) {
    return 'телефон: $installs, ашылу: $views';
  }

  @override
  String get pilotTabOpenRound => 'Ашық тур';

  @override
  String get pilotTabSeasons => 'Тур маусымдары';

  @override
  String get orIntro =>
      'Аптаның барлық әрекеттері. Аяқталған тақтадағы бірінші әрекет есептеледі, онда толық 5 сериясы бар кемінде үш клуб мүшесі болуы керек. «Алып тастау» — шағым бойынша.';

  @override
  String orWeekOf(String from, String to) {
    return '$from — $to аптасы';
  }

  @override
  String get orPrev => 'Өткен апта';

  @override
  String get orNext => 'Келесі апта';

  @override
  String get orEmpty => 'Бұл аптада әрекет жоқ';

  @override
  String get orCounted => 'Есепте';

  @override
  String orReason(String code) {
    String _temp0 = intl.Intl.selectLogic(code, {
      'not_finished': 'Тақта аяқталмаған',
      'not_full': '5 серияның бәрі емес',
      'few_witnesses': 'Үштен аз куә',
      'excluded': 'Оператор алып тастады',
      'no_sex': 'Жынысы көрсетілмеген',
      'later_attempt': 'Аптаның бірінші әрекеті емес',
      'disowned': '«Бұл мен емес» деді',
      'other': 'Есепке кірмейді',
    });
    return '$_temp0';
  }

  @override
  String orSex(String sex) {
    String _temp0 = intl.Intl.selectLogic(sex, {
      'm': 'ер',
      'f': 'әйел',
      'other': 'жынысы жоқ',
    });
    return '$_temp0';
  }

  @override
  String orHits(int hits) {
    return '25-тен $hits';
  }

  @override
  String get orExclude => 'Алып тастау';

  @override
  String get orRestore => 'Қайтару';

  @override
  String get orExcludeTitle => 'Нәтижені алып тастау';

  @override
  String get orExcludeReason => 'Себебі (операторларға көрінеді)';

  @override
  String orError(String code) {
    return 'Орындалмады: $code';
  }

  @override
  String get seasonsIntro =>
      'Маусым күндері — федерация күнтізбесі бойынша. Маусым кестесіне садақшының ең үздік апталарының қосындысы кіреді; олардың саны осында беріледі. Маусымдар қиылыспайды.';

  @override
  String get seasonsEmpty => 'Маусымдар әлі жоқ';

  @override
  String get seasonAdd => 'Маусым қосу';

  @override
  String get seasonName => 'Атауы';

  @override
  String get seasonStarts => 'Басы (ЖЖЖЖ-АА-КК)';

  @override
  String get seasonEnds => 'Соңы (ЖЖЖЖ-АА-КК)';

  @override
  String get seasonBest => 'Есептелетін үздік апталар';

  @override
  String get seasonSave => 'Сақтау';

  @override
  String get seasonDelete => 'Жою';

  @override
  String seasonLine(String from, String to, int best) {
    return '$from — $to · үздік апта: $best';
  }

  @override
  String seasonError(String code) {
    String _temp0 = intl.Intl.selectLogic(code, {
      'season_overlap': 'Маусым басқасымен қиылысады',
      'season_invalid': 'Күндер мен апта санын тексер',
      'other': 'Сақталмады',
    });
    return '$_temp0';
  }

  @override
  String get navLessons => 'Сабақтар';

  @override
  String get lessonsTitle => 'Сабақтар';

  @override
  String get lessonsIntro =>
      'Қосымшаға арналған видеосабақтар. Видеоның өзі YouTube, Instagram немесе TikTok-та, мұнда тек қазақша және/немесе орысша сілтеме. Жасырын сабақ қосымшада көрінбейді. «Ашылды» — соңғы 30 күнде сабақ неше рет ашылды (анонимді).';

  @override
  String get lessonsEmpty => 'Сабақтар әлі жоқ';

  @override
  String get lessonAdd => 'Сабақ қосу';

  @override
  String get lessonEdit => 'Сабақ';

  @override
  String get lessonTopicLabel => 'Тақырып';

  @override
  String lessonTopic(String topic) {
    String _temp0 = intl.Intl.selectLogic(topic, {
      'beginner': 'Жаңадан бастағандарға',
      'technique': 'Техника',
      'gear': 'Жабдық',
      'rules': 'Ату түрлерінің ережелері',
      'other': 'Басқа',
    });
    return '$_temp0';
  }

  @override
  String get lessonTitleKk => 'Қазақша атауы';

  @override
  String get lessonTitleRu => 'Орысша атауы';

  @override
  String get lessonDescriptionKk => 'Қазақша сипаттама';

  @override
  String get lessonDescriptionRu => 'Орысша сипаттама';

  @override
  String get lessonUrlKk => 'Қазақша видео сілтемесі';

  @override
  String get lessonUrlRu => 'Орысша видео сілтемесі';

  @override
  String get lessonUrlHint =>
      'Кемінде бір сілтеме: https://youtu.be/…, youtube.com, instagram.com немесе tiktok.com';

  @override
  String get lessonMinutesLabel => 'Ұзақтығы, минут (міндетті емес)';

  @override
  String get lessonShownInApp => 'Қосымшада көрсету';

  @override
  String get lessonSave => 'Сақтау';

  @override
  String get lessonDelete => 'Жою';

  @override
  String get lessonDeleteConfirm => 'Сабақты жою керек пе?';

  @override
  String get lessonUp => 'Жоғары';

  @override
  String get lessonDown => 'Төмен';

  @override
  String get lessonShown => 'Көрінеді';

  @override
  String get lessonHidden => 'Жасырын';

  @override
  String get lessonHasKk => 'kk';

  @override
  String get lessonHasRu => 'ru';

  @override
  String lessonMinutes(int count) {
    return '$count мин';
  }

  @override
  String lessonOpens(int count) {
    return 'Ашылды: $count';
  }

  @override
  String lessonError(String code) {
    String _temp0 = intl.Intl.selectLogic(code, {
      'lesson_url':
          'Сілтеме: тек https, YouTube, Instagram немесе TikTok, кемінде біреу',
      'lesson_invalid':
          'Тақырып және кемінде бір тілде атау керек; ұзақтығы 1–600 минут',
      'unknown_lesson': 'Сабақ енді жоқ',
      'not_authorized': 'Оператор құқығы жоқ',
      'other': 'Болмады, байланысты тексер',
    });
    return '$_temp0';
  }

  @override
  String get tournamentsVote => '«Кім жеңеді» дауыс беру';

  @override
  String get tournamentsVoteAll => 'Барлық айналымнан';

  @override
  String get tournamentsVoteFrom1 => 'Тек финал';

  @override
  String get tournamentsVoteFrom2 => 'Жартылай финалдан';

  @override
  String get tournamentsVoteFrom3 => '1/4 финалдан';

  @override
  String get tournamentsVoteFrom4 => '1/8 финалдан';

  @override
  String get tournamentsVoteFrom5 => '1/16 финалдан';

  @override
  String get voteSavedToast => 'Дауыс беру айналымы сақталды';

  @override
  String get setupTabMedia => 'Медиа';

  @override
  String get mediaIntro =>
      'Мобилографқа арналған сәттер мен бейне атаулары, Nysana-да жазылған есеп бойынша.';

  @override
  String get mediaPrivate =>
      'Турнир әлі ашық емес: көрермендер көргенде сәттер шығады.';

  @override
  String get mediaReload => 'Жаңарту';

  @override
  String get mediaAllDays => 'Барлық күн';

  @override
  String get mediaPerfectRounds => 'Мінсіз раундтар';

  @override
  String get mediaCopyList => 'Тізімді көшіру';

  @override
  String get mediaCsv => 'CSV жүктеу';

  @override
  String get mediaNoMoments => 'Әзірге сәттер жоқ';

  @override
  String get mediaVideoTitle => 'YouTube үшін атау';

  @override
  String mediaLanguage(String lang) {
    String _temp0 = intl.Intl.selectLogic(lang, {
      'kk': 'Қазақша',
      'ru': 'Орысша',
      'other': '$lang',
    });
    return '$_temp0';
  }

  @override
  String get mediaNameHidden => 'Есім жасырылған: бұл сайысқа ашық атау жоқ.';

  @override
  String get mediaCopyTitle => 'Атауын көшіру';

  @override
  String get mediaCopyDescription => 'Сипаттамасын көшіру';

  @override
  String get mediaClose => 'Жабу';

  @override
  String get mediaCopied => 'Көшірілді';

  @override
  String get mediaPlates => 'Монтаж бен OBS-қа арналған табло';

  @override
  String get mediaPlatesIntro =>
      'Архивте әр раундтан кейінгі 1920×1080 мөлдір фонды суреттер бар: монтажда бейненің үстіне қойыңыз. OBS сілтемесі — сол табло тікелей эфирде («Браузер» көзі, 1920×1080).';

  @override
  String get mediaPlatesAll => 'Барлық сайыстар';

  @override
  String get mediaPlatesNone => 'Жартылай финалдан бастап сайыстар әлі жоқ';

  @override
  String get mediaPlatesDownload => 'Таблоны жүктеу (ZIP)';

  @override
  String get mediaPlatesObs => 'OBS сілтемесін көшіру';

  @override
  String get opErrorPrizePoolEmpty =>
      'Ұтыс ойнайтын ешкім жоқ: профилін алғандардың бәрі ұтып қойды.';

  @override
  String get opErrorInvalidPrize =>
      'Сыйлық атауын жазыңыз (100 таңбаға дейін).';

  @override
  String get setupTabPrizes => 'Ұтыс';

  @override
  String get prizeIntro =>
      'Турнирдің Nysana профилін алған (QR арқылы кірген) садақшылары қатысады. Жеңімпазды сервер таңдап, жазып қояды. Ұтқан адам қайта қатыспайды.';

  @override
  String get prizeWholeTournament => 'Бүкіл турнир';

  @override
  String prizePool(int eligible, int participants, int owned) {
    return 'Барабанда: $eligible. Қатысушылар $participants, профилімен $owned.';
  }

  @override
  String get prizeName => 'Сыйлық';

  @override
  String get prizeDraw => 'Ұтыс ойнау';

  @override
  String get prizeHistory => 'Ойналды';

  @override
  String get prizeNone => 'Әлі ештеңе ойналған жоқ';

  @override
  String get prizeShow => 'Экранға';

  @override
  String get prizeNotHanded => 'Тапсырылмады';

  @override
  String get prizeNotHandedConfirm =>
      '«Тапсырылмады» деп белгілейміз бе? Бұл адам енді қатыспайды, сыйлықты қайта ойнауға болады.';

  @override
  String get prizeCancel => 'Болдырмау';

  @override
  String get prizeWinner => 'Жеңімпаз';

  @override
  String get prizeClose => 'Жабу';

  @override
  String get protocolTitle => 'Қорытынды хаттама';

  @override
  String get protocolHint =>
      'Жария бағдарламадағы барлық кезең жарияланғаннан кейін жүктеуге болады.';

  @override
  String get protocolUnavailable =>
      'Жарияланған хаттама әзірге қолжетімсіз. Кезеңдерді, көрінуін және қорытынды орындарды тексеріңіз.';

  @override
  String get protocolHtml => 'Хаттама · басып шығару / PDF';

  @override
  String get protocolCsv => 'CSV жүктеу';

  @override
  String get protocolDownloaded => 'Файл браузерге берілді';

  @override
  String get protocolExportFailed => 'Хаттаманы дайындау мүмкін болмады';

  @override
  String get protocolNote => 'Ескертпе';

  @override
  String get protocolDisclaimer =>
      'Nysana Live жарияланған нәтижелерінің көшірмесі. Электрондық қолтаңба емес және ұйымдастырушы қол қойған хаттаманы алмастырмайды.';

  @override
  String get protocolSnapshot => 'Деректер көшірмесі (UTC)';

  @override
  String get protocolBib => 'Қатысушы №';

  @override
  String get protocolDelegation => 'Делегация';

  @override
  String get protocolCountry => 'Ел';

  @override
  String get protocolHidden => 'Қатысушы';

  @override
  String get protocolAggregate => 'Жалпы есеп';

  @override
  String get protocolFinal => 'Қорытынды орындар';

  @override
  String get protocolStage => 'Кезең';

  @override
  String get protocolTournament => 'Турнир';

  @override
  String get protocolProgram => 'Бағдарлама';

  @override
  String get protocolStatus => 'Қатысу мәртебесі';

  @override
  String get protocolActive => 'Қатысушы';

  @override
  String get protocolWithdrawn => 'Бас тартты';

  @override
  String get protocolDns => 'Бастамады';

  @override
  String get protocolDsq => 'Дисквалификация';
}
