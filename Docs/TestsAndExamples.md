# Приклади застосування та внутрішні тести OpenFramework

## Крок 6 плану — короткі приклади публічного API

До `HowTo` підключено `BorrowedListExample`, `CyclicTimerTaskExample`, `CheckDirectoryExample`,
`TextFileExample`, `ExceptionSnapshotExample` і `JsonConfigurationExample`. Приклади виконуються окремо в
циклічній задачі, файлові дії починаються за явним запитом з Watch. Кожне налаштування і результати наведено
в [HowTo README](../Sources/TwinCAT.OpenFramework.HowTo/README.md). Під'єднано потрібні бібліотеки до
проєкту HowTo. Попередні бібліотечні резолюції збережено. Компіляцію й запуск прикладів відкладено.

Розподіл файлових регресій звірено за `DirectoryTest` і `FileContentManagerOperationsTest`: створення/читання
тексту, read-only помилка, відміна запису й повторне використання вже запускаються окремими leaf-сценаріями.
Фікстури мають окремі каталоги. У Samples звірено `DemoWorkflowController` (`AddChildActivity`,
`SetRootActivity`, `RequestStart`), `IntersectionController.AssignPlugins` і циклічний `Runner.Execute`.
Практичні кроки для `Workflow` і `Intersection` лишаються в `Guides` і `Samples`.

Актуалізовано **2026-11-19** (погоджена архітектура розподілу проєктів рішення).

## Погоджений розподіл проєктів

1. **`TwinCAT_OpenFramework_HowTo`** — короткі виконувані навчальні приклади прямого використання публічних API без залежності від тестових фреймворків усередині самих прикладів (крім демонстрацій використання самої бібліотеки `Testing`, як-от `HowTo/Testing/*`). Вже містить:
   - `IO/IOModelsExample.TcPOU` — автономний приклад прив'язки й читання `EL3001_EX`.
   - `Testing/*` (`SingleCycleTestExample`, `MultiCycleTestExample`, `GroupedTestExample` тощо).
   - Короткі приклади `FileSystem`, `Tasks`, `Collections`, `Exceptions` і `JSON` перелічено вище.
2. **`TwinCAT_OpenFramework_Samples`** — цілісні прикладні демонстрації:
   - `Intersection/` (`IntersectionController`, `TrafficLight`, `TerminalModels`, `HmiIntersectionController`) — кероване перехрестя з HMI і політиками.
   - `Workflow/` (`DemoWorkflowController`, `DemoWorkflow`, `MoveFromToActivity`) — побудова і виконання динамічного сценарію.
3. **`TwinCAT_OpenFramework_Tests`** — модульні та регресійні тести на базі `TwinCAT_OpenFramework_Testing` (`TestRunner<N>`, `TestGroup<N>`, `SingleCycleTest`, `MultiCycleTest`). Контракти самого тестового фреймворку перевіряє незалежний `TestRunnerContractTest`.

## Автозапуск Tests у TwinCAT XAE

Після ініціалізації застосунку Tests основне дерево й незалежний набір контрактів тестового раннера
автоматично виконуються один раз. Основний раннер пише `[TOF_Testing] Starting` і `[TOF_Testing] Finished`.
У Watch `MAIN.TestAutomationUnit.TestsFinished` стає `TRUE` після завершення обох наборів,
а `MainTestExitCode` і `ContractTestFailures` показують їхні результати.
Щоб вимкнути тимчасовий автозапуск, зміни `TestAutomationController._AutoStartTests` на `FALSE`.

<a id="full-test-run-ads"></a>

## Повний прогін Tests через ADS

Для окремого повного прогону через локальний ADS-порт 864 задай новий UUID. Поки триває автозапуск,
CLI чекає готовності в межах свого тайм-ауту. Обидва набори під цим UUID починаються після
підтвердження PLC. Виконай команду в PowerShell з кореня репозиторію.

```powershell
$testRunId = [guid]::NewGuid().ToString('D')
dotnet run --project tools/OpenFramework.TestCli -- --run-id $testRunId --start --junit artifacts/junit.xml
```

Для вже підтвердженого прогону передай його `--run-id` і пропусти `--start`. `--junit` можна
пропустити, якщо потрібен лише код процесу. Код `0` означає успіх обох наборів, `1` означає
відмову тесту, `2` означає аварію, тайм-аут, помилку протоколу або недоступний прогін.
Повтор того самого активного ID повертає поточне підтвердження. Інший ID під час прогону з `RunId`
отримує `Busy`. Коли завершений прогін замінено до кінця читання, CLI завершується з кодом `2` без JUnit-файлу.

`RepeatMainTestsRequest` з Watch лишається діагностичним повтором основного дерева після штатного
завершення. Він робить попередній повний результат недоступним. Для ізольованих OOM-сценаріїв
спочатку заверши повний прогін, а новий ADS-прогін починай після переініціалізації.

## Вимоги до навчальних прикладів і тестів

