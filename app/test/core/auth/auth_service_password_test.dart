import 'dart:convert';

import 'package:airo_app/core/auth/auth_service.dart';
import 'package:airo_app/core/auth/password_hasher.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const hasher = Pbkdf2PasswordHasher(iterations: 10);
  final auth = AuthService.instance;

  Future<String> stored() async {
    final prefs = await SharedPreferences.getInstance();
    return '${prefs.getString('registered_users')}'
        '${prefs.getString('current_user')}';
  }

  test('a new account never stores its password', () async {
    SharedPreferences.setMockInitialValues({});
    await auth.initialize(passwordHasher: hasher);

    final registered = await auth.register(
      'asha',
      'secret99',
      passwordHasher: hasher,
    );
    expect(registered.success, isTrue);
    expect(await stored(), isNot(contains('secret99')));

    await auth.logout();
    final wrong = await auth.login('asha', 'secret98', passwordHasher: hasher);
    expect(wrong.success, isFalse);
    final right = await auth.login('Asha', 'secret99', passwordHasher: hasher);
    expect(right.success, isTrue);
    expect(auth.currentUser?.username, 'asha');
    expect(
      (await SharedPreferences.getInstance()).getString('current_user'),
      isNot(contains('passwordHash')),
    );
  });

  test('accounts saved as plain text are hashed and still sign in', () async {
    final old = {
      'id': '1',
      'username': 'asha',
      'password': 'secret99',
      'isAdmin': false,
      'createdAt': '2026-01-01T00:00:00.000',
    };
    SharedPreferences.setMockInitialValues({
      'registered_users': jsonEncode([old]),
      'current_user': jsonEncode(old),
      'is_logged_in': true,
    });

    await Future.wait([
      auth.initialize(passwordHasher: hasher),
      auth.initialize(passwordHasher: hasher),
    ]);

    expect(await stored(), isNot(contains('secret99')));
    expect(auth.isLoggedIn, isTrue);
    expect(auth.currentUser?.username, 'asha');
    final login = await auth.login('asha', 'secret99', passwordHasher: hasher);
    expect(login.success, isTrue);
  });

  test('the same password hashes differently for each account', () async {
    expect(await hasher.hash('demo'), isNot(await hasher.hash('demo')));
    expect(await hasher.verify('demo', 'demo'), isFalse);
  });
}
