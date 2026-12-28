// Pure, deterministic rules for the new character cycle.
// The ledger assigns a cycle and a rules version before using this calculator.

enum RewardMode { rank, manual }

const int maxManualReward = 300;

const rankRewards = <String, int>{
  'F': 5,
  'E': 10,
  'D': 20,
  'C': 35,
  'B': 50,
  'A': 75,
  'S': 100,
  'SS': 150,
  'SSS': 220,
  'R': 300,
};

int rankReward(String rank) =>
    rankRewards[rank] ?? (throw ArgumentError.value(rank, 'rank'));

int baseReward(String rank, {int? manualXp}) {
  final standard = rankReward(rank);
  if (manualXp == null) return standard;
  if (manualXp < 0 || manualXp > maxManualReward) {
    throw RangeError.range(manualXp, 0, maxManualReward, 'manualXp');
  }
  return manualXp;
}

// Legacy records did not distinguish an override equal to the old default.
RewardMode inferLegacyRewardMode(String rank, int legacyReward) {
  rankReward(rank);
  _nonNegative(legacyReward, 'legacyReward');
  return legacyReward == rankRewards.keys.toList().indexOf(rank) + 1
      ? RewardMode.rank
      : RewardMode.manual;
}

int _nonNegative(int value, String name) {
  if (value < 0) throw ArgumentError.value(value, name);
  return value;
}

int _checked(BigInt value) {
  final result = value.toInt();
  if (BigInt.from(result) != value) {
    throw RangeError('Reward exceeds int range');
  }
  return result;
}

DateTime _day(String value) {
  final parsed = DateTime.tryParse('${value}T00:00:00Z');
  if (value.length != 10 ||
      parsed == null ||
      parsed.toIso8601String().split('T').first != value) {
    throw ArgumentError.value(value, 'day');
  }
  return parsed;
}

String _dayKey(DateTime date) => date.toIso8601String().split('T').first;

