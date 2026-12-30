import 'dart:convert';
import 'dart:typed_data';

import 'package:core_app_shell/core_app_shell.dart' show CurrencyFormatter;
import 'package:core_workers/core_workers.dart';
import 'package:feature_coins_core/feature_coins_core.dart'
    show GroupCsvExporter;
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import '../../application/providers/coins_currency_provider.dart';
import '../../application/services/coins_invite_link_service.dart';
import '../../domain/entities/group.dart';
import '../../domain/entities/settlement.dart';
import '../../domain/entities/shared_expense.dart';
import '../../application/providers/group_providers.dart';
import '../../application/providers/settlement_providers.dart';
import '../../application/services/coins_platform_support.dart';
import 'add_split_expense_screen.dart';

/// Group Detail Screen
///
/// Shows group details including:
/// - Group info and members
/// - Expense list
/// - Balance summary
/// - Settlement actions
///
/// Phase: 2 (Split Engine)
/// See: docs/features/coins/UI_WIREFRAMES.md (Screen 6)
typedef GroupItemizedBillSplitOpener =
    Future<void> Function(BuildContext context, WidgetRef ref, String groupId);

typedef GroupInviteShareHandler =
    Future<void> Function(BuildContext context, WidgetRef ref, Group group);

class GroupDetailScreen extends ConsumerWidget {
  const GroupDetailScreen({
    super.key,
    required this.groupId,
    this.openItemizedBillSplit,
    this.shareGroupInvite,
  });

  final String groupId;

  /// When null, the "Upload bill" OCR path is hidden (standalone Airo Coin).
  final GroupItemizedBillSplitOpener? openItemizedBillSplit;

