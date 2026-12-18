import 'package:flutter/widgets.dart';

import 'app/miusicx_app.dart';

void main(List<String> args) {
  runApp(MiusicxApp(temporaryLaunch: args.contains('temporary')));
}
