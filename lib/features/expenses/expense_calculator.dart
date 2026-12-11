class ExpenseAllocation {
  const ExpenseAllocation({required this.userId, required this.amountCents});

  final String userId;
  final int amountCents;
}

class ExpenseRecord {
  const ExpenseRecord({
    required this.paidBy,
    required this.amountCents,
    required this.allocations,
  });

  final String paidBy;
  final int amountCents;
  final List<ExpenseAllocation> allocations;
}

class SettlementRecord {
  const SettlementRecord({
    required this.payerId,
    required this.recipientId,
    required this.amountCents,
    required this.status,
  });

  final String payerId;
  final String recipientId;
  final int amountCents;
  final String status;
}

class SettlementPayment {
  const SettlementPayment({
    required this.payerId,
    required this.recipientId,
    required this.amountCents,
  });

  final String payerId;
  final String recipientId;
  final int amountCents;
}

class MemberBalance {
  const MemberBalance({
    required this.paidCents,
    required this.assignedCents,
    this.settledOutCents = 0,
    this.settledInCents = 0,
  });

  final int paidCents;
  final int assignedCents;
  final int settledOutCents;
  final int settledInCents;

  int get balanceCents =>
      paidCents - assignedCents + settledOutCents - settledInCents;
}

class ExpenseCalculator {
  const ExpenseCalculator._();

  static List<ExpenseAllocation> splitEqually(
    int amountCents,
    List<String> selectedUserIds,
  ) {
    if (amountCents <= 0) {
      throw ArgumentError.value(amountCents, 'amountCents', 'Must be positive');
    }
    if (selectedUserIds.isEmpty ||
        selectedUserIds.toSet().length != selectedUserIds.length) {
      throw ArgumentError.value(
        selectedUserIds,
        'selectedUserIds',
        'Select at least one unique participant',
      );
    }

    final quotient = amountCents ~/ selectedUserIds.length;
    final remainder = amountCents % selectedUserIds.length;
    return List.generate(
      selectedUserIds.length,
      (index) => ExpenseAllocation(
        userId: selectedUserIds[index],
        amountCents: quotient + (index < remainder ? 1 : 0),
      ),
      growable: false,
    );
  }

  static List<ExpenseAllocation> validateCustomSplit({
    required int amountCents,
    required Map<String, int> amountsByUser,
  }) {
    if (amountCents <= 0 || amountsByUser.isEmpty) {
      throw ArgumentError('The amount and participant list must be positive.');
    }
    if (amountsByUser.values.any((amount) => amount < 0)) {
      throw ArgumentError('Participant amounts cannot be negative.');
    }
    final sum = amountsByUser.values.fold<int>(
      0,
      (total, value) => total + value,
    );
    if (sum != amountCents) {
      throw StateError('The split must equal the expense total.');
    }
    return amountsByUser.entries
        .map(
          (entry) =>
              ExpenseAllocation(userId: entry.key, amountCents: entry.value),
        )
        .toList(growable: false);
  }

  static Map<String, MemberBalance> calculateBalances({
    required Iterable<String> memberIds,
    required Iterable<ExpenseRecord> expenses,
    Iterable<SettlementRecord> settlements = const [],
  }) {
    final totals = {
      for (final id in memberIds) id: [0, 0, 0, 0],
    };
    for (final expense in expenses) {
      if (expense.amountCents <= 0 || !totals.containsKey(expense.paidBy)) {
        throw FormatException('Expense contains an invalid payer or total.');
      }
      final assigned = expense.allocations.fold<int>(
        0,
        (sum, allocation) => sum + allocation.amountCents,
      );
      if (assigned != expense.amountCents ||
          expense.allocations.any(
            (allocation) =>
                allocation.amountCents < 0 ||
                !totals.containsKey(allocation.userId),
          )) {
        throw FormatException('Expense contains an invalid split.');
      }
      totals[expense.paidBy]![0] += expense.amountCents;
      for (final allocation in expense.allocations) {
        totals[allocation.userId]![1] += allocation.amountCents;
      }
    }
    for (final settlement in settlements) {
      if (settlement.amountCents <= 0 ||
          settlement.payerId == settlement.recipientId ||
          !totals.containsKey(settlement.payerId) ||
          !totals.containsKey(settlement.recipientId)) {
        throw FormatException('Settlement contains an invalid payer or total.');
      }
      if (settlement.status == 'pending' ||
          settlement.status == 'payment_received' ||
          settlement.status == 'transferred') {
        totals[settlement.payerId]![2] += settlement.amountCents;
        totals[settlement.recipientId]![3] += settlement.amountCents;
      }
    }

    final balances = {
      for (final entry in totals.entries)
        entry.key: MemberBalance(
          paidCents: entry.value[0],
          assignedCents: entry.value[1],
          settledOutCents: entry.value[2],
          settledInCents: entry.value[3],
        ),
    };
    if (balances.values.fold<int>(
          0,
          (sum, balance) => sum + balance.balanceCents,
        ) !=
        0) {
      throw FormatException('The total balance must be zero.');
    }
    return balances;
  }

  static List<SettlementPayment> planSettlements(
    Map<String, MemberBalance> balances,
  ) {
    final creditors = {
      for (final entry in balances.entries)
        if (entry.value.balanceCents > 0) entry.key: entry.value.balanceCents,
    };
    final payments = <SettlementPayment>[];
    for (final entry in balances.entries) {
      var debt = -entry.value.balanceCents;
      if (debt <= 0) continue;
      for (final creditorId in creditors.keys.toList()) {
        final credit = creditors[creditorId]!;
        if (credit <= 0) continue;
        final amount = debt < credit ? debt : credit;
        payments.add(
          SettlementPayment(
            payerId: entry.key,
            recipientId: creditorId,
            amountCents: amount,
          ),
        );
        debt -= amount;
        creditors[creditorId] = credit - amount;
        if (debt == 0) break;
      }
      if (debt != 0) {
        throw FormatException('The settlement plan does not balance.');
      }
    }
    if (creditors.values.any((amount) => amount != 0)) {
      throw FormatException('The settlement plan does not balance.');
    }
    return payments;
  }
}
