# Workflow: актуальний статус і контракти впровадження

<a id="workflow-execute-first-step-2026-12-01"></a>

## 2026-12-01. Перший крок Workflow у Execute

Власник погодив міграцію в чаті після аналізу точності таймерів. Прийнятий Request одразу публікує
стан ACTIVE_RUNNING, ACTIVE_SUSPENDING, ACTIVE_CANCELLING або ACTIVE_RESETTING. Найближчий
Execute робить перший прикладний крок, у тому числі в тому самому PLC-скані. Пауза до першої
прикладної дії зберігає свіжий запуск, а скасування пропускає цю дію. Delay запускає або
відновлює TON у першому робочому Execute, залишок фіксує в першому зупинковому Execute.
Reset зберігає діагностику до завершення або до нової відмови. Після READY власні
оголошення повертаються до початкових значень.

Композити після прийнятої дочірньої команди просувають перший крок у своєму Execute. Якщо дитина
вже отримала Execute у цьому проході, запит скасування у Parallel і TryCatch просувається
наступним викликом. На межі While успішний Reset і перший крок нової ітерації можуть відбутися
у різних фазах одного батьківського Execute. Sequence зберігає вибір дитини після завершення
попередньої та запуск на наступному Execute. Захищені admission hooks і негайний OnFail лишаються
синхронними. Правило явного RequestTryStopRetry використовує наступний PLC-скан.

