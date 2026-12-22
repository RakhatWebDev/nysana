// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'admin_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Russian (`ru`).
class AdminLocalizationsRu extends AdminLocalizations {
  AdminLocalizationsRu([String locale = 'ru']) : super(locale);

  @override
  String get arenaBroadcast => 'Видеоэфир';

  @override
  String get arenaBroadcastHint =>
      'Ссылка видна зрителям только во время публичного турнира. Она не запускает трансляцию и не содержит ключа вещания.';

  @override
  String get arenaVideoUrl => 'Публичная ссылка YouTube';

  @override
  String get arenaPermission =>
      'Подтверждаю право на публикацию видео и необходимые согласия участников.';

  @override
  String get arenaInvalidUrl =>
      'Укажите публичную ссылку YouTube без дополнительных параметров.';

  @override
  String get arenaSaved => 'Настройка эфира сохранена';

  @override
  String get arenaSaveLink => 'Сохранить ссылку';

  @override
  String get arenaRemoveLink => 'Убрать ссылку';

  @override
  String get arenaNoLink => 'Ссылка не задана';

  @override
  String get arenaLinkConfigured => 'Ссылка настроена';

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
  String get sexMale => 'м';

  @override
  String get sexFemale => 'ж';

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

  @override
  String get navLists => 'Списки';

  @override
  String get back => 'Назад';

  @override
  String get listsTitle => 'Списки участников';

  @override
  String get listsIntro =>
      'Список участников от организатора (Excel) превращается в Nysana ID: каждому — профиль и QR-карточка на аккредитацию, по которой спортсмен забирает профиль, войдя через Google.';

  @override
  String get listsUpload => 'Загрузить список';

  @override
  String get listsTemplate => 'Шаблон Excel';

  @override
  String get listsTemplateFile => 'Шаблон участников Nysana.xlsx';

  @override
  String get listsEmpty => 'Списков пока нет';

  @override
  String listsCounts(int rows, int claimed) {
    return '$rows чел. · вошли $claimed';
  }

  @override
  String get importTitle => 'Загрузка списка';

  @override
  String get importHowTo =>
      'Таблица со столбцами: фамилия, имя, отчество (или один столбец «ФИО»), дата или год рождения, пол, регион, команда, согласие на публикацию имени (да/нет, можно пусто — отметите на аккредитации). Заголовки на казахском, русском или английском, в любом порядке. Формат .xlsx или .csv.';

  @override
  String get importPick => 'Выбрать файл';

  @override
  String get importPickAnother => 'Другой файл';

  @override
  String get importNoBirthColumn =>
      'Нет столбца с датой рождения: без неё детей не отличить от взрослых, поэтому все строки отложены.';

  @override
  String importSummary(int total, int valid, int invalid) {
    return 'Строк: $total · готово: $valid · с ошибками: $invalid';
  }

  @override
  String get importInvalidHint =>
      'Строки с ошибками не загружаются. Исправьте их в файле и загрузите позже отдельным списком.';

  @override
  String rowNo(int row) {
    return 'стр. $row';
  }

  @override
  String get importListTitle => 'Название списка';

  @override
  String get importListTitleHint => 'например, Чемпионат РК, январь 2027';

  @override
  String importMatch(int count) {
    return 'Сверить $count строк с реестром';
  }

  @override
  String importMatched(int similar, int fresh) {
    return 'Похожие в реестре: $similar строк. Новых людей: $fresh.';
  }

  @override
  String get importNew => 'новый профиль';

  @override
  String get importSame => 'Это он(а):';

  @override
  String get importYearMatch => 'год рождения совпадает';

  @override
  String get importNewAnyway => 'Другой человек — новый профиль';

  @override
  String importUnresolved(int count) {
    return 'Выберите для $count строк: тот же человек или новый профиль.';
  }

  @override
  String importCreate(int count) {
    return 'Создать ID и коды ($count)';
  }

  @override
  String get sheetFileUnsupported =>
      'Только файлы .xlsx и .csv. Старый .xls сохраните в Excel как .xlsx.';

  @override
  String get sheetFileUnreadable =>
      'Файл не читается. Откройте его в Excel и сохраните заново.';

  @override
  String get sheetFileNoHeader =>
      'Не найдена строка заголовков с именами. Проверьте названия столбцов или возьмите шаблон.';

  @override
  String get issueMissingName => 'нет фамилии и имени';

  @override
  String get issueMissingBirth => 'нет даты рождения';

  @override
  String get issueBadBirth => 'дата рождения не распознана';

  @override
  String get issueBadSex => 'пол не распознан';

  @override
  String get issueBadConsent => 'согласие: пишите да или нет';

  @override
  String get issueDuplicateInFile => 'дважды в файле';

  @override
  String listStats(int rows, int claimed, int consented) {
    return '$rows чел. · вошли $claimed · согласие $consented';
  }

  @override
  String listQrSheet(int count) {
    return 'Лист QR, PDF ($count карточек)';
  }

  @override
  String get listCsv => 'CSV с Nysana ID';

  @override
  String get listNoPublicUrl =>
      'Для листа QR нужен адрес приложения спортсменов: соберите админку с NYSANA_PUBLIC_URL.';

