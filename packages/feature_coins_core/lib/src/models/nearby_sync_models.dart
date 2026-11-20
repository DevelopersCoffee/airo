import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:equatable/equatable.dart';

/// Single split allocation for an expense in a Nearby sync payload.
class NearbyExpenseSplit extends Equatable {
  const NearbyExpenseSplit({
    required this.userId,
    required this.amountCents,
    this.percentage,
    this.shares,
    this.isPaid = false,
  });

  factory NearbyExpenseSplit.fromJson(Map<String, dynamic> json) {
    return NearbyExpenseSplit(
      userId: json['userId'] as String,
      amountCents: json['amountCents'] as int,
      percentage: (json['percentage'] as num?)?.toDouble(),
      shares: json['shares'] as int?,
      isPaid: json['isPaid'] as bool? ?? false,
    );
  }

  final String userId;
  final int amountCents;
  final double? percentage;
  final int? shares;
  final bool isPaid;

  Map<String, dynamic> toJson() => {
    'userId': userId,
    'amountCents': amountCents,
    if (percentage != null) 'percentage': percentage,
    if (shares != null) 'shares': shares,
    'isPaid': isPaid,
  };

  @override
  List<Object?> get props => [userId, amountCents, percentage, shares, isPaid];
}

/// A shared expense representation for peer-to-peer sync.
class NearbySharedExpense extends Equatable {
  const NearbySharedExpense({
    required this.id,
    required this.groupId,
    required this.description,
    required this.totalAmountCents,
    this.currencyCode = 'INR',
    required this.paidByUserId,
    required this.splits,
    required this.expenseDate,
    this.isDeleted = false,
    required this.createdAt,
    this.updatedAt,
    this.notes,
  });

  factory NearbySharedExpense.fromJson(Map<String, dynamic> json) {
    return NearbySharedExpense(
      id: json['id'] as String,
      groupId: json['groupId'] as String,
      description: json['description'] as String,
      totalAmountCents: json['totalAmountCents'] as int,
      currencyCode: json['currencyCode'] as String? ?? 'INR',
      paidByUserId: json['paidByUserId'] as String,
      splits: (json['splits'] as List<dynamic>)
          .map((s) => NearbyExpenseSplit.fromJson(s as Map<String, dynamic>))
          .toList(),
      expenseDate: DateTime.parse(json['expenseDate'] as String),
      isDeleted: json['isDeleted'] as bool? ?? false,
      createdAt: DateTime.parse(json['createdAt'] as String),
      updatedAt: json['updatedAt'] != null
          ? DateTime.parse(json['updatedAt'] as String)
          : null,
      notes: json['notes'] as String?,
    );
  }

  final String id;
  final String groupId;
  final String description;
  final int totalAmountCents;
  final String currencyCode;
  final String paidByUserId;
  final List<NearbyExpenseSplit> splits;
  final DateTime expenseDate;
  final bool isDeleted;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final String? notes;

  bool get areSplitsValid {
    final splitSum = splits.fold<int>(0, (sum, s) => sum + s.amountCents);
    return splitSum == totalAmountCents;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'groupId': groupId,
    'description': description,
    'totalAmountCents': totalAmountCents,
    'currencyCode': currencyCode,
    'paidByUserId': paidByUserId,
    'splits': splits.map((s) => s.toJson()).toList(),
    'expenseDate': expenseDate.toIso8601String(),
    'isDeleted': isDeleted,
    'createdAt': createdAt.toIso8601String(),
    if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
    if (notes != null) 'notes': notes,
  };

  @override
  List<Object?> get props => [
    id,
    groupId,
    description,
    totalAmountCents,
    currencyCode,
    paidByUserId,
    splits,
    expenseDate,
    isDeleted,
    createdAt,
    updatedAt,
    notes,
  ];
}

/// A group member in a Nearby sync payload.
class NearbyGroupMember extends Equatable {
  const NearbyGroupMember({
    required this.userId,
    required this.displayName,
    this.role = 'member',
    required this.joinedAt,
  });

  factory NearbyGroupMember.fromJson(Map<String, dynamic> json) {
    return NearbyGroupMember(
      userId: json['userId'] as String,
      displayName: json['displayName'] as String,
      role: json['role'] as String? ?? 'member',
      joinedAt: DateTime.parse(json['joinedAt'] as String),
    );
  }

