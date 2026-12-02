# Карта архітектури

Оновлено **2026-11-19** (редакція `1.0.12.0`, TwinCAT 3.1 Build 4026). Це оглядова карта погоджених меж між підсистемами; деталі контрактів живуть біля декларацій у коді.

- **Solution**: `Sources/TwinCAT.OpenFramework.sln`. ST зберігається у XML/CDATA (UTF-8 з BOM і CRLF); існуючі object IDs та `[TwinCAT Open Framework ...]` placeholders у `.plcproj` зберігаються.
- **`Core` (`TOF_Core`)**: `Object`/`IObject` (`Equals`/`GetHashCode` через identity та адресу), `GENERIC_VALUE` (25 категорій `GENERIC_TYPE_CLASS`, borrowing/cloning/adoption), `DynamicMemoryManager` (per-task реєстр, terminal OOM latch + `HasAllocationFailed`), `ExceptionManager` (per-task payload), `TOF_Core.Exceptions` (zero-allocation фасад), `ERROR` та `ERROR_MESSAGE` (`WSTRING(Parameters.ERROR_MESSAGE_WIDE_CHAR_SIZE)` = 500), `System` (per-task readiness/time/cycle count), `LogManager` (task-local `CurrentTaskLogger`/`ExecuteCurrentTaskLogger`), `EventLoggerMessage`, `IConfigurationSerializable` / `IConfigurationReader` / `IConfigurationWriter` / `IConfigurationDeserializationContext`, базові interfaces `Actions`/`Events`.
- **`Comparison` (`TOF_Comparison`) & `Collections` (`TOF_Collections`)**:
  - `Comparison` забезпечує стратегії порівняння та рівності для `GENERIC_VALUE`; `GENERIC_VALUE.CompareTo` реалізує NaN-first, точне змішане integer/real порівняння і порівняння повних рядків.
  - `Collections` (`List`, `ByteList`, `Dictionary`, `UniqueDataSet`, `Queue`, `Stack`) використовують `no_assign` (заборона побітового копіювання), хеш-бекенд у `Dictionary`/`UniqueDataSet`, перевірку `HasAllocationFailed` у Try-методах, optional default `CompareTo` у `List.Sort` та курсори `IEnumerable.CreateEnumerator` із явним звільненням.
