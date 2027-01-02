# Byapar mobile (Flutter): UI rules

The user is one workshop owner, not used to apps, reading Nepali or English on a phone. If a design skill conflicts with this file, this file wins.

- **Large and plain.** Big text, buttons at least 52dp high, one main action per screen (`SaveBar`).
- **Words, not only icons or colours.** Every action has a label. Icon-only buttons need a `tooltip`.
- **Two languages.** Every text is `tr('नेपाली', 'English')`, called while building. Check that both fit.
- **Confirm before money moves.** Use `confirm` with the person, the kind and the amount in the question.
- **Don't add or remove widgets above a text field while he types in it.** It loses focus and the keyboard closes.
- **Never lose typed work.** Leaving a screen with unsaved changes asks first, with `UnsavedGuard`.
- **Colours and component styles** go in `lib/theme/app_theme.dart`, not in screens: deep green, a light grey page, and white cards with thin borders. Take text styles from `Theme.of(context).textTheme`.
- **Every screen** uses `BackdropScaffold`, not `Scaffold`, for the icons in the background.
- **Red means cancel, remove or decline.** Use `dangerText` or `dangerOutlined` for the button and `danger: true` for its question. Removing is a `DeleteButton`, a red bin; the others keep their words.
- **People** are shown with `EmployeeAvatar`, wherever an employee is listed.
- **Numbers, money and dates** go through `lib/utils/format.dart`, which follows the language. The calendar is always Nepali.
- **Screens that load and act on data** use the `ScreenActions` mixin: `load`, `open`, `run`.
- **Give `_load()` (or `load()`) a block body.** `setState` rejects an arrow function that returns a Future, and the screen doesn't reload.
- **Reuse `lib/widgets/`.** When a pattern shows up a second time, move it there.
- **Import Material from `package:material_ui/material_ui.dart`**, as the existing files do.
