# Винятки: підсумок E1–E9 і чинні контракти

Актуалізовано **2026-11-19**. Підсумковий стан підсистеми `Core/Exceptions` та суміжних політик; перевірки на цільовому PLC виконує власник ([validation.md](../../Audit/VALIDATION.md)).

<a id="copy-to-error-current-snapshot-2026-11-30"></a>

## 2026-11-30. Актуальність знімка CopyToError

Власник погодив, що кожен виклик `ExceptionManager.CopyToError` формує знімок із
поточного вмісту живого винятку та призначає запитану severity. Це поширюється на
повторне копіювання того самого динамічного екземпляра в одному PLC-скані, зокрема
після зміни агрегату або вкладеної причини. Раніше скопійований `ERROR` залишається
самостійним знімком. Час життя й транспорт винятку визначає чинний контракт.

Кеш за ідентичністю з рішення R-2 пропускав зміни payload. Погоджена
семантика замінює правило кешування з R-2. Обробники з однаковим контекстом
можуть повторно використовувати вже скопійований `ERROR`, якщо така оптимізація
знадобиться за вимірами аварійного шляху. Реалізовано пряме копіювання без кешу за ідентичністю та додано регресію в `AggregateExceptionPropagationTest`. TwinCAT-перевірка і виміри відкриті.

<a id="registration-context-native-error-2026-11-30"></a>

## 2026-11-30. Відхилення реєстрації поза циклічним контекстом

Власник погодив збереження `RTSEXCPT_ACCESS_VIOLATION` для відмови реєстрації динамічного
об’єкта поза циклічним контекстом. Така відмова не встановлює й не скидає глобальний
OOM-латч. Відмова фактичної алокації надалі використовує terminal OOM.

Власник погодив зберегти відповідальність менеджера за спробу звільнення переданого
живого динамічного об’єкта, що до виклику належав виключно викликачу. Старим вказівником
після відмови користуватися заборонено. Це зберігає поведінку прямих `Clone`, які
реєструють щойно виділений об’єкт і покладаються на менеджер при відмові. Варіант із
попередньою перевіркою до `__NEW` та збереженням власності у викликача потребував би
міграції шляхів створення. Обов’язковий контракт `FB_exit` зберігається.

За невалідного індексу нативний виняток тепер піднімається поза обробником
terminal OOM. Перевірка TwinCAT і спостереження `FB_exit` у нециклічному контексті — **UNKNOWN**.

## Lifetime і transport

- `Exception` — подія поточного PLC-циклу; `ERROR` зберігає скопійований стан довше (між циклами).
- Dynamic exceptions створюються в `Clone` (`__NEW` → null guard → `DynamicMemoryManager.RegisterAutoDisposedObject` → копіювання payload) і належать виключно `DynamicMemoryManager` до `CleanupMemory` поточної задачі. Ручне видалення, передача між задачами або утримання посилань після `CleanupMemory` заборонені.
- У `FB_init`, `FB_exit`, `FB_reinit` не виконують `Throw` і не створюють dynamic exceptions (статичні шаблони допустимі без спільного мутабельного використання з кількох задач).
- `ExceptionManager` має per-task payload та per-task `SystemException` wrapper; `DynamicMemoryManager` має per-task реєстр і лічильник `MissedCleanupCount` (насичується на максимумі `UDINT`, звичайний cleanup його не скидає). Поза циклічною задачею операції відхиляються native guard без heap exception.
- `Shutdown` (`CleanupAllTasks`) дозволений лише при зупиненому циклічному виконанні.
- **Terminal OOM**: глобальний latch під короткою критичною секцією (`RaiseAllocationFailure`); після збою алокації кидається одразу і повторно на межі задачі (`RaiseIfAllocationFailed`). Latch не скидається наступного циклу (лише переініціалізація застосунку). `Try*` методи містять перевірку `HasAllocationFailed` без очищення latch і без підняття винятку всередині `Try`.
- Задачі без `AutomationRunner` наприкінці кожного циклу поза recoverable catch виконують:

```structuredtext
TOF_Core.DynamicMemoryManager.RaiseIfAllocationFailed();

TOF_Core.ExceptionManager.Cleanup();
TOF_Core.DynamicMemoryManager.CleanupMemory();
```

## Представлення, Zero-Allocation Throwing та вкладення