String normalizeRewardFamily(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll('ё', 'е')
    .replaceAll(RegExp(r'\s+'), ' ');

BigInt _xpAtLevel(int level) {
  if (level < 1) throw ArgumentError.value(level, 'level');
  final n = BigInt.from(level - 1);
  return BigInt.from(200) * n + BigInt.from(20) * n * (n - BigInt.one);
}

int xpAtLevel(int level) => _checked(_xpAtLevel(level));

int xpForNextLevel(int level) {
  if (level < 1) throw ArgumentError.value(level, 'level');
  return _checked(BigInt.from(200) + BigInt.from(40) * BigInt.from(level - 1));
}

int levelForXp(int xp) {
  final total = BigInt.from(_nonNegative(xp, 'xp'));
  var low = 1, high = 2;
  while (_xpAtLevel(high) <= total) {
    low = high;
    high *= 2;
  }
  while (low + 1 < high) {
    final mid = low + (high - low) ~/ 2;
    if (_xpAtLevel(mid) <= total) {
      low = mid;
    } else {
      high = mid;
    }
  }
  return low;
}

String rankForLevel(int level) {
  if (level < 1) throw ArgumentError.value(level, 'level');
  return rankRewards.keys.elementAt(((level - 1) ~/ 5).clamp(0, 9));
}

const skillThresholds = [100, 400, 1200, 3000];
const traitXpPerPoint = 200;
const traitDailyCap = 50;

int skillTierV2(int xp) {
  _nonNegative(xp, 'xp');
  return skillThresholds.where((threshold) => xp >= threshold).length;
}

int traitScoreV2(int baseline, int earnedProfileXp) {
  if (baseline < 0 || baseline > 100) {
    throw ArgumentError.value(baseline, 'baseline');
  }
  return (baseline +
          _nonNegative(earnedProfileXp, 'earnedProfileXp') ~/ traitXpPerPoint)
      .clamp(0, 100);
}

typedef RewardAmounts = ({int xp, int pesetas, int isotret});

RewardAmounts xpReward(int xp) {
  _nonNegative(xp, 'xp');
  return (
    xp: xp,
    pesetas: _checked(BigInt.from(xp) * BigInt.from(5)),
    isotret: 0
  );
}

// Explicitly authorized event rewards have no implicit boss/season defaults.
RewardAmounts authorizedReward({
  required int xp,
  required int pesetas,
  required int isotret,
}) =>
    (
      xp: _nonNegative(xp, 'xp'),
      pesetas: _nonNegative(pesetas, 'pesetas'),
      isotret: _nonNegative(isotret, 'isotret'),
    );

RewardAmounts rewardDelta(RewardAmounts previous, RewardAmounts desired) => (
      xp: _checked(BigInt.from(desired.xp) - BigInt.from(previous.xp)),
      pesetas: _checked(
          BigInt.from(desired.pesetas) - BigInt.from(previous.pesetas)),
      isotret: _checked(
          BigInt.from(desired.isotret) - BigInt.from(previous.isotret)),
    );

int signedBalance(Iterable<int> amounts) => _checked(amounts.fold<BigInt>(
    BigInt.zero, (sum, amount) => sum + BigInt.from(amount)));

int spendablePesetas(int signed) => signed < 0 ? 0 : signed;

int pesetaDeficit(int signed) =>
    signed >= 0 ? 0 : _checked(-BigInt.from(signed));

enum RewardTagKind { trait, skill }

class RewardTag {
  const RewardTag(this.id, this.kind, {this.weight = 1});
  final int id;
  final RewardTagKind kind;
  final int weight;
}

class ProfileRewardAllocation {
  const ProfileRewardAllocation({
    required this.tagId,
    required this.kind,
    required this.allocatedXp,
    required this.xp,
  });

  final int tagId;
  final RewardTagKind kind;
  // Allocation from the common pool before the daily trait cap.
  final int allocatedXp;
  final int xp;
}

int _tagOrder(RewardTag a, RewardTag b) {
  final id = a.id.compareTo(b.id);
  return id != 0 ? id : a.kind.index.compareTo(b.kind.index);
}

// Distribute the common pool exactly. Repeated identical tags do not get extra
// weight; largest remainders use immutable tag IDs as a deterministic tie-break.
List<ProfileRewardAllocation> splitProfileXp(
    int xp, Iterable<RewardTag> input) {
  _nonNegative(xp, 'xp');
  final unique = <(RewardTagKind, int), RewardTag>{};
  for (final tag in input) {
    if (tag.weight < 1) throw ArgumentError.value(tag.weight, 'weight');
    final key = (tag.kind, tag.id);
    final previous = unique[key];
    if (previous != null && previous.weight != tag.weight) {
      throw ArgumentError('Conflicting weights for the same tag');
    }
    unique[key] = tag;
  }
  if (unique.isEmpty) return [];
  final tags = unique.values.toList()..sort(_tagOrder);
  final totalWeight = tags.fold<BigInt>(
      BigInt.zero, (sum, tag) => sum + BigInt.from(tag.weight));
  final shares = <(RewardTagKind, int), int>{};
  final remainders = <({RewardTag tag, BigInt remainder})>[];
  var remaining = xp;
  for (final tag in tags) {
    final numerator = BigInt.from(xp) * BigInt.from(tag.weight);
    final amount = _checked(numerator ~/ totalWeight);
    shares[(tag.kind, tag.id)] = amount;
    remaining -= amount;
    remainders.add((tag: tag, remainder: numerator.remainder(totalWeight)));
  }
  remainders.sort((a, b) {
    final remainder = b.remainder.compareTo(a.remainder);
    return remainder != 0 ? remainder : _tagOrder(a.tag, b.tag);
  });
  for (final entry in remainders.take(remaining)) {
    final key = (entry.tag.kind, entry.tag.id);
    shares[key] = shares[key]! + 1;
  }
  return [
    for (final tag in tags)
      ProfileRewardAllocation(
          tagId: tag.id,
          kind: tag.kind,
          allocatedXp: shares[(tag.kind, tag.id)]!,
          xp: shares[(tag.kind, tag.id)]!)
  ];
}

Map<(RewardTagKind, int), int> profileRewardDelta(
    Iterable<ProfileRewardAllocation> previous,
    Iterable<ProfileRewardAllocation> desired) {
  final delta = <(RewardTagKind, int), int>{};
  for (final (allocations, sign) in [(previous, -1), (desired, 1)]) {
    for (final entry in allocations) {
      final key = (entry.kind, entry.tagId);
      delta[key] = (delta[key] ?? 0) + sign * entry.xp;
    }
  }
  return delta..removeWhere((_, xp) => xp == 0);
}

class OrdinaryRewardSource {
  const OrdinaryRewardSource({
    required this.id,
    required this.day,
    required this.family,
    required this.rank,
    this.manualXp,
    this.habit = false,
    this.tags = const [],
  });
  // Stable recognition ID, not a mutable date or entered event time.
  final int id;
  final String day, family, rank;
  final int? manualXp;
  final bool habit;
  final List<RewardTag> tags;
}

class OrdinaryRewardAward {
  const OrdinaryRewardAward({
    required this.sourceId,
    required this.day,
    required this.baseXp,
    required this.repeatIndex,
    required this.streakPercent,
    required this.xp,
    required this.allocations,
  });
  final int sourceId, baseXp, repeatIndex, streakPercent, xp;
  final String day;
  final List<ProfileRewardAllocation> allocations;
  RewardAmounts get reward => xpReward(xp);
  int get pesetas => reward.pesetas;
}

// Quarter factors and both marginal caps are exactly representable in 1/16 XP.
// The streak percentage is applied before flooring the cumulative daily award.
BigInt _cappedTicks(BigInt raw) {
  final first = BigInt.from(150 * 16), second = BigInt.from(250 * 16);
  if (raw <= first) return raw;
  if (raw <= second) return first + (raw - first) ~/ BigInt.two;
  return first +
      (second - first) ~/ BigInt.two +
      (raw - second) ~/ BigInt.from(4);
}

List<OrdinaryRewardAward> calculateOrdinaryRewards(
    Iterable<OrdinaryRewardSource> input) {
  final ids = <int>{};
  final days = <String, List<OrdinaryRewardSource>>{};
  for (final source in input) {
    _day(source.day);
    if (!ids.add(source.id)) throw ArgumentError('Duplicate reward source ID');
    if (normalizeRewardFamily(source.family).isEmpty) {
      throw ArgumentError.value(source.family, 'family');
    }
    baseReward(source.rank, manualXp: source.manualXp);
    (days[source.day] ??= []).add(source);
  }
  final awards = <OrdinaryRewardAward>[];
  DateTime? previousDaily;
  var streak = 0;
  for (final day in days.keys.toList()..sort()) {
    final sources = days[day]!..sort((a, b) => a.id.compareTo(b.id));
    final date = _day(day);
    var streakPercent = 0;
    if (sources.any((source) => !source.habit)) {
      streak =
          previousDaily != null && date.difference(previousDaily).inDays == 1
              ? streak + 1
              : 1;
      previousDaily = date;
      streakPercent = ((streak - 1) * 3).clamp(0, 15);
    }
    final repeats = <String, int>{};
    final traitEarned = <int, int>{};
    var raw = BigInt.zero, awarded = BigInt.zero;
    for (final source in sources) {
      final base = baseReward(source.rank, manualXp: source.manualXp);
      final family = normalizeRewardFamily(source.family);
      final repeat =
          repeats.update(family, (count) => count + 1, ifAbsent: () => 1);
      const repeatTicks = [16, 8, 4, 0];
      raw += BigInt.from(base) *
          BigInt.from(repeatTicks[(repeat - 1).clamp(0, 3)]);
      final cumulative = _cappedTicks(raw) *
          BigInt.from(100 + streakPercent) ~/
          BigInt.from(1600);
      final xp = _checked(cumulative - awarded);
      awarded = cumulative;
      final allocations = <ProfileRewardAllocation>[];
      for (final share in splitProfileXp(xp, source.tags)) {
        var applied = share.xp;
        if (share.kind == RewardTagKind.trait) {
          final used = traitEarned[share.tagId] ?? 0;
          applied = applied.clamp(0, traitDailyCap - used);
          traitEarned[share.tagId] = used + applied;
        }
        allocations.add(ProfileRewardAllocation(
            tagId: share.tagId,
            kind: share.kind,
            allocatedXp: share.allocatedXp,
            xp: applied));
      }
      awards.add(OrdinaryRewardAward(
          sourceId: source.id,
          day: day,
          baseXp: base,
          repeatIndex: repeat,
          streakPercent: streakPercent,
          xp: xp,
          allocations: allocations));
    }
  }
  return awards;
}

class FocusRewardSource {
  const FocusRewardSource({
    required this.id,
    required this.day,
    required this.duration,
  });
  final int id;
  final String day;
  final Duration duration;
}

class FocusRewardAward {
  const FocusRewardAward(this.sourceId, this.day, this.xp);
  final int sourceId, xp;
  final String day;
  RewardAmounts get reward => xpReward(xp);
  int get pesetas => reward.pesetas;
}

int _focusXp(BigInt microseconds) {
  final blocks =
      microseconds ~/ BigInt.from(const Duration(minutes: 25).inMicroseconds);
  return blocks >= BigInt.from(4) ? 20 : blocks.toInt() * 5;
}

List<FocusRewardAward> calculateFocusRewards(
    Iterable<FocusRewardSource> input) {
  final ids = <int>{};
  final days = <String, List<FocusRewardSource>>{};
  for (final source in input) {
    _day(source.day);
    if (!ids.add(source.id)) throw ArgumentError('Duplicate focus source ID');
    if (source.duration.isNegative) {
      throw ArgumentError.value(source.duration, 'duration');
    }
    (days[source.day] ??= []).add(source);
  }
  final awards = <FocusRewardAward>[];
  for (final day in days.keys.toList()..sort()) {
    var duration = BigInt.zero;
    var awarded = 0;
    for (final source in days[day]!..sort((a, b) => a.id.compareTo(b.id))) {
      duration += BigInt.from(source.duration.inMicroseconds);
      final cumulative = _focusXp(duration);
      awards.add(FocusRewardAward(source.id, day, cumulative - awarded));
      awarded = cumulative;
    }
  }
  return awards;
}

enum GoalKind { water, sleep, steps }

class GoalRewardSource {
  const GoalRewardSource({
    required this.kind,
    required this.day,
    required this.reached,
  });
  final GoalKind kind;
  final String day;
  final bool reached;
}

class GoalRewardAward {
  const GoalRewardAward(this.kind, this.day, this.xp);
  final GoalKind kind;
  final String day;
  final int xp;
  RewardAmounts get reward => xpReward(xp);
  int get pesetas => reward.pesetas;
}

List<GoalRewardAward> calculateGoalRewards(Iterable<GoalRewardSource> input) {
  final states = <(String, GoalKind), bool>{};
  for (final source in input) {
    _day(source.day);
    final key = (source.day, source.kind);
    if (states.containsKey(key) && states[key] != source.reached) {
      throw ArgumentError('Conflicting goal snapshots');
    }
    states[key] = source.reached;
  }
  final keys = states.keys.toList()
    ..sort((a, b) {
      final day = a.$1.compareTo(b.$1);
      return day != 0 ? day : a.$2.index.compareTo(b.$2.index);
    });
  return [
    for (final key in keys)
      GoalRewardAward(key.$2, key.$1, states[key]! ? 5 : 0)
  ];
}

class AchievementRewardSource {
  const AchievementRewardSource({
    required this.key,
    required this.day,
    required this.valid,
  });
  final String key, day;
  final bool valid;
}

class IsotretAward {
  const IsotretAward(this.key, this.day);
  final String key, day;
  int get isotret => 1;
  RewardAmounts get reward => (xp: 0, pesetas: 0, isotret: isotret);
}

List<IsotretAward> achievementIsotretRewards(
    Iterable<AchievementRewardSource> input) {
  final dates = <String, String>{};
  for (final source in input) {
    _day(source.day);
    if (source.key.trim().isEmpty) throw ArgumentError.value(source.key, 'key');
    if (!source.valid) continue;
    dates.update(
        source.key, (old) => old.compareTo(source.day) <= 0 ? old : source.day,
        ifAbsent: () => source.day);
  }
  return [
    for (final entry in dates.entries)
      IsotretAward('achievement/${entry.key}', entry.value)
  ]..sort((a, b) {
      final day = a.day.compareTo(b.day);
      return day != 0 ? day : a.key.compareTo(b.key);
    });
}

List<IsotretAward> weeklyIsotretRewards(Iterable<String> activeDays) {
  final counts = <String, int>{};
  final awards = <IsotretAward>[];
  for (final day in activeDays.toSet().toList()..sort()) {
    final date = _day(day);
    final monday = _dayKey(date.subtract(Duration(days: date.weekday - 1)));
    final count = counts.update(monday, (n) => n + 1, ifAbsent: () => 1);
    if (count == 3) awards.add(IsotretAward('weekly/$monday', day));
  }
  return awards;
}

// A confirmed boss victory is its own event category, not an ordinary task.
class BossRewardSource {
  const BossRewardSource({
    required this.id,
    required this.day,
    required this.rank,
    required this.confirmed,
  });
  final int id;
  final String day, rank;
  final bool confirmed;
}

class BossRewardAward {
  const BossRewardAward(this.sourceId, this.day, this.xp);
  final int sourceId, xp;
  final String day;
  RewardAmounts get reward => xpReward(xp);
  int get pesetas => reward.pesetas;
}

List<BossRewardAward> calculateBossRewards(Iterable<BossRewardSource> input) {
  final ids = <int>{};
  final sources = input.toList();
  for (final source in sources) {
    _day(source.day);
    rankReward(source.rank);
    if (!ids.add(source.id)) throw ArgumentError('Duplicate boss source ID');
  }
  sources.sort((a, b) {
    final day = a.day.compareTo(b.day);
    return day != 0 ? day : a.id.compareTo(b.id);
  });
  return [
    for (final source in sources)
      BossRewardAward(
          source.id, source.day, source.confirmed ? rankReward(source.rank) : 0)
  ];
}