  @override
  String get listRowNew => 'Новый ID';

  @override
  String get listRowLinked => 'Из реестра';

  @override
  String get listRowClaimed => 'Профиль забран';

  @override
  String get listRowManaged => 'Забрал родитель или тренер';

  @override
  String listRowCode(String code) {
    return 'Код $code';
  }

  @override
  String get listConsentGranted => 'Имя: публикуется';

  @override
  String get listConsentRefused => 'Имя: скрыто (отказ)';

  @override
  String get listConsentUnknown => 'Согласие не собрано';

  @override
  String get listRowActions => 'Действия';

  @override
  String get listConsentYes => 'Согласие на бумаге: да';

  @override
  String get listConsentNo => 'Согласие на бумаге: нет';

  @override
  String get listReissue => 'Новый код (старый перестанет работать)';

  @override
  String get listOpenPerson => 'Открыть карточку';

  @override
  String get csvRow => 'Строка';

  @override
  String get csvName => 'ФИО';

  @override
  String get csvLatin => 'Латиница';

  @override
  String get csvBirthYear => 'Год рождения';

  @override
  String get csvRegion => 'Регион';

  @override
  String get csvTeam => 'Команда';

  @override
  String get csvConsent => 'Согласие';

  @override
  String get opErrorListExists =>
      'Этот список уже сохранён. Откройте его в «Списках».';

  @override
  String get opErrorListInvalid => 'Дайте списку название.';

  @override
  String get opErrorRowsInvalid => 'В списке от 1 до 2000 человек.';

  @override
  String get opErrorRowInvalid => 'В строке неверные данные.';

  @override
  String get opErrorRowNamesInvalid => 'В строке неполное имя.';

  @override
  String get opErrorRowPersonInvalid =>
      'Выбранной записи реестра больше нет или она слита. Сверьте заново.';

  @override
  String get opErrorRowDuplicate => 'Один человек выбран для двух строк.';

  @override
  String get opErrorUnknownList => 'Такого списка нет.';

  @override
  String get opErrorProfileOwned => 'Профиль уже забран — код не нужен.';

  @override
  String get opErrorHideInvalid => 'Заметка — не длиннее 500 знаков.';

  @override
  String get personNameSection => 'Имя в результатах';

  @override
  String get personNameShown =>
      'Показывается по общим правилам (согласие человека или основание организатора турнира).';

  @override
  String personNameHiddenSince(String date, String email) {
    return 'Скрыто по просьбе с $date · $email';
  }

  @override
  String personNameHiddenNote(String note) {
    return 'Заметка: $note';
  }

  @override
  String get personHideName => 'Скрыть имя';

  @override
  String get personShowName => 'Показать имя';

  @override
  String hideNameTitle(String name) {
    return 'Скрыть имя $name?';
  }

  @override
  String get hideNameMessage =>
      'В таблицах и сетках всех турниров будет «Участник № N», место и счёт останутся. Личная страница перестанет открываться. Скрытие сильнее согласия и основания организатора.';

  @override
  String get hideNameNoteLabel => 'Кто попросил и как (необязательно)';

  @override
  String get hiddenToast => 'Имя скрыто';

  @override
  String showNameTitle(String name) {
    return 'Показать имя $name?';
  }

  @override
  String get showNameMessage =>
      'Имя снова будет видно по общим правилам: по согласию человека или по основанию организатора турнира. Делайте это, только если человек сам попросил.';

  @override
  String get shownToast => 'Имя снова показывается';

  @override
  String get personAnonymize => 'Обезличить';

  @override
  String personAnonymizedSince(String date, String email) {
    return 'Обезличен $date · $email';
  }

  @override
  String personAnonymizedReason(String reason) {
    return 'Основание: $reason';
  }

  @override
  String anonymizeTitle(String name) {
    return 'Обезличить $name?';
  }

  @override
  String get anonymizeMessage =>
      'Это нельзя отменить. Сотрутся имя, дата рождения, страна, документы и QR-коды. Удалятся тренировки, членство в клубах и вход в приложение. Результаты турниров останутся: в таблицах будет «Участник № N». Касается и слитых дублей.';

  @override
  String get anonymizeReasonLabel => 'Основание: откуда просьба, без имени';

  @override
  String anonymizeConfirmLabel(String no) {
    return 'Наберите $no для подтверждения';
  }

  @override
  String get anonymizedToast => 'Человек обезличен';

  @override
  String get opErrorAnonymizeInvalid => 'Укажите основание, до 200 знаков.';

  @override
  String get opErrorAnonymizeConfirm => 'Номер набран неверно.';

  @override
  String get opErrorAnonymizeStaff =>
      'Это сотрудник платформы: сначала уберите его из операторов.';

  @override
  String get navTournaments => 'Турниры';

  @override
  String get tournamentsTitle => 'Турниры';

  @override
  String get tournamentsIntro =>
      'Отметка «Большой турнир» даёт каждому, кто в нём стрелял, значок в профиле. Медали за 1–3 места выдаются сами по итогам программ.';

  @override
  String get tournamentsMajor => 'Большой турнир';

  @override
  String get tournamentsEmpty => 'Турниров пока нет.';

