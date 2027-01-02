# Byapar API

Fastify API for the mobile app. Node runs the TypeScript directly. Start it with `make run` from the repo root.

| Route | Purpose |
| --- | --- |
| `GET /health` | The API and database are up |
| `POST /login` | Phone and PIN for a token and the role, `owner` or `employee`. Five wrong PINs lock it for 15 minutes, and each later five for twice as long, up to a day |
| `POST /logout` | Sign out: ends this sign-in and its notifications |
| `PUT /me/pin` | Change your own PIN, with the old one. Signs out your other phones |
| `PUT /me/push` | Where to send this sign-in's phone notifications, until it ends |
| `GET`, `POST /employees`, `PATCH /employees/:id` | Employees and their daily rate |
| `PUT /employees/:id/login`, `POST /employees/:id/login/remove` | Give an employee a login, change it, or take it away |
| `GET`, `PUT /attendance` | Hours for everyone on one day |
| `GET /salary` | Every employee's balance for a month |
| `GET /employees/:id/month` | One employee's month: salary, days and payments |
| `POST /payments`, `POST /payments/:id/void` | Give or cancel an advance or salary |
| `GET /advance-requests`, `POST /advance-requests/:id/give`, `POST /advance-requests/:id/decline` | Advances employees asked for: give one, which records the payment, or refuse it |
| `GET`, `POST /parties`, `GET`, `PATCH /parties/:id` | Customers and suppliers, their balance and entries |
| `POST /entries`, `POST /entries/:id/void` | Record or cancel a sale, purchase or payment |
| `GET /projects`, `GET /projects/:id` | Projects with their price, costs and profit |
| `PUT /projects/:id` | Create a project or replace its details and items |
| `PATCH /projects/:id` | Mark it finished or open again |
| `POST /projects/:id/costs`, `POST /project-costs/:id/void` | Record or cancel a cost with no supplier |
| `GET`, `POST /products`, `GET`, `PATCH /products/:id` | Furniture: its code, price and how many are at each stage |
| `POST /products/:id/moves`, `POST /product-moves/:id/void` | Add, move, deliver or correct furniture, or cancel that |
| `GET`, `POST /materials`, `GET`, `PATCH /materials/:id` | Materials and how much is left |
| `POST /materials/:id/moves`, `POST /material-moves/:id/void` | Material in, used or corrected, or cancel that |
| `GET`, `PUT /business` | The details printed on bills, and whether VAT is charged |
| `POST /projects/:id/bills`, `POST /bills/:id/void` | Make a project's bill, or cancel any bill |
| `POST /bills` | Make a bill without a project, from products and other lines |
| `GET /bills` | The bills between two days and their totals |
| `GET /bills/:id` | One bill with its lines |
| `GET /bills/:id/pdf` | The bill to print or send |
| `GET /entries` | The sales or purchases between two days and their total |
| `PATCH /entries/:id` | Add or correct the supplier's bill number on a purchase |
| `GET`, `PUT /entries/:id/photo`, `GET`, `PUT /products/:id/photo` | The photo of a bill or a product: JPEG or PNG, up to 10 MB |

All but the first two need `Authorization: Bearer <token>`.
Migrations in `migrations/` run on start. The code layout is in [CLAUDE.md](../CLAUDE.md#backend-api-node).

An employee's token works only on these, on `POST /logout`, `PUT /me/pin`, `PUT /me/push` and on `GET /products/:id/photo`. Every other route that needs a token answers it with 403.

| Route | Purpose |
| --- | --- |
| `GET /me/month` | Their own month: salary, days and payments |
| `GET`, `POST /me/advances`, `POST /me/advances/:id/withdraw` | Ask for an advance, see the answers, or take the request back |
| `GET /me/coworkers` | Names and phones of the people who work here |
| `GET /me/projects`, `GET /me/projects/:id` | Projects and what to make, without money |
