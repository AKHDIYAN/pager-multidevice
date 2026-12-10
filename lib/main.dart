import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'config/app_theme.dart';
import 'providers/store_provider.dart';
import 'screens/auth/login_screen.dart';
import 'screens/onboarding/profile_setup_screen.dart';
import 'screens/pos/pos_screen.dart';
import 'services/auth_service.dart';
import 'services/storage_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await StorageService.init();

  runApp(
    MultiProvider(
      providers: [
        // Cek sesi login dulu: data toko hanya dimuat bila token tersimpan.
        // Bila belum login, StoreProvider.init() dipanggil LoginScreen setelah login berhasil.
        ChangeNotifierProvider(create: (_) {
          final store = StoreProvider();
          if (AuthService.isLoggedIn) store.init();
          return store;
        }),
      ],
      child: const KasirApp(),
    ),
  );
}

class KasirApp extends StatelessWidget {
  const KasirApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Aksiva Kasir POS & Pager',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.theme,
      navigatorKey: AuthService.navigatorKey,
      scaffoldMessengerKey: AuthService.messengerKey,
      // Route '/' = gerbang sesi; dipakai juga saat logout / respons 401.
      initialRoute: '/',
      routes: {'/': (_) => const _SessionGate()},
    );
  }
}

class _SessionGate extends StatelessWidget {
  const _SessionGate();

  @override
  Widget build(BuildContext context) {
    if (!AuthService.isLoggedIn) return const LoginScreen();
    return Consumer<StoreProvider>(
        builder: (context, store, _) {
          if (!store.isInitialized) {
            return const Scaffold(
              backgroundColor: AppTheme.backgroundSand,
              body: Center(
                child: CircularProgressIndicator(color: AppTheme.primaryNavy),
              ),
            );
          }
          final isOnboarded = store.hasOnboarded || StorageService.isOnboarded();
          return isOnboarded ? const PosScreen() : const ProfileSetupScreen(isInitialSetup: true);
        },
    );
  }
}
