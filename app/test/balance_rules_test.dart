import 'package:app21/balance_rules.dart';
import 'package:flutter_test/flutter_test.dart';

OrdinaryRewardSource ordinary(int id, String day, int xp,
        {String? family,
        bool habit = false,
        List<RewardTag> tags = const []}) =>
    OrdinaryRewardSource(
        id: id,
        day: day,
        family: family ?? 'task/$id',
        rank: 'F',
        manualXp: xp,
        habit: habit,
        tags: tags);

void main() {
  const day = '2027-01-04';

  test('Ранги, ручная награда и распознавание старого режима', () {
    expect(rankRewards.values.toList(),
        [5, 10, 20, 35, 50, 75, 100, 150, 220, 300]);
    expect(rankReward('C'), 35);
    expect(baseReward('R'), 300);
    expect(baseReward('R', manualXp: 0), 0);
    expect(baseReward('F', manualXp: 300), 300);
    expect(maxManualReward, 300);
    expect(() => baseReward('F', manualXp: 301), throwsRangeError);
    expect(() => baseReward('F', manualXp: -1), throwsRangeError);
    expect(() => rankReward('X'), throwsArgumentError);
    expect(inferLegacyRewardMode('F', 1), RewardMode.rank);
    expect(inferLegacyRewardMode('C', 4), RewardMode.rank);
    expect(inferLegacyRewardMode('R', 10), RewardMode.rank);
    expect(inferLegacyRewardMode('C', 7), RewardMode.manual);
  });

  test('Накопительная кривая уровня, пять уровней на ранг', () {
    expect(xpAtLevel(1), 0);
    expect(xpForNextLevel(1), 200);
    expect(xpForNextLevel(2), 240);
    expect(xpAtLevel(2), 200);
    expect(xpAtLevel(3), 440);
    expect(xpAtLevel(4), 720);
    expect(xpAtLevel(6), 1400);
    expect(levelForXp(199), 1);
    expect(levelForXp(200), 2);
    expect(levelForXp(439), 2);
    expect(levelForXp(440), 3);
    expect(rankForLevel(levelForXp(1399)), 'F');
    expect(rankForLevel(levelForXp(1400)), 'E');
    expect(xpAtLevel(46), 48600);
    expect(rankForLevel(levelForXp(48599)), 'SSS');
    expect(rankForLevel(levelForXp(48600)), 'R');
    expect(rankForLevel(100), 'R');
    expect(() => levelForXp(-1), throwsArgumentError);
  });

  test(
      'Обычные награды: повтор по стабильной семье/дню, округление общей суммы',
      () {
    final results = calculateOrdinaryRewards([
      ordinary(4, day, 5, family: 'учеба'),
      ordinary(2, day, 5, family: 'УЧЁБА'),
      ordinary(1, day, 5, family: '  учёба   '),
      ordinary(3, day, 5, family: 'Учеба'),
      ordinary(5, '2027-01-06', 5, family: 'учеба'),
    ]);
    expect(results.map((r) => r.sourceId).toList(), [1, 2, 3, 4, 5]);
    expect(results.map((r) => r.repeatIndex).toList(), [1, 2, 3, 4, 1]);
    expect(results.map((r) => r.xp).toList(), [5, 2, 1, 0, 5]);
    expect(results.map((r) => r.pesetas).toList(), [25, 10, 5, 0, 25]);
    expect(
        () => calculateOrdinaryRewards(
            [ordinary(1, day, 5), ordinary(1, day, 5)]),
        throwsArgumentError);
  });

  test('Мягкие пороги маржинальны, дроби не теряются при разбиении', () {
    final crossing = calculateOrdinaryRewards([
      ordinary(1, day, 140),
      ordinary(2, day, 30),
      ordinary(3, day, 70),
      ordinary(4, day, 30),
    ]);
    expect(crossing.map((r) => r.xp).toList(), [140, 20, 35, 10]);
    expect(crossing.map((r) => r.xp).reduce((a, b) => a + b), 205);
    final small = calculateOrdinaryRewards([
      ordinary(1, day, 250),
      for (var i = 2; i <= 5; i++) ordinary(i, day, 1),
    ]);
    expect(small.map((r) => r.xp).toList(), [200, 0, 0, 0, 1]);
    expect(
        calculateOrdinaryRewards([
          ordinary(1, day, 254),
        ]).single.xp,
        201);
  });

  test(
      'Стрик с дня 2, потолок 15%, после мягкого порога и без штрафа за разрыв',
      () {
    final streak = calculateOrdinaryRewards([
      for (var i = 1; i <= 7; i++) ordinary(i, '2027-01-0$i', 100),
      ordinary(9, '2027-01-09', 100),
      ordinary(10, '2027-01-10', 100, habit: true),
      ordinary(11, '2027-01-11', 100),
    ]);
    expect(streak.map((r) => r.streakPercent).toList(),
        [0, 3, 6, 9, 12, 15, 15, 0, 0, 0]);
    expect(streak.map((r) => r.xp).toList(),
        [100, 103, 106, 109, 112, 115, 115, 100, 100, 100]);
    final crossing = calculateOrdinaryRewards([
      ordinary(1, '2027-01-03', 0),
      ordinary(2, day, 140),
      ordinary(3, day, 30, habit: true),
    ]);
    expect(crossing.map((r) => r.xp).toList(), [0, 144, 20]);
    expect(crossing[1].streakPercent, 3);
  });

  test('Общий профильный пул, стабильные остатки, ограничение характеристики',
      () {
    const trait = RewardTag(1, RewardTagKind.trait);
    const skill = RewardTag(2, RewardTagKind.skill);
    const otherTrait = RewardTag(3, RewardTagKind.trait);
    final split = splitProfileXp(5, [otherTrait, skill, trait, trait]);
    expect(
        split.map((r) => (r.tagId, r.xp)).toList(), [(1, 2), (2, 2), (3, 1)]);
    final weighted = splitProfileXp(
        5, [trait, const RewardTag(2, RewardTagKind.skill, weight: 3)]);
    expect(weighted.map((r) => r.xp).toList(), [1, 4]);
    expect(
        () => splitProfileXp(
            5, [trait, const RewardTag(1, RewardTagKind.trait, weight: 2)]),
        throwsArgumentError);

    final capped = calculateOrdinaryRewards([
      ordinary(1, day, 100, tags: [trait]),
      ordinary(2, day, 40, tags: [trait, skill]),
      ordinary(3, '2027-01-06', 50, tags: [trait]),
    ]);
    expect(capped[0].allocations.single.allocatedXp, 100);
    expect(capped[0].allocations.single.xp, 50);
    expect(capped[1].allocations.map((r) => (r.allocatedXp, r.xp)).toList(),
        [(20, 0), (20, 20)]);
    expect(capped[2].allocations.single.xp, 50);
    expect(profileRewardDelta(capped[0].allocations, []),
        {(RewardTagKind.trait, 1): -50});
    expect(traitScoreV2(20, 199), 20);
    expect(traitScoreV2(20, 200), 21);
    expect(traitScoreV2(99, 9999), 100);
    expect(
        [0, 99, 100, 399, 400, 1199, 1200, 2999, 3000]
            .map(skillTierV2)
            .toList(),
        [0, 0, 1, 1, 2, 2, 3, 3, 4]);
  });

  test(
      'Фокус суммирует полные блоки дня, потолок 20 и новое начисление на другой день',
      () {
    FocusRewardSource session(int id, int minutes, {String date = day}) =>
        FocusRewardSource(
            id: id, day: date, duration: Duration(minutes: minutes));
    final focus = calculateFocusRewards([
      session(3, 5),
      session(1, 10),
      session(2, 10),
      session(4, 75),
      session(5, 25),
      session(6, 25, date: '2027-01-05'),
    ]);
    expect(focus.map((r) => r.sourceId).toList(), [1, 2, 3, 4, 5, 6]);
    expect(focus.map((r) => r.xp).toList(), [0, 0, 5, 15, 0, 5]);
    expect(focus.map((r) => r.pesetas).toList(), [0, 0, 25, 75, 0, 25]);
    final corrected = calculateFocusRewards([session(2, 10), session(3, 5)]);
    expect(corrected.map((r) => r.xp).toList(), [0, 0]);
    expect(rewardDelta(focus[2].reward, corrected[1].reward),
        (xp: -5, pesetas: -25, isotret: 0));
    expect(() => calculateFocusRewards([session(1, 25), session(1, 25)]),
        throwsArgumentError);
  });

  test('Цели дают по 5 XP один раз на вид и дату; корректировка не дублирует',
      () {
    const water =
        GoalRewardSource(kind: GoalKind.water, day: day, reached: true);
    const sleep =
        GoalRewardSource(kind: GoalKind.sleep, day: day, reached: true);
    const steps =
        GoalRewardSource(kind: GoalKind.steps, day: day, reached: false);
    const undoWater =
        GoalRewardSource(kind: GoalKind.water, day: day, reached: false);
    final goals = calculateGoalRewards([water, sleep, water, steps]);
    expect(goals.map((r) => r.xp).toList(), [5, 5, 0]);
    expect(goals.map((r) => r.pesetas).toList(), [25, 25, 0]);
    expect(
        rewardDelta(goals.first.reward,
            calculateGoalRewards([undoWater]).single.reward),
        (xp: -5, pesetas: -25, isotret: 0));
    expect(() => calculateGoalRewards([water, undoWater]), throwsArgumentError);
  });

  test('Изотрет: одно достижение и одна недельная награда за три активных дня',
      () {
    final achievements = achievementIsotretRewards([
      const AchievementRewardSource(
          key: 'first', day: '2027-01-05', valid: true),
      const AchievementRewardSource(key: 'first', day: day, valid: true),
      const AchievementRewardSource(key: 'not-earned', day: day, valid: false),
    ]);
    expect(achievements.map((r) => (r.key, r.day, r.isotret)).toList(),
        [('achievement/first', day, 1)]);
    final weeks = weeklyIsotretRewards([
      day,
      day,
      '2027-01-05',
      '2027-01-06',
      '2027-01-07',
      '2027-01-11',
      '2027-01-12',
    ]);
    expect(weeks.map((r) => (r.key, r.day, r.isotret)).toList(),
        [('weekly/2027-01-04', '2027-01-06', 1)]);
  });

  test('Отмена начисления сохраняет долг без отрицательного доступного баланса',
      () {
    final grant = xpReward(5);
    expect(grant, (xp: 5, pesetas: 25, isotret: 0));
    final reverse = rewardDelta(grant, xpReward(0));
    expect(reverse, (xp: -5, pesetas: -25, isotret: 0));
    final signed = signedBalance([grant.pesetas, -12, reverse.pesetas]);
    expect(signed, -12);
    expect(spendablePesetas(signed), 0);
    expect(pesetaDeficit(signed), 12);
    expect(spendablePesetas(signedBalance([signed, 10, 5])), 3);
    expect(authorizedReward(xp: 2, pesetas: 0, isotret: 0),
        (xp: 2, pesetas: 0, isotret: 0));
  });
  test('Флешн подтверждённого босса даёт полную ранговую награду один раз', () {
    const won = BossRewardSource(id: 1, day: day, rank: 'R', confirmed: true);
    const pending =
        BossRewardSource(id: 2, day: day, rank: 'D', confirmed: false);
    const other = BossRewardSource(id: 3, day: day, rank: 'D', confirmed: true);
    final awards = calculateBossRewards([other, pending, won]);
    expect(awards.map((award) => award.xp).toList(), [300, 0, 20]);
    expect(awards.map((award) => award.pesetas).toList(), [1500, 0, 100]);
    expect(awards.first.reward.isotret, 0);
    expect(() => calculateBossRewards([won, won]), throwsArgumentError);
  });
}
