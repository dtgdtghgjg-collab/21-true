import 'package:sqflite/sqflite.dart';

/// Capture inside an explicit user-action transaction, immediately before
/// the domain mutation. Never use as a trigger from a progress read.
class AwardReceiptCheckpoint {
  const AwardReceiptCheckpoint(this.cycleId, this.lastLedgerId);
  final int cycleId;
  final int lastLedgerId;
}

/// Signed amounts actually persisted by the action's reconciliation, before
/// the caller commits. The UI must wait for a successful commit to play sound.
class AwardReceipt {
  const AwardReceipt({
    required this.cycleId,
    required this.sourceXp,
    required this.sourcePesetas,
    required this.transactionXp,
    required this.transactionPesetas,
    required this.scopeXp,
    required this.scopePesetas,
  });

  /// Legacy uses the exact V1 persisted change, not the current rank table.
  const AwardReceipt.legacy({required int xp, required int pesetas})
      : cycleId = null,
        sourceXp = xp,
        sourcePesetas = pesetas,
        transactionXp = xp,
        transactionPesetas = pesetas,
        scopeXp = xp,
        scopePesetas = pesetas;

  final int? cycleId;
  final int sourceXp, sourcePesetas, transactionXp, transactionPesetas;
  final int scopeXp, scopePesetas;

  /// The action source, its kind/day cap group and the whole transaction
  /// must all have positive net earnings for the same asset. An unrelated
  /// expired focus session cannot mask an ordinary award redistribution.
  bool get hasPositiveAward =>
      (sourceXp > 0 && scopeXp > 0 && transactionXp > 0) ||
      (sourcePesetas > 0 && scopePesetas > 0 && transactionPesetas > 0);
}

Future<AwardReceiptCheckpoint?> beginAwardReceiptIn(DatabaseExecutor tx) async {
  try {
    final rows = await tx.rawQuery('''
    SELECT c.id AS cycle_id,
      COALESCE((SELECT max(l.id) FROM reward_ledger l WHERE l.cycle_id=c.id),0) AS ledger_id
    FROM character_cycles c
    WHERE c.status='active' AND c.rule_version='slow_v2'
  ''');
    if (rows.isEmpty) return null;
    final row = rows.single;
    return AwardReceiptCheckpoint(
        row['cycle_id'] as int, row['ledger_id'] as int);
  } catch (_) {
    // An optional audio observation must not block a real action.
    return null;
  }
}

/// Reads ONLY the existing ledger rows added since checkpoint
/// by explicit action source identity. No reconciliation or writes here.
/// Call inside the same transaction, then return the receipt after commit.
Future<AwardReceipt?> readAwardReceiptIn(
    DatabaseExecutor tx, AwardReceiptCheckpoint? checkpoint,
    {required Iterable<int> sourceIds}) async {
  final ids = sourceIds.toSet().toList()..sort();
  if (checkpoint == null || ids.isEmpty) return null;
  try {
    final rows = await tx.rawQuery('''
    WITH selected AS (
      SELECT id,kind,event_day FROM reward_sources
      WHERE cycle_id=? AND id IN (${List.filled(ids.length, '?').join(',')})
    )
    SELECT l.asset, COALESCE(SUM(l.delta),0) AS transaction_delta,
      COALESCE(SUM(CASE WHEN EXISTS(
        SELECT 1 FROM selected a WHERE a.id=l.source_id
      ) THEN l.delta ELSE 0 END),0) AS source_delta,
      COALESCE(SUM(CASE WHEN EXISTS(
        SELECT 1 FROM selected a WHERE a.kind=s.kind AND a.event_day=l.effective_day
      ) THEN l.delta ELSE 0 END),0) AS scope_delta
    FROM reward_ledger l JOIN character_cycles c ON c.id=l.cycle_id
    LEFT JOIN reward_sources s ON s.id=l.source_id
    WHERE c.id=? AND c.status='active' AND c.rule_version='slow_v2'
      AND l.id>? AND l.entry_type='award' AND l.asset IN ('xp','peseta')
    GROUP BY l.asset
  ''', [
      checkpoint.cycleId,
      ...ids,
      checkpoint.cycleId,
      checkpoint.lastLedgerId
    ]);
    final byAsset = {for (final row in rows) row['asset']: row};
    final xp = byAsset['xp'], peseta = byAsset['peseta'];
    return AwardReceipt(
      cycleId: checkpoint.cycleId,
      sourceXp: xp?['source_delta'] as int? ?? 0,
      sourcePesetas: peseta?['source_delta'] as int? ?? 0,
      transactionXp: xp?['transaction_delta'] as int? ?? 0,
      transactionPesetas: peseta?['transaction_delta'] as int? ?? 0,
      scopeXp: xp?['scope_delta'] as int? ?? 0,
      scopePesetas: peseta?['scope_delta'] as int? ?? 0,
    );
  } catch (_) {
    return null;
  }
}

/// Audio is a post-commit effect, never part of a fact transaction.
/// A faulty callback must not report a persisted action as failed.
void notifyCommittedAward(
    AwardReceipt? receipt, void Function(AwardReceipt)? onAward) {
  if (receipt == null || !receipt.hasPositiveAward || onAward == null) return;
  try {
    onAward(receipt);
  } catch (_) {
    // The committed fact remains authoritative even if audio is unavailable.
  }
}