- **`Automation` (`TOF_Automation`)**: `MAIN → AutomationRunner → AutomationController<N> / CompositeAutomationComponent<N> / LeafAutomationComponent`.
  - `AutomationRunner` приймає масив коренів у `FB_init`, має стани `INITIALIZING`, `RUNNING`, `INVALID`, працює без вкладеності в одній задачі, на кожному `Execute()` обслуговує `System.Execute()`, `LogManager.ExecuteCurrentTaskLogger()`, `DynamicMemoryManager.RaiseIfAllocationFailed()` та task cleanup.
  - Фіксоване дерево перевіряється перед initialization hooks (обов'язковий constructor-bound `Parent`, ненульові та унікальні слоти `Children`).
  - Cycle-service hooks контролера (`OnCycleStart` / `OnCycleEnd` для `IAutomationControllerPlugin` / `HmiAutomationComponentElement`) обслуговуються в `WORKING` та `STOPPED` навіть за `Enabled = FALSE`; технологічні I/O і робочі фази вимагають `Enabled = TRUE`.
  - Перехід стану під час фази виходів зупиняє подальший обхід виходів гілки; під час входу при `Enabled = TRUE` обхід продовжується.
  - `Reset` (працює лише в `Enabled` і `STOPPED`) та `OnRecover` не консультуються з `ExceptionHandlingPolicy` для власних hooks — їхня відмова завжди записує `CRITICAL` помилку та переводить/залишає компонент у `STOPPED`. Для помилок дітей у `Branch.Reset`/`doWork` діє `IChildCriticalErrorHandlingPolicy` (`Ignore`/`SetErrorAndContinue` продовжують обхід решти дітей); `Branch.doWork` не викликає `OnRecover`, доки активна критична помилка увімкненої дитини під `SET_ERROR_AND_CONTINUE`.
  - `OnAfterChildrenInitializing` викликається через `AND_THEN` лише після готовності всіх дітей; `InitializationTimeout` одразу замінює `T#0S` у сеттері та розширюється в гілці до максимуму серед дітей; `Stop` переводить `WORKING → STOPPED` незалежно від `Enabled`, а `Enable` не виконує автоматичний `Reset`.
  - Поточний звіт: [automation-audit-2026-11-18.md](../Audit/Reports/automation-audit-2026-11-18.md).
- **`IO.Models` (`TOF_IOModels`) & `Devices.IO` (`TOF_Devices_IO`)**:
  - `IO.Models` — пасивні mapping-структури терміналів EtherCAT (`EL*`/`EP*` + `_EX`), звірені з Beckhoff ESI; один owner-task, без вбудованих locks або перевірок лінків ([io-models-terminal-recheck-2026-11-06.md](../Audit/Reports/io-models-terminal-recheck-2026-11-06.md), [Guides/IOModels.md](../Guides/IOModels.md)).
  - `Devices.IO` — пристрої `DigitalInput`/`DigitalOutput`/`AnalogInput`/`AnalogOutput` і конвертери `Direct`/`StaticRange`/`DynamicRange`. Повторний аудит від 2026-11-19 зафіксував `DIO19-01..06` ([devices-io-audit-2026-11-19.md](../Audit/Reports/devices-io-audit-2026-11-19.md)).
- **`Tasks` (`TOF_Tasks`), `Timers` (`TOF_Timers`), `FileSystem` (`TOF_FileSystem`), `Loggers` (`TOF_Loggers`)**:
  - Кооперативна машина станів `Task` із фазами `PROCESSING` та `STOPPING`. Початкова причина зберігається при вході в зупинку. `TaskQueue` просуває поточну дитину. [Міграція API](../Guides/TaskLifecycleMigration.md)
  - `Timers` розширює `Task` для часових інтервалів (`Timer`).
  - `FileSystem` виконує файлові й каталожні задачі асинхронно. `FileContentManager` володіє open, дренуванням файлової черги та close. Перед online change власник завершує ці операції ([Guides/FileSystemOnlineChange.md](../Guides/FileSystemOnlineChange.md)).
  - `Loggers` реалізує `SimpleTextFileLogger` (кільцевий буфер без динамічної пам'яті, незалежні `AdsLogger` для внутрішніх задач), `EventLogger` (на базі `Core.EventLoggerMessage`) та `QueuedLogger` (безпечний міст для shared backend з однією owner-task).
- **`JSON` (`TOF_JSON`) & `Workflow` (`TOF_Workflow`)**:
  - `JSON`: `AutomaticJsonSerializer` (`ANY`/`VAR_INFO`) та `JsonConfigurationReader` / `JsonConfigurationWriter` (потокове читання/запис `IConfigurationSerializable`). Обидва та `EventLoggerMessage` вимагають одного owner-task на екземпляр без реентрантності ([Guides/JsonAndEventLoggerOwnership.md](../Guides/JsonAndEventLoggerOwnership.md)).
  - `Workflow` виконує сценарії з активностей, умов і областей змінних активностей і Workflow (`IWorkflowLifecycle.TryGetVariable`, `IOwnedVariableScope`, `IExternalVariableBinder`). Прикладний власник складає статичний або динамічний граф у ST, а `WorkflowLoader` відновлює граф із конфігурації через `IConfigurationSerializable`. Встановлений корінь позначає готовність у всіх трьох випадках. [Рішення Workflow](Decisions/Workflow.md#external-workflow-construction)
  - `ILoopActivity` визначає межу найближчого циклу для Break і Continue. `IExclusiveCompositeActivity`
    передає успішний перехід від активної дитини перед вибором наступної. Parallel утворює межу передавання.
  - `Workflows` надає операції складання зі ST, прив’язки задач і компараторів для рецептів та доступ до таблиці переходів. `WorkflowConfiguration`
    читає й записує спільні поля вузлів, вкладені конфігурації та прив’язки, а також тлумачить IEC-типи
    й оператори збереженого сценарію. [Рішення про поділ API](Decisions/Workflow.md#workflow-program-api-2026-12-04)
- **`Testing` (`TOF_Testing`), `Tests`, `Samples`, `HowTo`**:
  - `Testing`: один FB на тест (`SingleCycleTest`/`MultiCycleTest` із `TEST_CYCLE_RESULT` `BUSY`/`DONE`), абстрактні `TestGroup<N>`/`TestRunner<N>` із фіксованими `Children` і `GetPath()`, 26 типізованих assertion-контекстів + generic `AssertionContext`, `AdsReporter` і `JUnitXmlReporter` ([Testing README](../Sources/TwinCAT.OpenFramework.Testing/README.md)).
  - `Tests`: регресійні набори `TwinCAT.OpenFramework.Testing` і окремий `TestRunnerContractTest` для перевірки самого фреймворку.
  - `Samples`: цілісні прикладні демонстрації (`Intersection`, `Workflow`).
  - `HowTo`: короткі автономні навчальні приклади без тестових фреймворків у самих прикладах (`IO/IOModelsExample`, `Testing/*`).

Чинні детальні рішення: [Core](Decisions/Core.md), [Tasks/FileSystem](Decisions/Tasks.md), [Exceptions](Decisions/Exceptions.md). Відкриті питання та межі: [findings.md](../BACKLOG.md), матриця перевірок: [validation.md](../Audit/VALIDATION.md).
