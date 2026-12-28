import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:platform_local_backup/platform_local_backup.dart';

void main() {
  final cipher = BackupCipher.insecureForTesting();
  const passphrase = 'correct horse battery staple';
  final identity = BackupIdentity(
    appId: 'com.developerscoffee.airo',
    schemaVersion: 7,
    deviceId: 'install-3f1c',
    createdAt: DateTime.utc(2026, 12, 7, 5),
  );
  const marker = 'PLAINTEXT-MARKER-coffee-ledger-row-42';
  final plaintext = utf8.encode('SQLite format 3\u0000 ... $marker ...');

  test('round-trips and fills the manifest', () async {
    final sealed = await cipher.seal(
      plaintext: plaintext,
      passphrase: passphrase,
      identity: identity,
    );

    expect(sealed.manifest.formatVersion, kLocalBackupFormatVersion);
    expect(sealed.manifest.appId, identity.appId);
    expect(sealed.manifest.schemaVersion, 7);
    expect(sealed.manifest.createdAt, identity.createdAt);
    expect(sealed.manifest.sizeBytes, sealed.ciphertext.length);
    expect(sealed.manifest.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));

    final opened = await cipher.open(backup: sealed, passphrase: passphrase);
    expect(opened, plaintext);
  });

  test('no plaintext leaves the device: neither the ciphertext nor the '
      'manifest carries a known marker', () async {
    final sealed = await cipher.seal(
      plaintext: plaintext,
      passphrase: passphrase,
      identity: identity,
    );

    final outgoing = latin1.decode(sealed.ciphertext, allowInvalid: true);
    expect(outgoing.contains(marker), isFalse);
    expect(outgoing.contains('SQLite format 3'), isFalse);
    final manifestText = sealed.manifest.encode();
    expect(manifestText.contains(marker), isFalse);
    expect(manifestText.contains(passphrase), isFalse);
  });

  test('a wrong passphrase fails closed', () async {
    final sealed = await cipher.seal(
      plaintext: plaintext,
      passphrase: passphrase,
      identity: identity,
    );

    await expectLater(
      cipher.open(backup: sealed, passphrase: 'not the passphrase at all'),
      throwsA(isA<BackupKeyRejectedException>()),
    );
  });

  test('editing the clear manifest breaks decryption', () async {
    final sealed = await cipher.seal(
      plaintext: plaintext,
      passphrase: passphrase,
      identity: identity,
    );
    final json = sealed.manifest.toJson()..['schema_version'] = 6;
    final tampered = SealedBackup(
      manifest: BackupManifest.fromJson(json),
      ciphertext: sealed.ciphertext,
    );

    await expectLater(
      cipher.open(backup: tampered, passphrase: passphrase),
      throwsA(isA<BackupKeyRejectedException>()),
    );
  });

  test('a truncated or altered blob fails the integrity check before any '
      'key work', () async {
    final sealed = await cipher.seal(
      plaintext: plaintext,
      passphrase: passphrase,
      identity: identity,
    );
    final truncated = SealedBackup(
      manifest: sealed.manifest,
      ciphertext: Uint8List.sublistView(sealed.ciphertext, 0, 10),
    );
    final flipped = Uint8List.fromList(sealed.ciphertext)..[0] ^= 0xff;

    expect(
      () => BackupCipher.verifyCiphertext(truncated),
      throwsA(isA<BackupIntegrityException>()),
    );
    await expectLater(
      cipher.open(
        backup: SealedBackup(manifest: sealed.manifest, ciphertext: flipped),
        passphrase: passphrase,
      ),
      throwsA(isA<BackupIntegrityException>()),
    );
  });

  test('a production cipher refuses a weak work factor', () async {
    final weak = await cipher.seal(
      plaintext: plaintext,
      passphrase: passphrase,
      identity: identity,
    );

    await expectLater(
      BackupCipher().open(backup: weak, passphrase: passphrase),
      throwsA(isA<InvalidManifestException>()),
    );
  });

  test('a short passphrase is refused', () async {
    await expectLater(
      cipher.seal(
        plaintext: plaintext,
        passphrase: 'short',
        identity: identity,
      ),
      throwsA(isA<WeakPassphraseException>()),
    );
  });

  test('the production cipher uses the documented PBKDF2 floor', () {
    expect(BackupCipher().iterations, BackupCipher.minimumIterations);
    expect(BackupCipher.minimumIterations, greaterThanOrEqualTo(600000));
  });
}
