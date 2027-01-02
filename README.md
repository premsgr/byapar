# Byapar

Phone app for furniture workshops, in Nepali and English: attendance, advances and monthly salary (phase 1), purchases, sales and bill photos (phase 2), projects with their costs and profit (phase 3), stock (phase 4), and bills as PDF (phase 5).

One installation holds many businesses. An admin creates each business and its owner in the admin app, and the owner does the rest on the phone. The API, the phone app and the admin app are separate and communicate only over HTTP.

## Structure

- **api-node/**: Fastify API (Node runs the TypeScript directly, no build step). One folder per feature in `src/`.
- **mobile/**: Flutter app for Android.
- **admin/**: the admin's web page, with a small server that passes its requests to the API. No dependencies.
- **dockerServices/**: Postgres, MinIO for photos, Caddy for HTTPS, and the backup script.
- **docs/**: [server setup, phone builds and backups](docs/deployment.md).

`compose.yaml` joins the Docker files, so `docker compose` works from this folder.
Coding agents start at [CLAUDE.md](CLAUDE.md).

## Local development

Needs Docker, Node 24 or newer, and Flutter 3.50.4 or newer (Dart 3.14.4).

```sh
make setup                                  # first time: api-node/.env, dependencies, Postgres, MinIO
make run                                    # Postgres (63005), MinIO (63006) and the API (63000), with reload
make set-admin PHONE=98XXXXXXXX PIN=123456  # in a second terminal: the admin's login
make run-admin                              # the admin app on http://localhost:63001: create a business and its owner there
make mobile                                 # the app, on an emulator
```

If your `api-node/.env` is older than phase 2, add a `MINIO_PASSWORD` to it (`openssl rand -hex 24`).

Owners can change their PIN in the app. If one is forgotten, the admin sets a new one in the admin app, which also signs out that owner's phones. A forgotten admin PIN is set again with `make set-admin`. Owners give their employees logins in the app.

For a real phone on the same Wi-Fi: `make mobile API_URL=http://<computer's IP>:63000`.

`make docker-up` runs the API in a container instead of `make run`. Both use port 63000, so stop one before you start the other.
The container answers only this computer unless `api-node/.env` has `API_BIND=0.0.0.0`.

## Tests

```sh
make test         # API tests in a throwaway byapar_test database, the admin app's, then the Flutter tests
make ci-quality   # typecheck and analyze
```

`make` lists every command.

## Who sees what

The server decides what each login gets.

- The admin creates businesses and their owners, and can reset an owner's PIN. The admin sees the names of businesses and the names and phones of their owners, but nothing inside a business. An admin's sign-in lasts 12 hours and does not open the phone app.
- An owner sees and changes everything in their own businesses, and nothing of anyone else's. One login can own several: the app asks which one to open, and the menu switches between them. Nothing is shared between two businesses, not even customers or bill numbers.
- An employee's phone number works in one business only.
- An employee can ask for an advance and change their own PIN and photo, and otherwise only look: at their own salary with their attendance and payments, at the names, phones and photos of the people who work here, at the projects, and at the company's name and logo.
- On a project an employee sees its name, customer, address or note, and what to make (quantity, size, notes, code and photo). Never a price, cost, sale or profit.
- The owner gives an employee a login (phone and PIN) when adding them, or later on the employee's page. A new PIN signs them out. So does taking the login away, or marking them as no longer working.

## Salary rules

- Pay for a day = hours × daily rate ÷ 8. Overtime has the same rate.
- Each day keeps the rate it was saved with, so a raise does not change old days.
- Salary = last balance + earned − advances. Anything left, or taken in excess, moves to the next month.
- Money an employee takes for expenses is an advance too.
- The owner's phone is notified of a new request, and the employee's of the answer and when their salary is paid, once [Firebase is set up](docs/deployment.md#phone-notifications). Notifications never contain a name or an amount.
- An advance can also be given on the attendance page. It is a new advance on that day, added to any already given. The day and its advances are saved together or not at all.
- If nobody's attendance is saved by 6 pm Nepal time, the owner's home page shows it and their phone is notified. This also happens on holidays, which the app doesn't know.
- An advance an employee asks for in the app counts only once the owner gives it, for the amount and day he gives it. An employee can have one request waiting at a time.
- Months are Nepali calendar months. The database stores English dates.

## Purchase and sale rules

- Customers and suppliers are one list, because the same person can be both. Each has one balance.
- A sale adds what is still unpaid to what they owe us. A purchase adds what is still unpaid to what we owe them.
- Money received or paid moves the balance the other way. Paying more than is owed is allowed: it is an advance.
- A purchase can keep the number on the supplier's bill. The supplier's PAN is saved with the supplier. The app warns when the same supplier's bill number is already recorded, but allows it, because numbers may start again each year.
- A cancelled entry stays visible but no longer counts.
- A planned date says when someone will pay, or when we will pay them, with an amount and a note. One person can have several. It never changes the balance.
- Money recorded from a planned date closes it. If less was paid, the rest stays planned. Money recorded in any other way does not close it. Cancelling that money plans the same amount again, on the same date.
- Planned dates show on the owner's home page from their day until they are closed. At 9 am Nepal time on the day, the phone is notified how many there are, without names or amounts.

## Project rules

- Price = the total of the items (quantity × price of one). Profit = price − discounts − labour − material − other costs. VAT is not income.
- Labour is what the attendance marked for the project earned. A person has one project per day. It never changes their salary.
- Material is the full amount of purchases marked for the project, paid or not.
- Material taken from stock for the project costs quantity × the price entered then. A later price does not change it.
- Costs with no supplier (transport, outside labour, small things not kept in stock) are added on the project itself.
- A project's price goes in the customer's balance only when its sale or bill is recorded. Payments and discounts change the balance at once, so until then an advance shows as money we owe them.
- The customer can pay for a project in any number of parts, before, during or after the work. Remaining = the bill's total, or the price when there is no bill − money received − discounts given later. Paying more is allowed.
- A discount can be given later, up to what remains. It lowers the profit and the customer's balance, but not the bill, its VAT or the spreadsheets.
- While a sale, payment or discount of the project counts, its customer cannot be changed. Cancelling the bill leaves the payments.
- An item can have a size and notes for special requirements. Employees see both, so don't write prices there. They are not printed on the bill.
- An item is chosen from the list of products, for the code and photo on the bill. One that is not in the list is added to it first. Its price can differ from the product's, and what is special about it goes in its notes. This does not change the stock: record the delivery there.
- Finished projects are no longer offered in attendance and purchases, but keep their costs.

## Stock rules

- Furniture is counted at three stages: parts ready (whole sets), joined but not painted, painted. Delivered pieces leave the stock.
- Every count is worked out from the recorded moves and never goes below zero. An entry cannot be cancelled while later ones depend on it.
- Correcting a count records the difference, so the history still adds up.
- Stock and money are separate: a delivery does not record a sale, and a purchase does not add stock. Only a bill without a project does both.
- The owner keeps the lists of kinds and colours, each with its letters for the code. The app suggests the letters and the owner can change them. New letters are used only for new codes.
- A product has a code: kind, size, colour, then a design number for that combination. `SO3W24` is design 24 of a 3-seat wood-coloured sofa. The owner can type the number of furniture that already has a code. Otherwise the server gives the next one. No code is used twice. Once a product is on a bill, its code cannot change.
- The stock pages name the colour in the code and list the projects a product is in, with the quantity, size and price there.
- Many products can have the same name, such as Sofa: the code and the photo tell them apart. The size, such as 7x4, is kept as typed, apart from the digits in the code.
- Every product should have a photo. The app asks before saving one without.
- A product's price is only what a new bill starts with. It can be changed on the bill.
- Material bought for a project and also taken from stock for it would count twice, so record it only one way.

## Languages

- The app is in Nepali until someone switches it, at the top right of the home page or in the settings. Each phone keeps its own choice.
- The calendar is Nepali in both languages, because salary months and fiscal years follow it.
- Bills and the accountant's spreadsheets are always in Nepali. Names and notes show as they were typed.

## Bill rules

- A bill is made from a project's items, or without a project from products and lines the owner types, such as a repair. It always has today's date. One project has one valid bill.
- A bill without a project takes its products out of the finished (painted) stock. If there are too few, the app warns, and only what is there is taken. Cancelling the bill puts the same pieces back.
- What the customer pays on the spot can be entered with a bill without a project. The rest goes in their balance.
- A bill can also be made before the work starts. It then starts a project with the same items and leaves the stock alone. The advance is recorded as money received for that project, so cancelling the bill leaves it.
- Total = items − discount, plus 13% VAT only when the business is registered for VAT. This is off until it is turned on in the business details.
- Making a bill brings the sale in the customer's balance up to the bill's total. Cancelling it takes that part out again.
- While a bill counts, the project's items, customer and sales cannot change. Costs still can.
- Numbers run in order within the Nepali fiscal year, which starts in Shrawan. A cancelled bill keeps its number.
- A bill keeps its own copy of everything printed on it, so later changes to names, sizes, prices or product photos don't alter it.
- The owner chooses in the company profile what is printed: the logo, phone, PAN or VAT number, product photos, codes, sizes and the place to sign. The choice and the logo are kept with each bill, so they apply only to new ones.
- The size printed is the one on the project's item, or else the product's.
- The list of bills shows totals by month or fiscal year, without cancelled bills. The spreadsheets for the accountant, of bills, sales and purchases, list cancelled ones with no amounts.
- A sale made with a bill is in both the bills and the sales spreadsheet, with its bill number. Don't add the two together.
- Ask an accountant before using these as official tax bills: Nepal has rules on billing software and on numbering alongside a printed bill book.
