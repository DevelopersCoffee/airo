import 'dart:convert';
import 'dart:io';

import 'package:feature_coins_core/feature_coins_core.dart';
import 'package:test/test.dart';

void main() {
  group('NearbySyncCrypto', () {
    const crypto = NearbySyncCrypto();

    test('generatePairingPin generates 6-digit pin', () {
      final pin = NearbySyncCrypto.generatePairingPin();
      expect(pin, matches(r'^\d{6}$'));
    });

    test('encrypts and decrypts payload correctly with correct PIN', () {
      const plaintext = '{"test": "ledger-data", "amount": 1500}';
      const pin = '482910';

      final envelope = crypto.encrypt(plaintext: plaintext, pairingPin: pin);

      expect(envelope.ciphertextHex, isNotEmpty);
      expect(envelope.ciphertextHex, isNot(contains('ledger-data')));
      expect(envelope.salt, isNotEmpty);
      expect(envelope.mac, isNotEmpty);

      final decrypted = crypto.decrypt(envelope: envelope, pairingPin: pin);
      expect(decrypted, plaintext);
    });

    test('wrong PIN fails authentication check', () {
      const plaintext = 'secret data';
      final envelope = crypto.encrypt(
        plaintext: plaintext,
        pairingPin: '123456',
      );

      expect(
        () => crypto.decrypt(envelope: envelope, pairingPin: '654321'),
        throwsA(isA<NearbySyncSecurityException>()),
      );
    });

    test('tampered ciphertext fails authentication MAC check', () {
      const plaintext = 'sensitive data';
      final envelope = crypto.encrypt(
        plaintext: plaintext,
        pairingPin: '123456',
      );

      final tampered = EncryptedNearbyEnvelope(
        salt: envelope.salt,
        ciphertextHex: envelope.ciphertextHex.endsWith('0')
            ? '${envelope.ciphertextHex.substring(0, envelope.ciphertextHex.length - 1)}1'
            : '${envelope.ciphertextHex.substring(0, envelope.ciphertextHex.length - 1)}0',
        mac: envelope.mac,
      );

      expect(
        () => crypto.decrypt(envelope: tampered, pairingPin: '123456'),
        throwsA(isA<NearbySyncSecurityException>()),
      );
    });
  });

  group('NearbyGroupMergeEngine (ADR 0028)', () {
    const engine = NearbyGroupMergeEngine();
    final now = DateTime.now();

    final alice = NearbyGroupMember(
      userId: 'u_alice',
      displayName: 'Alice',
      joinedAt: now.subtract(const Duration(days: 2)),
    );
    final bob = NearbyGroupMember(
      userId: 'u_bob',
      displayName: 'Bob',
      joinedAt: now.subtract(const Duration(days: 1)),
    );
    final charlie = NearbyGroupMember(
      userId: 'u_charlie',
      displayName: 'Charlie',
      joinedAt: now,
    );

    test('merges disjoint expenses without conflict (append-only)', () {
      final exp1 = NearbySharedExpense(
        id: 'e1',
        groupId: 'g1',
        description: 'Dinner',
        totalAmountCents: 4000,
        paidByUserId: 'u_alice',
        splits: const [
          NearbyExpenseSplit(userId: 'u_alice', amountCents: 2000),
          NearbyExpenseSplit(userId: 'u_bob', amountCents: 2000),
        ],
        expenseDate: now.subtract(const Duration(hours: 4)),
        createdAt: now.subtract(const Duration(hours: 4)),
      );

      final exp2 = NearbySharedExpense(
        id: 'e2',
        groupId: 'g1',
        description: 'Groceries',
        totalAmountCents: 1500,
        paidByUserId: 'u_bob',
        splits: const [
          NearbyExpenseSplit(userId: 'u_alice', amountCents: 750),
          NearbyExpenseSplit(userId: 'u_bob', amountCents: 750),
        ],
        expenseDate: now.subtract(const Duration(hours: 2)),
        createdAt: now.subtract(const Duration(hours: 2)),
      );

      final localPayload = NearbySyncPayload(
        groupId: 'g1',
        groupName: 'Trip',
        members: [alice, bob],
        expenses: [exp1],
        exportedAt: now,
      );

      final incomingPayload = NearbySyncPayload(
        groupId: 'g1',
        groupName: 'Trip',
        members: [alice, bob, charlie],
        expenses: [exp2],
        exportedAt: now,
      );

      final result = engine.merge(
        local: localPayload,
        incoming: incomingPayload,
      );

      expect(result.conflicts, isEmpty);
      expect(result.newExpensesCount, 1);
      expect(result.mergedExpenses.length, 2);
      expect(result.mergedMembers.length, 3);
      expect(result.mergedMembers.map((m) => m.displayName), contains('Charlie'));
    });

    test(
      'detects and surfaces financial conflict when amounts or splits differ',
      () {
        final localExp = NearbySharedExpense(
          id: 'e1',
          groupId: 'g1',
          description: 'Hotel Room',
          totalAmountCents: 6000,
          paidByUserId: 'u_alice',
          splits: const [
            NearbyExpenseSplit(userId: 'u_alice', amountCents: 3000),
            NearbyExpenseSplit(userId: 'u_bob', amountCents: 3000),
          ],
          expenseDate: now,
          createdAt: now.subtract(const Duration(hours: 2)),
          updatedAt: now.subtract(const Duration(minutes: 30)),
        );

        final incomingExp = NearbySharedExpense(
          id: 'e1',
          groupId: 'g1',
          description: 'Hotel Room',
          totalAmountCents: 7500, // Conflict: different total amount
          paidByUserId: 'u_alice',
          splits: const [
            NearbyExpenseSplit(userId: 'u_alice', amountCents: 3750),
            NearbyExpenseSplit(userId: 'u_bob', amountCents: 3750),
          ],
          expenseDate: now,
          createdAt: now.subtract(const Duration(hours: 2)),
          updatedAt: now.subtract(const Duration(minutes: 10)),
        );

        final localPayload = NearbySyncPayload(
          groupId: 'g1',
          groupName: 'Trip',
          members: [alice, bob],
          expenses: [localExp],
          exportedAt: now,
        );

        final incomingPayload = NearbySyncPayload(
          groupId: 'g1',
          groupName: 'Trip',
          members: [alice, bob],
          expenses: [incomingExp],
          exportedAt: now,
        );

        final result = engine.merge(
          local: localPayload,
          incoming: incomingPayload,
        );

        expect(result.hasConflicts, isTrue);
        expect(result.conflicts.length, 1);
        expect(result.conflicts.first.expenseId, 'e1');
        expect(result.conflicts.first.reason, contains('Amount mismatch'));
        // Local state preserved pending user confirmation
        expect(result.mergedExpenses.first.totalAmountCents, 6000);
      },
    );

    test('reconciles non-financial metadata by latest timestamp', () {
      final localExp = NearbySharedExpense(
        id: 'e1',
        groupId: 'g1',
        description: 'Snacks',
        totalAmountCents: 500,
        paidByUserId: 'u_alice',
        splits: const [
          NearbyExpenseSplit(userId: 'u_alice', amountCents: 250),
          NearbyExpenseSplit(userId: 'u_bob', amountCents: 250),
        ],
        notes: 'Initial note',
        expenseDate: now,
        createdAt: now.subtract(const Duration(hours: 2)),
        updatedAt: now.subtract(const Duration(hours: 1)),
      );

      final incomingExp = NearbySharedExpense(
        id: 'e1',
        groupId: 'g1',
        description: 'Snacks & Drinks', // Updated description
        totalAmountCents: 500,
        paidByUserId: 'u_alice',
        splits: const [
          NearbyExpenseSplit(userId: 'u_alice', amountCents: 250),
          NearbyExpenseSplit(userId: 'u_bob', amountCents: 250),
        ],
        notes: 'Added chips and soda', // Updated note
        expenseDate: now,
        createdAt: now.subtract(const Duration(hours: 2)),
        updatedAt: now.subtract(const Duration(minutes: 5)),
      );

      final localPayload = NearbySyncPayload(
        groupId: 'g1',
        groupName: 'Trip',
        members: [alice, bob],
        expenses: [localExp],
        exportedAt: now,
      );

      final incomingPayload = NearbySyncPayload(
        groupId: 'g1',
        groupName: 'Trip',
        members: [alice, bob],
        expenses: [incomingExp],
        exportedAt: now,
      );

      final result = engine.merge(
        local: localPayload,
        incoming: incomingPayload,
      );

      expect(result.conflicts, isEmpty);
      expect(result.updatedExpensesCount, 1);
      expect(result.mergedExpenses.first.description, 'Snacks & Drinks');
      expect(result.mergedExpenses.first.notes, 'Added chips and soda');
    });
  });

  group('NearbySyncTransport (LAN Transfer & Wire Encryption)', () {
    final now = DateTime.now();
    final testPayload = NearbySyncPayload(
      groupId: 'g100',
      groupName: 'Weekend Getaway',
      members: [
        NearbyGroupMember(
          userId: 'u1',
          displayName: 'User 1',
          joinedAt: now,
        ),
      ],
      expenses: [
        NearbySharedExpense(
          id: 'exp1',
          groupId: 'g100',
          description: 'Cab fare',
          totalAmountCents: 1200,
          paidByUserId: 'u1',
          splits: const [
            NearbyExpenseSplit(userId: 'u1', amountCents: 1200),
          ],
          expenseDate: now,
          createdAt: now,
        ),
      ],
      exportedAt: now,
    );

    test('transfers encrypted payload end-to-end and verifies zero plaintext on wire', () async {
      final server = NearbySyncServer();
      final client = NearbySyncClient();
      const pin = '582910';

      final session = await server.start(
        payload: testPayload,
        pairingPin: pin,
        advertisedHost: '127.0.0.1',
      );
      addTearDown(session.close);

      // Verify that raw HTTP request receives encrypted ciphertext with no plaintext ledger data
      final rawClient = HttpClient();
      final rawRequest = await rawClient.getUrl(session.uri);
      rawRequest.headers.set('airo-nearby-pin', pin);
      final rawResponse = await rawRequest.close();
      expect(rawResponse.statusCode, HttpStatus.ok);

      final rawBody = await utf8.decodeStream(rawResponse);
      expect(rawBody, isNot(contains('Cab fare')));
      expect(rawBody, isNot(contains('Weekend Getaway')));
      expect(rawBody, contains('ciphertextHex'));
      expect(rawBody, contains('mac'));
      rawClient.close(force: true);

      // Verify legitimate client fetch parses and decrypts accurately
      // Start a new session since server shuts down after serving
      final session2 = await server.start(
        payload: testPayload,
        pairingPin: pin,
        advertisedHost: '127.0.0.1',
      );
      addTearDown(session2.close);

      final receivedPayload = await client.fetch(
        uri: session2.uri,
        pairingPin: pin,
      );

      expect(receivedPayload.groupId, testPayload.groupId);
      expect(receivedPayload.groupName, testPayload.groupName);
      expect(receivedPayload.expenses.length, 1);
      expect(receivedPayload.expenses.first.description, 'Cab fare');
      expect(session2.isClosed, isTrue); // Verified server torn down after transfer
    });

    test('server rejects unauthorized request with wrong PIN', () async {
      final server = NearbySyncServer();
      final client = NearbySyncClient();

      final session = await server.start(
        payload: testPayload,
        pairingPin: '112233',
        advertisedHost: '127.0.0.1',
      );
      addTearDown(session.close);

      expect(
        () => client.fetch(uri: session.uri, pairingPin: '998877'),
        throwsA(isA<NearbySyncSecurityException>()),
      );
    });

    test('client enforces zero-egress: rejects non-private WAN IP addresses', () async {
      final client = NearbySyncClient();
      final wanUri = Uri.parse('http://8.8.8.8:8080/airo-nearby-sync');

      expect(
        () => client.fetch(uri: wanUri, pairingPin: '123456'),
        throwsA(
          isA<NearbySyncSecurityException>().having(
            (e) => e.message,
            'message',
            contains('Egress violation'),
          ),
        ),
      );
    });
  });
}
