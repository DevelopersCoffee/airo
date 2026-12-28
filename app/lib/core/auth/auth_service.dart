import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/app_config.dart';

/// Demo credentials configuration.
/// Only available in development/demo builds, never in production.
class DemoCredentials {
  DemoCredentials._();

  /// Demo username - only used in dev/demo mode
  static const String _demoUsername = String.fromEnvironment(
    'DEMO_USERNAME',
    defaultValue: 'demo',
  );

  /// Demo password - only used in dev/demo mode
  static const String _demoPassword = String.fromEnvironment(
    'DEMO_PASSWORD',
    defaultValue: 'demo123',
  );

  /// Check if demo login is enabled
  static bool get isEnabled => AppConfig.isDemoMode && !AppConfig.isProd;

  /// Get demo username (only in demo mode)
  static String? get username => isEnabled ? _demoUsername : null;

  /// Get demo password (only in demo mode)
  static String? get password => isEnabled ? _demoPassword : null;

  /// Validate demo credentials
  static bool validate(String username, String password) {
    if (!isEnabled) return false;
    return username.toLowerCase() == _demoUsername.toLowerCase() &&
        password == _demoPassword;
  }
}

/// One-way password storage. Implemented by `Pbkdf2PasswordHasher`.
abstract interface class PasswordHasher {
  Future<String> hash(String password);
  Future<bool> verify(String password, String stored);
}

/// Authentication service for the super app
class AuthService {
  static const String _keyCurrentUser = 'current_user';
  static const String _keyUsers = 'registered_users';
  static const String _keyIsLoggedIn = 'is_logged_in';

  static AuthService? _instance;
  static AuthService get instance => _instance ??= AuthService._();

  AuthService._();

  SharedPreferences? _prefs;

  /// Initialize the auth service.
  ///
  /// Earlier releases stored passwords as plain text. This removes them
  /// from the signed-in user's record, and with a [passwordHasher] also hashes
  /// the ones in the account list.
  Future<void> initialize({PasswordHasher? passwordHasher}) async {
    final prefs = await SharedPreferences.getInstance();
    _prefs = prefs;

    final currentJson = prefs.getString(_keyCurrentUser);
    if (currentJson != null && currentJson.contains('"password"')) {
      final user = currentUser;
      if (user != null) {
        await prefs.setString(_keyCurrentUser, jsonEncode(user.toJson()));
      }
    }
    if (passwordHasher != null) {
      await _hashPlainTextPasswords(passwordHasher);
    }
  }

  Future<void>? _hashing;

  /// Shared between callers, because every route change initializes auth.
  Future<void> _hashPlainTextPasswords(PasswordHasher hasher) {
    final accounts = _readAccounts();
    if (!accounts.any((account) => account.containsKey('password'))) {
      return Future.value();
    }
    return _hashing ??= _hashAccounts(
      accounts,
      hasher,
    ).whenComplete(() => _hashing = null);
  }

  Future<void> _hashAccounts(
    List<Map<String, dynamic>> accounts,
    PasswordHasher hasher,
  ) async {
    for (final account in accounts) {
      final plainText = account.remove('password') as String?;
      if (plainText != null) {
        account['passwordHash'] = await hasher.hash(plainText);
      }
    }
    await _writeAccounts(accounts);
  }

  /// Check if user is currently logged in
  bool get isLoggedIn {
    return _prefs?.getBool(_keyIsLoggedIn) ?? false;
  }

  /// Get current user
  User? get currentUser {
    final userJson = _prefs?.getString(_keyCurrentUser);
    if (userJson != null) {
      try {
        return User.fromJson(jsonDecode(userJson));
      } catch (e) {
        debugPrint('Error parsing current user: $e');
      }
    }
    return null;
  }

  /// Login with username and password
  Future<AuthResult> login(
    String username,
    String password, {
    required PasswordHasher passwordHasher,
  }) async {
    try {
      if (username.trim().isEmpty || password.trim().isEmpty) {
        return AuthResult.failure('Username and password are required');
      }

      // Check for demo login (only in dev/demo mode, never in production)
      if (DemoCredentials.validate(username, password)) {
        final demoUser = User(
          id: 'demo',
          username: DemoCredentials.username!,
          isAdmin: true,
          createdAt: DateTime.now(),
        );

        await _setCurrentUser(demoUser);
        return AuthResult.success(demoUser);
      }

      // Check registered users
      await _hashPlainTextPasswords(passwordHasher);
      final account = _readAccounts().firstWhere(
        (a) =>
            (a['username'] as String).toLowerCase() == username.toLowerCase(),
        orElse: () => throw Exception('User not found'),
      );

      final passwordHash = account['passwordHash'] as String?;
      if (passwordHash == null ||
          !await passwordHasher.verify(password, passwordHash)) {
        return AuthResult.failure('Invalid password');
      }
      final user = User.fromJson(account);

      await _setCurrentUser(user);
      return AuthResult.success(user);
    } catch (e) {
      return AuthResult.failure('Invalid username or password');
    }
  }

