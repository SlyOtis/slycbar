# Names

A new or renamed function, type, column, route, field or value.

8. A name is the user's. A session never coins a column, route, type, field or value name; it proposes the name and writes it only when the user has said it.
9. A function is named by what it does to the thing, with the verbs of the project: the repo rules, or the verbs of the surrounding code. One name never covers a get, a create and an update of different things.


---
description: Function, table and endpoint names
load: before naming a function, a table, a column or an endpoint
---

- Never By in a function name. Parameters describe the lookup.
- Singular returns one. Plural returns many.
- Sub resource handlers wrap the root handler. Never duplicate logic.
