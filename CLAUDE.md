# Byapar: agent guide

This file is for every coding agent working in this repo, not only Claude. Read it before you change code. Then read:

- [SKILLS.md](SKILLS.md): the design skills and the playbooks for recurring tasks.
- [mobile/CLAUDE.md](mobile/CLAUDE.md): the UI rules for any Flutter work.

## What this repo is

A phone app for the owners of furniture workshops: attendance, advances, monthly salary, purchases, sales, bill photos, project costs, stock and bills, in Nepali and English. There are many businesses, each with its own Postgres schema. An owner sees everything in their own businesses, and can have several. The admin app creates businesses and owners, and sees nothing inside them. Employees can have a login that reads their own pay, their coworkers' names and the projects without money, can ask for an advance, and can change their own photo and PIN. The parts talk to each other **only over HTTP**.

| Part | Stack | Port | Purpose |
| --- | --- | --- | --- |
| `api-node/` | Fastify 5, TypeScript run directly by Node, raw SQL via `pg` | 63000 | JSON API |
| `mobile/` | Flutter (Android), `http`, Material 3 | | The owner's app |
| `admin/` | Plain HTML, CSS and JavaScript, served by a small Node server without dependencies | 63001 | The admin's web page |
| `dockerServices/` | Postgres 18, MinIO, Caddy (production only, without the `/admin` routes) | 63005 (Postgres), 63006 (MinIO) | Infrastructure and backups |

