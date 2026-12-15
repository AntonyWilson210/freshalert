import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_application_1/firebase_options.dart';
import 'package:flutter_application_1/state/auth_state.dart';
import 'package:flutter_application_1/state/inventory_state.dart';
import 'package:flutter_application_1/state/scan_state.dart';
import 'package:flutter_application_1/services/notification_service.dart';
import 'package:flutter_application_1/ui/auth/login_screen.dart';
import 'package:flutter_application_1/ui/dashboard/dashboard_screen.dart';
import 'package:flutter_application_1/ui/theme/app_theme.dart';

export 'package:flutter_application_1/ui/theme/app_theme.dart' show AppColors;

/// Shared Material 3 theme for every screen of the app.
ThemeData freshAlertTheme() => buildFreshAlertTheme();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  await NotificationService.instance.initialize();
  NotificationService.instance.requestPermission();
  runApp(const FreshAlertApp());
}

class FreshAlertApp extends StatelessWidget {
  const FreshAlertApp({super.key});

  @override
  Widget build(BuildContext context) {
    // AuthState, ScanState, and InventoryState live ABOVE MaterialApp so every
    // pushed route (ScannerScreen, BillingScreen) and every
    // showModalBottomSheet route (BillHistorySheet, receipt, inventory picker)
    // can resolve them. There is exactly ONE InventoryState instance in the
    // entire widget tree, owned here and disposed by the provider.
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthState()),
        ChangeNotifierProvider(create: (_) => ScanState()),
        ChangeNotifierProvider(create: (_) => InventoryState()),
      ],
      child: MaterialApp(
        title: 'FreshAlert — Inventory & Billing',
        debugShowCheckedModeBanner: false,
        theme: freshAlertTheme(),
        home: const AuthWrapper(),
      ),
    );
  }
}

class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  String? _loadedUid;

  @override
  Widget build(BuildContext context) {
    final authState = context.watch<AuthState>();
    final user = authState.currentUser;
    final uid = user?.uid ?? '';

    // Reuse the single root-level InventoryState instance. Load inventory only
    // once per user ID, and only after this frame completes. Calling
    // loadForUser() (which notifies listeners) directly inside build triggers
    // "setState() or markNeedsBuild() called during build".
    final inventoryState = context.read<InventoryState>();
    if (_loadedUid != uid) {
      _loadedUid = uid;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        inventoryState.loadForUser(uid);
      });
    }

    return user != null ? const DashboardScreen() : const LoginScreen();
  }
}
