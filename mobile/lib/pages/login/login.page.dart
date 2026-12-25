import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/extensions/build_context_extensions.dart';
import 'package:immich_mobile/extensions/platform_extensions.dart';
import 'package:immich_mobile/extensions/theme_extensions.dart';
import 'package:immich_mobile/generated/translations.g.dart';
import 'package:immich_mobile/providers/account.provider.dart';
import 'package:immich_mobile/routing/router.dart';
import 'package:immich_mobile/widgets/forms/login/login_form.dart';
import 'package:package_info_plus/package_info_plus.dart';

@RoutePage()
class LoginPage extends HookConsumerWidget {
  const LoginPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appVersion = useState('0.0.0');
    final hasOtherAccounts = ref.watch(accountRegistryProvider).valueOrNull?.otherAccounts.isNotEmpty ?? false;

    Future<void> getAppInfo() async {
      final PackageInfo packageInfo = await PackageInfo.fromPlatform();
      appVersion.value = packageInfo.version;
    }

    useEffect(() {
      unawaited(getAppInfo());
      return null;
    });

    return Scaffold(
      body: LoginForm(),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 16.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // The way back when adding an account, or after signing out of one of several
              if (CurrentPlatform.isAndroid && hasOtherAccounts)
                TextButton.icon(
                  onPressed: () => unawaited(ref.read(accountServiceProvider).showPicker()),
                  icon: const Icon(Icons.switch_account_outlined),
                  label: Text(context.t.account_choose),
                ),
              SizedBox(
                height: 50,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      'v${appVersion.value}',
                      style: TextStyle(
                        color: context.colorScheme.onSurfaceSecondary,
                        fontWeight: FontWeight.bold,
                        fontFamily: "GoogleSansCode",
                      ),
                    ),
                    const Text(' '),
                    GestureDetector(
                      child: Text(
                        'Logs',
                        style: TextStyle(
                          color: context.primaryColor,
                          fontWeight: FontWeight.bold,
                          fontFamily: "GoogleSansCode",
                        ),
                      ),
                      onTap: () {
                        unawaited(context.pushRoute(const AppLogRoute()));
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
