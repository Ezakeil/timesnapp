import 'package:anti_fraud_timestamp_camera/src/core/app_state.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'presentation/camera_view.dart';

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AppState>(
          create: (_) => AppState(),
        ),
      ],
      child: MaterialApp(
        title: 'Anti-Fraud Timestamp Camera',
        theme: ThemeData.dark(useMaterial3: true),
        home: const CameraView(),
      ),
    );
  }
}
