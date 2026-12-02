# Core: погоджені рішення

## Підсумок кроку 1 плану — 2026-11-24

Опорні контракти для залежних бібліотек: `GENERIC_VALUE` копіює дескриптор, а право звільнення задає
операція. Курсор і його `Current` мають окремі строки життя. Виняток живе в межах задачі, `ERROR` зберігає
копію. Try зберігає terminal OOM latch для межі задачі. `LogManager` читає позичені діагностичні дані під
час виклику. Залежні бібліотеки можуть спиратися на ці контракти в межах їхніх передумов.

У `Stopwatch` уточнено фактичну дію `FB_init`/`FB_exit`. Спостереження за `Stopwatch` при online change,
`Unknown`/`Invalid` і terminal OOM лишаються окремими перевірками. Формат ERROR погоджено: зовнішня діагностика і першопричина з окремими бюджетами при усіканні. Загальний аудит усіх алокацій за межами кроку.
Нових висновків про TwinCAT runtime цей прохід не додає. Актуальна база — 396 успішних тестів зі слів власника.

Актуалізовано **2026-11-19**. Це конспект чинних контрактів бібліотеки `TwinCAT_OpenFramework_Core`. Деталі реалізації описано біля декларацій у коді. Цільові сценарії й результати зібрано в [матриці перевірок](../../Audit/VALIDATION.md).

<a id="logmanager--task-local-api-2026-11-04"></a>

## LogManager — task-local API

- `CurrentTaskLogger` (get/set) та `ExecuteCurrentTaskLogger` замінили спільні `Logger`, `SetTaskLogger` і параметри logger у `TryLog*`; `NonCyclicLogger` не підтримується.
- Кожна cyclic task має незалежний стандартний `AdsLogger` у `_DefaultLoggers` і borrowed assignment у `_TaskLoggers`; `0` скидає assignment на стандартний logger задачі.
- Поза cyclic task: `CurrentTaskLogger` = `0`, `ExecuteCurrentTaskLogger`/setter — без дій, `TryLog*` повертає `FALSE` до читання діагностик, фільтрів, лічильників чи виклику backend.
- Спільний backend використовується через `QueuedLogger` з одним циклічним owner-task. `LogManager` та `AdsLogger` містять no-throw fatal observations у `TryLog*` (prelatched або contained OOM → `FALSE`, latch не скидається).

## Object і пам'ять

