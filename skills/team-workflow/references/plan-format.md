# Plan format: show the code before approval (MANDATORY)

Every plan presented with ExitPlanMode, and every research brief it is built from, contains these three sections so the user can see what the code will look like before approving.

## 1. Expected changes
| File | Change | Agent (matrix row) | Summary |
|---|---|---|---|
| src/app/users/users.service.ts | modify | middle-front-end (M) | add paged fetch |
| src/app/users/page.model.ts | new | junior-front-end (J) | `Page<T>` type |

## 2. Change preview (one block per file)

### src/app/users/users.service.ts (modify)
Before (`users.service.ts:12-18`):
```ts
getUsers(): Observable<User[]> {
  return this.http.get<User[]>('/api/users');
}
```
After:
```ts
getUsers(page = 1, size = 20): Observable<Page<User>> {
  if (page < 1 || size < 1) return throwError(() => new RangeError('page/size must be >= 1'));
  return this.http.get<Page<User>>('/api/users', { params: { page, size } });
}
```
Why: the list endpoint is now paged; callers pass page/size.

## 3. Edge cases
| Case | Expected behaviour | Handled in | Proven by (QA test) |
|---|---|---|---|
| page = 0 | RangeError, no HTTP call | users.service.ts `getUsers` | "rejects page < 1" |
| empty result | `{ items: [], total: 0 }` rendered as empty state | users-list.component.html | "shows empty state" |

## Rules
- **Modified file**: Before (current code with `path:line`) and After (proposed code).
- **New file**: skeleton instead of Before - imports, exported signatures, key logic.
- **Deleted code/file**: Before only, plus its callers (`grep` evidence) and what replaces them.
- **Contracts and data**: DTO/interface, API request/response shape, DB schema or migration `up`/`down` shown as snippets.
- **Focused snippets**: changed lines plus enough context to place them; `// ...` for unchanged parts; about 30 lines max per snippet; never whole files.
- **Large changes**: still one block per file, but only the changed hunks.
- **Generated/lock files**: listed in Expected changes, no snippet.
- **Edge cases**: consider empty/invalid input, auth/permission, not found, errors/timeouts, boundaries, concurrency where relevant; each row maps to where the After code handles it and to the QA test that proves it.
- **Tests**: shown as test-case names with given/when/then - `qa` writes the test code.
- **Trivial tier**: the lead writes the three sections from the spot it read (no researcher).
- **Approved target**: the After snippets are what developers implement. A developer reports any deviation; a material deviation (different behaviour, signature, file or edge-case handling) goes back to the user as an updated plan for approval.
