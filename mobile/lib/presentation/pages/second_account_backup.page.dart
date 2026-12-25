import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:immich_mobile/domain/models/second_account.model.dart';
import 'package:immich_mobile/domain/services/second_account.service.dart';
import 'package:immich_mobile/extensions/build_context_extensions.dart';
import 'package:immich_mobile/extensions/theme_extensions.dart';
import 'package:immich_mobile/generated/translations.g.dart';
import 'package:immich_mobile/providers/background_sync.provider.dart';
import 'package:immich_mobile/providers/backup/backup.provider.dart';
import 'package:immich_mobile/providers/backup/backup_album.provider.dart';
import 'package:immich_mobile/providers/backup/second_account.provider.dart';
import 'package:immich_mobile/providers/infrastructure/platform.provider.dart';
import 'package:immich_mobile/providers/infrastructure/settings.provider.dart';
import 'package:immich_mobile/providers/user.provider.dart';
import 'package:immich_mobile/widgets/common/immich_toast.dart';
import 'package:immich_ui/immich_ui.dart';
import 'package:logging/logging.dart';

@RoutePage()
class SecondAccountBackupPage extends ConsumerStatefulWidget {
  const SecondAccountBackupPage({super.key});

  @override
  ConsumerState<SecondAccountBackupPage> createState() => _SecondAccountBackupPageState();
}

class _SecondAccountBackupPageState extends ConsumerState<SecondAccountBackupPage> {
  SecondAccount? _initialAccount;

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(secondAccountRepositoryProvider).get().then((account) => _initialAccount = account));
  }

  Future<void> _applyChanges() async {
    // Everything is read up front, the page is gone by the time the calls below finish
    final backupNotifier = ref.read(backupProvider.notifier);
    final backgroundSync = ref.read(backgroundSyncProvider);
    final nativeSync = ref.read(nativeSyncApiProvider);
    final isBackupEnabled = ref.read(appConfigProvider).backup.enabled;
    final user = ref.read(currentUserProvider);
    final account = await ref.read(secondAccountRepositoryProvider).get();

    if (account == _initialAccount || user == null) {
      return;
    }

    try {
      if (isBackupEnabled) {
        backupNotifier.stopForegroundBackup(reason: "second account updated");
      }
      // Newly selected albums have to be hashed before they can be compared with the server
      await nativeSync.cancelHashing();
      await backgroundSync.hashAssets();
      if (isBackupEnabled && await backgroundSync.syncRemote()) {
        await backupNotifier.startForegroundBackup(user.id);
      } else {
        await backupNotifier.getSecondAccountStatus();
      }
    } catch (error, stack) {
      Logger('SecondAccountBackupPage').warning('Failed to apply the second account changes', error, stack);
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(secondAccountProvider);

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          unawaited(_applyChanges());
        }
      },
      child: Scaffold(
        appBar: AppBar(title: Text(context.t.second_account), elevation: 0),
        body: switch (account) {
          AsyncData(value: final account?) when !account.needsLogin => _AlbumList(account: account),
          AsyncData(:final value) => _LoginForm(expiredAccount: value),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }
}

class _LoginForm extends ConsumerStatefulWidget {
  final SecondAccount? expiredAccount;

  const _LoginForm({this.expiredAccount});

  @override
  ConsumerState<_LoginForm> createState() => _LoginFormState();
}

class _LoginFormState extends ConsumerState<_LoginForm> {
  late final _emailController = TextEditingController(text: widget.expiredAccount?.email);
  final _passwordController = TextEditingController();
  final _passwordFocusNode = FocusNode();

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _passwordFocusNode.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    try {
      await ref.read(secondAccountServiceProvider).login(_emailController.text.trim(), _passwordController.text);
    } on SameAccountException {
      _showError((t) => t.second_account_error_same_account);
    } catch (error, stack) {
      Logger('SecondAccountBackupPage').warning('Failed to sign in to the second account', error, stack);
      _showError((t) => t.login_form_failed_login);
    }
  }

  void _showError(String Function(Translations t) message) {
    if (mounted) {
      ImmichToast.show(context: context, msg: message(context.t), toastType: ToastType.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isExpired = widget.expiredAccount != null;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          isExpired ? context.t.second_account_session_expired : context.t.second_account_description,
          style: context.textTheme.bodyLarge?.copyWith(color: isExpired ? context.colorScheme.error : null),
        ),
        const SizedBox(height: 24),
        ImmichForm(
          onSubmit: _login,
          submitText: context.t.login,
          submitIcon: Icons.login_rounded,
          builder: (context, form) => Column(
            spacing: ImmichSpacing.md,
            children: [
              ImmichEmailInput(
                controller: _emailController,
                label: context.t.email,
                hintText: context.t.login_form_email_hint,
                keyboardAction: TextInputAction.next,
                onSubmit: (_) => _passwordFocusNode.requestFocus(),
              ),
              ImmichPasswordInput(
                controller: _passwordController,
                focusNode: _passwordFocusNode,
                label: context.t.password,
                hintText: context.t.login_form_password_hint,
                keyboardAction: TextInputAction.go,
                onSubmit: (_) => form.submit(),
              ),
            ],
          ),
        ),
        if (isExpired) ...[const SizedBox(height: 8), _RemoveAccountButton(account: widget.expiredAccount!)],
      ],
    );
  }
}

class _AlbumList extends ConsumerWidget {
  final SecondAccount account;

  const _AlbumList({required this.account});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final albums = ref.watch(backupAlbumProvider).sortedBy((album) => album.name.toLowerCase());
    final secondaryStyle = context.textTheme.labelLarge?.copyWith(color: context.colorScheme.onSurfaceSecondary);

    return ListView.builder(
      itemCount: albums.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ListTile(
                leading: const Icon(Icons.account_circle_outlined, size: 32),
                title: Text(account.name.isEmpty ? account.email : account.name),
                subtitle: account.name.isEmpty ? null : Text(account.email, style: secondaryStyle),
                trailing: _RemoveAccountButton(account: account),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text(context.t.second_account_albums, style: context.textTheme.titleSmall),
              ),
            ],
          );
        }

        final album = albums[index - 1];
        return CheckboxListTile(
          value: account.albumIds.contains(album.id),
          title: Text(album.name, style: context.textTheme.titleSmall),
          subtitle: Text(album.assetCount.toString(), style: secondaryStyle),
          controlAffinity: ListTileControlAffinity.leading,
          onChanged: (isSelected) =>
              unawaited(ref.read(secondAccountServiceProvider).setAlbumSelected(album.id, isSelected ?? false)),
        );
      },
    );
  }
}

class _RemoveAccountButton extends ConsumerWidget {
  final SecondAccount account;

  const _RemoveAccountButton({required this.account});

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    final service = ref.read(secondAccountServiceProvider);
    final isConfirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.t.sign_out),
        content: Text(context.t.second_account_remove_description(email: account.email)),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: Text(context.t.cancel)),
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: Text(context.t.sign_out)),
        ],
      ),
    );
    if (isConfirmed ?? false) {
      await service.logout();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      TextButton(onPressed: () => unawaited(_remove(context, ref)), child: Text(context.t.sign_out));
}
