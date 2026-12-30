# Glossary

Cross-cutting terms used across the documentation. Detailed contracts stay beside the corresponding declarations;
this page only fixes the shared vocabulary.

| Term | Meaning |
| --- | --- |
| **Adopted** | Storage transferred to a descriptor together with disposal rights (`STORE_ORIGINAL_REFERENCE_AND_OWNS_MEMORY`). No copy is made, and the previous owner must not release the storage separately. |
| **Borrowed** | A descriptor or view points to storage that remains owned and kept alive by the caller. The library does not copy or release it. The source must stay at the same address with a valid representation while the borrowed descriptor or call uses it. |
| **Descriptor** | Metadata for externally stored data: type category, address, byte size and ownership flag. Copying a descriptor aliases the same payload. |
| **Fatal allocation latch** | An application-wide flag set before an allocation failure is raised. It stays set across tasks and is cleared only by application reinitialization. Cleanup does not clear it, and `RaiseIfAllocationFailed` raises again while it is set. |
| **Mapped type class** | The TwinCAT runtime `__SYSTEM.TYPE_CLASS` produced from a `GENERIC_TYPE_CLASS` by `SystemTypeClassConverter`. Used when one representation can be described by different generic categories. |
| **Null descriptor (`IsNull`)** | A descriptor with `UNSPECIFIED` type class, zero address or zero size. It has no usable value metadata, but it may still own storage, so `IsNull` does not remove the duty to release it. |
| **Online change (relocation)** | TwinCAT updates a running application and may move variables and function block instances. Raw addresses, self-references and borrowed bindings can become stale. The runtime calls `FB_exit` and `FB_init` with `bInCopyCode`, copies fields, then calls `FB_reinit` so the instance can rebind them. |
| **Owned** | The holder has disposal rights and must eventually release the storage or transfer those rights. Release it only once. `IsMemoryOwner = TRUE` is metadata: a borrowed descriptor copy can carry it, so disposal rights follow the operation contract, not the flag alone. |
| **Payload** | The bytes or value in the storage that a descriptor points to. |
| **Predicate** | An object implementing `IPredicate` that decides whether a supplied value descriptor matches. Collections use it for searching and removal. |
| **Query** | The candidate value descriptor passed to a lookup or to `IPredicate.Matches`. It is borrowed for the call and is compared with the stored reference, when the predicate has one. |
| **Read-only view** | A borrowed reference exposed for reading. Do not retain it beyond the documented scope, modify the source through it, or release it. |
| **Reference** | The descriptor and payload that a comparison or predicate is bound to as its baseline. Not the same as an ST `REFERENCE TO` variable. |
| **Release vs. reset** | `Release` frees owned storage and then clears the descriptor. `Reset` or `Clear` only clears the descriptor and leaves storage untouched, which is the correct action for borrowed storage. |
| **Shallow copy** | A copy of metadata or bytes that does not copy the storage they point to. Nested pointers, references, interfaces and buffers still point to the same targets. |
| **Snapshot** | An independent copy kept as a comparison baseline, so later changes to the source do not affect the comparison. |
| **Task affinity (single-task)** | An instance is used from one PLC task only, without concurrent or reentrant access, unless the declaration documents synchronization. Other tasks need separate instances. |
| **Terminal OOM** | A dynamic allocation failure after which normal execution cycles must not continue. The failure sets the fatal allocation latch, and the task boundary raises it so the program does not keep running in a broken state. |
| **Try method** | A method whose name starts with `Try`, in any capitalization or visibility. No exception may escape it, including from nested calls or callbacks; it reports failure through its result. On terminal OOM it returns failure and leaves the fatal allocation latch set. |