  /// When null, invites share locally without cloud sign-in.
  final GroupInviteShareHandler? shareGroupInvite;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!CoinsPlatformSupport.groupsAvailable()) {
      return Scaffold(
        appBar: AppBar(title: const Text('Groups')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Group expense splitting is available on mobile and desktop. Web support needs a non-SQLite storage backend.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    final groupAsync = ref.watch(groupByIdProvider(groupId));
    return groupAsync.when(
      loading: () => Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => Scaffold(
        appBar: AppBar(),
        body: Center(child: Text('Error: $error')),
      ),
      data: (group) {
        if (group == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: Text('Group not found')),
          );
        }

        return DefaultTabController(
          length: 3,
          child: Scaffold(
            appBar: AppBar(
              title: Text(group.name),
              actions: [
                IconButton(
                  icon: const Icon(Icons.ios_share_outlined),
                  tooltip: 'Share invite',
                  onPressed: () =>
                      _shareGroupInvite(context, ref, group, shareGroupInvite),
                ),
                IconButton(
                  icon: const Icon(Icons.person_add_outlined),
                  onPressed: () {
                    _showAddMemberDialog(context, ref, groupId);
                  },
                ),
                PopupMenuButton<_GroupMenuAction>(
                  key: const ValueKey('group_menu_button'),
                  tooltip: 'Group options',
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                      value: _GroupMenuAction.edit,
                      child: Text('Edit group'),
                    ),
                    PopupMenuItem(
                      value: _GroupMenuAction.export,
                      child: Text('Export as spreadsheet'),
                    ),
                    PopupMenuItem(
                      value: _GroupMenuAction.archive,
                      child: Text('Archive group'),
                    ),
                  ],
                  onSelected: (action) => switch (action) {
                    _GroupMenuAction.edit => _editGroup(context, group),
                    _GroupMenuAction.export => _exportGroup(
                      context,
                      ref,
                      group,
                    ),
                    _GroupMenuAction.archive => _archiveGroup(
                      context,
                      ref,
                      group,
                    ),
                  },
                ),
              ],
              bottom: const TabBar(
                tabs: [
                  Tab(text: 'Expenses'),
                  Tab(text: 'Balances'),
                  Tab(text: 'Members'),
                ],
              ),
            ),
            body: TabBarView(
              children: [
                // Expenses Tab
                _ExpensesTab(groupId: groupId),

                // Balances Tab
                _BalancesTab(groupId: groupId),

                // Members Tab
                _MembersTab(groupId: groupId),
              ],
            ),
            floatingActionButton: FloatingActionButton.extended(
              onPressed: () => _showAddExpenseActions(
                context,
                ref,
                groupId,
                openItemizedBillSplit,
              ),
              icon: const Icon(Icons.add),
              label: const Text('Add Expense'),
            ),
          ),
        );
      },
    );
  }

  Future<void> _editGroup(BuildContext context, Group group) =>
      showDialog<void>(
        context: context,
        builder: (_) => _EditGroupDialog(group: group),
      );

  Future<void> _exportGroup(
    BuildContext context,
    WidgetRef ref,
    Group group,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final expenses = await ref.read(groupExpensesProvider(group.id).future);
      final settlements = await ref.read(
        groupSettlementsProvider(group.id).future,
      );
      final members = await ref.read(groupMembersProvider(group.id).future);
      if (expenses.isEmpty && settlements.isEmpty) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Nothing to export yet')),
        );
        return;
      }
      final names = {for (final m in members) m.userId: m.displayName};
      final bytes = await _encodeCsv(expenses, settlements, names);
      final fileName =
          '${group.name.replaceAll(RegExp(r'[^\w\- ]'), '').trim()} expenses.csv';
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(bytes, mimeType: 'text/csv', name: fileName)],
          fileNameOverrides: [fileName.trim()],
          subject: '${group.name} expenses',
        ),
      );
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not export the group: $error')),
      );
    }
  }

  /// Static so the isolate closure captures only the rows.
  static Future<Uint8List> _encodeCsv(
    List<SharedExpense> expenses,
    List<Settlement> settlements,
    Map<String, String> names,
  ) => runOffMain(
    // The byte order mark makes Excel read names and currency as UTF-8.
    () => utf8.encode(
      '\uFEFF${const GroupCsvExporter().export(expenses: expenses, settlements: settlements, namesByUserId: names)}',
    ),
  );

  Future<void> _archiveGroup(
    BuildContext context,
    WidgetRef ref,
    Group group,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final repository = ref.read(groupRepositoryProvider);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Archive ${group.name}?'),
        content: const Text(
          'It leaves your groups list and your balances on this phone. '
          'Its expenses are kept, and other members are not affected.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Archive'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final result = await repository.archive(group.id);
    if (result.error != null) {
      messenger.showSnackBar(SnackBar(content: Text(result.error!)));
      return;
    }
    if (navigator.mounted && navigator.canPop()) navigator.pop();
    messenger.showSnackBar(
      SnackBar(
        content: Text('${group.name} archived'),
        persist: false,
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => repository.update(group),
        ),
      ),
    );
  }

  Future<void> _shareGroupInvite(
    BuildContext context,
    WidgetRef ref,
    Group group,
    GroupInviteShareHandler? shareHandler,
  ) async {
    if (shareHandler != null) {
      await shareHandler(context, ref, group);
      return;
    }

    var inviteCode = group.inviteCode;
    if (inviteCode == null || inviteCode.isEmpty) {
      final result = await ref
          .read(groupRepositoryProvider)
          .generateInviteCode(group.id);
      if (!context.mounted) return;
      if (result.error != null || result.data == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(result.error ?? 'Could not create invite')),
        );
        return;
      }
      inviteCode = result.data!;
    }

    final link = const CoinsInviteLinkService().buildInviteLink(
      groupId: group.id,
      inviteCode: inviteCode,
      ownerUserId: 'local_user',
      cloudMode: false,
    );
    await SharePlus.instance.share(
      ShareParams(
        text: 'Join ${group.name} on Airo Coin: $link',
        subject: 'Airo Coin group invite',
      ),
    );
  }

  void _showAddExpenseActions(
    BuildContext context,
    WidgetRef ref,
    String groupId,
    GroupItemizedBillSplitOpener? openItemizedBillSplit,
  ) {
    if (openItemizedBillSplit == null) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => AddSplitExpenseScreen(groupId: groupId),
        ),
      );
      return;
    }

    showAiroGlassSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Add manually'),
              subtitle: const Text('Enter amount and split equally'),
              onTap: () {
                Navigator.pop(sheetContext);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => AddSplitExpenseScreen(groupId: groupId),
                  ),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.receipt_long_outlined),
              title: const Text('Upload bill'),
              subtitle: const Text('Scan items, assign owners, save split'),
              onTap: () {
                Navigator.pop(sheetContext);
                openItemizedBillSplit(context, ref, groupId);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showAddMemberDialog(
    BuildContext context,
    WidgetRef ref,
    String groupId,
  ) {
    final nameController = TextEditingController();
    final dialog = showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Add Member'),
        content: TextField(
          key: const ValueKey('add_member_name_field'),
          controller: nameController,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Member name',
            hintText: 'Rahul',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              await ref
                  .read(addMemberProvider.notifier)
                  .addMemberFromInput(
                    groupId: groupId,
                    displayName: nameController.text,
                  );
              if (!context.mounted || !dialogContext.mounted) return;
              final state = ref.read(addMemberProvider);
              state.whenOrNull(
                data: (_) => Navigator.pop(dialogContext),
                error: (error, _) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text(error.toString())));
                },
              );
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
    dialog.whenComplete(nameController.dispose);
  }
}

enum _GroupMenuAction { edit, export, archive }

