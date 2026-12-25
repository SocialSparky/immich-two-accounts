/// An account that is signed in on this device. Every account lives in its own [slot], which has its own database.
class DeviceAccount {
  final int slot;
  final String userId;
  final String name;
  final String email;

  const DeviceAccount({required this.slot, required this.userId, required this.name, required this.email});

  factory DeviceAccount.fromJson(Map<String, dynamic> json) => DeviceAccount(
    slot: json['slot'] as int,
    userId: json['userId'] as String,
    name: json['name'] as String,
    email: json['email'] as String,
  );

  Map<String, dynamic> toJson() => {'slot': slot, 'userId': userId, 'name': name, 'email': email};

  @override
  bool operator ==(Object other) =>
      other is DeviceAccount &&
      other.slot == slot &&
      other.userId == userId &&
      other.name == name &&
      other.email == email;

  @override
  int get hashCode => Object.hash(slot, userId, name, email);
}

/// The accounts on this device and which of them the app has open
class AccountRegistry {
  final int activeSlot;
  final List<DeviceAccount> accounts;

  /// False while the session shared by the whole app (cookies, media checkpoint) still belongs to another slot
  final bool isSessionReady;

  /// The account was just chosen, so the next start opens it without asking again
  final bool skipPicker;

  /// How to reach the server, used to prepare the slot of an account that is being added
  final Map<String, String?>? connection;

  const AccountRegistry({
    this.activeSlot = 0,
    this.accounts = const [],
    this.isSessionReady = true,
    this.skipPicker = false,
    this.connection,
  });

  factory AccountRegistry.fromJson(Map<String, dynamic> json) => AccountRegistry(
    activeSlot: json['activeSlot'] as int,
    accounts: [
      for (final account in json['accounts'] as List) DeviceAccount.fromJson((account as Map).cast<String, dynamic>()),
    ],
    isSessionReady: json['isSessionReady'] as bool,
    skipPicker: json['skipPicker'] as bool,
    connection: (json['connection'] as Map?)?.cast<String, String?>(),
  );

  Map<String, dynamic> toJson() => {
    'activeSlot': activeSlot,
    'accounts': [for (final account in accounts) account.toJson()],
    'isSessionReady': isSessionReady,
    'skipPicker': skipPicker,
    'connection': connection,
  };

  List<DeviceAccount> get otherAccounts => accounts.where((account) => account.slot != activeSlot).toList();

  /// There is something to choose from: more than one account, or one that is not the open one
  bool get needsChoice => !skipPicker && otherAccounts.isNotEmpty;

  int get freeSlot {
    var slot = 0;
    while (accounts.any((account) => account.slot == slot)) {
      slot++;
    }
    return slot;
  }

  /// Opens [slot] on the next start
  AccountRegistry activate(int slot, {Map<String, String?>? connection}) => AccountRegistry(
    activeSlot: slot,
    accounts: accounts,
    isSessionReady: slot == activeSlot && isSessionReady,
    skipPicker: true,
    connection: connection,
  );

  AccountRegistry askAgain() => AccountRegistry(
    activeSlot: activeSlot,
    accounts: accounts,
    isSessionReady: isSessionReady,
    connection: connection,
  );

  AccountRegistry sessionReady() =>
      AccountRegistry(activeSlot: activeSlot, accounts: accounts, skipPicker: skipPicker, connection: connection);

  /// The [connection] is used up once the account it was meant for has signed in
  AccountRegistry add(DeviceAccount account) => AccountRegistry(
    activeSlot: activeSlot,
    accounts: [...accounts.where((other) => other.slot != account.slot), account]
      ..sort((a, b) => a.slot.compareTo(b.slot)),
    isSessionReady: isSessionReady,
    skipPicker: skipPicker,
  );

  AccountRegistry remove(int slot) => AccountRegistry(
    activeSlot: activeSlot,
    accounts: accounts.where((account) => account.slot != slot).toList(),
    isSessionReady: isSessionReady,
    skipPicker: skipPicker,
    connection: connection,
  );
}
