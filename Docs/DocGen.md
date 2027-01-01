# DocGen comments — 2026-10-06

## Decision and scope

On the owner's instruction, the old documentation comments in the Sources declarations and those added during the audit
were converted to the TwinCAT Documentation Generation XML format (TcDocGen, TE1030). This is a documentation change,
not a new contract approval. The meaning of the explanations and preconditions was preserved; missing descriptions were
not written automatically.

Covered `.TcPOU`, `.TcIO`, `.TcDUT`, `.TcGVL`, including nested method and property declarations. Algorithm comments
inside implementations and commented-out code remain ordinary ST comments: they are not API documentation.
Historical audit materials were not rewritten for the new license.

The source of the current license is the root `LICENSE.txt`: MIT.
Existing LGPL-3.0-only SPDX notices were replaced with MIT; authorship and years were preserved.
Files without an existing notice were not automatically assigned authorship.

## DocGen format for the library API

Place documentation in the Declaration before the object declaration and attributes.
Use one summary per object; write contract details in the description. For a method or property, place the description
beside its declaration, not in the general FB header.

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

The license block is an ordinary comment; do not add it to the API summary.
DocGen comments start with `(*!` or `//!`. Do not mix Markdown/rST with DocGen XML markup. Do not escape
`&`, `<`, `>` as XML entities (`&amp;`, `&lt;`, `&gt;`): the owner confirmed in TE1030 preview (2026-12-25,
`StringNaturalComparer`) that `&lt;` is emitted literally instead of decoded, while raw `<` renders correctly inside
`<code>` and `<c>`. For tag-like text (for example `<unspecified>`, `Type<3>`), verify in Preview whether TE1030
preserves it or requires `<literal>...</literal>`. When sections are needed, use markup supported by DocGen, for
example `<h2>`, not Markdown headings. In the same `StringNaturalComparer` preview (2026-12-25), line breaks inside
`<code>...</code>` collapsed onto one line while `<ul><li><c>...</c></li></ul>` rendered one item per line cleanly;
use `<code>` for single-line snippets and `<ul>`/`<ol>` with `<li><c>...</c></li>` for multi-line examples.
The language of the existing descriptions was not changed during this migration.

The format is based on Beckhoff documentation:
[comment rules](https://infosys.beckhoff.com/content/1033/te1030_tc3_documentation_generation/10365497611.html),
[parameter description](https://infosys.beckhoff.com/content/1033/te1030_tc3_documentation_generation/10806225291.html).

## Status

The format and MIT were approved by the owner. Generation of documentation and the appearance of the result in his
configuration are still to be verified by the owner. The quantitative migration report and the docgen-before backups
were removed during the agreed cleanup on 2026-10-16.

## Extended markup — 2026-11-25

1. In Testing, tidy the TestRunner description, format the re-run as a list and add links to the relevant members.
   In JUnitXmlReporter, highlight the buffer lifetime and link to an example.
2. In Core, add a short call from the existing HowTo to IReadOnlyException.ToError.
   In GENERIC_VALUE, show the criterion for choosing between Release and Reset in a table.
3. Review the declaration changes and record what to verify in TwinCAT XAE.

Syntax sources for this step — [Beckhoff markup](https://infosys.beckhoff.com/content/1033/te1030_tc3_documentation_generation/10365497611.html)
and [cross references](https://infosys.beckhoff.com/content/1033/te1030_tc3_documentation_generation/10806191371.html).

The changes were made in four PLC files. A diff review confirmed that the edits touch only comments beside declarations.
The ToError call was checked against ExceptionSnapshotExample, and the link target from JUnitXmlReporter — against the
example version in origin/main.

Verification of the display in TwinCAT XAE remains with the owner. In Generate Documentation Preview, check the
numbering of the Reset steps and the links to Execute and Finished, the information block and the link to the example
from JUnitXmlReporter, the ToError code block and the link to ERROR, as well as the GENERIC_VALUE headings and table.
DocGen generation was not run.

### Memory ownership and exception lifetime

- In Memory and DynamicMemoryManager, the choice of release method depending on the owner and the kind of memory, the
  address state after TryRelease and the order of calls at the PLC task boundary are described.
- In ExceptionManager.GetLastException, the lifetime of the registered exception is distinguished from that of the
  shared native wrapper. For Clone, registration before copying is described, and for GeneralException and
  AggregateException — the rules for working with shared inner causes.
- In GenericValueFactory, borrowing, adoption and cloning are described.
  In IEnumerable.CreateEnumerator, List.ContainsGeneric and Dictionary.SetGeneric it is stated who releases the cursor,
  the search argument and the data after successful adoption.

To review in XAE, open Memory, DynamicMemoryManager, GetLastException, Exception.Clone and GenericValueFactory. Check the
tables, notes, step order and the example block at the task boundary. The diff review covered only these DocGen changes.
Generation was not run.

### Cyclic execution in Tasks, Workflow and Automation

- Tasks. In ITask the cycle from Start to Reset, StopReason, Succeeded and IErrorProvider are described; in Task —
  the contract of one OnRunning step, the typed OnStopping result, immediate transition on OnStopping errors/exceptions,
  and error chaining via RecordChildError; in TaskQueue — separate ownership of the queue and child tasks.
- Workflow. The attachment APIs describe transfer of dynamic element ownership at registration and retention of
  that ownership if a later graph operation fails. `Workflow.Clear` releases registered nodes, while
  `WorkflowElementFactory.CreateElement` establishes ownership at creation. The documentation also covers
  embedded and external task binding, safe resource reuse after `TryCatchActivity`, and the `EXTERNAL_CANCEL`
  result in `InvokeTaskActivity.OnRunning` and `OnStopping`.
- Automation. In IAutomationComponent, Enable, Disable, Stop and Reset are compared. In AutomationRunner.Execute,
  cleanup at the boundary of the current PLC task is described, and in AutomationController — the consequences of a
  state change in the middle of output processing.

The declarations, the corresponding implementations and the diff were checked. In Generate Documentation Preview,
review the ITask list, the InvokeTaskActivity and IAutomationComponent tables and the notes on cleanup and recovery.
DocGen generation was not run.

## DocGen scope — 2026-11-25

The owner approved narrowing the requirement in AGENTS.md to the public API of libraries and protected members
available to descendants. A summary is enough for a simple declaration. Description details, parameter descriptions and
richer markup are added as the contract requires.

In 632 files of the PLC solution, 3327 documentation blocks of private and internal declarations, implementation
variables, tests and examples were converted to ordinary ST comments. Descriptions were kept beside the declarations.
The diff and the sample works with parameters, local variables, test enumerations and HowTo programs were reviewed.
Compilation and review in TwinCAT XAE were not run.
