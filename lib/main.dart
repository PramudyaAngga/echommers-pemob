import 'package:flutter/material.dart';
import 'controllers/app_controller.dart';
import 'controllers/auth_controller.dart';
import 'core/constants.dart';
import 'core/theme.dart';
import 'views/admin/admin_shell_view.dart';
import 'views/auth/login_view.dart';
import 'views/customer/shell_view.dart';

export 'controllers/app_controller.dart';
export 'controllers/auth_controller.dart';
export 'controllers/visual_search_controller.dart';
export 'core/constants.dart';
export 'core/env.dart';
export 'core/theme.dart';
export 'data/refs.dart';
export 'data/repositories.dart';
export 'data/sync.dart';
export 'models/address_model.dart';
export 'models/message_model.dart';
export 'models/notification_model.dart';
export 'models/order_model.dart';
export 'models/product_model.dart';
export 'models/store_config.dart';
export 'models/user_model.dart';
export 'views/admin/admin_account_view.dart';
export 'views/admin/admin_payment_view.dart';
export 'views/admin/admin_products_view.dart';
export 'views/admin/admin_shell_view.dart';
export 'views/auth/login_view.dart';
export 'views/auth/phone_login_view.dart';
export 'views/auth/register_view.dart';
export 'views/customer/cart_view.dart';
export 'views/customer/chat_view.dart';
export 'views/customer/checkout_view.dart';
export 'views/customer/home_view.dart';
export 'views/customer/notif_view.dart';
export 'views/customer/orders_view.dart';
export 'views/customer/payment_view.dart';
export 'views/customer/shell_view.dart';
export 'views/customer/voucher_view.dart';
export 'views/profile/account_view.dart';
export 'views/profile/address_view.dart';
export 'views/profile/help_view.dart';
export 'views/profile/payment_methods_view.dart';
export 'views/profile/profile_view.dart';
export 'views/profile/settings_view.dart';
export 'views/widgets/common_widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Auth.init();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: storeName,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: pink,
        scaffoldBackgroundColor: bg,
      ),
      // sesi Firebase yang tersimpan -> langsung masuk tanpa login ulang
      home: Auth.user.value == null
          ? const Login()
          : (Auth.isAdmin ? const AdminShell() : const Shell()),
      // Banner status sinkronisasi Firestore (fase 1).
      builder: (context, child) => AnimatedBuilder(
        animation: app,
        builder: (context, _) => Column(
          children: [
            if (app.syncError != null) const _SyncBanner(),
            Expanded(child: child ?? const SizedBox.shrink()),
          ],
        ),
      ),
    );
  }
}

/// Muncul kalau Firestore menolak/mati (rules, emulator belum jalan, offline).
class _SyncBanner extends StatelessWidget {
  const _SyncBanner();

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.red.shade700,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                const Icon(Icons.cloud_off, size: 16, color: Colors.white),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Data server belum tersambung — jalankan '
                    '`firebase emulators:start` atau cek Firestore rules.',
                    style: const TextStyle(color: Colors.white, fontSize: 11),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}
