import 'package:sqflite/sqflite.dart';

import 'journal.dart';
import 'character_cycle_service.dart';
import 'reward_reconciliation.dart';

/// Owner-approved new-cycle prices, independent of the legacy catalog.
enum CycleShopRarity {
  common('Обычный', 1500),
  rare('Редкий', 6000),
  epic('Эпический', 25000),
  legendary('Легендарный', 100000);

  const CycleShopRarity(this.label, this.price);
  final String label;
  final int price;
}

/// Each sale requires an explicitly approved item and rarity. The price
/// cannot be supplied separately from its approved rarity tier.
class CycleShopOffer {
  const CycleShopOffer({required this.title, required this.rarity});
  final String title;
  final CycleShopRarity rarity;
  int get price => rarity.price;
}

// The owner rejected the old assortment; no new item stock is approved yet.
// Previous receipts remain owned by their original character cycles.
const approvedCycleShopOffers = <String, CycleShopOffer>{};

enum CyclePurchaseResult {
  purchased,
  alreadyOwned,
  pricePending,
  insufficient,
  cycleChanged
}

enum CycleRoomResult { saved, notOwned, cycleChanged }

/// Reject stale screens after a character cutover; never mutate a legacy or
/// archived character with a slow-cycle API.
Future<bool> _isActiveSlowCycle(DatabaseExecutor tx, int cycleId) async {
  final rows = await tx.query('character_cycles',
      columns: ['id'],
      where: "id=? AND status='active' AND rule_version='slow_v2'",
      whereArgs: [cycleId]);
  return rows.isNotEmpty;
}

class CycleShopState {
  const CycleShopState(this.cycleId, this.spendablePesetas, this.purchases);
  final int cycleId, spendablePesetas;
  final List<Map<String, Object?>> purchases;
}

Future<CycleShopState?> readCycleShop(Database db, int expectedCycleId) =>
    db.transaction((tx) async {
      if (!await _isActiveSlowCycle(tx, expectedCycleId)) return null;
      return CycleShopState(
          expectedCycleId,
          await spendablePesetasIn(tx, expectedCycleId),
          await tx.query('cycle_purchases',
              where: 'cycle_id=?',
              whereArgs: [expectedCycleId],
              orderBy: 'purchased_at DESC,item'));
    });

/// Only a compiled, explicit approved offer can be bought. Tests may supply a
/// fixture policy. Never derive a new-cycle price from shopItems (legacy).
Future<CyclePurchaseResult> buyCycleItem(
  Database db, {
  required int expectedCycleId,
  required String itemKey,
  Map<String, CycleShopOffer> approvedOffers = approvedCycleShopOffers,
  DateTime? at,
}) async {
  final offer = approvedOffers[itemKey];
  if (offer == null) return CyclePurchaseResult.pricePending;
  if (offer.title.trim().isEmpty) {
    throw ArgumentError('Invalid approved offer');
  }
  final recorded = at ?? DateTime.now(), day = dayKey(recorded);
  return db.transaction((tx) async {
    if (!await _isActiveSlowCycle(tx, expectedCycleId)) {
      return CyclePurchaseResult.cycleChanged;
    }
    if ((await tx.query('cycle_purchases',
            columns: ['item'],
            where: 'cycle_id=? AND item=?',
            whereArgs: [expectedCycleId, itemKey]))
        .isNotEmpty) {
      return CyclePurchaseResult.alreadyOwned;
    }
    // Settle matured rewards and corrections before evaluating spendable P.
    await reconcileRewards(tx, at: recorded);
    final grantKey = 'purchase/$expectedCycleId/$itemKey';
    if ((await tx.query('reward_ledger',
            columns: ['id'],
            where: "cycle_id=? AND entry_type='purchase' AND grant_key=?",
            whereArgs: [expectedCycleId, grantKey]))
        .isNotEmpty) {
      throw StateError('Purchase debit already exists without receipt');
    }
    final spendable = await spendablePesetasIn(tx, expectedCycleId);
    if (spendable < offer.price) return CyclePurchaseResult.insufficient;
    await tx.insert('cycle_purchases', {
      'cycle_id': expectedCycleId,
      'item': itemKey,
      'day': day,
      'price': offer.price,
      'purchased_at': recorded.millisecondsSinceEpoch
    });
    // Immutable debit; reconciliation owns awards only and cannot remove a
    // purchased item if corrected past earnings create a deficit.
    await tx.insert('reward_ledger', {
      'cycle_id': expectedCycleId,
      'grant_key': grantKey,
      'source_id': null,
      'effective_day': day,
      'recorded_at': recorded.millisecondsSinceEpoch,
      'asset': 'peseta',
      'target_tag_id': null,
      'delta': -offer.price,
      'entry_type': 'purchase',
      'reason': offer.title
    });
    return CyclePurchaseResult.purchased;
  });
}