  /// Register a new user
  Future<AuthResult> register(
    String username,
    String password, {
    required PasswordHasher passwordHasher,
  }) async {
    try {
      if (username.trim().isEmpty || password.trim().isEmpty) {
        return AuthResult.failure('Username and password are required');
      }

      if (username.length < 3) {
        return AuthResult.failure('Username must be at least 3 characters');
      }

      if (password.length < 4) {
        return AuthResult.failure('Password must be at least 4 characters');
      }

      // Check if username already exists
      if (_getRegisteredUsers().any(
            (u) => u.username.toLowerCase() == username.toLowerCase(),
          ) ||
          username.toLowerCase() == 'admin') {
        return AuthResult.failure('Username already exists');
      }

      // Create new user
      final newUser = User(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        username: username.trim(),
        isAdmin: false,
        createdAt: DateTime.now(),
      );

      // Save user
      final passwordHash = await passwordHasher.hash(password);
      await _writeAccounts([
        ..._readAccounts(),
        {...newUser.toJson(), 'passwordHash': passwordHash},
      ]);

      // Auto-login after registration
      await _setCurrentUser(newUser);
      return AuthResult.success(newUser);
    } catch (e) {
      return AuthResult.failure('Registration failed: ${e.toString()}');
    }
  }

  /// Logout current user
  Future<void> logout() async {
    await _prefs?.remove(_keyCurrentUser);
    await _prefs?.setBool(_keyIsLoggedIn, false);
  }

  /// Set Google user (called from GoogleAuthService)
  Future<void> setGoogleUser(User user) async {
    await _setCurrentUser(user);
  }

  /// Get all registered users (admin only)
  Future<List<User>> getRegisteredUsers() async {
    if (currentUser?.isAdmin != true) {
      throw Exception('Admin access required');
    }
    return _getRegisteredUsers();
  }

  /// Delete a user (admin only)
  Future<bool> deleteUser(String userId) async {
    if (currentUser?.isAdmin != true) {
      return false;
    }

    await _writeAccounts(
      _readAccounts()..removeWhere((account) => account['id'] == userId),
    );
    return true;
  }

  List<User> _getRegisteredUsers() =>
      _readAccounts().map(User.fromJson).toList();

  /// The stored account list: [User] fields plus `passwordHash`, which never
  /// leaves this class.
  List<Map<String, dynamic>> _readAccounts() {
    final usersJson = _prefs?.getString(_keyUsers);
    if (usersJson == null) return [];
    try {
      return (jsonDecode(usersJson) as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .toList();
    } catch (e) {
      debugPrint('Error parsing users: $e');
      return [];
    }
  }

  Future<void> _writeAccounts(List<Map<String, dynamic>> accounts) async {
    await _prefs?.setString(_keyUsers, jsonEncode(accounts));
  }

  Future<void> _setCurrentUser(User user) async {
    await _prefs?.setString(_keyCurrentUser, jsonEncode(user.toJson()));
    await _prefs?.setBool(_keyIsLoggedIn, true);
  }
}

/// User model
class User {
  final String id;
  final String username;
  final String? email;
  final String? photoUrl;
  final bool isAdmin;
  final bool isGoogleUser;
  final DateTime createdAt;

  const User({
    required this.id,
    required this.username,
    this.email,
    this.photoUrl,
    required this.isAdmin,
    this.isGoogleUser = false,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'username': username,
      'email': email,
      'photoUrl': photoUrl,
      'isAdmin': isAdmin,
      'isGoogleUser': isGoogleUser,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  factory User.fromJson(Map<String, dynamic> json) {
    return User(
      id: json['id'],
      username: json['username'],
      email: json['email'],
      photoUrl: json['photoUrl'],
      isAdmin: json['isAdmin'] ?? false,
      isGoogleUser: json['isGoogleUser'] ?? false,
      createdAt: DateTime.parse(json['createdAt']),
    );
  }

  User copyWith({
    String? id,
    String? username,
    String? email,
    String? photoUrl,
    bool? isAdmin,
    bool? isGoogleUser,
    DateTime? createdAt,
  }) {
    return User(
      id: id ?? this.id,
      username: username ?? this.username,
      email: email ?? this.email,
      photoUrl: photoUrl ?? this.photoUrl,
      isAdmin: isAdmin ?? this.isAdmin,
      isGoogleUser: isGoogleUser ?? this.isGoogleUser,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  String toString() {
    return 'User(id: $id, username: $username, email: $email, isAdmin: $isAdmin, isGoogleUser: $isGoogleUser)';
  }
}

/// Authentication result
class AuthResult {
  final bool success;
  final String? message;
  final User? user;

  const AuthResult._({required this.success, this.message, this.user});

  factory AuthResult.success(User user) {
    return AuthResult._(success: true, user: user);
  }

  factory AuthResult.failure(String message) {
    return AuthResult._(success: false, message: message);
  }
}
