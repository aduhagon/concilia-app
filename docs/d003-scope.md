# D003 — Motor de conciliación
Base D002: 31443a6aa8e08df59d262090d07611d00268c0a4. Development only; no deployment or main merge.
Release blocked until D002 production schema compatibility and real backup recovery are verified.
D003.1: strict amounts, calendar dates, retain nonempty rows. Argentine dot grouping retained for 1.234; ambiguous comma grouping remains decimal unless mixed with dot decimal. Blank amounts retain zero semantics. Invalid nonblank amounts stop import with row/column context. Invalid dates become null; matching guards for all levels remain pending.
D003.2: explicit currency and sign semantics, unique candidate selection; D003.3: group exclusivity and ambiguity; D003.4: comparison and paper reconciliation conservation; D003.5: pilot evidence.
No claims of financial correctness until regression and real representative samples are reviewed.
