import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import '../utils/format.dart';
import '../utils/language.dart';
import '../widgets/home_button.dart';
import '../widgets/home_frame.dart';
import 'coworkers_screen.dart';
import 'my_advances_screen.dart';
import 'my_projects_screen.dart';
import 'my_salary_screen.dart';

/// The home screen of an employee, who can only look, ask for an advance and change their photo and PIN.
class EmployeeHomeScreen extends StatelessWidget {
  const EmployeeHomeScreen({super.key, required this.api});
  final Api api;

  @override
  Widget build(BuildContext context) {
    void open(Widget screen) =>
        Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));
    return HomeFrame(
      api: api,
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(dayLabel(today), style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 16),
          HomeGrid(
            children: [
              HomeButton(
                Icons.account_balance_wallet,
                tr('मेरो तलब', 'My salary'),
                () => open(MySalaryScreen(api: api)),
              ),
              HomeButton(
                Icons.payments,
                tr('पेस्की', 'Advance'),
                () => open(MyAdvancesScreen(api: api)),
              ),
              HomeButton(
                Icons.chair_alt,
                tr('प्रोजेक्ट', 'Projects'),
                () => open(MyProjectsScreen(api: api)),
              ),
              HomeButton(
                Icons.groups,
                tr('कामदार', 'Employees'),
                () => open(CoworkersScreen(api: api)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
