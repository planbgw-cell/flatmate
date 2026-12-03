import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'core/di/injection.dart';
import 'core/maps/naver_map_bootstrap.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await configureDependencies();
  await NaverMapBootstrap.ensureInitialized();
  runApp(ProviderScope(child: FlatmateApp()));
}
