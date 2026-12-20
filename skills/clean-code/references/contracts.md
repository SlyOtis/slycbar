# Contracts

A change that touches an API, a shared mechanism, or removes or replaces something.

10. The deployed API of a service is a contract: its spec as served in prd fixes every route, parameter, body, response shape, status, enum and required field. A change that would alter one is stopped and handed to the user.
11. Nothing is added to an API, no route, parameter, column or SQL function, unless the user named that addition. A need is met first through what the API already has.
12. Shared mechanisms stay shared: paging, the return envelope, settings, search, sharing and access each have one pattern. A change is made to the pattern, never to one endpoint.
13. Removing or replacing an endpoint, function or query carries its exact behaviour over: every filter, order, limit and access check. When the replacement cannot express one, stop and say so before removing anything.