The salary rules are in [README.md](README.md#salary-rules). They decide how much people are paid, so don't change them unless asked. The same goes for [who sees what](README.md#who-sees-what), the [purchase and sale rules](README.md#purchase-and-sale-rules) and the [project](README.md#project-rules), [stock](README.md#stock-rules) and [bill rules](README.md#bill-rules).

## Commands

Run these from the repo root. `make` lists them all.

```bash
make run          # Postgres, MinIO and the API, with reload
make run-admin    # the admin app; the API must be running
make test         # API tests (they recreate a separate byapar_test database), then the admin app's and Flutter tests
make ci-quality   # typecheck and analyze
```

The app needs Flutter 3.50.4 or newer. The Makefile also looks in `~/flutter/bin`.

**Definition of done:** `make ci-quality` and `make test` pass. If you cannot run a check, say so. Never claim it passed.

## Backend (`api-node/`)

```
src/
  main.ts                 # migrates the database, then listens
  app.ts                  # buildApp: registers the routes, with the sign-in check
  <feature>/controller.ts # routes and their JSON schemas; turns results into status codes
  <feature>/service.ts    # business rules and transactions; no SQL and no Fastify types
  <feature>/sqls.ts       # every query of the feature, each a named function; no rules
  common/                 # schemas and SQL used by more than one feature
  admin/                  # the admin app's routes: businesses, owners, their PINs
  database/db.ts          # pool, business(id), transaction(), migrate()
  push/                   # phone notifications through Firebase; no names or amounts in them; the 9 am and 6 pm reminders
  storage/files.ts        # photos in MinIO; phones only get them through the API
  storage/controller.ts   # the photo routes of entries, products, employees, the owner and the business
migrations/public/        # users, sessions, business: applied in order on start
migrations/business/      # every other table: applied to the schema of each business
fonts/                    # Nepali and English letters for the bills
scripts/set-admin.ts      # creates or changes the admin's login
test/helpers.ts           # gives each test file its own business with a signed-in owner; shared helpers
test/<feature>/           # the API tests of that feature
test/businesses/          # nothing crosses between businesses; the admin
```

- **TypeScript:** Node strips the types, so no enums, parameter properties or path aliases. Import with the `.ts` extension.
- **Layers:** the controller calls the service, and the service calls `sqls.ts` (`import * as sqls`). A query without rules is passed on with `export { listX } from './sqls.ts'`. A service may use another feature's `sqls.ts`, such as `lockParty`. In a transaction, pass `tx`, never `db`.
- **Routes:** register the owner's routes inside the last `app.register` block in `app.ts`: they are closed to employees. What employees may use is only in `src/me/` (advance requests: `src/advances/`), whose queries list every column, and the photos in `employeePhotos` (`src/auth/controller.ts`). Every body, query and param has a schema built with `object()`, which rejects unknown fields.
- **Businesses:** the owner's app sends `x-business` with every request, and `requireRole` checks it and sets `req.db`, a `BusinessDb` that finds only that business's tables. Use `req.db` in routes, never the shared `db`. Write shared tables as `public.users`, so that a mistake fails instead of reading the wrong table. `test/businesses/businesses.test.ts` tries every route with someone else's business, new ones too.
- **Errors:** `{ error: 'snake_case_code' }`. When the app should explain one, add its Nepali text to `ApiException` in `mobile/lib/api/api_client.dart`.
- **SQL:** always parameterised. Return `numeric` as `::float8` and use camelCase aliases. Do money arithmetic in SQL.
- **Dates:** `YYYY-MM-DD` strings everywhere. "Today" means today in Nepal: use `isFuture`.
- **Payments:** the app makes the id, so a retry is stored once. Never delete a payment: void it. Keep the `for update` lock in `insertPayment`, which `recordPayment` and `giveAdvance` both go through.
- **Purchases and sales:** `entries` follows the same rules as payments. The balance is `opening_balance` plus the generated `effect` column.
- **Planned dates:** `reminders` never count in a balance. `recordEntry` closes or lowers one through `settleReminder`, and `voidEntry` undoes that through `reopenReminder`, each in the same transaction.
- **Attendance:** `saveAttendance` saves the day and its advances in one transaction. Keep it that way: a failed save must not leave an advance behind.
- **Projects:** `projectSql` works out every cost and the profit. `project_costs` follows the same rules as payments.
- **Stock:** `product_moves` and `material_moves` follow the same rules as payments. Counts are always summed from them, never stored. `nextCode` gives product codes: keep its table lock. Kinds and colours are rows in `product_options`.
- **Bills:** never change one: cancel it. Project bills (`createBill`) and bills from typed lines (`createDirectBill`, which can start a project) both go through `insertBill`. Keep its `business` lock, which keeps the numbers in order. `src/bills/pdf.ts` draws the PDF with the fonts in `fonts/`.
- **Migrations:** never edit one that has run on a real database. Add the next number, in `public/` or `business/`.

## Mobile (`mobile/lib/`)

- `api/api_client.dart`: `Api` (get, post, put, patch, photos, sign-in) and `ApiException`.
- `Api.forBusiness`: each `Api` belongs to one business. Screens keep the one they were given, so a save that is still running never lands in the business he switched to.
- `push.dart`: phone notifications. Off when built without `android/app/google-services.json`.
- `screens/<name>_screen.dart`: one screen per file.
- `widgets/`: shared widgets and dialogs.
- `utils/format.dart`: Nepali numbers, money and calendar. Never format these by hand.
- `utils/language.dart`: `tr('नेपाली', 'English')` and the chosen language.
- `theme/app_theme.dart`: colours and component styles.

All text the user sees goes through `tr('नेपाली', 'English')`, written inline. Call it while building, not in a constant or a stored field, or switching the language won't change it. The bill PDF and the spreadsheets stay in Nepali.

## Admin app (`admin/`)

- `server.js`: serves `public/` and passes on only `/admin/*` to the API.
- `public/lib/`: `api.js` (the only place that talks to the API) and `page.js` (page helpers).
- `public/features/<name>.js`: one file per feature. A new feature gets its own.
- English only. Put names in the page as text, never as HTML.

## Cross-cutting rules

- **Keep both sides in sync.** An API change usually needs a change in `mobile/lib/screens`, or in `admin/public` for `/admin` routes.
- **No old versions to support yet.** The app is not released, so change the API and the app together, without fallbacks for older ones. Remove this rule at the first release: from then on, installed phones update late.
- **Keep scope tight.** Don't refactor code you weren't asked to touch, and don't add dependencies without a clear need.
- **Comments** explain why, not what.
- **Secrets:** never commit `.env`, backups or signing keys. `api-node/.env.example` lists the variables; the app has none, its `API_URL` and `SUPPORT_PHONE` are set at build time.

## Git

- Only commit or push when the user asks.
- Commit message: one plain English sentence, imperative mood, ending with a period. No `feat:` or `fix:` prefixes and no emoji.