  final String userId;
  final String displayName;
  final String role;
  final DateTime joinedAt;

  Map<String, dynamic> toJson() => {
    'userId': userId,
    'displayName': displayName,
    'role': role,
    'joinedAt': joinedAt.toIso8601String(),
  };

  @override
  List<Object?> get props => [userId, displayName, role, joinedAt];
}

/// Envelope representing a complete offline group ledger snapshot.
class NearbySyncPayload extends Equatable {
  NearbySyncPayload({
    required this.groupId,
    required this.groupName,
    this.currencyCode = 'INR',
    required this.members,
    required this.expenses,
    required this.exportedAt,
    String? checksum,
  }) : checksum = checksum ?? _computeChecksum(groupId, expenses, members);

  factory NearbySyncPayload.fromJson(Map<String, dynamic> json) {
    final groupId = json['groupId'] as String;
    final expenses = (json['expenses'] as List<dynamic>)
        .map((e) => NearbySharedExpense.fromJson(e as Map<String, dynamic>))
        .toList();
    final members = (json['members'] as List<dynamic>)
        .map((m) => NearbyGroupMember.fromJson(m as Map<String, dynamic>))
        .toList();

    return NearbySyncPayload(
      groupId: groupId,
      groupName: json['groupName'] as String,
      currencyCode: json['currencyCode'] as String? ?? 'INR',
      members: members,
      expenses: expenses,
      exportedAt: DateTime.parse(json['exportedAt'] as String),
      checksum: json['checksum'] as String?,
    );
  }

  final String groupId;
  final String groupName;
  final String currencyCode;
  final List<NearbyGroupMember> members;
  final List<NearbySharedExpense> expenses;
  final DateTime exportedAt;
  final String checksum;

  static String _computeChecksum(
    String groupId,
    List<NearbySharedExpense> expenses,
    List<NearbyGroupMember> members,
  ) {
    final content = StringBuffer()..write('$groupId:');
    for (final m in members) {
      content.write('${m.userId}:${m.displayName};');
    }
    for (final e in expenses) {
      content.write('${e.id}:${e.totalAmountCents}:${e.isDeleted};');
    }
    return sha256.convert(utf8.encode(content.toString())).toString();
  }

  bool get isValidChecksum =>
      checksum == _computeChecksum(groupId, expenses, members);

  Map<String, dynamic> toJson() => {
    'groupId': groupId,
    'groupName': groupName,
    'currencyCode': currencyCode,
    'members': members.map((m) => m.toJson()).toList(),
    'expenses': expenses.map((e) => e.toJson()).toList(),
    'exportedAt': exportedAt.toIso8601String(),
    'checksum': checksum,
  };

  String serialize() => jsonEncode(toJson());

  @override
  List<Object?> get props => [
    groupId,
    groupName,
    currencyCode,
    members,
    expenses,
    exportedAt,
    checksum,
  ];
}

/// Represents an unresolved conflict between local and incoming expense edits.
class AiroExpenseConflict extends Equatable {
  const AiroExpenseConflict({
    required this.expenseId,
    required this.description,
    required this.localExpense,
    required this.incomingExpense,
    required this.reason,
  });

  final String expenseId;
  final String description;
  final NearbySharedExpense localExpense;
  final NearbySharedExpense incomingExpense;
  final String reason;

  @override
  List<Object?> get props => [
    expenseId,
    description,
    localExpense,
    incomingExpense,
    reason,
  ];
}

/// Result of an offline group merge.
class NearbyMergeResult extends Equatable {
  const NearbyMergeResult({
    required this.groupId,
    required this.mergedMembers,
    required this.mergedExpenses,
    this.conflicts = const [],
    required this.newExpensesCount,
    required this.updatedExpensesCount,
  });

  final String groupId;
  final List<NearbyGroupMember> mergedMembers;
  final List<NearbySharedExpense> mergedExpenses;
  final List<AiroExpenseConflict> conflicts;
  final int newExpensesCount;
  final int updatedExpensesCount;

  bool get hasConflicts => conflicts.isNotEmpty;

  @override
  List<Object?> get props => [
    groupId,
    mergedMembers,
    mergedExpenses,
    conflicts,
    newExpensesCount,
    updatedExpensesCount,
  ];
}
