import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:immich_mobile/constants/locales.dart';
import 'package:immich_mobile/domain/models/account_registry.model.dart';
import 'package:immich_mobile/domain/models/config/app_config.dart';
import 'package:immich_mobile/generated/codegen_loader.g.dart';
import 'package:immich_mobile/generated/translations.g.dart';
import 'package:immich_mobile/theme/color_scheme.dart';
import 'package:immich_mobile/theme/theme_data.dart';
import 'package:immich_mobile/utils/fallback_localizations.dart';
import 'package:immich_mobile/widgets/common/immich_logo.dart';
import 'package:immich_mobile/widgets/common/immich_title_text.dart';

/// Shown before the app itself starts, as the database to open depends on the chosen account
class AccountPickerApp extends StatelessWidget {
  final AccountRegistry registry;
  final void Function(int slot) onSelected;

  const AccountPickerApp({super.key, required this.registry, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final immichTheme = defaultConfig.theme.primaryColor.themeOfPreset;

    return EasyLocalization(
      supportedLocales: locales.values.toList(),
      path: translationsPath,
      useFallbackTranslations: true,
      fallbackLocale: locales.values.first,
      assetLoader: const CodegenLoader(),
      child: Builder(
        builder: (context) => MaterialApp(
          title: 'Immich',
          debugShowCheckedModeBanner: false,
          localizationsDelegates: [...context.localizationDelegates, ...fallbackLocalizationDelegates],
          supportedLocales: context.supportedLocales,
          locale: context.locale,
          themeMode: ThemeMode.system,
          darkTheme: getThemeData(colorScheme: immichTheme.dark, locale: context.locale),
          theme: getThemeData(colorScheme: immichTheme.light, locale: context.locale),
          home: AccountPicker(accounts: registry.accounts, onSelected: onSelected),
        ),
      ),
    );
  }
}

class AccountPicker extends StatefulWidget {
  final List<DeviceAccount> accounts;
  final void Function(int slot) onSelected;

  const AccountPicker({super.key, required this.accounts, required this.onSelected});

  @override
  State<AccountPicker> createState() => _AccountPickerState();
}

class _AccountPickerState extends State<AccountPicker> {
  int? _selected;

  void _select(int slot) {
    if (_selected != null) {
      return;
    }
    setState(() => _selected = slot);
    widget.onSelected(slot);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                children: [
                  const ImmichLogo(size: 80),
                  const SizedBox(height: 12),
                  const ImmichTitleText(fontSize: 32),
                  const SizedBox(height: 32),
                  Text(context.t.account_choose, style: theme.textTheme.titleMedium),
                  const SizedBox(height: 16),
                  for (final account in widget.accounts)
                    Card(
                      elevation: 0,
                      color: theme.colorScheme.surfaceContainer,
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        leading: CircleAvatar(
                          backgroundColor: theme.colorScheme.primary,
                          foregroundColor: theme.colorScheme.onPrimary,
                          child: Text(account.name.isEmpty ? '?' : account.name.characters.first.toUpperCase()),
                        ),
                        title: Text(account.name),
                        subtitle: Text(account.email),
                        trailing: _selected == account.slot
                            ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.chevron_right_rounded),
                        onTap: () => _select(account.slot),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