- `Object.ReferenceEquals` — `FINAL`, identity comparison; `Objects.ReferenceEquals` для двох `0` повертає `TRUE`, одного `0` — `FALSE`.
- `IObject`/`Object` надають перевизначувані `Equals(other : IObject) : BOOL` та `GetHashCode() : UDINT` (за замовчуванням — identity та адреса без кешування; рівні об'єкти повинні мати однаковий hash).
- `ClassName` (через `VAR_STAT _ClassName := __POUNAME()` у FB, або `VAR` у `PROGRAM`) та `NamespaceName` сталі протягом життя екземпляра; повернуті посилання лише для читання.
- `ProbeObjectReference` — діагностична спроба `__QUERYINTERFACE` із `__TRY/__CATCH` без евристики меж стеку (`TRUE` не доводить, що вихідний об'єкт не перевикористаний).
- `Memory.GetAddressFromInterface` використовує `__QUERYPOINTER` (для `0`/невдачі повертає `0`; адреса borrowed).
- `DynamicMemoryManager`:
  - `Clone` явно реєструє створений dynamic exception через `RegisterAutoDisposedObject` після `__NEW` та null guard, до копіювання payload; реєстрація передає виключний ownership менеджеру до `CleanupMemory` поточної задачі.
  - Невдала алокація виставляє глобальний terminal OOM latch (`RaiseAllocationFailure`); `HasAllocationFailed` синхронізовано спостерігає latch без скидання й без raise (використовується у `Try*`). Наприкінці кожної задачі поза recoverable handlers обов'язково викликається `RaiseIfAllocationFailed()`.
  - У `cooperativeCleanupMemory` лічильник циклу читається напряму з `TwinCAT_SystemInfoVarList._TaskInfo[taskIndex].CycleCount` без виклику `Tc2_System.F_GetTaskInfo()` та копіювання `PlcTaskSystemInfo` (індекс `taskIndex` попередньо перевірений у `GetCurrentTaskIndex` в межах `1..System.TASK_COUNT`).
  - Реєстр задачі росте геометрично: початкова ємність становить `16` слотів (`{attribute 'hide'} INITIAL_BUFFER_CAPACITY : DWORD := 16`, що замінила колишню публічну константу `ALLOCATE_POINTER_COUNT = 10`), надалі ємність подвоюється (`BufferCapacity * 2`) із захистом від переповнення `UDINT`-розміру в байтах для `__NEW` і `MEMCPY` та переходом у `RaiseAllocationFailure()` при неможливості розширення.
  - Порожній базовий `FB_exit` збережено для коректного видалення через `Object` pointer (`__DELETE` через `IObject`/`PVOID` не викликає `FB_exit`).

## Interfaces, Actions, Events

- `INamed.Name` та `IErrorProvider.Error` — borrowed read-only views (для імен `INamed.Name` діє узгоджена ємність `WSTRING(80)`). `HasError`/`BoundToIO` не слід трактувати як загальний стан справності обладнання.
- `ICloneable.Clone` робить копію (правила deep/shallow та ownership визначає конкретний тип). `GenericValueFactory` не повинен приймати auto-disposed exceptions як звичайні owned clones.
- `IComparable.CompareTo` та `IComparer.Compare` працюють із `GENERIC_VALUE`; `IEqualityComparer` задає пару `AreEqual`/`GetValueHashCode`.
- `IEnumerable.CreateEnumerator` створює незалежний dynamic cursor, який caller явно звільняє через `Memory.TryReleaseDynamicObject`. `Current` порожній до першого успішного `MoveNext`, після `Reset` та після завершення; структурна мутація джерела під час обходу не підтримана.
- `IResourceManager`: `StartAcquire`/`StartRelease` запускають фази, `Execute` просуває їх. Один викликач,
  стабільна конфігурація, ресурс доступний від успішного отримання до початку звільнення. Після винятку
  стан ресурсу й можливість продовження визначає конкретний менеджер. Наслідки для життєвого циклу визначає
  викликач згідно з власним контрактом.
- **Actions**: `ActionDescriptor` / `requester` / `evaluator` ненульові й живі; синхронна оцінка без мутації обладнання; на `FALSE` заповнюється `rejectReason`.
- **Events**: один instance — одна подія (без `Reset`); синхронне запозичення, `SourceObject` може бути `0`; `Handled` і `stopPropagation` незалежні; доставка не залежить від `Enabled`/`OperationalState`; виняток перериває маршрут без відкату вже виконаних ефектів.

## GENERIC_VALUE і типові операції

- `GENERIC_VALUE` — FB-дескриптор (`Address`, `Size`, `TypeClass : GENERIC_TYPE_CLASS`, `IsMemoryOwner`, `IsNull`). Побітове копіювання копіює метадані, не payload.
- `STRING_8` описує IEC `STRING` із 8-бітними кодовими одиницями, а `STRING_16` описує IEC `WSTRING` із 16-бітними. Теги описують представлення в пам’яті. Кодування під час перетворення тексту визначає контракт відповідної операції. Числові значення тегів збережено.
- `Equals` / `GetHashCode` зберігають категорії типів, нормалізують NaN та signed zero і делегують `OBJECT` до `IObject`.
- `CompareTo`: усі NaN рівні між собою й передують non-NaN; mixed integer/REAL/LREAL порівнюються точно через `compareIntegerToReal`; повні рядки порівнюються без обмеження 255 символів; `OBJECT` вимагає `IComparable`.
- `IsConvertibleTo` перевіряє лише статичну підтримку пари `TypeClass` без читання payload чи гарантій діапазону/часу життя.

## System

- `System.GetCurrentTaskIndex` публічний; `TASK_COUNT` визначений лише в `System` за `_TaskInfo`.
- `TaskSystemState` зберігає незалежні ADS FB, `SystemDataValid`, кешований час/timezone та лічильник циклів для кожної cyclic task (`Execute` не повертає `BOOL`; поза cyclic task — defaults/`FALSE`/no-op).
- `GetTaskCycleTime` повертає `0` і `ERROR` поза задачею без heap exception; множення періоду розширюється до `ULINT`.

## Серіалізація конфігурації (Utilities/Configuration)

- Єдиний контракт `IConfigurationSerializable` (`Serialize(writer)` / `Deserialize(reader, node, context)`) разом з `IConfigurationDeserializationContext`, `IConfigurationReader`, `IConfigurationWriter`, `CONFIGURATION_NODE` та `CONFIGURATION_VALUE_TYPE` (25 елементарних типів IEC 61131-3).
- Деталі реалізації JSON-адаптерів та `Workflow` див. у [serialization-improvements-2026-11-09.md](../../Audit/Reports/serialization-improvements-2026-11-09.md).
- 2026-11-04 власник погодив залишити `AutomaticJsonSerializer` без атрибута `no_assign`. Чинні вимоги до використання екземпляра описано біля декларації.

<a id="fb-assignment-2026-11-29"></a>

## 2026-11-29. Копіювання FB, що володіють буфером або посилаються на власні поля

Власник погодив у чаті `no_assign` для `StringBuilder`, `WideStringBuilder`, `JUnitXmlReporter`,
`StaticRangeAnalogValueConverter` і `DynamicRangeAnalogValueConverter`. Присвоєння значення FB
має бути помилкою компіляції. Розглянутий `no_assign_warning` залишає небезпечну операцію доступною,
тому його відхилено для цих типів. Штатні способи використання передбачають окрему ініціалізацію
екземплярів та позичання живого екземпляра через посилання або інтерфейс.

Обидва builders звільняють власний буфер. `JUnitXmlReporter` містить `StringBuilder`, тож
побітова копія репортера теж дублює право звільнити буфер. Статичний конвертер посилається на
чотири власні поля меж, динамічний може посилатися на власні нульові значення. Присвоєння FB
копіює ці посилання без переприв’язки. Контракти описано біля декларацій.

Усі 15 конкретних нащадків `TestRunner` в Tests і HowTo вже мають власний `no_assign`.
Для зовнішніх нащадків діє чинний контракт базового типу про заборону побітового копіювання.
Поведінка компілятора для прямих присвоєнь, `ThrowingTestReporter` і вкладених FB відкрита.
[Перевірки XAE](../../Audit/VALIDATION.md#audit-1-1-1-3-2026-11-29).

## Політика `FINAL`

- `FINAL` закріплено на критичних descriptor/buffer/cursor/predicate/comparer/policy-операціях; методи `Object` equality, конкретні метадані (`ClassName`, `NamespaceName`, `SelfSize`), lifecycle та розширення exception payload залишено перевизначуваними.

## 2026-11-23. Межі копіювання GENERIC_VALUE

Переглянуто FromParts, FromDWordReference, CopyTo, TryCopyTo, internalCopyTo, TryChangeValueByAny,
TryChangeValueByAnyType і copyMappedValue. Цей прохід охоплює запозичене живе сховище та порожній результат
фабрики. Володіння клонами, native exceptions і terminal OOM потребують окремих сценаріїв.

- FromParts повертає порожній дескриптор до обробки політики, коли адреса або розмір нульові.
  Попередній опис пропускав цю умову. Уточнено DocGen. У CopiesRepresentation кожну умову перевірено
  окремими вхідними даними й за всіма чотирма полями результату.
- CopyTo і TryCopyTo передають дані в internalCopyTo з MEMMOVE лише після перевірки адрес і рівності розмірів.
  Новий сценарій CopiesRepresentation охоплює обидва напрями невідповідності розміру у TryCopyTo,
  збереження призначення, DWORD → REAL за бітовим поданням, ту саму адресу та часткове перекриття
  праворуч (CopyTo) і ліворуч (TryCopyTo). Очікувані байти задано явно.
- Для TryChangeValueByAny через copyMappedValue допустимий менший розмір джерела. До ChangesCompatibleValues
  додано копіювання STRING(1) у STRING(4) з перевіркою тексту, термінатора і всіх байтів після скопійованої області.
  Два API копіювання мають різні вимоги до розміру, тож сценарії перевіряють їх окремо.

Виконано статичний огляд, підключено новий тест до GenericValueTestGroup і проєкту Tests.
CopiesRepresentation та ChangesCompatibleValues увійшли до [успішного прогону 368 тестів](../../Audit/VALIDATION.md#core-collections-2026-11-23).
Код робочих операцій не змінювався. Наступна окрема тема — lifetime та передача відповідальності
за Release при копіюванні дескриптора, який посилається на owned storage.

## Поточний склад Core і прохід за межами GENERIC_VALUE

У поточному .plcproj 174 Compile Include. Розподіл: Actions 6, Data 55, EventLogger 1, Events 6,
Exceptions 61, Interfaces 10, Internal 2, Objects 4, Parameters 1, Utilities 27, Version 1.
Для порівняння, статичний аудит від 03.11 охоплював 165 об’єктів. Його висновки описують ту редакцію.
У цьому проході звірено інвентар, вибрані реалізації Actions, Events, ERROR, конфігураційних типів,
EventLogger, математики, LinearRamp, Stopwatch і переходи DeadbandHysteresis. Суцільного повторного
перегляду кожного методу й усіх callers 174 об’єктів у цьому проході не виконано.

Для DeadbandHysteresis зіставлено обидва Restart, Evaluate, ResetValue та HYSTERESIS_MODE.
Рівність з порогом активації вмикає стан, рівність з порогом скидання утримує його.
Для рівних заданих порогів RestartWithResetValue вибирає спадний напрямок.
Новий самостійний DeadbandHysteresisTest перевіряє обидва напрямки, перезапуск із активного стану,
нульову ширину і повторну рівність. Зареєстровано у спільному runner та Tests.plcproj.
Семантику не змінено. Сценарій увійшов до [успішного прогону 368 тестів](../../Audit/VALIDATION.md#core-collections-2026-11-23).
Для LinearRamp і Stopwatch час, отриманий від нативних таймерів, статично не підтверджено.

<a id="generic-ownership-2026-11-23"></a>

## 2026-11-23. Володіння сховищем GENERIC_VALUE в List і Dictionary

- **Код.** [FromParts](../../Sources/TwinCAT.OpenFramework.Core/Data/Generic/GenericValueFactory.TcPOU)
  або позичає адресу, або приймає її з правом звільнення, або створює копію. Для `OBJECT` копію створює
  конкретний `ICloneable`. Власник і строк життя результату залежать від контракту конкретного `Clone`.
  Копіювання `GENERIC_VALUE` копіює адресу та `IsMemoryOwner`. `Release` робить спробу звільнити сховище
  за цим прапорцем і скидає лише цей дескриптор. `Reset` очищає лише його поля.
  [GENERIC_VALUE](../../Sources/TwinCAT.OpenFramework.Core/Data/Generic/GENERIC_VALUE.TcPOU)
- **Погоджено і звірено з кодом.** `List.InsertGeneric` і `List.SetGeneric` та `Dictionary.SetGeneric`
  приймають відповідальність за owned-дані після валідації, потрібного пошуку і розширення. До цього
  відповідальність лишається у викликача. При заміні тією самою придатною адресою володіння зберігається.
  У спільній алокації ключа й значення `Dictionary` право звільнення залишається за ключем. Зайві локальні
  дескриптори очищаються через `Reset`. Видалення звільняє вилучені дані, а дубль дескриптора після ущільнення
  очищається без повторного звільнення. [List](../../Sources/TwinCAT.OpenFramework.Collections/List/List.TcPOU) ·
  [Dictionary](../../Sources/TwinCAT.OpenFramework.Collections/Dictionary/Dictionary.TcPOU)
- **Код, межа контракту.** `Dictionary.TryGetValueByKey` і `TryGetValueByGenericKey` повертають позичену
  копію, яка може мати `IsMemoryOwner = TRUE`. Такий результат не можна звільнити або передати як owned.
  При `releaseKey := TRUE` ключ звільняється після пошуку. Якщо його алокацію словник позичає для ключа
  чи значення, звільнення порушує передумову зберігати позичене сховище живим. У такому разі успішний
  пошук може повернути адресу вже звільненої пам’яті. Це наслідок порушення чинної передумови життя
  сховища. За погодженням власника DocGen для `GENERIC_VALUE`, `Release` та обох методів пошуку уточнено
  біля реалізацій і в `IReadOnlyDictionary`. Додано правило щодо права звільнення, `Reset` локальної копії
  й межу `releaseKey`. Це зміна документації чинного контракту.
- **TwinCAT.** `ListOwnershipReplacement` і `HashOwnershipAliases` входять до прогону 368 тестів. Вони
  спостерігають збереження алокації при заміні та один `FB_exit` при очищенні. Фізичне повернення пам’яті,
  повтор після `Reset()` раннера і випадки з terminal OOM потребують окремих спостережень.

<a id="enumeration-2026-11-23"></a>

## 2026-11-23. Перебір колекцій і фрагментів рядків

**Обсяг.** `IEnumerable`, `IEnumerator`, усі шість фабрик і конкретних курсорів Collections, обидва
рядкові splitters, їхні фабрики й споживачі `Join`/`TryJoin`, звільнення через `Memory` та реєстрація
наявних тестів. Апаратну поведінку, зовнішні реалізації `IEnumerator` і реальне повернення heap не виконували.

| Ділянка | Звірений контракт і код |
| --- | --- |
| `IEnumerable.CreateEnumerator` | Кожна з шести фабрик робить типовий `__NEW`, перевіряє адресу і віддає незалежний курсор власнику виклику. Для звільнення тестові виклики присвоюють `IEnumerator` змінній `IObject` і викликають `Memory.TryReleaseDynamicObject`. При помилці очищення повторно використати стару адресу не можна. |
| `IEnumerator.Current` | Дійсний лише після успішного `MoveNext` за живого незміненого джерела. `List`, `Queue`, `Stack`, `UniqueDataSet` копіюють дескриптор і позичають дані елемента. `ByteList` повертає адресу байта всередині курсора. `Dictionary` повертає адресу пари всередині курсора, а вкладені дескриптори позичають дані запису. Копіювання дескриптора не подовжує життя цих адрес. |
| `MoveNext`, `Reset`, конфігурація | Шість курсорів перевіряють джерело перед `MoveNext` і `Current`, до `Reset` індекс зупиняється на кінці незмінної колекції. `Reset` повертає курсор перед початком і не чіпає колекцію. `FB_init` лише зберігає посилання. |
| `StringSplittingEnumerator`, `WideStringSplittingEnumerator` | Фабрики повертають ініціалізований FB без алокації фрагмента. Початковий рядок позичений. Фрагмент належить курсору, його `MoveNext`, `Reset` або `FB_exit` звільняє. `Join` і `TryJoin` позичають та просувають курсор, читають `Current` у межах ітерації і не беруть на себе очищення. |

**Підтверджена прогалина тесту.** [AllCursorContracts](../../Sources/TwinCAT.OpenFramework.Tests/Tests/Collections/Contract/CollectionsContractTestFixture.TcPOU)
для всіх шести контейнерів перевіряє кількість, незалежність, порожній стан і завершення, але загальна
перевірка `checkCursor` вимагає від `Current` лише ненульового результату. Підміна даних на перший запис при
кожному `Current` пройшла б цю частину. Для `ByteList` існує окрема перевірка фактичних байтів, для `Stack` —
окремий `StackIndexedAccessAndEnumerationTest`. Для `List` і `Queue` доречні незалежні очікувані послідовності,
для `Dictionary` і `UniqueDataSet` — перевірка складу без залежності від порядку. `MissingCursorSources` покриває
нульове джерело, а `FixtureCleanupAfterException` — збереження власника курсора після винятку та спробу
звільнення зі збереженням джерела. Рядкові `Join` і `Split` suites перевіряють дані і викликають `Reset` у cleanup.

**Виправлено 2026-11-24.** У [Strings](../../Sources/TwinCAT.OpenFramework.Core/Data/Strings/Strings.TcPOU) і
[WideStrings](../../Sources/TwinCAT.OpenFramework.Core/Data/Strings/WideStrings.TcPOU) публічний `Join`
відхиляє `sourceEnumerator = 0` до запису. Тепер `InternalJoin` також перевіряє інтерфейс до очищення цілі.
`TryJoin` повертає `FALSE` і залишає ціль як була. Сценарії для обох типів рядка додано до існуючих тестів.
`AllCursorContracts` тепер звіряє послідовність значень `List` і `Queue`, два елементи `UniqueDataSet`
без прив’язки до порядку та дві пари ключ–значення `Dictionary`. Для `Dictionary` перевіряє також тип
і розмір дескриптора перед його читанням. Використано наявне володіння курсорами у фікстурі.

**TwinCAT.** 368 успішних тестів стосуються попередньої редакції. Для цих правок очікується повторний
прогін. Фізичне звільнення пам’яті, online change, сторонні курсори та terminal OOM потребують своїх перевірок.

<a id="core-system-time-2026-11-23"></a>

## 2026-11-23. Готовність системного часу і Stopwatch

- **Рішення власника 2026-11-24, реалізовано.** `TaskSystemState.Execute` приймає лише Standard і Daylight після завершеного успішного ADS-запиту. Unknown, Invalid або ADS-помилка залишають старт коренів заблокованим і формують новий фронт запиту. Для діагностики доступні `System.SystemTimeZoneId` та `System.SystemTimeZoneAdsErrorId` з поточної задачі. Після валідного локального часу та першого обчислення UTC готовність фіксується до переініціалізації. Перевірка географічного поясу машини до контракту не входить.
- **Stopwatch.** Перед перенесенням активний екземпляр зберігає останній відлік і запит на відновлення. Після копіювання `FB_reinit` поновлює вимір у попередньому напрямку та режимі пам’яті. Зупинений екземпляр залишається зупиненим. Інтервал перенесення виключено. Звичайний вихід зберігає відлік без запиту на запуск. Для першого оновлення зі старого коду старий `FB_exit` ще не записує новий прапорець.
- **Стан перевірки.** Зовнішні відповіді ADS та перенесення екземпляра потребують окремих випробувань у [TwinCAT](../../Audit/VALIDATION.md#core-clock-cursors-2026-11-23).

<a id="core-equality-2026-11-23"></a>

## 2026-11-23. Рівність, хешування та порядок

- **Код.** `GENERIC_VALUE.Equals` порівнює цілі різної ширини й знаковості за значенням. Для `REAL` та `LREAL`
  `Equals` і `GetHashCode` використовують спільне канонічне подання, де всі NaN та обидва знаки нуля
  утворюють відповідні класи рівності. Для `OBJECT` дескриптор делегує рівність і хеш відповідному FB. Вступний DocGen
  `GENERIC_VALUE` тепер узгоджено з детальними описами методів, оскільки твердження про збереження всіх
  категорій було надто широким. [GENERIC_VALUE](../../Sources/TwinCAT.OpenFramework.Core/Data/Generic/GENERIC_VALUE.TcPOU)
- **Код.** `Dictionary` та `UniqueDataSet` спочатку порівнюють кешований хеш, потім застосовують `Equals`
  з тією самою `IEqualityComparer`. Однаковий хеш сам по собі не встановлює рівності. `CompareTo` і
  `IComparer` обслуговують порядок. Наприклад, ціле й дійсне `1` можуть мати однакову позицію в сортуванні,
  але лишаються різними ключами під час вбудованого пошуку. Typed `RealComparer`, `LRealComparer`,
  `StringComparer` та `ObjectComparer` мають власні передумови щодо представлення; вони не є стратегіями
  `IEqualityComparer`. [IEqualityComparer](../../Sources/TwinCAT.OpenFramework.Core/Interfaces/Comparison/IEqualityComparer.TcIO) ·
  [IComparer](../../Sources/TwinCAT.OpenFramework.Core/Interfaces/Comparison/IComparer.TcIO)
- **TwinCAT і покриття.** `HashEqualityRepresentations` у прогоні 368 тестів перевіряє `Dictionary` і
  `UniqueDataSet` на рівних знакових/беззнакових цілих, `REAL +0`/`LREAL -0`, NaN різної ширини й порожньому
  дескрипторі. Це інтеграційна перевірка рівності та збігу хешів. `GenericNaNOrderingTest` і
  `GenericMixedNumericPrecisionTest` перевіряють загальний `CompareTo`. Пряме покриття каталогу `Comparison`
  залишається в черзі його бібліотеки. [CollectionsContractTestFixture](../../Sources/TwinCAT.OpenFramework.Tests/Tests/Collections/Contract/CollectionsContractTestFixture.TcPOU) ·
  [Відкриті питання Comparison](../../BACKLOG.md#4-comparison-workflow-filesystem-і-багатозадачне-логування)

<a id="core-configuration-2026-11-23"></a>

## 2026-11-23. Контракти Core на межі конфігурації JSON та Workflow

**Обсяг.** Вісім об’єктів `Core/Utilities/Configuration`, реалізації `JsonConfigurationReader` і
`JsonConfigurationWriter` для відповідних викликів, мапінг `JsonDatatypes`, `WorkflowLoader.Load`,
`ReadElement`, `ResolveWorkflowLoader` і реєстрація елемента за власником. Загальна ревізія JSON та
перевірка кожної серіалізованої активності Workflow залишаються в їхніх відповідних проходах.

- **Код.** `CONFIGURATION_NODE` — позичений handle поточного документа. `ConfigurationNodes.EMPTY_NODE`
  має `Handle = 0`. `IConfigurationReader.FindField` дає порожній handle для відсутнього поля, а `GetField`,
  `GetItem` і `ReadValue` піднімають діагностику для неприпустимої форми, відсутнього значення або невідповідного
  буфера. Діагностика читача є частиною JSON-адаптера. `ConfigurationValueTypes.IsValidSize` задає ширини
  всіх 25 типів для читача і writer через спільний `JsonDatatypes`. [Core Configuration](../../Sources/TwinCAT.OpenFramework.Core/Utilities/Configuration)
- **Код, межа контракту.** [JsonConfigurationReader.IsPresent](../../Sources/TwinCAT.OpenFramework.JSON/Configuration/JsonConfigurationReader.TcPOU)
  перевіряє лише `Handle <> 0`. Після нового `Parse` старий ненульовий handle може й далі пройти `IsPresent`,
  хоча за контрактом його строк уже скінчився. `FindField` обіцяє відсутність винятку для коректного
  використання; прямі native-виклики зроблено без `__CATCH`, а перевірка часу життя і належності handle
  до reader у форматі відсутня. Рекомендація для наступного DocGen-проходу JSON — явно описати
  `IsPresent` як перевірку на порожній handle в межах того самого активного документа. Контракт уже
  забороняє використання прострочених handle, тож нова поведінка тут не потрібна.
- **Код.** `IConfigurationWriter` отримує живі буфери на час виклику; serializer керує полями, а caller —
  зовнішнім об’єктом, коректною вкладеністю та строком життя документа. `JsonConfigurationWriter.Serialize`
  очищає ціль і починає новий документ перед викликом джерела. `IConfigurationDeserializationContext` загалом
  опційний. Workflow-типи з дітьми та залежностями перевіряють `IWorkflowLoader` через `__QUERYINTERFACE`.
  `ReadElement` створює елемент із реєстрацією у workflow до `Deserialize`. `Load` на відмові очищає позичений
  стан і намагається звільнити частковий workflow; на успіху передає готовий workflow викликачу.
  [WorkflowLoader](../../Sources/TwinCAT.OpenFramework.Workflow/Configuration/WorkflowLoader.TcPOU)
- **TwinCAT.** `JsonConfigurationReaderTest`, `JsonConfigurationWriterTest` і `JsonConfigurationRoundTripTest`
  входять до прогону 368 тестів. Вони перевіряють відсутні поля, форму вузлів, помилки буферів і кругову
  передачу типів. Покриття фактичного звільнення часткового native-графа й довільних сторонніх контекстів
  цим прогоном окремо не встановлено.

<a id="core-logging-2026-11-23"></a>

## 2026-11-23. Маршрут діагностики та terminal OOM після callback

- **Код.** `LogManager` підбирає backend поточної задачі, синхронізує лічильники короткими критичними
  секціями і викликає спільний фільтр та backend поза блокуванням. `AdsLogger` обмежує аргумент ADS до
  253 байтів разом із номерним префіксом. `QueuedLogger` копіює текст у чергу й викликає backend у його
  задачі. Успішний прийом у чергу означає admission, а кінцеву спробу доставки обліковують окремо.
  [LogManager](../../Sources/TwinCAT.OpenFramework.Core/Utilities/Logging/LogManager.TcPOU) ·
  [AdsLogger](../../Sources/TwinCAT.OpenFramework.Core/Utilities/Logging/AdsLogger.TcPOU) ·
  [QueuedLogger](../../Sources/TwinCAT.OpenFramework.Loggers/QueuedLogger/QueuedLogger.TcPOU)
- **Підтверджена розбіжність із LOG26-02.** У трьох `LogManager.TryLog*` latch перевіряється на вході та
  після backend. Якщо `ILogFilter.ShouldLog` перехопить terminal OOM і поверне `TRUE`, фасад інкрементує
  `PassedFilter` і викличе обраний backend, а вже потім поверне `FALSE`. У `TryLogException` getter `ClassName`
  аналогічно може залишити latch установленим до входу у фільтр. Старий звіт LOG26-02 описував перевірки
  після callback як виконані. Поточний код їх не містить. [Попередній звіт Loggers](../../Audit/Reports/loggers-audit-2026-11-04.md)
- **Виправлено 2026-11-24.** У `TryLogException` latch перевіряється одразу після отримання метаданих,
  в усіх трьох методах — після виклику фільтра, перед лічильниками `PassedFilter` і backend. Уже виконані
  інкременти `Total` зберігаються. Результат `FALSE` і підняття винятку на межі задачі відповідають
  чинному контракту. Ізольована регресія — у [validation.md](../../Audit/VALIDATION.md#core-clock-cursors-2026-11-23).
- **TwinCAT.** Прогін 368 охоплює наявні локальні маршрути, rejection і доставку черги. Рядок `Finished`
  підтверджує одну доставку ADS для цього повідомлення. Він не встановлює коректне multi-task interleaving,
  UTF-8 на всіх виходах чи поведінку callback при terminal OOM.

Час життя `IReadOnlyException`, знімок `ERROR` і підміну native wrapper після callback розглянуто окремо.
[exceptions-status.md](Exceptions.md#error-snapshot-2026-11-24)

<a id="dmm-aggregate-growth-2026-11-26"></a>

## 2026-11-26. Оптимізація росту буферів DynamicMemoryManager та AggregateException

- **DynamicMemoryManager.** У `cooperativeCleanupMemory` усунено виклик `Tc2_System.F_GetTaskInfo()` та стекову копію `PlcTaskSystemInfo`; `CycleCount` читається напряму з `TwinCAT_SystemInfoVarList._TaskInfo[taskIndex].CycleCount`. Лінійне розширення буфера реєстру кроком `+10` замінено на початкову ємність `16` слотів (`{attribute 'hide'} INITIAL_BUFFER_CAPACITY : DWORD := 16`) і подальше подвоєння ємності (`BufferCapacity * 2`) з обмеженням відносно максимуму `UDINT` байтового розміру для `__NEW` та `MEMCPY`. Поведінка `CleanupMemory(releaseBuffer := FALSE/TRUE)`, ігнорування повторної реєстрації того самого об'єкта, `MissedCleanupCount` і `RaiseIfAllocationFailed` збережена без змін.
- **AggregateException.** Додано приватне поле `_InnerExceptionCapacity : UINT` і константу `INITIAL_INNER_EXCEPTION_CAPACITY : UINT := 4`. Замість переаллокації кроком `+1` на кожному `AddInnerException` масив `_InnerExceptions` росте за послідовністю `4 -> 8 -> 16 -> 32 -> 64 -> 128 -> 255` (обмежено `MAX_INNER_EXCEPTION_COUNT = 255`). `Clear()` скидає `_InnerExceptionCapacity := 0` при звільненні масиву, а `CopyFields` попередньо резервує ємність під елементи джерела.
- **Покриття тестами.** У `ObjectLifetimeTestGroup` (тепер 5 сценаріїв) додано `DynamicMemoryRegistryGrowthTest` (`RegistryGrowthAndReuse`): перевіряє старт зі звільненого буфера, реєстрацію 35 динамічних `ObjectExitProbe` через пороги `16` і `32`, ігнорування дублікатів до й після переаллокацій, одноразовий `FB_exit` на межі циклу, повторний цикл із 20 об'єктами на вже розширеному буфері та незмінність `MissedCleanupCount`. У `ExceptionTestGroup` (тепер 13 сценаріїв) додано `AggregateExceptionGrowthTest` (`AggregateBufferGrowth`): перевіряє пряме додавання й розплющення 35 причин через пороги `4 -> 8 -> 16 -> 32 -> 64`, збереження порядку, клонування з попереднім резервуванням, `Clear()` та повторне заповнення після `Clear()`. Очікує перевірки власником у TwinCAT ([validation.md](../../Audit/VALIDATION.md#dmm-aggregate-growth-2026-11-26)).