- **Статичний фасад `TOF_Core.Exceptions`**: `ThrowStandard`, `ThrowArgumentNotSpecified`, `ThrowArgumentOutOfRange`, `ThrowDataMemberNotSpecified`, `ThrowNullReference` тощо форматують повідомлення у фіксованому буфері на стеку без динамічного `StringBuilder`/`WideStringBuilder`.
- `ERROR_MESSAGE` = `WSTRING(Parameters.ERROR_MESSAGE_WIDE_CHAR_SIZE)` (за замовчуванням **500** wide-символів; надлишок обрізається до `capacity - 1` + `WideStrings.ELLIPSIS` без нового overflow exception).
- Framework timestamps фіксуються при `Throw`; native timestamps — при `GetLastException` (для `SystemException` буфер дати перенесено на `VAR_IN_OUT ERROR_MESSAGE`); `Clone` зберігає timestamps.
- `SystemException` — спільний мутабельний wrapper поточної задачі: перед вкладеним handling, яке може викликати інший native catch, слід викликати `Clone` або скопіювати в `ERROR` через `ToError`.
- `ReThrowLastException` передає caught code/context; збережений `IException` передається через `Throw(exception)`.
- `Source` / `SourceMessage` — read-only references; `InnerException`, `GetRootException` і `GetInnerException` повертають `IReadOnlyException`. Граф вкладених винятків перевіряється на ациклічність до мутації (`StandardException`).
- `AggregateException`: максимум 255 записів (256-й запис спричиняє terminal allocation failure до підготовки/клонування чергового елемента); внутрішній буфер `_InnerExceptions` росте геометрично (`4 -> 8 -> 16 -> 32 -> 64 -> 128 -> 255` через `_InnerExceptionCapacity : UINT`), `Clear()` скидає `_InnerExceptionCapacity := 0`, а `CopyFields` попередньо резервує ємність для непустого джерела; `ToError` бере root першої причини та повідомлення агрегату.
- Для `Exception.ToError` та `SystemException.ToError` джерело й повідомлення форматуються одноразово, а root отримує копії top; у `GeneralException`/`AggregateException` top і root можуть описувати різні об'єкти.
- Колишні описки перейменовані в `StringOverflowException` та `IncompatibleGenericValueTypeException` (оновлено всю кодову базу).
- Довгі діагностичні параметри (>255 символів) передаються через `VAR_IN_OUT CONSTANT`, короткі (`STRING(255)` / `WSTRING(255)`) та `Concat`/`Append` helpers — за значенням.

## Policies, logging та відоме обмеження runtime

- `IExceptionHandlingPolicy` аналізує контекст і повертає `EXCEPTION_REACTION` без підняття чи обробки вкладених винятків; `IGNORE` залишає логування, але не записує `ERROR` і не зупиняє компонент (крім фаз `Initialize`, `Reset` і `OnRecover` в `Automation`, які мають фіксовану `CRITICAL`/`STOPPED` або `INVALID` поведінку).
- Logging APIs приймають `IReadOnlyException` (borrowed лише на час виклику); `SimpleTextFileLogger` використовує zero-allocation кільцевий буфер на 50 слотів; `AdsLogger` передає `messageNumber` також для singleton aggregate.
- **Принцип раціонального використання винятків**: штатні очікувані результати виражаються через return value / стан (`Try*`, відсутність, очікування), а винятки — лише для переривання неможливої операції за контрактом (`Concepts/Exceptions/ExceptionsConcept.md#when-to-use-exceptions`).
- **Відоме обмеження Build 4026.27/28**: на первинному `F_RaiseException` власник спостерігав native code `3902013441` замість `28`. Обгортка зберігає отриманий код, але не може відновити інформацію, втрачену до `__CATCH`.

<a id="error-snapshot-2026-11-24"></a>

## 2026-11-24. Час життя винятку й копія ERROR

**Обсяг.** Шість об’єктів `Core/Data/Errors`, `IReadOnlyException`, `IException`, чотири реалізації `ToError`,
передавання й очищення в `ExceptionManager` та `DynamicMemoryManager`, місця виклику в Automation,
Workflow і логерах, наявні тести знімка та native wrapper. Конкретні `Clone` інших типів розглянуто лише
як залежність цього шляху. Перевірка статична, PLC і тести в цьому проході не запускалися.