class _EditGroupDialog extends ConsumerStatefulWidget {
  const _EditGroupDialog({required this.group});

  final Group group;

  @override
  ConsumerState<_EditGroupDialog> createState() => _EditGroupDialogState();
}

class _EditGroupDialogState extends ConsumerState<_EditGroupDialog> {
  late final _name = TextEditingController(text: widget.group.name);
  late final _description = TextEditingController(
    text: widget.group.description,
  );
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a name');
      return;
    }
    final result = await ref
        .read(groupRepositoryProvider)
        .update(
          widget.group.copyWith(
            name: name,
            description: _description.text.trim(),
          ),
        );
    if (!mounted) return;
    if (result.error != null) {
      setState(() => _error = result.error);
      return;
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edit group'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const ValueKey('edit_group_name_field'),
            controller: _name,
            decoration: InputDecoration(
              labelText: 'Group name',
              errorText: _error,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _description,
            decoration: const InputDecoration(
              labelText: 'Description (optional)',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}

class _ExpensesTab extends ConsumerWidget {
  final String groupId;
  const _ExpensesTab({required this.groupId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final expensesAsync = ref.watch(groupExpensesProvider(groupId));
    final membersAsync = ref.watch(groupMembersProvider(groupId));

    return expensesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(child: Text('Error: $error')),
      data: (expenses) {
        if (expenses.isEmpty) {
          return const Center(
            child: Text('No expenses yet.\nAdd your first expense!'),
          );
        }
        final namesByUserId = membersAsync.maybeWhen(
          data: (members) => {
            for (final member in members) member.userId: member.displayName,
          },
          orElse: () => const <String, String>{},
        );
        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: expenses.length,
          itemBuilder: (context, index) {
            final expense = expenses[index];
            return _ExpenseListTile(
              expense: expense,
              namesByUserId: namesByUserId,
            );
          },
        );
      },
    );
  }
}

class _ExpenseListTile extends ConsumerWidget {
  final SharedExpense expense;
  final Map<String, String> namesByUserId;

  const _ExpenseListTile({required this.expense, required this.namesByUserId});

  String _nameOf(String userId) => namesByUserId[userId] ?? userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final formatter = ref.watch(coinsCurrencyFormatterProvider);
    return ListTile(
      leading: CircleAvatar(
        child: Text(expense.description.substring(0, 1).toUpperCase()),
      ),
      title: Text(expense.description),
      subtitle: Text('Paid by ${_nameOf(expense.paidByUserId)}'),
      trailing: Text(
        formatter.formatCents(expense.totalAmountCents),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      onTap: () => _showDetails(context, formatter),
    );
  }

  void _showDetails(BuildContext context, CurrencyFormatter formatter) {
    final notes = expense.notes?.trim() ?? '';
    showAiroGlassSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        final textTheme = Theme.of(context).textTheme;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(expense.description, style: textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(
                  formatter.formatCents(expense.totalAmountCents),
                  style: textTheme.headlineSmall,
                ),
                const SizedBox(height: 4),
                Text(
                  'Paid by ${_nameOf(expense.paidByUserId)} on '
                  '${MaterialLocalizations.of(context).formatMediumDate(expense.expenseDate)}',
                ),
                const SizedBox(height: 16),
                Text(
                  expense.splitType.displayName,
                  style: textTheme.titleSmall,
                ),
                for (final split in expense.splits)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(_nameOf(split.userId)),
                    trailing: Text(formatter.formatCents(split.amountCents)),
                  ),
                if (notes.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('Notes', style: textTheme.titleSmall),
                  const SizedBox(height: 4),
                  Text(notes),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _BalancesTab extends ConsumerWidget {
  final String groupId;
  const _BalancesTab({required this.groupId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final balancesAsync = ref.watch(groupBalanceSummaryProvider(groupId));
    final membersAsync = ref.watch(groupMembersProvider(groupId));
    final settlementsAsync = ref.watch(groupSettlementsProvider(groupId));
    final formatter = ref.watch(coinsCurrencyFormatterProvider);

    return balancesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(child: Text('Error: $error')),
      data: (summary) {
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Group Summary',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Total expenses: ${formatter.formatCents(summary.totalExpensesCents)}',
                    ),
                    Text(
                      'Total settled: ${formatter.formatCents(summary.totalSettlementsCents)}',
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Simplified Debts',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            membersAsync.when(
              loading: () => const CircularProgressIndicator(),
              error: (error, _) => Text('Error loading members: $error'),
              data: (members) {
                if (summary.simplifiedDebts.isEmpty) {
                  return const Text('All debts settled!');
                }
                final namesByUserId = {
                  for (final member in members)
                    member.userId: member.displayName,
                };
                return Column(
                  children: summary.simplifiedDebts
                      .map(
                        (debt) => _DebtTile(
                          groupId: groupId,
                          fromName:
                              namesByUserId[debt.fromUserId] ?? debt.fromUserId,
                          toName: namesByUserId[debt.toUserId] ?? debt.toUserId,
                          fromUserId: debt.fromUserId,
                          toUserId: debt.toUserId,
                          amountCents: debt.amountCents,
                          currencyCode: debt.currencyCode,
                          amountLabel: formatter.formatCents(debt.amountCents),
                        ),
                      )
                      .toList(),
                );
              },
            ),
            const SizedBox(height: 24),
            Text(
              'Settlement History',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            settlementsAsync.when(
              loading: () => const CircularProgressIndicator(),
              error: (error, _) => Text('Error loading settlements: $error'),
              data: (settlements) {
                final completedSettlements = settlements
                    .where((settlement) => settlement.isCompleted)
                    .toList();
                if (completedSettlements.isEmpty) {
                  return const Text('No settlements yet.');
                }

                return membersAsync.when(
                  loading: () => const CircularProgressIndicator(),
                  error: (error, _) => Text('Error loading members: $error'),
                  data: (members) {
                    final namesByUserId = {
                      for (final member in members)
                        member.userId: member.displayName,
                    };
                    return Column(
                      children: completedSettlements
                          .map(
                            (settlement) => _SettlementTile(
                              fromName:
                                  namesByUserId[settlement.fromUserId] ??
                                  settlement.fromUserId,
                              toName:
                                  namesByUserId[settlement.toUserId] ??
                                  settlement.toUserId,
                              amountLabel: formatter.formatCents(
                                settlement.amountCents,
                              ),
                              paymentMethod:
                                  settlement.paymentMethod.displayName,
                            ),
                          )
                          .toList(),
                    );
                  },
                );
              },
            ),
          ],
        );
      },
    );
  }
}

class _DebtTile extends ConsumerWidget {
  final String groupId;
  final String fromName;
  final String toName;
  final String fromUserId;
  final String toUserId;
  final int amountCents;
  final String currencyCode;
  final String amountLabel;

  const _DebtTile({
    required this.groupId,
    required this.fromName,
    required this.toName,
    required this.fromUserId,
    required this.toUserId,
    required this.amountCents,
    required this.currencyCode,
    required this.amountLabel,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text('$fromName owes $toName'),
      subtitle: Text(amountLabel),
      trailing: FilledButton(
        onPressed: () async {
          final now = DateTime.now();
          await ref
              .read(recordSettlementProvider.notifier)
              .recordSettlement(
                Settlement(
                  id: 'settlement_${now.microsecondsSinceEpoch}',
                  groupId: groupId,
                  fromUserId: fromUserId,
                  toUserId: toUserId,
                  amountCents: amountCents,
                  currencyCode: currencyCode,
                  status: SettlementStatus.completed,
                  settlementDate: now,
                  createdAt: now,
                ),
              );
          if (!context.mounted) return;
          final state = ref.read(recordSettlementProvider);
          if (state.hasError) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(state.error.toString())));
            return;
          }
          ref.invalidate(groupSettlementsProvider(groupId));
          ref.invalidate(groupBalanceSummaryProvider(groupId));
        },
        child: const Text('Settle'),
      ),
    );
  }
}

