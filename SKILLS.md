# Skills and playbooks

Read [CLAUDE.md](CLAUDE.md) first.

## Part 1: Design skills (`.claude/skills/`)

Claude loads these automatically. **Other agents don't, so open the `SKILL.md` yourself** when a task matches.

| Skill | Open when |
| --- | --- |
| [flutter-design](.claude/skills/flutter-design/SKILL.md) | Theming, `ThemeData`, `ColorScheme`, text styles in Flutter |
| [mobile-app-design-mastery](.claude/skills/mobile-app-design-mastery/SKILL.md) | Designing or restyling a screen, list, form, sheet or navigation |
| [mobile-app-ui-design](.claude/skills/mobile-app-ui-design/SKILL.md) | Designing a new flow or screen from scratch |
| [ui-ux-pro-max](.claude/skills/ui-ux-pro-max/SKILL.md) | Accessibility review, palette or typography choices |

- [mobile/CLAUDE.md](mobile/CLAUDE.md) and CLAUDE.md come before any skill.
- Ignore their web-only advice (Tailwind, CSS, React, landing pages).
- Don't use `--persist`, and don't write `design-system/` folders into the repo unless the user asks.

## Part 2: Playbooks

### P1. Add an API feature

Reference: `api-node/src/attendance/`.

1. If it needs a table, add `api-node/migrations/business/NNN_<what>.sql` with the next number (`public/` only for what all businesses share).
2. `src/<feature>/sqls.ts`: one named function for each query, without rules.
3. `src/<feature>/service.ts`: the rules, without SQL. Use `transaction` when more than one statement must succeed together.
4. `src/<feature>/controller.ts`: export `<feature>Routes(app, db)` with a schema for every input.
5. Register it in `src/app.ts`, inside the signed-in block.
6. Add tests in `test/<feature>/<feature>.test.ts`, with `test/helpers.ts`: the normal case, the rule that protects money, and bad input.
7. `make test-node`.

### P2. Add a mobile screen

Reference: `mobile/lib/screens/attendance_screen.dart`.

1. `lib/screens/<name>_screen.dart`, taking `api` in the constructor.
2. Load with `Loader` (spinner, error and retry). Save with `SaveBar`, and report with `showMessage`.
3. Write every text as `tr('नेपाली', 'English')`.
4. Add its card to the `HomeGrid` in `home_screen.dart`, or its line in the sidebar (`widgets/home_frame.dart`) if it is rarely used.
5. Widget test in `test/`, with `Api(client: MockClient(...))`. Never hit the network.
6. `make mobile-test`.

### P3. Change a salary rule

1. Change `api-node/src/salary/sqls.ts`. The salary list, the employee's month and the limit on salary payments all use it.
2. The rate per day and its rounding are in the `attendance.earned` column, so changing those needs a migration. Ask what should happen to old days.
3. Update the test with the worked example, and the rules in README.md.
