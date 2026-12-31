import 'package:material_ui/material_ui.dart';

import '../api/api_client.dart';
import 'cached_photo.dart';

/// The round photo of an employee, or of the owner, or else the first letter of their name.
class EmployeeAvatar extends StatelessWidget {
  const EmployeeAvatar({super.key, required this.api, required this.employee, this.size = 48})
    : _isOwner = false;

  /// [employee] is the signed-in owner's own profile.
  const EmployeeAvatar.owner({super.key, required this.api, required this.employee, this.size = 48})
    : _isOwner = true;

  final bool _isOwner;
  final Api api;

  /// A row with their id (`employeeId` or `id`), name and photo.
  final Json employee;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colours = Theme.of(context).colorScheme;
    final name = (employee['name'] as String).trim();
    // The name is always written next to it.
    return ExcludeSemantics(
      child: CachedPhoto(
        api: api,
        path: _isOwner
            ? '/me/profile/photo'
            : '/employees/${employee['employeeId'] ?? employee['id']}/photo',
        name: employee['photo'] as String?,
        label: name,
        size: size,
        radius: size / 2,
        fallback: ColoredBox(
          color: colours.primaryContainer,
          child: Center(
            child: name.isEmpty
                ? Icon(Icons.person, size: size * 0.5, color: colours.onPrimaryContainer)
                : Text(
                    name.characters.first,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      fontSize: size * 0.42,
                      fontWeight: FontWeight.w700,
                      color: colours.onPrimaryContainer,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
