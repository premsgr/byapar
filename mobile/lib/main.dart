import 'package:material_ui/material_ui.dart';

import 'api/api_client.dart';
import 'app.dart';
import 'push.dart';

void main() => runApp(ByaparApp(api: Api(), push: Push()));