  @override
  String get tournamentsPrivate => 'скрыт';

  @override
  String get majorOnToast => 'Турнир отмечен большим';

  @override
  String get majorOffToast => 'Отметка снята';

  @override
  String get opErrorUnknownTournament => 'Такого турнира нет.';

  @override
  String get setupNewTitle => 'Новый турнир';

  @override
  String get setupNewOrg => 'Организатор';

  @override
  String get setupNewNameRu => 'Название (рус.)';

  @override
  String get setupNewNameKk => 'Название (каз.)';

  @override
  String get setupNewSlug => 'Имя в ссылке: a-z, 0-9, дефис';

  @override
  String get setupNewStarts => 'Начало (ГГГГ-ММ-ДД)';

  @override
  String get setupNewEnds => 'Конец (ГГГГ-ММ-ДД)';

  @override
  String get setupNewVenue => 'Место';

  @override
  String get setupNewCreate => 'Создать';

  @override
  String get setupNewIncomplete => 'Заполни название, имя в ссылке и обе даты.';

  @override
  String get setupTabPrograms => 'Программы';

  @override
  String get setupTabEntries => 'Участники';

  @override
  String get setupTabTargets => 'Мишени';

  @override
  String get setupTabStaff => 'Судьи';

  @override
  String get setupAddProgram => 'Добавить программу';

  @override
  String get setupAdd => 'Добавить';

  @override
  String get setupSave => 'Сохранить';

  @override
  String get setupRemove => 'Убрать';

  @override
  String get setupNoPrograms => 'Программ пока нет. Добавь из пресета.';

  @override
  String get setupStarted => 'началась';

  @override
  String get setupStartedReadOnly =>
      'Квалификация началась: программу менять нельзя.';

