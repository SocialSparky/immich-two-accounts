import 'dart:convert';

import 'package:flutter/foundation.dart';

/// An additional account on the same server that a separate set of device albums is backed up to.
///
/// The app itself stays signed in to the main account, this one is only used for uploads.
@immutable
class SecondAccount {
  final String userId;
  final String email;
  final String name;
  final String accessToken;

  /// Ids of the device albums that are backed up to this account
  final Set<String> albumIds;

  /// The server rejected the access token, the user has to sign in again
  final bool needsLogin;

  const SecondAccount({
    required this.userId,
    required this.email,
    required this.name,
    required this.accessToken,
    this.albumIds = const {},
    this.needsLogin = false,
  });

  SecondAccount copyWith({Set<String>? albumIds, bool? needsLogin}) => SecondAccount(
    userId: userId,
    email: email,
    name: name,
    accessToken: accessToken,
    albumIds: albumIds ?? this.albumIds,
    needsLogin: needsLogin ?? this.needsLogin,
  );

  factory SecondAccount.fromJson(String source) {
    final map = jsonDecode(source) as Map<String, dynamic>;
    return SecondAccount(
      userId: map['userId'] as String,
      email: map['email'] as String,
      name: map['name'] as String,
      accessToken: map['accessToken'] as String,
      albumIds: (map['albumIds'] as List<dynamic>).cast<String>().toSet(),
      needsLogin: map['needsLogin'] as bool,
    );
  }

  String toJson() => jsonEncode({
    'userId': userId,
    'email': email,
    'name': name,
    'accessToken': accessToken,
    'albumIds': albumIds.toList(),
    'needsLogin': needsLogin,
  });

  /// Headers that make a request run as this account instead of the one signed in to the app
  Map<String, String> get requestHeaders => {kSeparateSessionHeader: 'true', 'x-immich-user-token': accessToken};

  @override
  bool operator ==(Object other) =>
      other is SecondAccount &&
      other.userId == userId &&
      other.email == email &&
      other.name == name &&
      other.accessToken == accessToken &&
      other.needsLogin == needsLogin &&
      setEquals(other.albumIds, albumIds);

  @override
  int get hashCode => Object.hash(userId, email, name, accessToken, needsLogin, Object.hashAllUnordered(albumIds));
}

/// Tells the native HTTP client to keep a request apart from the main session's cookies.
/// Keep in sync with SeparateSessionInterceptor.kt, which also removes it before sending.
const kSeparateSessionHeader = 'x-immich-app-separate-session';