| Ділянка | Що підтверджено кодом |
| --- | --- |
| `IReadOnlyException` і `IException` | `IReadOnlyException` позичає живий об’єкт чи його вкладені причини. Деякі властивості повертають змінюваний за можливостями ST `REFERENCE TO` з контрактом читання. `IException.Clear` змінює дані джерела. `GetMessage` та `GetSourceDescription` повертають значення. |
| `ExceptionManager` і очищення | Framework payload та статичний `SystemException` окремі для кожної задачі. Наступний native catch у тій самій задачі перезаписує wrapper. `CleanupMemory` скидає framework payload до звільнення зареєстрованих екземплярів. Переносити `IReadOnlyException` чи посилання на його поля через цю межу не можна. |
| `ERROR.Fill`, `Clear` і доступ | Дві копії рядків повідомлення, два джерела, severity та обидва timestamps зберігаються у власних полях. Після `ToError` ці дані зберігаються, поки живе сам `ERROR` і його не очищено чи не замінено. `IErrorProvider.Error` повертає живий позичений запис компонента. `HasError` самого `ERROR` перевіряє `TopMessage`. |
| Чотири `ToError` | `Exception` і `SystemException` копіюють однакові top/root. `GeneralException` копіює повідомлення ланцюжка і найглибшу причину окремо. `AggregateException` копіює повідомлення агрегату та найглибшу причину першого елемента. Усі чотири ігнорують незв’язану ціль і збирають діагностику до `Fill`. |
| Споживачі | `AutomationComponent.ProcessException` робить потрібну копію до `TryLogException`. `CatchActivity` зберігає `ERROR` перед виконанням recovery. `StatefulWorkflowObject.CaptureExecutionException` стабілізує статичний native wrapper клонуванням перед наступними callbacks і записує запасне повідомлення при невдалій конверсії. |

### Виправлено — підміна винятку фільтром у журналі

[LogManager.TryLogException](../../Sources/TwinCAT.OpenFramework.Core/Utilities/Logging/LogManager.TcPOU)
раніше після читання `exception.ClassName` викликав спільний `ILogFilter.ShouldLog`, потім передавав той самий
`IReadOnlyException` бекенду. Фільтр може обробити інший native виняток без повторного входу в LogManager.
Виклик [GetLastException](../../Sources/TwinCAT.OpenFramework.Core/Exceptions/ExceptionManager.TcPOU) тоді
заповнить той самий wrapper новим кодом, місцем catch і timestamps. Бекенд прочитає другий виняток
як перший. Уже скопійований `AutomationComponent.Error` лишиться від першого, тож стан компонента й лог
можуть розійтися. `ILogFilter` забороняє повторний вхід у LogManager, але не забороняє вкладене опрацювання
винятків. `IExceptionHandlingPolicy` має окрему явну заборону такого вкладення.

2026-11-24 додано локальний `SystemException`. Якщо налаштовано фільтр і вхідний інтерфейс збігається з
перезавантажуваною обгорткою поточної задачі, код, catch point і timestamps копіюються до локального FB
перед callback. Бекенд читає цей FB під час синхронного виклику. Збережено тип, формат, сигнатури та
допустимість обробки вкладеного винятку у фільтрі. Копія займає місце в стеку виклику і не алокує heap.
В `CurrentTaskLoggerRoutingTest` фільтр перезаписує оригінал і пропускає запис, а фікстура окремо звіряє
підміну коду оригіналу та первинний catch point у повідомленні черги. Прогін відкладено.

### EventLoggerMessage і terminal OOM — 2026-11-24

У Core `InternalTrySend` міг продовжити native `CreateEx`, якщо getter `EventEntry` перехопив terminal OOM і
повернув запис. Додано guard перед роботою, після getter, після створення й встановлення JSON та після Send.
Успішно створений native екземпляр залишається врахованим для звичайного звільнення. `Loggers.EventLogger`
вже перевіряє latch біля native send і має окремий контракт `ILogger`. Власник експлуатує кожен екземпляр
EventLoggerMessage в одній задачі. Перевірка примусового збою відокремлена від звичайного прогону.

### Підтверджені особливості форматування

- 2026-11-24 погоджено зберігати крайні повідомлення. `GeneralException.ToError` бере повідомлення обгортки з її кодом помилки та окремо найглибшу причину. У листка поля однакові. `AggregateException.ToError` копіює кількість записів та корінь першої гілки. `GetMessage()` зберігає формат ланцюга чи переліку.
- `ToString()` друкує однаковий текст один раз. Різні повідомлення ділять місткість після резервування роздільника, коротший звільняє місце довшому. Джерело й час дописуються в залишок. Очікування оновлено в основному раннері. Попередні 396 успішних тестів передували зміні.
- `ToString` обіцяє припиняти форматування після усікання. `WideStrings.TryAppendFit` повертає `TRUE`, коли
  штатно усік текст до еліпсиса, тому `ToString` далі обробляє решту полів. Підтверджено розбіжність DocGen
  з потоком викликів. Помилкового кінцевого тексту лише через продовження цих дописувань не встановлено.
  2026-11-24 DocGen уточнено щодо результату без обіцянки раннього завершення.