  @override
  String setupEntriesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count участников',
      few: '$count участника',
      one: '$count участник',
      zero: 'нет участников',
    );
    return '$_temp0';
  }

  @override
  String get setupFromList => 'Из списка участников';

  @override
  String get setupAddPerson => 'Добавить по Nysana ID';

  @override
  String get setupNoEntries => 'Участников пока нет.';

  @override
  String get setupNoLists => 'Списков нет. Загрузи список в «Списки».';

  @override
  String setupListResult(int added, int existing, int wrongSex, int noSex) {
    return 'Добавлено $added, уже были $existing, другой пол $wrongSex, без пола в списке $noSex.';
  }

  @override
  String setupPlaceInOrder(int count) {
    return 'Расставить по порядку, по $count на мишень';
  }

  @override
  String setupTarget(int number) {
    return 'Мишень $number';
  }

  @override
  String get setupTargetLabel => 'Номер мишени';

  @override
  String get setupUnplaced => 'Без мишени';

  @override
  String get setupAddStaff => 'Назначить судью';

  @override
  String get setupNoStaff => 'Пока никто не назначен.';

  @override
  String setupTargets(String list) {
    return 'мишени $list';
  }

  @override
  String get setupTargetsLabel => 'Мишени этого судьи';

  @override
  String get setupPlaceFirst => 'Сначала расставь участников по мишеням.';

  @override
  String get setupFindPerson => 'Найти человека';

  @override
  String get setupFindPersonHint => 'Nysana ID или имя';

  @override
  String get setupNobodyFound => 'Никого не нашли.';

  @override
  String get setupCategoryMen => 'Мужчины';

  @override
  String get setupCategoryWomen => 'Женщины';

  @override
  String get setupRoleDirector => 'Директор';

  @override
  String get setupRoleHeadJudge => 'Главный судья';

  @override
  String get setupRoleJudge => 'Судья';

  @override
  String get setupRoleSecretary => 'Секретарь';

  @override
  String get setupStatusDraft => 'черновик';

  @override
  String get setupStatusEntriesOpen => 'заявки открыты';

  @override
  String get setupStatusRunning => 'идёт';

  @override
  String get setupStatusClosed => 'закрыт';

  @override
  String get setupStatusArchived => 'в архиве';

  @override
  String get opErrorSlugTaken => 'Это имя в ссылке уже занято.';

  @override
  String get opErrorBadSlug => 'Имя в ссылке: 3–64 знака a-z, 0-9, дефис.';

  @override
  String get opErrorBadDates => 'Конец раньше начала.';

  @override
  String get opErrorBadProgram => 'Из этого пресета программу не собрать.';

  @override
  String get opErrorProgramExists => 'Такая программа уже есть в турнире.';

  @override
  String get opErrorHasEntries =>
      'В программе есть участники: сначала убери их.';

  @override
  String get opErrorEntryExists => 'Этот человек уже в программе.';

  @override
  String get opErrorAlreadyStarted => 'Квалификация началась: менять нельзя.';

  @override
  String get opErrorBadTargets => 'Неверная мишень или позиция.';

  @override
  String get opErrorBadRole => 'Неизвестная роль.';

  @override
  String get opErrorJudgeScopeRequired => 'Судье нужны программа и мишени.';

  @override
  String get opErrorNotFound => 'Не найдено: возможно, уже удалено.';

  @override
  String get navConsole => 'Пульт';

  @override
  String get consoleTitle => 'Пульт главного судьи';

  @override
  String get consoleIntro =>
      'Квалификация программы по шагам: правила, старт, ввод, закрытие, проверка, утверждение, публикация. Каждый шаг — событие журнала с твоей подписью.';

  @override
  String get consoleEmpty => 'Нет турниров, где у тебя роль пульта.';

  @override
  String get consoleReadOnly => 'только просмотр';

  @override
  String get consoleQualification => 'квалификация';

  @override
  String get consolePublished => 'Итоги опубликованы';

  @override
  String get consoleStepRules => 'Правила';

  @override
  String get consoleStepStart => 'Старт';

  @override
  String get consoleStepClose => 'Закрыть ввод';

  @override
  String get consoleStepValidate => 'Проверка';

  @override
  String get consoleStepCertify => 'Утверждение';

  @override
  String get consoleStepPublish => 'Публикация';

  @override
  String get consoleHintRules =>
      'Воркер проверил правила программы; технический делегат их утверждает. После этого их не поменять.';

  @override
  String get consoleHintStart =>
      'Старт фиксирует, кто и на какой мишени стреляет. После него судьи вводят подходы.';

  @override
  String get consoleHintClose =>
      'Судьи вводят подходы. Закрой ввод, когда у всех сданы все подходы.';

  @override
  String get consoleHintValidate =>
      'Ввод закрыт. Проверь таблицу и отметки воркера, затем отметь этап проверенным.';

  @override
  String get consoleHintCertify =>
      'Утверждение делает итоги официальными. После него итоги меняются только через отзыв.';

  @override
  String get consoleHintPublish =>
      'Публикация показывает утверждённые итоги на открытой странице турнира.';

  @override
  String get consoleHintDone => 'Квалификация завершена.';

  @override
  String get consoleActionRules => 'Утвердить правила';

  @override
  String get consoleActionStart => 'Начать квалификацию';

  @override
  String get consoleActionClose => 'Закрыть ввод';

  @override
  String get consoleActionValidate => 'Отметить проверенным';

  @override
  String get consoleActionCertify => 'Утвердить итоги';

  @override
  String get consoleActionPublish => 'Опубликовать итоги';

  @override
  String get consoleConfirmPlain => 'Это запишется в журнал с твоей подписью.';

  @override
  String get consoleConfirmStart =>
      'Места фиксируются как в таблице. Поменять их потом — отдельное решение.';

  @override
  String get consoleConfirmClose =>
      'Судьи больше не смогут вводить подходы этого этапа.';

  @override
  String get consoleConfirmCertify => 'Итоги станут официальными.';

  @override
  String get consoleConfirmPublish => 'Итоги увидят все на странице турнира.';

  @override
  String consoleSent(String step) {
    return 'Готово: $step';
  }

  @override
  String get consoleQuarantined =>
      'Сервер отправил решение в карантин: оно ждёт разбора.';

  @override
  String consoleOnlyRole(String role) {
    return 'Этот шаг делает: $role';
  }

  @override
  String get consoleBlockRulesNotChecked =>
      'Воркер ещё не проверил правила. Он запущен?';

  @override
  String get consoleBlockRulesInvalid =>
      'Воркер нашёл ошибки в правилах: поправь программу в конструкторе.';

  @override
  String get consoleBlockNoEntries => 'В программе нет участников.';

  @override
  String get consoleBlockUnplaced =>
      'Сначала расставь всех по мишеням (конструктор, «Мишени»).';

  @override
  String get consoleReasonNotAuthorized =>
      'Отклонено: у тебя нет права на этот шаг.';

  @override
  String get consoleReasonRulesNotApproved =>
      'Отклонено: правила ещё не утверждены.';

  @override
  String get consoleReasonPreviousStage =>
      'Отклонено: предыдущий этап не утверждён.';

  @override
  String get consoleReasonSnapshot =>
      'Отклонено: список мест неверен (кто-то дважды или на занятом месте).';

  @override
  String get consoleReasonAlreadyStarted => 'Этап уже начат.';

  @override
  String get consoleReasonNotOpen => 'Отклонено: этап уже не открыт.';

  @override
  String get consoleReasonStale =>
      'Отклонено: воркер ещё не догнал журнал. Повтори через минуту.';

  @override
  String consoleReasonOther(String reason) {
    return 'Сервер отклонил: $reason';
  }

  @override
  String get consoleWorkerNotYet =>
      'Воркер ещё не обработал этап: суммы и места появятся после него.';

  @override
  String consoleWorkerError(String error) {
    return 'Ошибка воркера: $error';
  }

  @override
  String get consoleFlagTie => 'Равенство на границе выхода: нужен жребий.';

  @override
  String consoleFlagOther(String flag) {
    return 'Отметка воркера: $flag';
  }

  @override
  String consoleQuarantineCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count событий в карантине',
      few: '$count события в карантине',
      one: '$count событие в карантине',
    );
    return '$_temp0';
  }

  @override
  String get consoleColTarget => 'Мишень';

  @override
  String get consoleColArcher => 'Лучник';

  @override
  String get consoleColEnds => 'Подходов сдано/введено';

  @override
  String get consoleColTotal => 'Сумма';

  @override
  String get consoleColRank => 'Место';

  @override
  String get setupRoleTechnicalDelegate => 'Технический делегат';

  @override
  String get consoleRoleChiefSecretary => 'Главный секретарь';

  @override
  String get consoleDrawLots => 'Провести жребий';

  @override
  String get consoleLotsDrawn => 'Жребий проведён: воркер обновит места.';

  @override
  String get consoleReasonProtestWindow =>
      'Отклонено: окно протестов ещё открыто.';

  @override
  String consoleProtestWindow(String time) {
    return 'Окно протестов открыто до $time: проверка возможна после него.';
  }

  @override
  String get consoleBracket => 'Сетка';

  @override
  String get bracketStepStart => 'Построить сетку';

  @override
  String get bracketHintStart =>
      'Сетка строится по посеву квалификации и сразу стартует. После этого судьи вводят матчи.';

  @override
  String get bracketHintClose =>
      'Судьи вводят матчи. Закрой ввод, когда все матчи завершены.';

  @override
  String bracketConfirmStart(int size) {
    return 'Построить сетку на $size мест по посеву квалификации и начать? Перестроить её будет нельзя.';
  }

  @override
  String get bracketBlockQualification => 'Сначала утверди квалификацию.';

  @override
  String get bracketBlockSeeds => 'Воркер ещё не посеял лучников. Он запущен?';

  @override
  String bracketBlockOpen(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Не завершено $count матчей.',
      few: 'Не завершены $count матча.',
      one: 'Не завершён $count матч.',
    );
    return '$_temp0';
  }

  @override
  String get bracketFinal => 'Финал';

  @override
  String get bracketThird => 'За 3 место';

  @override
  String bracketRoundOf(int n) {
    return '1/$n';
  }

  @override
  String get bracketNoMatches => 'Пока нет матчей с двумя лучниками.';

  @override
  String get bracketStatusPending => 'ждёт';

  @override
  String get bracketStatusInProgress => 'идёт';

  @override
  String get bracketStatusDecided => 'завершён';

  @override
  String get bracketStatusVoid => 'пустой';

  @override
  String get bracketByShootoff => 'перестрелка';

  @override
  String get bracketByJudged => 'ближе к центру';

  @override
  String get bracketJudgedHint =>
      'Ничья после раундов. Когда и стрелы перестрелки равны, выбери, кто ближе к центру:';

  @override
  String bracketJudgedConfirm(String name) {
    return '$name выигрывает матч: ближе к центру. Записать?';
  }

  @override
  String get bracketJudgedDone => 'Решение записано.';

  @override
  String get bracketComplete => 'Завершить матч';

  @override
  String bracketCompleteConfirm(String a, String b) {
    return 'Завершить матч $a — $b? После этого его меняет только исправление.';
  }

  @override
  String get bracketCompleteDone => 'Матч завершён.';

  @override
  String get setupWholeProgram => 'вся программа (сетка)';

  @override
  String get setupTargetsNone =>
      'Мишени не выбраны: судья работает на всю программу и сам выбирает матчи сетки.';

  @override
  String get consoleQueue => 'Спорное';

  @override
  String get queueQuarantine => 'Карантин';

  @override
  String get queueConflicts => 'Разные значения';

  @override
  String queueEnd(int n) {
    return 'подход $n';
  }

  @override
  String queueRound(int n) {
    return 'раунд $n';
  }

  @override
  String queueShootoff(int n) {
    return 'перестрелка $n';
  }

  @override
  String queueBy(String name) {
    return 'ввёл $name';
  }

  @override
  String get queueReasonOutsideAssignment => 'вне назначения судьи';

  @override
  String get queueReasonAuthority =>
      'исправление после подтверждения, нужно основание';

  @override
  String get queueReasonDevice => 'с отозванного телефона';

  @override
  String get queueAccept => 'Принять';

  @override
  String get queueReject => 'Отклонить';

  @override
  String get queueAcceptConfirm => 'Принять событие? Оно войдёт в счёт.';

  @override
  String get queueRejectConfirm => 'Отклонить событие? В счёт оно не войдёт.';

  @override
  String get queueResolved => 'Решение записано.';

  @override
  String queueTake(String value) {
    return 'Взять $value';
  }

  @override
  String get queueOther => 'Другое значение';

  @override
  String queueCorrectConfirm(String value, String name, String what) {
    return 'Записать $value за $name, $what?';
  }

  @override
  String get queueCorrect => 'Записать';

  @override
  String get queueCorrected => 'Исправлено.';

  @override
  String get queueValueLabel => 'Значение';

  @override
  String get queueInvalid => 'недопустимое значение';

  @override
  String get queueOnlyHeadJudge => 'Решает главный судья.';

  @override
  String get setupLeagueTop => 'Высшая лига';

  @override
  String setupLeagueLetter(String letter) {
    return 'Лига $letter';
  }

  @override
  String get consoleLeague => 'Лига';

  @override
  String get leagueStepStart => 'Начать лигу';

  @override
  String get leagueHintStart =>
      'Круговой турнир строится по участникам в порядке списка: кто с кем стреляет в каждом туре и на какой мишени. После этого судьи вводят матчи.';

  @override
  String get leagueHintClose =>
      'Судьи вводят матчи. Закрой ввод, когда все матчи завершены.';

  @override
  String leagueConfirmStart(int count, int matches) {
    return 'Начать лигу из $count участников, $matches матчей? Расписание перестроить будет нельзя.';
  }

  @override
  String get leagueBlockRules => 'Сначала утверди правила.';

  @override
  String get leagueBlockFew => 'В лиге нужно хотя бы два участника.';

  @override
  String leagueTour(int n) {
    return 'Тур $n';
  }

  @override
  String leagueTarget(int n) {
    return 'мишень $n';
  }

  @override
  String get leagueTable => 'Таблица';

  @override
  String get leagueColPoints => 'Очки';

  @override
  String get leagueColSets => 'ЖПС';

  @override
  String get leagueColHits => 'ТОС';

  @override
  String get leagueColWdl => 'В-Н-П';

  @override
  String get leagueStatusDraw => 'ничья';

  @override
  String get leagueStatusUnconfirmed => 'ждёт подтверждения';

  @override
  String get navPilot => 'Пилот';

  @override
  String get pilotTitle => 'Пилот';

  @override
  String get pilotIntro =>
      'Что сообщают лучники пилота, что падает в приложении и сколько людей им пользуются по неделям. Смотреть раз в день.';

  @override
  String get pilotTabOpen => 'Новые';

  @override
  String get pilotTabResolved => 'Разобранные';

  @override
  String get pilotTabErrors => 'Падения';

  @override
  String get pilotTabWeekly => 'По неделям';

  @override
  String get pilotOpenEmpty => 'Новых сообщений нет';

  @override
  String get pilotResolvedEmpty => 'Разобранных пока нет';

  @override
  String get pilotGuest => 'гость';

  @override
  String pilotFromScreen(String screen) {
    return 'с экрана $screen';
  }

  @override
  String get pilotOpenPerson => 'Человек';

  @override
  String get pilotResolve => 'Разобрано';

  @override
  String get pilotReopen => 'Вернуть в новые';

  @override
  String get pilotShowShot => 'Показать снимок';

  @override
  String get pilotErrorsEmpty => 'За 7 дней падений нет';

  @override
  String get pilotErrorsIntro =>
      'Последние 7 дней, одинаковые ошибки сложены вместе, частые сверху. Записи хранятся 90 дней.';

  @override
  String pilotErrorInstalls(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'на $count телефонах',
      one: 'на $count телефоне',
    );
    return '$_temp0';
  }

  @override
  String pilotErrorLast(String when) {
    return 'последнее $when';
  }

  @override
  String get pilotWeeklyEmpty => 'Данных пока нет';

  @override
  String get pilotWeeklyIntro =>
      'Анонимный счётчик: телефоны (установки), без имён. Неделя — с понедельника по воскресенье, время Казахстана.';

  @override
  String pilotWeekOf(String date) {
    return 'Неделя с $date';
  }

  @override
  String pilotWeekActive(int active, int trained) {
    return 'Открывали приложение: $active · записали тренировку: $trained';
  }

  @override
  String get pilotBackTitle => 'Возвращаются ли';

  @override
  String get pilotBackIntro =>
      'Телефоны по неделе первого запуска: сколько из них открывали приложение и записали тренировку через 1, 2 и 4 недели. Тренировки с общей доски видны только у того, кто её вёл.';

  @override
  String pilotBackCohort(String date, int size) {
    return 'Первый запуск на неделе с $date · телефонов: $size';
  }

  @override
  String pilotBackLine(int weeks, int active, int trained) {
    return 'Через $weeks нед.: открывали $active, записали тренировку $trained';
  }

  @override
  String pilotBackEarly(int weeks) {
    return 'Через $weeks нед.: ещё рано';
  }

  @override
  String get pilotTopScreens => 'Чаще всего открывают';

  @override
  String pilotScreenLine(int installs, int views) {
    return 'телефонов: $installs, открытий: $views';
  }

  @override
  String get pilotTabOpenRound => 'Открытый тур';

  @override
  String get pilotTabSeasons => 'Сезоны тура';

  @override
  String get orIntro =>
      'Все попытки недели. В зачёт идёт первая попытка на завершённой доске, где не меньше трёх членов клуба с полными 5 сериями. «Снять» — по жалобе.';

  @override
  String orWeekOf(String from, String to) {
    return 'Неделя $from — $to';
  }

  @override
  String get orPrev => 'Прошлая неделя';

  @override
  String get orNext => 'Следующая неделя';

  @override
  String get orEmpty => 'На этой неделе попыток нет';

  @override
  String get orCounted => 'В зачёте';

  @override
  String orReason(String code) {
    String _temp0 = intl.Intl.selectLogic(code, {
      'not_finished': 'Доска не завершена',
      'not_full': 'Не все 5 серий',
      'few_witnesses': 'Меньше трёх свидетелей',
      'excluded': 'Снят оператором',
      'no_sex': 'Не указан пол',
      'later_attempt': 'Не первая попытка недели',
      'disowned': 'Сказал «Это не я»',
      'other': 'Не в зачёте',
    });
    return '$_temp0';
  }

  @override
  String orSex(String sex) {
    String _temp0 = intl.Intl.selectLogic(sex, {
      'm': 'муж.',
      'f': 'жен.',
      'other': 'пол не указан',
    });
    return '$_temp0';
  }

  @override
  String orHits(int hits) {
    return '$hits из 25';
  }

  @override
  String get orExclude => 'Снять';

  @override
  String get orRestore => 'Вернуть';

  @override
  String get orExcludeTitle => 'Снять результат';

  @override
  String get orExcludeReason => 'Причина (видна операторам)';

  @override
  String orError(String code) {
    return 'Не удалось выполнить: $code';
  }

  @override
  String get seasonsIntro =>
      'Даты сезона — по календарю федерации. В таблицу сезона идёт сумма лучших недель лучника; их число задаётся здесь. Сезоны не пересекаются.';

  @override
  String get seasonsEmpty => 'Сезонов пока нет';

  @override
  String get seasonAdd => 'Добавить сезон';

  @override
  String get seasonName => 'Название';

  @override
  String get seasonStarts => 'Начало (ГГГГ-ММ-ДД)';

  @override
  String get seasonEnds => 'Конец (ГГГГ-ММ-ДД)';

  @override
  String get seasonBest => 'Лучших недель в зачёте';

  @override
  String get seasonSave => 'Сохранить';

  @override
  String get seasonDelete => 'Удалить';

  @override
  String seasonLine(String from, String to, int best) {
    return '$from — $to · лучших недель: $best';
  }

  @override
  String seasonError(String code) {
    String _temp0 = intl.Intl.selectLogic(code, {
      'season_overlap': 'Сезон пересекается с другим',
      'season_invalid': 'Проверь даты и число недель',
      'other': 'Не удалось сохранить',
    });
    return '$_temp0';
  }

  @override
  String get navLessons => 'Уроки';

  @override
  String get lessonsTitle => 'Уроки';

  @override
  String get lessonsIntro =>
      'Видеоуроки для приложения. Само видео лежит на YouTube, Instagram или TikTok, здесь только ссылка на казахском и/или русском. Скрытый урок в приложении не виден. «Открыли» — сколько раз урок открывали за 30 дней (анонимно).';

  @override
  String get lessonsEmpty => 'Уроков пока нет';

  @override
  String get lessonAdd => 'Добавить урок';

  @override
  String get lessonEdit => 'Урок';

  @override
  String get lessonTopicLabel => 'Тема';

  @override
  String lessonTopic(String topic) {
    String _temp0 = intl.Intl.selectLogic(topic, {
      'beginner': 'Для новичков',
      'technique': 'Техника',
      'gear': 'Снаряжение',
      'rules': 'Правила дисциплин',
      'other': 'Другое',
    });
    return '$_temp0';
  }

  @override
  String get lessonTitleKk => 'Название на казахском';

  @override
  String get lessonTitleRu => 'Название на русском';

  @override
  String get lessonDescriptionKk => 'Описание на казахском';

  @override
  String get lessonDescriptionRu => 'Описание на русском';

  @override
  String get lessonUrlKk => 'Ссылка на видео на казахском';

  @override
  String get lessonUrlRu => 'Ссылка на видео на русском';

  @override
  String get lessonUrlHint =>
      'Хотя бы одна ссылка: https://youtu.be/…, youtube.com, instagram.com или tiktok.com';

  @override
  String get lessonMinutesLabel => 'Длительность, минут (необязательно)';

  @override
  String get lessonShownInApp => 'Показывать в приложении';

  @override
  String get lessonSave => 'Сохранить';

  @override
  String get lessonDelete => 'Удалить';

  @override
  String get lessonDeleteConfirm => 'Удалить урок?';

  @override
  String get lessonUp => 'Выше';

  @override
  String get lessonDown => 'Ниже';

  @override
  String get lessonShown => 'Виден';

  @override
  String get lessonHidden => 'Скрыт';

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
    return 'Открыли: $count';
  }

  @override
  String lessonError(String code) {
    String _temp0 = intl.Intl.selectLogic(code, {
      'lesson_url':
          'Ссылка: только https с YouTube, Instagram или TikTok, хотя бы одна',
      'lesson_invalid':
          'Нужны тема и название хотя бы на одном языке; длительность 1–600 минут',
      'unknown_lesson': 'Урока уже нет',
      'not_authorized': 'Нет прав оператора',
      'other': 'Не получилось, проверь связь',
    });
    return '$_temp0';
  }

  @override
  String get tournamentsVote => 'Голосование «Кто победит»';

  @override
  String get tournamentsVoteAll => 'Со всех кругов';

  @override
  String get tournamentsVoteFrom1 => 'Только финал';

  @override
  String get tournamentsVoteFrom2 => 'С полуфинала';

  @override
  String get tournamentsVoteFrom3 => 'С 1/4 финала';

  @override
  String get tournamentsVoteFrom4 => 'С 1/8 финала';

  @override
  String get tournamentsVoteFrom5 => 'С 1/16 финала';

  @override
  String get voteSavedToast => 'Круг голосования сохранён';

  @override
  String get setupTabMedia => 'Медиа';

  @override
  String get mediaIntro =>
      'Моменты для мобилографа и готовые названия видео, по счёту, записанному в Nysana.';

  @override
  String get mediaPrivate =>
      'Турнир ещё не публичный: моменты появятся, когда его увидят зрители.';

  @override
  String get mediaReload => 'Обновить';

  @override
  String get mediaAllDays => 'Все дни';

  @override
  String get mediaPerfectRounds => 'Идеальные раунды';

  @override
  String get mediaCopyList => 'Скопировать список';

  @override
  String get mediaCsv => 'Скачать CSV';

  @override
  String get mediaNoMoments => 'Моментов пока нет';

  @override
  String get mediaVideoTitle => 'Название для YouTube';

  @override
  String mediaLanguage(String lang) {
    String _temp0 = intl.Intl.selectLogic(lang, {
      'kk': 'Казахский',
      'ru': 'Русский',
      'other': '$lang',
    });
    return '$_temp0';
  }

  @override
  String get mediaNameHidden =>
      'Имя скрыто: публичного названия у этого матча нет.';

  @override
  String get mediaCopyTitle => 'Скопировать название';

  @override
  String get mediaCopyDescription => 'Скопировать описание';

  @override
  String get mediaClose => 'Закрыть';

  @override
  String get mediaCopied => 'Скопировано';

  @override
  String get mediaPlates => 'Табло для монтажа и OBS';

  @override
  String get mediaPlatesIntro =>
      'Архив — картинки 1920×1080 с прозрачным фоном, по одной после каждого раунда: положи над видео в монтаже. Ссылка для OBS — то же табло вживую (источник «Браузер», 1920×1080).';

  @override
  String get mediaPlatesAll => 'Все матчи';

  @override
  String get mediaPlatesNone => 'Матчей с полуфинала пока нет';

  @override
  String get mediaPlatesDownload => 'Скачать табло (ZIP)';

  @override
  String get mediaPlatesObs => 'Скопировать ссылку для OBS';

  @override
  String get opErrorPrizePoolEmpty =>
      'Разыгрывать не среди кого: все, кто забрал профиль, уже выиграли.';

  @override
  String get opErrorInvalidPrize => 'Напиши название приза (до 100 знаков).';

  @override
  String get setupTabPrizes => 'Розыгрыш';

  @override
  String get prizeIntro =>
      'Участвуют лучники турнира, которые забрали профиль Nysana (вошли по QR). Победителя выбирает сервер и записывает. Кто выиграл, повторно не участвует.';

  @override
  String get prizeWholeTournament => 'Весь турнир';

  @override
  String prizePool(int eligible, int participants, int owned) {
    return 'В барабане: $eligible. Участников $participants, с профилем $owned.';
  }

  @override
  String get prizeName => 'Приз';

  @override
  String get prizeDraw => 'Разыграть';

  @override
  String get prizeHistory => 'Разыграно';

  @override
  String get prizeNone => 'Ещё ничего не разыграли';

  @override
  String get prizeShow => 'На экран';

  @override
  String get prizeNotHanded => 'Не вручён';

  @override
  String get prizeNotHandedConfirm =>
      'Отметить «не вручён»? Этот человек больше не участвует, приз можно разыграть заново.';

  @override
  String get prizeCancel => 'Отмена';

  @override
  String get prizeWinner => 'Победитель';

  @override
  String get prizeClose => 'Закрыть';

  @override
  String get protocolTitle => 'Итоговый протокол';

  @override
  String get protocolHint =>
      'Выгрузка доступна после публикации всех этапов публичной программы.';

  @override
  String get protocolUnavailable =>
      'Опубликованный протокол пока недоступен. Проверьте этапы, видимость и итоговые места.';

  @override
  String get protocolHtml => 'Протокол · печать / PDF';

  @override
  String get protocolCsv => 'Скачать CSV';

  @override
  String get protocolDownloaded => 'Файл передан браузеру';

  @override
  String get protocolExportFailed => 'Не удалось подготовить протокол';

  @override
  String get protocolNote => 'Примечание';

  @override
  String get protocolDisclaimer =>
      'Выгрузка опубликованных результатов Nysana Live. Не является электронной подписью или заменой подписанного организатором протокола.';

  @override
  String get protocolSnapshot => 'Снимок данных (UTC)';

  @override
  String get protocolBib => '№ участника';

  @override
  String get protocolDelegation => 'Делегация';

  @override
  String get protocolCountry => 'Страна';

  @override
  String get protocolHidden => 'Участник';

  @override
  String get protocolAggregate => 'Общий зачёт';

  @override
  String get protocolFinal => 'Итоговые места';

  @override
  String get protocolStage => 'Этап';

  @override
  String get protocolTournament => 'Турнир';

  @override
  String get protocolProgram => 'Программа';

  @override
  String get protocolStatus => 'Статус участия';

  @override
  String get protocolActive => 'Участник';

  @override
  String get protocolWithdrawn => 'Снялся';

  @override
  String get protocolDns => 'Не стартовал';

  @override
  String get protocolDsq => 'Дисквалификация';
}