class _SettlementTile extends StatelessWidget {
  final String fromName;
  final String toName;
  final String amountLabel;
  final String paymentMethod;

  const _SettlementTile({
    required this.fromName,
    required this.toName,
    required this.amountLabel,
    required this.paymentMethod,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.check_circle_outline),
      title: Text('$fromName paid $toName'),
      subtitle: Text(paymentMethod),
      trailing: Text(
        amountLabel,
        style: Theme.of(context).textTheme.titleMedium,
      ),
    );
  }
}

class _MembersTab extends ConsumerWidget {
  final String groupId;
  const _MembersTab({required this.groupId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final membersAsync = ref.watch(groupMembersProvider(groupId));

    return membersAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(child: Text('Error: $error')),
      data: (members) {
        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: members.length,
          itemBuilder: (context, index) {
            final member = members[index];
            return ListTile(
              leading: CircleAvatar(
                backgroundImage: member.avatarUrl != null
                    ? NetworkImage(member.avatarUrl!)
                    : null,
                child: member.avatarUrl == null
                    ? Text(member.displayName.substring(0, 1).toUpperCase())
                    : null,
              ),
              title: Text(member.displayName),
              subtitle: Text(member.role.name),
              trailing: member.role.name == 'admin'
                  ? const Chip(label: Text('Admin'))
                  : null,
            );
          },
        );
      },
    );
  }
}