### Покриття і статус

`AggregateExceptionPropagationTest` перевіряє копії повідомлень і severity в межах одного виклику.
`SystemExceptionCloneTest` перевіряє збереження першого винятку в клоні після повторної конфігурації wrapper.
2026-11-24 `StandardExceptionChainTest` переведено на `MultiCycleTest`. Він зберігає попередні перевірки
ланцюжка і копіює `ERROR` в першому циклі. На наступному PLC-циклі звіряє повідомлення, джерела, severity,
timestamps, форматований UTC і `Clear`. Фікстура не зберігає інтерфейси винятків між циклами. Сценарій
очікує запуску. Останній результат від власника — 396 успішних тестів до цих змін.

2026-11-24 власник повідомив про збій `ExceptionTest/StandardExceptions` на перевірці місткості.
Фікстура писала кодові одиниці через покажчик і покладалася на нулі після тексту. Тепер вона явно
завершує вхідний рядок в обох сценаріях, формує еталон незалежно від `WideStrings.AppendFit255`
і порівнює весь результат разом із нульовим словом. Джерело й UTC запитуються в обох сценаріях.
Повторний прогін у TwinCAT очікується.

<a id="aggregate-buffer-growth-2026-11-26"></a>

### Геометричний ріст буфера AggregateException та реєстру DynamicMemoryManager — 2026-11-26

