import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/bootstrap/app_bootstrap.dart';
import 'app/bootstrap/bootstrap_result.dart';
import 'app/router/entry_mode.dart';
import 'app/vending_navi_app.dart';
import 'features/auth/application/providers/auth_providers.dart';
import 'features/auth/data/confirmed_deleted_accounts.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  var bootstrapResult = await bootstrap();
  ConfirmedDeletedAccounts? deletedAccounts;
  if (bootstrapResult.isSuccess) {
    try {
      deletedAccounts = ConfirmedDeletedAccounts(
        await SharedPreferences.getInstance(),
      );
    } catch (_) {
      // Do not expose a cached account until its deletion status is available.
      bootstrapResult = const BootstrapResult.failure(
        '端末のログイン情報を読み込めませんでした。アプリを開き直してください。',
      );
    }
  }
  final entryMode = AppEntryMode.fromEnvironment();

  runApp(
    ProviderScope(
      overrides: [
        if (deletedAccounts != null)
          confirmedDeletedAccountsProvider.overrideWithValue(deletedAccounts),
      ],
      child: VendingNaviApp(
        bootstrapResult: bootstrapResult,
        entryMode: entryMode,
      ),
    ),
  );
}