Реалізовано в робочому дереві. Для старого коду перенести читання результату після Execute та
мігрувати власні IActivity. Для дедлайну від точної події використовувати окремий таймер задачі.
Перевірка на Build 4026 — UNKNOWN.
[Посібник](../../Guides/WorkflowConstruction.md#migrating-command-callers) · [Перевірка](../../Audit/VALIDATION.md#workflow-execute-first-step-implementation)

<a id="workflow-condition-lookup-2026-12-01"></a>

## 2026-12-01. Спільний пошук змінної умови

Власник підтвердив порядок штатного дерева і доручив усунути розбіжність для окремих
реалізацій TryGetVariable. Базовий Condition використовує спільний порядок для прямого
пошуку, який викликає WorkflowLoader, і для звичайного Evaluate. Першими є прямі
прив'язки умови та її найближчих предків. Legacy-провайдери лишаються fallback перед
Workflow. Evaluate може додатково отримати явний контекст із чинним пріоритетом.
Формат v1 зберігає перевірку наявності імені. Зміни внесено у вихідний код.
Перевірка Build 4026 — UNKNOWN.
[Регресія й перевірки](../../Audit/VALIDATION.md#workflow-simplification-lookup-implementation)

<a id="workflow-request-acceptance"></a>

## 2026-11-30. Прийняття команд Workflow

Власник доручив передавати фактичний результат кореня незалежно від рішення про момент першої дії.
`Workflow.RequestStart`, `RequestSuspend`, `RequestCancel` і `RequestReset` повертають FALSE,
коли допуск відхиляє команду або корінь її не приймає. TRUE означає прийняття команди.
При відмові Start або Reset Workflow зберігає свій попередній знімок. Час очищення знімка
для прийнятого Reset визначено у рішенні від 2026-12-01. Workflow відновлює свої оголошення
після успішного завершення прийнятого Reset у READY. Це реалізовано в робочому дереві.
Компіляція й виконання в Build 4026 мають статус UNKNOWN.
[Перевірка](../../Audit/VALIDATION.md#workflow-simplification-command-results)

<a id="external-workflow-construction"></a>

## 2026-11-30. Зовнішнє складання статичних сценаріїв

**Статус.** Власник погодив архітектурний напрям і доручив реалізацію в чаті. Міграцію виконано у вихідному коді. Збірка й перевірка в TwinCAT мають статус UNKNOWN. Для самоконфігурації цей запис замінює рішення від 27–28 листопада.

**Контракт.** Прикладний FB містить екземпляр `Workflow` і статичні кроки й умови як поля. Під час явної ініціалізації власник налаштовує вузли, з’єднує їх і наприкінці передає готовий корінь через `SetRootActivity()`. Так само зовнішній код може складати динамічний граф, а завантажувач відновлює рецепт через десеріалізацію. Усі три шляхи використовують спільні типи та механізм виконання. Перший `Execute()` або `RequestStart()` має лише виконувати свою штатну операцію. За готового кореня повторний прогін використовує `RequestReset()`.

**Наслідки.** Захищений `Workflow.OnConfigure()` та його автоматичний виклик вилучено. Це несумісна зміна для нащадків, які перевизначали хук. Зовнішнє складання використовує чинний API приєднання і володіння. Прикладний власник повідомляє помилку складання до публікації Workflow. Фіксована місткість композитів і статичне сховище змінних залишаються окремими пропозиціями. Приклад зі статичними FB виділяє пам’ять під час конфігурації. Правила `FB_init` застосовуються й до цього сценарію. [Посібник зі складання](../../Guides/WorkflowConstruction.md#building-a-static-or-mixed-workflow)


<a id="trycatch-stop-fault-policy-2026-11-30"></a>

## 2026-11-30. Відмова до початку скасування Try у TryCatchActivity

Власник погодив у чаті правило для винятку з `TryActivity.RequestCancel` до початку зупинки.
`TryCatchActivity` зберігає посилання на дитину та обидві причини відмови й залишається
в `ACTIVE_FAILING` з `Busy = TRUE`, доки дитина зайнята. Автоматичного повтору
`RequestCancel` після цієї відмови немає. Звичайний `Execute` дитини та `Catch`
не запускаються. Циклічні виклики для дренування доречні після фактичного початку зупинки.
Після підтвердженого виходу дитини з `Busy` батько переходить у `PASSIVE_FAILED`.

Власник також погодив явну команду повтору на конкретному `TryCatchActivity`. Застосунок
подає запит після усунення причини, а композит приймає не більше одного запиту, коли очікує
через відмову до початку зупинки. Наступний `Execute` у задачі-власнику робить одну спробу
`TryActivity.RequestCancel`. Прийняття команди означає постановку запиту. Якщо зупинка
почалася, композит продовжує її по одному кроку за скан. Якщо спроба знову відхилена або
кидає до початку зупинки, зберігає діагностику й чекає нового явного рішення. `Catch` не запускається.

Під час уже розпочатої зупинки власник погодив поведінку за станом дитини після звичайного винятку.
Якщо дитина перейшла в `ACTIVE_FAILING`, наступні скани автоматично просувають її `OnFailing`
як новий шлях очищення, по одному кроку. Якщо дитина лишилася зайнятою і такого переходу немає,
композит зберігає діагностику і призупиняє дренування. Та сама явна команда дозволяє один наступний
крок уже розпочатої зупинки. У цьому випадку виконується `Execute` дитини, коли її стан дозволяє
крок зупинки. Новий `RequestCancel` застосовується для відмови до початку зупинки за правилом вище.

Це залишає ведення життєвого циклу дитини в композиті, а рішення про повтор невдалого кроку
в застосунку. Реалізовано `RequestTryStopRetry` і перевірку номера скану в задачі-власнику.
Перший спільний знімок причин залишається у `FailError`, наступні збої зупинки потрапляють у журнал.
TwinCAT-перевірка — **UNKNOWN**. [Сценарій](../../Audit/VALIDATION.md#trycatch-stop-recovery-implementation-2026-11-30)

<a id="invoke-task-conflict-2026-11-30"></a>

## 2026-11-30. Конфлікт під час запуску спільного зовнішнього ITask

Власник погодив у чаті негайну відмову з діагностикою, якщо друга `InvokeTaskActivity`
намагається почати запуск того самого екземпляра `ITask`, яким уже керує інша активність.
Спільне прив’язування для запусків без перекриття дозволено. Очікування ресурсу або
серіалізацію задає автор сценарію явно. Відхилена активність не викликає `Start`,
`Execute`, `Cancel` чи `Reset` для чужого запуску, включно зі своїм шляхом `OnFailing`.
`ParallelActivity` обробляє відмову дочірньої гілки за чинним контрактом і за потреби
звертається до гілки, яка керує власним запуском.

Власник погодив межу перевірки. Вона охоплює всі `InvokeTaskActivity` однієї задачі PLC,
включно з різними `Workflow`, і визначає конфлікт за конкретним екземпляром `ITask`.
Ключ резолюції та належність до графа Workflow не визначають ідентичність задачі.
Спільне керування між різними задачами PLC потребує окремого контракту.

Власник погодив момент передачі права для штатного завершення й скасування. Активність тримає право,
доки `ITask` не завершиться в `STOPPED` і потрібний результат не буде перенесено у стан та діагностику
активності. Після останнього доступу до результату цього запуску право звільняється в тому самому скані.
Під час `STOPPING` право залишається в поточного виконавця. Якщо пізній `Cancel` повертає FALSE,
активність далі просуває запуск і після `STOPPED` переносить потрібну діагностику.
Термінальний `OnStopping.ERROR` доходить до `FailError` перед наступним допуском до запуску.

Під час повторного аудиту власник погодив обробку `Reset` із дочірнього `OnAfterStop`.
Якщо після виконання видно `READY`, фінальний результат вже втрачено. Як у робочому шляху,
так і під час зупинки `InvokeTaskActivity` публікує діагностовану відмову. Після останнього читання
позиченого екземпляра вона звільняє слот до обробки помилки. Колишній виконавець, включно з
`OnFailing` і локальним `RequestReset`, більше не просуває цей запуск і не втручається в наступний.
Для задач, які повертають результат Workflow, залишайте його доступним у `STOPPED` до читання.
Виправлення реалізовано у вихідному коді, перевірка TwinCAT — **UNKNOWN**.
[Перевірки](../../Audit/VALIDATION.md#task-lifecycle-audit-fixes-2026-11-30)

Власник погодив окремий допуск до повторного використання після відомого збою звільнення.
Завершений запуск зберігає діагностику й віддає право керування після `STOPPED`.
Новий запуск дозволяється лише після явного підтвердження готовності від власника ресурсу.
Постачальник `ITask` може передати цей допуск до Workflow. Загальний `FAILURE` та
файлова ознака `FileHandle = 0` самі по собі не встановлюють причину відмови або фізичну готовність.
Звичайний збій роботи зі штатним очищенням використовує погоджене правило передачі права.

Власник погодив локальний `RequestReset` завершеної активності з зовнішнім `ITask`.
Активність скидає власний стан і діагностику. `PASSIVE_READY` означає, що вона готова запитати
новий запуск. Якщо під час нового запуску зовнішньому `ITask` потрібен `Reset`, його виконує
новий виконавець після отримання права керування й перевірки допуску, перед `Start`.
Відмова зовнішнього `Reset` проявляється під час підготовки нового запуску.

Власник погодив передавання допуску через необов’язковий інтерфейс самого зовнішнього
екземпляра `ITask`. Інтерфейс надає поточне рішення та причину відмови для читання, однаково
для прямої прив’язки й JSON-резолюції. Власник ресурсу змінює допуск і підтверджує готовність
після відомої відмови звільнення. Скидання активності або задачі не відновлює допуск.
`InvokeTaskActivity` перевіряє його перед зміною стану зовнішньої задачі. Гарантія такого
блокування поширюється на екземпляри, що надають допуск.

Власник погодив реєстр активних запусків фіксованої місткості на задачу PLC.
Запис пов’язує конкретний екземпляр `ITask` з активністю, яка ним керує. Пошук під час
отримання права має обмежений час і не виділяє пам’ять. На штатному циклі виконавець
використовує вже отриманий слот. Якщо місць немає, нова спроба отримує окрему діагностику
до зміни стану `ITask`. Запуски, що вже утримують право, зберігають свої слоти.

Реалізовано спільний реєстр до 32 активних позичених `ITask` на кожну задачу PLC. Типізований
`ITask` ідентифікує екземпляр, а індекси рядка та слота належать тільки активності-власнику.
Цей самий контракт поширюється на позичене виконання через `Configure`. Вбудовані залежності
мають виключного власника за контрактом приєднання і скидаються як раніше. Допуск постачальника
представлено як `TOF_Tasks.ITaskRunAdmission`. Місткість 32 є реалізаційною межею, яку треба
підтвердити на цілі разом із перенесенням живих прив’язок. TwinCAT — **UNKNOWN**.
[Перевірки](../../Audit/VALIDATION.md#invoke-task-conflict-implementation-2026-11-30)

## 2026-11-28. Структурна замкненість `TryCatchActivity`, `ACTIVE_FAILING` та `ICatchActivity.CaptureError`

- **Структурна замкненість (`ACTIVE_FAILING` / `OnFailing`)**:
  - У `WORKFLOW_ELEMENT_STATE` додано активний стан `ACTIVE_FAILING` (`Activity.Busy = TRUE`), що входить у `WorkflowElementHelper` (`ValidateTransition`, `displayOrder`, `ResetChildActivity`) та `ExclusiveCompositeActivity.MapChildResettingState`/`MapChildStoppingState`.
  - Додано `ACTIVITY_FAILING_STATE` (`WORK_IN_PROGRESS`, `WORK_FAILED`) та захищений метод `Activity.OnFailing(startFailing : BOOL)`. Композити (`ExclusiveCompositeActivity`, `ParallelActivity`, `WhileActivity`) і `InvokeTaskActivity` завершують зупинку активних дочірніх активностей / задачі перед переходом у `PASSIVE_FAILED`. У `ParallelActivity` уніфіковано скасування через `ValidateTransition` (`tryCancelChild`/`cancelRemainingBranches`), у `OnStopping` забезпечено повернення `WORK_COMPLETED` для `WAIT_ANY` при завершенні зупинки решти гілок і скасування `PASSIVE_SUSPENDED` під час `ACTIVE_CANCELLING`, а збій зупинки гілки в `OnFailing` зберігає обидва контексти помилок у `"Parallel branch failed to stop: ...; initial error: ..."`.
- **Трьохфазна машина станів `TryCatchActivity` (`TRY_CATCH_PHASE`: `RUNNING_TRY`, `ABORTING_TRY`, `RUNNING_CATCH`)**:
  - У `RUNNING_TRY` успіх `TryActivity` завершує композит, при `_CatchActivity = 0` виняток прокидається далі (`ReThrowLastException`), а `ExclusiveCompositeActivity.OnFailing` дренує асинхронну `TryActivity` до `PASSIVE_FAILED`.
  - За наявності `_CatchActivity` виняток `TryActivity` копіюється в довготривалий `_PendingError : TOF_Core.ERROR` (жодне циклічне посилання `IException` не переноситься за межу task cleanup), і композит переходить у `ABORTING_TRY` без запуску `Catch`.
  - У `ABORTING_TRY` на першому допустимому кроці викликається `RequestCancel` (один раз через `_TryCancelRequested` за `Workflows.ValidateTransition`), далі викликається `Execute` на `TryActivity` до пасивного стабільного стану (`PASSIVE_CANCELLED`, `PASSIVE_FAILED` або `PASSIVE_READY`) із `Busy = FALSE`. Без таймауту зупинки (як у `ParallelActivity` і `TaskQueue`). Виняток на кроці зупинки скидає `_PendingError`, обнуляє `CurrentActivity` і піднімає `"Try failed to stop"` із текстом початкової помилки та `innerException`; `CatchActivity` не стартує. Terminal OOM (`RaiseIfAllocationFailed`) зберігає пріоритет у всіх фазах.
  - Після зупинки `TryActivity` викликається `_CatchActivity.CaptureError(error := _PendingError)` і запускається `RUNNING_CATCH`. `CurrentActivity` під час `ABORTING_TRY` вказує на `TryActivity`.
  - У `OnStopping` для `ABORTING_TRY`: `Cancel` дочікується зупинки `Try`, очищає `_PendingError`/`CurrentActivity` і завершує зупинку без `Catch`; `Suspend` дочікується зупинки `Try` і переводить `TryCatchActivity` в `PASSIVE_SUSPENDED` до старту `Catch` (resume через `RequestStart` запускає `Catch`, cancel зі стану `PASSIVE_SUSPENDED` пропускає `Catch`).
- **Зміна публічного контракту (`ICatchActivity.CaptureException` → `CaptureError`)**:
  - За погодженням з власником метод `ICatchActivity.CaptureException(exception : TOF_Core.IReadOnlyException)` і реалізацію в `CatchActivity` замінено на `CaptureError(VAR_IN_OUT CONSTANT error : TOF_Core.ERROR)`, оскільки `DynamicMemoryManager` звільняє динамічні винятки наприкінці кожного циклу задачі.
- **Тести та перевірки**: у `WorkflowContractTestGroup` оновлено `TestCatchCleanupBoundary`, `TestTransitionDiagnostics` і додано 7 сценаріїв (усього 43 у групі включно з `TestParallelFailureDrain` і `TestParallelStoppingEdges`), а в `IsolatedOomTestProgram` додано 3 сценарії термінального OOM для всіх трьох фаз. Очікує перевірки власником у TwinCAT 3.1 Build 4026 ([validation.md](../../Audit/VALIDATION.md#workflow-trycatch-structural-closure-2026-11-28)).

## 2026-11-28. Властивість `IWorkflow.Configured` та некидальний `RequestReset` до конфігурації

- На `IWorkflow` і `Workflow` додано властивість `Configured : BOOL` (`_ConfigurationState = WORKFLOW_CONFIGURATION_STATE.CONFIGURED AND_THEN _RootActivity <> 0`).
- `StartingAllowed`, `ResettingAllowed`, `CancellingAllowed` і `SuspendingAllowed` перевіряють `NOT Configured` (зокрема повертають `FALSE` також під час `CONFIGURING`).
- `Workflow.RequestReset()` при `NOT Configured` (після перевірки реентрантності `CONFIGURING` і логування запиту) повертає `FALSE` без запуску `OnConfigure()` і без `DataMemberNotSpecifiedException`, зберігаючи `FailError`. `RequestStart()`, `RequestCancel()` і `RequestSuspend()` за `_RootActivity = 0` (`_ConfigurationState <> FAILED`) далі кидають `DataMemberNotSpecifiedException`.
- У `WorkflowContractTestGroup` додано сценарій `TestWorkflowConfiguredContract` (36 у групі) та розширено `StaticConfiguration`-сценарії. Очікує перевірки власником у TwinCAT 3.1 Build 4026 ([validation.md](../../Audit/VALIDATION.md#workflow-configured-2026-11-28)).

## 2026-11-27. Самоконфігурація статичних і змішаних сценаріїв (`Workflow.OnConfigure`)

- Додано внутрішній стан `WORKFLOW_CONFIGURATION_STATE` (`UNCONFIGURED`, `CONFIGURING`, `CONFIGURED`, `FAILED`)
  та захищений хук `Workflow.OnConfigure` для побудови графа статичних (оголошених полями з `workflow := THIS^`
  або `0`) і змішаних сценаріїв у нащадках `Workflow`.
- Одноразова конфігурація через приватний `ensureConfigured` запускається автоматично з `Execute()` (перед
  `OnBeforeRootActivityExecute()`) або `RequestStart()` у стані `UNCONFIGURED` і пропускається, якщо
  ненульовий `RootActivity` уже встановлено ззовні через `SetRootActivity` (зокрема під час `Deserialize`).
- Заборонено реентрантні виклики `Execute`, `RequestStart`, `RequestSuspend`, `RequestCancel`, `RequestReset`
  і `DisposeDynamicChildren` під час `CONFIGURING` (`WorkflowConfigurationException`).
- Нетермінальна відмова `OnConfigure()` примусово скидає `_RootActivity := 0`, защеплює `FAILED` /
  `PASSIVE_FAILED` без відновлення через `RequestReset()`, зберігає первинний `_FailError` (наступні `Request*`
  повертають `FALSE`, `SetRootActivity`/`AttachEmbeddedDependency` кидають `WorkflowConfigurationException`).
- Очищення в `FB_exit` та `DisposeDynamicChildren` розділено через безвинятковий `disposeDynamicChildrenInternal`;
  повторні прогони статичних полів виконуються через `RequestReset()`, а не `DisposeDynamicChildren()`.
- Очікує перевірки власником у TwinCAT 3.1 Build 4026 ([validation.md](../../Audit/VALIDATION.md#workflow-onconfigure-2026-11-27)).

## Крок 5 плану — виконання, серіалізація і діагностика

Звірено `InvokeTaskActivity`, `CatchActivity.CaptureException` та `StatefulWorkflowObject.CaptureExecutionException`
з контрактом позичених задач, task-scoped exceptions і копії `ERROR`. `Guides/WorkflowConstruction.md` тепер
пояснює вибір Workflow, Task або циклічного коду й межу recovery щодо вже виконаних дій.

На межі JSON перевірено `JsonConfigurationReader.Parse`/`ReadValue`, writer `Serialize` і Try-обгортки
`AutomaticJsonSerializer`. Уточнено призначення двох API, lifetime курсора та споживання результату. Це
поширюється на конфігурацію Workflow через `IConfigurationSerializable`. Межі WCET потребують окремих запусків.

## 2026-11-24. Часткова зміна VariableHasValueCondition при відмові

У межах звірки споживачів Comparison перевірено `Configure`, `configureInternal`, `Deserialize`,
`Configured`, властивості стану і `OnEvaluate`. Раніше невдала підготовка нової копії міняла ім’я,
зберігаючи попереднє значення. Тепер `Configure` запам’ятовує ім’я після успішного копіювання. Сигнатура,
пошук змінної та потрібне звільнення часткового об’єкта після невдалого `Deserialize` збережені.
Сценарій відмови очікує виконання в ізольованій копії [за журналом перевірок](../../Audit/VALIDATION.md#comparison-reset-2026-11-24).

Актуалізовано **2026-11-19** (версія `1.0.12.0`, 89 об'єктів). Рефакторинг бібліотеки Workflow (Кроки 0–7), узгодження іменування та редизайн серіалізації конфігурації (Етап 5) виконано у вихідному коді. Історичні діагностики старих кешів `_Libraries/` та проміжних прототипів вилучено; повна історія серіалізації — у [serialization-improvements-2026-11-09.md](../../Audit/Reports/serialization-improvements-2026-11-09.md).

## Рефакторинг бібліотеки Workflow (2026-11-10 – 2026-11-11) — виконано

1. **Крок 0**: перевірено кодування CRLF/BOM, перенесено довгі рядки (>120–140 символів).
2. **Крок 1**: приватизовано `InternalConfigure` у `configureInternal` (`VariableHasValueCondition`).
3. **Крок 2**: виправлено описку `AddBarnch` → `AddBranch` у `IWaitAndPickActivity`, `WaitAndPickActivity` і тестах.
4. **Крок 3**: збережено композиційну модель між `Condition` та `StatefulWorkflowObject` через `VariableScope`.
5. **Крок 4**: `IVariableContainer` усунено та розділено на `IVariableLookup` і `IVariableBinder`; виділено `IVariableResetScope` та `IWorkflowLifecycle`; локальний пошук переведено на `ILocalVariableLookup`.
6. **Крок 5**: додано `ICondition.EnclosingActivity` для транзитивного пошуку батьківської активності; симетризовано `Condition.ParentActivity`.
7. **Крок 6**: `IWhileActivity` та `WhileActivity` переведено на чисту модель циклу з єдиним тілом `Body : IActivity` (успадкування від `ExclusiveCompositeActivity` замість `SequenceActivity`).
8. **Крок 7 та іменування (2026-11-11)**: збережено тонкий публічний фасад `Workflows` із внутрішньою декомпозицією в `Internal/`; реалізовано конкретний `CatchActivity` (опційна відновлювальна дія); узгоджено документацію та іменування (`IWorkflowDependencyFactory` / `IWorkflowElementFactory`); виправлено W5 (`VariableScope.TryGetLocalVariable` `__CATCH` cleanup).

## Уніфікація серіалізації конфігурації (Етап 5) — виконано

- **Core**: типізовано вузли та значення (`CONFIGURATION_NODE`, `ConfigurationNodes.EMPTY_NODE`, `CONFIGURATION_VALUE_TYPE` з 25 елементарних типів IEC 61131-3), оновлено `IConfigurationReader` та `IConfigurationWriter`, впроваджено єдиний контракт `IConfigurationSerializable` із `IConfigurationDeserializationContext`.
- **JSON**: `JsonConfigurationReader` та `JsonConfigurationWriter` (`BeginDocument` / `EndDocument`, `Parse` / `Serialize`) реалізують контракти Core із перевіркою буферів через `valueTypeToDatatype`.
- **Workflow**: розділено ролі побудови й прив’язки за ISP (`IWorkflowElementFactory`, `IWorkflowDependencyFactory`, `IWorkflowDependencyResolver`, `IWorkflowVariableBinder`, `WorkflowLoader`); серіалізацію та десеріалізацію вбудовано через `IConfigurationSerializable` активностей, умов і кореневого `Workflow`.
- **Деталі**: [serialization-improvements-2026-11-09.md](../../Audit/Reports/serialization-improvements-2026-11-09.md).

## Погоджені архітектурні та конструкторські контракти

- **Життєвий цикл і винятки**: `FailError : REFERENCE TO TOF_Core.ERROR` (`_FailError`) в `IActivity`/`Activity`; на межі `Workflow` (`Execute`, `RequestStart`, `RequestSuspend`, `RequestCancel`, `RequestReset`) робочі винятки перехоплюються, копіюються в `_FailError` і логуються через `LogManager.TryLogException`, не валячи зовнішній `AutomationController` (terminal OOM `RaiseIfAllocationFailed` завжди прокидається).
- **Стани і переходи**: 11 станів `WORKFLOW_ELEMENT_STATE` включно з `ACTIVE_RESETTING` та `ACTIVE_FAILING` (`ACTIVITY_RESETTING_STATE` і `ACTIVITY_FAILING_STATE`); перехід із паузи `PASSIVE_SUSPENDED` можливий через `Resume` або `Cancel`, із завершених станів — `Reset`. `Workflows.GetAllowedTransitionNames` формує діагностику за таблицею `ValidateTransition`.
- **Активності та умови**:
  - `SequenceActivity` (відстежує `_CurrentActivityStartPending`, передає `HaltReason`), `WhileActivity` (1 крок за цикл, єдине `Body`), `IfElseActivity`, `WaitAndPickActivity` (дві узгоджені колекції `_BranchConditions`/`_BranchActivities` із відкатом при збої `AddBranch`), `ParallelActivity` (`WAIT_ANY` скасовує активні гілки та чекає виходу з `Busy`; `OnFailing` дренує гілки перед `PASSIVE_FAILED`), `TryCatchActivity` + конкретний `CatchActivity` (`CaptureError(VAR_IN_OUT CONSTANT error : TOF_Core.ERROR)` та `_Error : TOF_Core.ERROR`, старт `Catch` лише після повної зупинки `TryActivity` у пасивний не-busy стан без таймауту зупинки), `DelayActivity` (лічить лише активний час і зберігає залишок при паузі), `WaitConditionActivity`, `WaitVariableValueActivity`, `AssignVariableActivity`, `InvokeTaskActivity`.
  - Умови (`Condition`, `CompositeCondition`, `NotCondition`, `TrueCondition`, `VariableHasValueCondition`, `CompareVariableCondition`): `TryResolveVariable` шукає по лексичній області (`condition locals → attached/parent conditions → activity/ancestors → workflow`), `CompareVariableCondition` використовує `GENERIC_VALUE.CompareTo` для numeric/text пар.
- **Динамічне складання, змінні та залежності**:
  - `Workflows.CreateElement` реєструє динамічні елементи в `Workflow` одразу після перевірки алокації до повернення позиченого інтерфейсу ([Guides/WorkflowConstruction.md](../../Guides/WorkflowConstruction.md)).
  - `DeclareVariable` / `DeclareArray` (скаляри та непорожні 1D-масиви простих типів, збереження початкових значень і скидання при успішному `Reset` власника) та `BindPlcVariable` (позичений сигнал PLC); спільний локальний namespace відхиляє дублікати.
  - Залежності `InvokeTaskActivity` та `CompareVariableCondition` явно розділено на вбудовані (`ConfigureEmbeddedTask` / `ConfigureEmbeddedComparer` — `Workflow` приймає ownership, перевірка унікальності `SelfAddress`, серіалізується тип і конфігурація) та зовнішні (`ConfigureExternalTask` / `ConfigureExternalComparer` — зберігається стабільний ключ, володіння лишається в аплікації).

## Архітектурна оцінка та відкриті межі

- Композиція `Activity → Composite/Leaf → Workflow` придатна для вкладених багатоциклових рецептів; найвища обчислювальна складність зосереджена в `Condition.TryResolveVariable` (оцінка WCET на глибоких деревах — на цільовій PLC).
- Складання сценарію з коду без JSON (`DemoWorkflowController.addMoveFromToActivity`) вимагає послідовного створення, реєстрації, конфігурації й приєднання; для спрощення подано `Workflows.CreateElement` та приклад у `Guides/WorkflowConstruction.md`.
- Консолідовані перевірки власника (збірка, `WorkflowComprehensiveTest`, `WorkflowContractTest`, `Samples/Workflow`, online change, OOM, WCET) зібрано у [validation.md](../../Audit/VALIDATION.md#workflow-checks).