- У `AggregateException` усунено переаллокацію `_InnerExceptions` кроком `+1` на кожному `AddInnerException`. Додано приватне поле `_InnerExceptionCapacity : UINT`, константу `INITIAL_INNER_EXCEPTION_CAPACITY : UINT := 4` та приватний метод `ensureInnerExceptionCapacity`, який розширює масив за послідовністю `4 -> 8 -> 16 -> 32 -> 64 -> 128 -> 255`.
- Перевірка ліміту `_InnerExceptionCount >= MAX_INNER_EXCEPTION_COUNT` у `AddInnerException` залишена перед клонуванням/підготовкою вхідної причини. `Clear()` скидає `_InnerExceptionCapacity := 0` разом зі звільненням `_InnerExceptions`. `CopyFields` попередньо резервує ємність для елементів джерела перед циклом додавання.
- У `DynamicMemoryManager` лічильник циклу в `cooperativeCleanupMemory` читається напряму з `TwinCAT_SystemInfoVarList._TaskInfo[taskIndex].CycleCount`, а буфер реєстру росте від `INITIAL_BUFFER_CAPACITY = 16` подвоєнням із захистом від переповнення `UDINT`-розміру в байтах.
- Додано регресійні сценарії `AggregateExceptionGrowthTest` (`ExceptionTest/AggregateBufferGrowth`, 13-й тест у `ExceptionTestGroup`) та `DynamicMemoryRegistryGrowthTest` (`ObjectLifetimeTest/RegistryGrowthAndReuse`, 5-й тест у `ObjectLifetimeTestGroup`). Перевірка на TwinCAT 3.1 Build 4026 очікується ([validation.md](../../Audit/VALIDATION.md#dmm-aggregate-growth-2026-11-26)).

<a id="exceptions-cycle-impact-audit-2026-11-26"></a>

### Наскрізний аудит раціонального використання винятків і впливу аварійних шляхів на час PLC-циклу — 2026-11-26

- Повний звіт записано в [`exceptions-cycle-impact-audit-2026-11-26.md`](../../Audit/Reports/exceptions-cycle-impact-audit-2026-11-26.md).
- Підтверджені порушення правил (P1/P2) — **виправлено 2026-11-26**:
  - **V-1 (`SimpleTextFileLogger.Execute` та `processPendingMessages`)**: усунено внутрішній control-flow через `ThrowStandard` із негайним перехопленням у власному `__CATCH`; замінено на прямий перехід у стан `FAILED`.
  - **V-2 (`LeafAutomationComponent.Initialize` та `BranchAutomationComponent.Initialize`)**: додано `GeneralException.ConfigureDiagnostic` та `Configure(...)` на `StandardException`, `TimeoutException`, `DataMemberNotSpecifiedException`, `ClassInitializationException`; локальні перевірки та таймаут у `Initialize` переведено на стекову конфігурацію без `__NEW`, `RegisterAutoDisposedObject` та `F_RaiseException`.
  - **V-3 (`HowTo`)**: додано `DynamicMemoryManager.CleanupMemory()` у `BuildDiagnosticMessageExample` та `IOModelsExample`, а також `TOF_Core.System.Execute()` у 5 автономних прикладах (`ExceptionSnapshotExample`, `JsonConfigurationExample`, `SingleCycleTestExample`, `MultiCycleTestExample`, `GroupedTestExample`).
- Архітектурні оптимізації аварійних шляхів (погоджено з власником і **впроваджено 2026-11-26**):
  - **R-1 (`FileSystem` + `Task.handleRunning`)**: нативні помилки ОС (`bError = TRUE`, `nErrId`) у `OnRunning` усіх 15 задач `FileSystem` переведено з `ThrowFileSystem` на `processingState := TASK_PROCESSING_STATE.ERROR` із форматуванням `stopReasonMessage` через `TOF_Core.Exceptions.ERROR_CODE_PREFIX`, а в `Task.handleRunning` додано логування `TryLogDiagnosticMessage` при переході в `TASK_STOP_REASON.FAILURE` (перевірки невалідної конфігурації `ThrowDataMemberNotSpecified` / `ThrowInvalidPath` та `FileHandleResourceManager.executeAcquire` залишено на винятках).
  - **R-2 (`ExceptionManager.CopyToError` + `Workflow.LogStateChanges`)**: додано per-task кешування `ERROR` у `ExceptionManager.CopyToError` для динамічних винятків (усуває `D` повторних форматувань `ToError` при підйомі винятку через ієрархію `Activity` -> `Workflow` / `CatchActivity`) та властивість `IWorkflow.LogStateChanges : BOOL` (за замовчуванням `TRUE`) для керування `INFORMATION`-логуванням переходів станів.
  - **R-5 (`QueuedLogger.MaxMessagesPerExecute`)**: додано константу `Parameters.QUEUED_LOGGER_MAX_MESSAGES_PER_EXECUTE : UINT := 16` та властивість `QueuedLogger.MaxMessagesPerExecute : UINT` для обмеження кількості повідомлень, що дренуються за один цикл `Execute()`, і оновлено `QueuedLoggerAggregateTest`.


<a id="automation-runner-boundary-2026-11-29"></a>

## 2026-11-29. Межа циклу AutomationRunner і поведінка у STOPPED

Власник погодив у чаті такі рішення.

- Один `AutomationRunner` володіє межею циклічної задачі й приймає масив її коренів. Звичайний
  необроблений виняток із сервісу циклу або кореня припиняє обхід. Runner копіює `ERROR` до очищення,
  очищає task-local payload і реєстр автозвільнення та передає первинний код із `__CATCH` нативному
  raise. Перетворення коду самим runtime лишається платформною межею.
- `ReadUnhandledException` на конкретному `AutomationRunner` копіює останній завершений знімок у
  сховище викликача. Коди відмови форматування і виходу з cleanup доступні окремо. При відмові
  форматування Runner зберігає первинний код і записує запасне повідомлення. Знімок не позичає
  task-local об'єкт винятку. Цей метод не розширює `IAutomationRunner`.
- Terminal OOM має пріоритет. Якщо latch уже зведено, Runner піднімає OOM поза recoverable handler
  перед формуванням знімка та звичайним очищенням. Поточну синхронізацію latch зберігати до
  кваліфікації незмінювального синхронізованого читання на фактичних цілях.
- `SystemDataWaitTime` показує час до порога `SystemDataWaitDiagnosticDelay` (30 с за замовчуванням)
  і зберігає останній відлік після готовності. Очікування готовності лишається необмеженим. На порозі
  дозволено одну спробу попередження.
- У `STOPPED` джерелом команд для `AnalogOutput` та `DigitalOutput` лишається застосунок. Окрема
  команда зупинки потребує вимог конкретного обладнання, зокрема до значення при відмові конвертера та
  до моменту відновлення команди після `Reset`.

Реалізовано межу Runner та уточнено DocGen часу очікування. Фактичні результати XAE записуються
окремо. [Перевірки](../../Audit/VALIDATION.md#automation-runner-boundary-2026-11-29).