/// Ownership comes from the authoritative current-cycle snapshot within the
/// same transaction, NOT a stale UI list or archived inventory.
typedef CycleOwnershipReader = Future<Set<String>> Function(
    DatabaseExecutor tx, int cycleId);

Future<Set<String>> readOwnedCycleKeys(
        DatabaseExecutor tx, int cycleId) async =>
    (await readCycleSnapshotIn(tx, cycleId))
        .inventory
        .map((item) => item.itemKey)
        .toSet();

Future<CharacterSnapshot?> readActiveCycleSnapshot(
        Database db, int expectedCycleId) =>
    db.transaction((tx) async {
      if (!await _isActiveSlowCycle(tx, expectedCycleId)) return null;
      await reconcileRewards(tx);
      return readCycleSnapshotIn(tx, expectedCycleId);
    });

class CycleShelfState {
  const CycleShelfState(
      {required this.cycleId,
      required this.storedItemKey,
      required this.ownedItemKeys});
  final int cycleId;
  final String? storedItemKey;
  final Set<String> ownedItemKeys;
  String? get displayedItemKey =>
      ownedItemKeys.contains(storedItemKey) ? storedItemKey : null;
  bool get hasUnavailableSelection =>
      storedItemKey != null && displayedItemKey == null;
}

Future<CycleShelfState?> readCycleShelf(Database db, int expectedCycleId,
        {CycleOwnershipReader readOwned = readOwnedCycleKeys}) =>
    db.transaction((tx) async {
      if (!await _isActiveSlowCycle(tx, expectedCycleId)) return null;
      final owned = await readOwned(tx, expectedCycleId);
      final row = (await tx.query('cycle_room',
              where: 'cycle_id=? AND slot=1', whereArgs: [expectedCycleId]))
          .singleOrNull;
      return CycleShelfState(
          cycleId: expectedCycleId,
          storedItemKey: row?['item'] as String?,
          ownedItemKeys: owned);
    });

// Slot 1 is the only existing shelf UX. The bigger room/catalog is still a
// Stage 5 decision, so do not expose invented additional slots.
Future<CycleRoomResult> setCycleShelf(
  Database db, {
  required int expectedCycleId,
  required String? itemKey,
  CycleOwnershipReader readOwned = readOwnedCycleKeys,
}) =>
    db.transaction((tx) async {
      if (!await _isActiveSlowCycle(tx, expectedCycleId)) {
        return CycleRoomResult.cycleChanged;
      }
      if (itemKey == null) {
        // An explicit clear affects the active shelf only, not purchase history,
        // other cycles, or archives.
        await tx.delete('cycle_room',
            where: 'cycle_id=? AND slot=1', whereArgs: [expectedCycleId]);
        return CycleRoomResult.saved;
      }
      await reconcileRewards(tx);
      final owned = await readOwned(tx, expectedCycleId);
      if (!owned.contains(itemKey)) return CycleRoomResult.notOwned;
      await tx.insert('cycle_room',
          {'cycle_id': expectedCycleId, 'slot': 1, 'item': itemKey},
          conflictAlgorithm: ConflictAlgorithm.replace);
      return CycleRoomResult.saved;
    });