- **Простий приклад (`HowTo`)**: одна навчальна мета, прямі публічні виклики без приховування логіки в абстрактних хелперах-обгортках, збереження реальних обов'язків викликача (lifetime, циклічний `Execute`, обробка відмов/закриття ресурсів) і відсутність ін'єкцій синтетичних несправностей чи test assertions усередині самого прикладу.
- **Тестування `FileSystem` (завдання Блоку 3.2)**:
  - розділити монолітні `DirectoryTest` і `FileContentManagerTest` на вузькі перевірки публічного API (`DirectoryExistsTest`, `DirectoryCreationTest`, `DirectoryRemovalTest`, `FileReadWriteTest`) та окремі внутрішні регресії (cancellation, failure cleanup, resource lifetime, повторний запуск, result guards);
  - забезпечити ізоляцію шляхів (уже частково зроблено через `FileTestRoot` / `FileTestDirectory` і owned directories), використання типізованих enum замість числових етапів (`stage=1/2/3`), і не вважати `STOPPED` доказом фізичного закриття серверного файлового handle.

Поточний статус реалізації й наступні дії — у [зведенні стану проєкту](../Audit/STATUS.md) та [validation.md](../Audit/VALIDATION.md).

## 2026-11-30. Спрощення Task

У `HowTo` приклад `SimpleTaskExample` запускає задачу, яка реалізує лише `OnRunning`. У `TextFileExample`
власник запитує скасування та читає обидві діагностики після завершення багатокрокової зупинки.
Файлові регресії окремо спостерігають скасування до подання open, пізній успіх, пізню помилку та
скасування запису. Фізичне закриття підтверджується окремою перевіркою на цілі.
[Приклади](../Sources/TwinCAT.OpenFramework.HowTo/README.md) · [Приймальні перевірки](../Audit/VALIDATION.md#task-lifecycle-simplification)

## 2026-11-24. Аудит усіх прикладів HowTo для новачка

Охоплення — 10 програм-прикладів, 7 допоміжних FB у Testing, MAIN, PlcTask, CurrentNamespace, згенерована
GVL версії, реєстрація об’єктів і посилання на бібліотеки у plcproj та README. Переглянуто декларації,
методи, властивості, зв’язки між об’єктами й відповідні контракти бібліотек. Бінарні артефакти,
фактичне розв’язання бібліотек у XAE, виконання на PLC і фізичне I/O не перевірялися.

| Приклад | Оцінка і результат |
| --- | --- |
| IO/IOModelsExample.Execute | Дефект спостереження. Якщо перший валідний виклик уже має InputToggle=TRUE, попередній код порівнював його з початковим FALSE і повідомляв про перехід. Додано ознаку попередньої вибірки. Перший виклик формує базу, далі порівняння залишається між сусідніми циклами. Підписано біти стану. |
| FileSystem/TextFileExample.startOperation | Гілки читання й запису повторювали Reset, Timeout і Enqueue. Вибраній операції відповідає IFileContentTask. Менеджер зберігає роль єдиного власника файлу й виконавця черги. Збережено очищення черги після відмови Start, результат читання та діагностику. README проводить через запис і повторне читання. |
| Testing/SingleCycleTestExample | Штатний маршрут PlcTask → MAIN → Execute був відсутній у таблиці прикладів. README веде від AdditionTest.ExecuteTest до AdditionTestRunner і результату одного тесту. Типізована перевірка ThatDInt приймає вираз напряму. |
| Testing/MultiCycleTestExample | TimerDelayTest зберігає TON між циклами, скидає його до і після запуску та покладається на дедлайн базового тесту. Прибрано невикористане поле простору імен, задано одну тривалість для TON і перевірки. Описано BUSY/DONE та зв’язок із TimerDelayTestRunner. |
| Testing/GroupedTestExample | BasicTestRunner → BasicTestGroup → AdditionTest і TimingTestGroup → TimerDelayTest. Масиви Children посилаються на власні постійні екземпляри, root має parent=0, вкладені елементи — свою групу. Додано очікувані два результати та посилання на всі рівні. |
| Collections/BorrowedListExample | Один постійний INT переживає читання запису списку. Для демонстрації запозичення достатньо змінити 42 на 7 і побачити результат без повторного додавання. Уточнено Watch-символи. |
| Exceptions/ExceptionSnapshotExample | GetLastException та ToError виконуються до очищення пам’яті задачі. Описано, яке повідомлення залишається в наступному циклі. |
| JSON/JsonConfigurationExample | BeginDocument відкриває кореневий об’єкт, EndDocument його закриває. Вузол читається до повторного Parse. README показує поле документа, значення після читання й ознаку успіху. |
| Tasks/CyclicTimerTaskExample | Reset готує таймер до повторного Start. Cancel лише запитує зупинку, Execute триває до Stopped. У README окремі проходи для завершення інтервалу й скасування. |
| FileSystem/CheckDirectoryExample | Execute обслуговує перевірку до зупинки. Описано порівняння каталогу зі звичайним файлом: обидві перевірки можуть бути успішними, але DirectoryExists різний. За помилки слід читати StopMessage. |

Спільна помилка діагностики: CurrentNamespace.Name містив TOF_Tests, хоча DefaultNamespace проєкту — TOF_HowTo.
Виправлено значення для 15 POU, що повертають посилання на цю GVL. Публічні сигнатури й штатне відображення
задачі збережено. Незавершена частина — збірка HowTo і ручний прохід за README; окремі регресійні сценарії
записані у validation.md. Відкритих питань щодо контрактів для цих правок немає.

### Три додаткові приклади HowTo

Додано три окремі програми без прив’язок до обладнання. README показує вхідні дані та спостережуваний
результат для кожної. Програми зареєстровано у HowTo; для масштабування додано посилання на Devices.IO
за зразком Samples. Штатний запуск через MAIN і решту прикладів збережено.

- BuildDiagnosticMessageExample зіставляє два результати з однакових фрагментів. Короткі рядки однакові,
  а при переповненні тільки ConcatFit255 позначає обрізання трикрапкою.
- ScaleAnalogInputExample демонструє статичне калібрування і насичення результату на обох межах.
  Вхід і межі використовують INT16. Це симульована шкала, окрема від PDO-моделі EL3001.
- SequentialTaskQueueExample демонструє FIFO, перехід до зупинки після останнього таймера і повторний
  запуск. Програма володіє двома постійними екземплярами. Черга запозичує їх, керує життєвим циклом
  і очищає записи перед наступною постановкою. Після невдалого подання програма прибирає записи.

Сценарії для штатного запуску в XAE записано у validation.md. Збірку й виконання очікуємо від власника.

## 2026-11-25. Публічні властивості та поля HowTo

Перевірено декларації й геттери всіх семи FB, зареєстрованих у HowTo, ланцюжки успадкування в Testing і Core
та звернення до виходів у репозиторії. Для суміжної перевірки переглянуто властивості всіх 14 PROGRAM.
Статус отримано читанням вихідного коду. Збірку, Watch і ADS на живій цілі залишено на перевірку в XAE.

| FB у HowTo | Результат |
| --- | --- |
| AdditionTestRunner, BasicTestRunner, TimerDelayTestRunner | Успадковують IObject через TestRunner і Object. Поле Root у VAR_OUTPUT відкриває власний кореневий екземпляр. У репозиторії Root використовується в ініціалізації масиву Children відповідного раннера. Поле _Children доступне через моніторинговий геттер Children, але саме поле без hide. |
| BasicTestGroup, TimingTestGroup | Вкладені екземпляри приватні. Геттер Children має monitoring, а поле _Children без hide. |
| AdditionTest, TimerDelayTest | Власні оголошення відповідають правилу. Є успадковані зауваження до TestCase і MultiCycleTest. |

Для трьох раннерів достатньо перенести Root у приватний _Root та зберегти реєстрацію через Children.
Пошук звернень до Root з інших об’єктів репозиторію збігів не дав. Зовнішній код, який використовує Root,
потребуватиме переходу на Children. Усім п’ятьом реалізаціям Children слід додати hide на _Children.
Ручна перевірка після цих змін має підтвердити ті самі результати трьох прикладів у порядку
SingleCycleTestExample, MultiCycleTestExample, GroupedTestExample — 1, 1 і 2 пройдені тести.

Успадковані зауваження стосуються бібліотеки Testing. TestRunner._ChildCount, TestCase._Assert, _Outcome,
_FailureMessage, _Elapsed, _CycleCount і MultiCycleTest._Timeout дублюють відповідні моніторингові
властивості у Watch. TestGroup.TestCount заповнює _TestCount у геттері, тому перше читання може
обійти вкладену групу й записати кеш. Усунення запису з моніторингового читання потребує окремого
рішення щодо моменту підрахунку та доступності TestCount до першого запуску.

У суміжних PROGRAM 10 полів _ClassName не мають hide попри наявність моніторингової властивості ClassName.
У IOModelsExample чотири властивості BindingsConfigured, InputValid, InputUpdated і Voltage не мають
monitoring, а відповідні поля не мають hide. У разі виправлення показу цих властивостей оновити імена
Watch у README для IOModelsExample. Символи прив’язки PDO з декларації цього прикладу окремі.

### Виправлення

Три раннери зберігають `_Root` у приватному `VAR`. Усі п’ять реалізацій `Children` приховують `_Children`.
У 10 програмах приховано `_ClassName`. `IOModelsExample` показує властивості в Watch, і README використовує
їхні публічні імена. У базових класах Testing додано `hide` до полів, які вже представлені властивостями.

`TestGroup.TestCount` до першого успішного `Reset` обчислює кількість без запису. `Reset` зберігає кількість
після скидання дочірніх елементів. Наступні читання повертають готове значення, включно з нулем.
У сценарії `checkIndexedChildren` позитивний контроль читає два листки до `Reset`. Потім тест тимчасово
прибирає один слот і вимагає помилку від читання, щоб виявити старий кеш у геттері. Після відновлення слота
і успішного `Reset` кількість знову має дорівнювати двом. Статус виконання див. у [validation.md](../Audit/VALIDATION.md).
