# Коментарі DocGen — 2026-10-06

## Рішення та межі

За дорученням власника старі та додані під час аудиту документаційні коментарі
в деклараціях Sources переведено на XML-формат TwinCAT Documentation Generation
(TcDocGen, TE1030). Це зміна документації, а не нове погодження контрактів.
Зміст пояснень і передумов збережено; відсутні описи не дописувалися автоматично.

Охоплено `.TcPOU`, `.TcIO`, `.TcDUT`, `.TcGVL`, включно з вкладеними деклараціями
методів і властивостей. Коментарі алгоритмів усередині реалізацій та закоментований
код залишаються звичайними ST-коментарями: вони не є API-документацією.
Історичні матеріали аудиту не переписувалися під нову ліцензію.

Джерело актуальної ліцензії — кореневий `LICENSE.txt`: MIT.
Наявні SPDX notices з LGPL-3.0-only замінено на MIT; авторство й роки збережено.
Файлам без наявного notice автоматично не приписувалося авторство.

## Формат DocGen для бібліотечного API

Документацію розташовуємо в Declaration перед декларацією об'єкта й attributes.
Для одного об'єкта використовуємо один summary; деталізацію контракту пишемо
в description. Для методу чи властивості опис розміщуємо біля їхньої декларації,
а не в загальному заголовку FB.

```structuredtext
(*
SPDX-FileCopyrightText: © 2026 Oleksandr Tiutyk <trofimich@gmail.com>
SPDX-License-Identifier: MIT
License: https://opensource.org/license/mit
*)

(*!
<summary>Short statement of purpose.</summary>
<description>
Explain the contract, ownership, lifetime and relevant restrictions here.
</description>
*)
//!<param name="object">A borrowed reference that must remain alive during the call.</param>
METHOD Example
VAR_INPUT
    object : IObject;
END_VAR
```

Ліцензійний блок — звичайний коментар; не додаємо його до summary API.
DocGen-коментарі починаються з `(*!` або `//!`. Не змішуємо Markdown/rST
з XML-розміткою DocGen. У тексті XML екрануємо `&`, `<`, `>`.
За потреби розділів використовуємо підтримувану DocGen розмітку,
наприклад `<h2>`, а не Markdown-заголовки.
Мову наявних описів під час цієї міграції не змінювали.

Підстава формату — документація Beckhoff:
[правила коментарів](https://infosys.beckhoff.com/content/1033/te1030_tc3_documentation_generation/10365497611.html),
[опис параметрів](https://infosys.beckhoff.com/content/1033/te1030_tc3_documentation_generation/10806225291.html).

## Статус

Формат і MIT погоджені власником. Генерацію документації та вигляд результату
в його конфігурації ще перевіряє власник. Кількісний migration report і резервні
копії docgen-before видалені під час погодженого прибирання 2026-10-16.

## Розширена розмітка — 2026-11-25

1. У Testing упорядкувати опис TestRunner, оформити повторний прогін списком і додати переходи
   до потрібних членів. У JUnitXmlReporter виділити час життя буфера й дати посилання на приклад.
2. У Core додати до IReadOnlyException.ToError короткий виклик із наявного HowTo.
   У GENERIC_VALUE показати критерій вибору між Release і Reset у таблиці.
3. Переглянути зміни декларацій і записати, що звірити у TwinCAT XAE.

Джерела синтаксису для цього кроку — [розмітка Beckhoff](https://infosys.beckhoff.com/content/1033/te1030_tc3_documentation_generation/10365497611.html)
та [перехресні посилання](https://infosys.beckhoff.com/content/1033/te1030_tc3_documentation_generation/10806191371.html).

Зміни внесено у чотири PLC-файли. Перегляд diff підтвердив, що правки стосуються лише
коментарів біля декларацій. Виклик ToError звірено з ExceptionSnapshotExample,
а ціль посилання з JUnitXmlReporter — з версією прикладу в origin/main.

Перевірка відображення в TwinCAT XAE залишається за власником. У Generate Documentation Preview
перевірити нумерацію кроків Reset і переходи до Execute та IsFinished, блок інформації
і перехід до прикладу з JUnitXmlReporter, блок коду ToError і перехід до ERROR,
а також заголовки та таблицю GENERIC_VALUE. Генерацію DocGen не запускали.

### Володіння пам’яттю та життєвий цикл винятків

- У Memory та DynamicMemoryManager описано вибір способу звільнення залежно від власника та виду
  пам’яті, стан адреси після TryRelease і порядок викликів на межі PLC-задачі.
- У ExceptionManager.GetLastException розмежовано час життя зареєстрованого винятку та спільної
  нативної обгортки. Для Clone описано реєстрацію до копіювання, а для GeneralException
  й AggregateException — правила роботи зі спільними внутрішніми причинами.
- У GenericValueFactory описано запозичення, прийняття у власність і клонування.
  В IEnumerable.CreateEnumerator, List.ContainsGeneric та Dictionary.SetGeneric виділено, хто
  звільняє курсор, аргумент пошуку й дані після успішного прийняття у власність.

Для перегляду в XAE відкрийте Memory, DynamicMemoryManager, GetLastException, Exception.Clone
і GenericValueFactory. Перевірте таблиці, примітки, порядок кроків і блок прикладу на межі задачі.
Огляд diff охопив лише ці зміни DocGen. Генерацію не запускали.

### Циклічне виконання в Tasks, Workflow та Automation

- Tasks. В ITask описано цикл від Start до Reset, у Task — контракт одного кроку OnRunning, типізований
  результат OnStopping і дві причини завершення, в TaskQueue — окреме володіння чергою та дочірніми задачами.
- Workflow. Виділено передачу володіння під час RegisterChild, різницю між DisposeDynamicChildren
  та циклічним очищенням, вибір вбудованої або зовнішньої задачі та умови безпечного повторного
  використання ресурсу після TryCatchActivity. У InvokeTaskActivity розведено результат
  EXTERNAL_CANCEL під час нормального виконання та під час зупинки згідно з OnRunning і OnStopping.
- Automation. В IAutomationComponent зіставлено Enable, Disable, Stop і Reset. В AutomationRunner.Execute
  описано очищення на межі поточної PLC-задачі, а в AutomationController — наслідки зміни стану
  посеред обробки виходів.

Звірено декларації, відповідні реалізації й diff. У Generate Documentation Preview переглянути
список ITask, таблиці InvokeTaskActivity та IAutomationComponent і примітки до очищення та відновлення.
Генерацію DocGen не запускали.

## Область застосування DocGen — 2026-11-25

Власник погодив звузити вимогу в AGENTS.md до публічного API бібліотек і захищених
членів, доступних нащадкам. Для простої декларації достатньо summary. Деталізацію
в description, описи параметрів і багатшу розмітку додаємо за потреби контракту.

У 632 файлах PLC-рішення 3327 блоків документації приватних і внутрішніх декларацій,
змінних реалізації, тестів та прикладів переведено у звичайні коментарі ST. Описи
залишено біля декларацій. Переглянуто diff і приклади робіт із параметрами,
локальними змінними, тестовими переліками та програмами HowTo. Компіляцію й
перегляд у TwinCAT XAE не запускали.
